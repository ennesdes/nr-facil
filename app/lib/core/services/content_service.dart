import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../constants/app_config.dart';
import '../constants/storage_keys.dart';
import '../models/acknowledge_update_reason.dart';
import '../models/app_meta.dart';
import '../models/manifest.dart';
import '../models/sync_progress.dart';
import '../models/nr_index.dart';
import '../models/nr_structure.dart';
import '../models/reading_history_entry.dart';
import '../models/search_chunk.dart';
import '../utils/app_logger.dart';
import '../utils/crash_reporting.dart';
import '../utils/performance_monitoring.dart';
import '../utils/user_messages.dart';
import 'analytics_service.dart';
import 'local_notification_service.dart';

/// ContentService — sincronizar e cache de NRs offline.
///
/// Responsabilidades:
/// - Baixar manifest.json do GitHub raw periodicamente
/// - Download sob demanda: conteúdo completo só quando o usuário abre uma NR
/// - Prefetch em background: favoritas + índices de busca leves
/// - Cache em path_provider (getApplicationDocumentsDirectory)
/// - Detectar atualização: last_synced_hash vs last_seen_hash
///
/// Usar via GetX: `Get.find<ContentService>()`
/// Bindings: ContentService será injetado como permanent: true em Binding
class ContentService extends GetxService {
  ContentService({http.Client? httpClient, this._cacheDirOverride})
    : _httpClientOverride = httpClient;

  final http.Client? _httpClientOverride;
  final Directory? _cacheDirOverride;

  late final http.Client _httpClient;
  late final Directory _cacheDir;

  /// Estado reativo — manifest atualmente em memória
  final manifest = Rxn<Manifest>();

  /// Estado reativo — feed de atualizações (app_meta.json) em memória
  final appMeta = Rxn<AppMeta>();

  /// Estado reativo — se está sincronizando no momento
  final isSyncing = false.obs;

  /// True após a primeira tentativa de sync de metadados (boot ou manual).
  final initialSyncComplete = false.obs;

  /// Estado reativo — mensagem de erro da última operação (null = sucesso)
  final lastError = Rxn<String>();

  /// Timestamp da última sincronização bem-sucedida
  final lastSyncedAt = Rxn<DateTime>();

  /// Lista reativa de IDs de NRs favoritadas (ordem de exibição importa)
  final favoriteIds = <String>[].obs;

  /// Sinal explícito para UI reagir a mudanças em [favoriteIds].
  final favoritesVersion = 0.obs;

  /// NRs com download em andamento (lista sob demanda na UI).
  final downloadingNrIds = <String>{}.obs;

  /// Contagem reativa de atualizações não lidas
  final unreadUpdatesCount = 0.obs;

  /// Card de atualizações pendentes na home (reativo).
  final pendingUpdatesCardVisible = false.obs;

  /// Progresso do download em massa (null = ocioso).
  final bulkSyncProgress = Rxn<BulkSyncProgress>();

  /// True enquanto existir NR não revogada pendente de download offline completo.
  final offlineDownloadNeeded = false.obs;

  bool _bulkSyncCancelRequested = false;
  Future<SyncAllContentResult>? _ongoingBulkSync;

  /// Download em massa ativo (persiste ao sair da tela de Atualizações).
  bool get isBulkDownloading =>
      isSyncing.value && bulkSyncProgress.value != null;

  /// Última NR aberta (reativo — alimenta "Continuar leitura").
  final lastOpenedNrId = Rxn<String>();

  /// Incrementado quando histórico/progresso de leitura mudam (UI reativa).
  final readingHistoryVersion = 0.obs;

  /// Incrementado quando assets de uma NR terminam de baixar (UI reativa).
  final RxMap<String, int> nrAssetVersions = <String, int>{}.obs;

  static const int _downloadConcurrency = 3;

  /// Concorrência baixa para índices de busca — evita pico de rede/memória no 1º uso.
  static const int _searchIndexDownloadConcurrency = 1;

  Future<void>? _ongoingSearchIndexSync;
  final Map<String, Future<bool>> _ongoingNrDownloads = {};
  final isSearchIndexSyncing = false.obs;

  @override
  Future<void> onInit() async {
    super.onInit();
    _httpClient = _httpClientOverride ?? http.Client();
    _cacheDir = _cacheDirOverride ?? await getApplicationDocumentsDirectory();
    AppLogger.info('ContentService iniciado. Cache em: ${_cacheDir.path}');

    // Carregar favoritos antes do manifest (síncrono) para aba padrão correta
    _loadFavorites();

    lastOpenedNrId.value = GetStorage().read<String?>(StorageKeys.lastOpenedNr);

    // Carregar manifest do cache local ao iniciar
    await _loadManifestFromCache();
    _pruneOrphanFavorites();

    // Atualizar contagem de atualizações não lidas
    _updateUnreadCount();
    _updateOfflineDownloadNeeded();
    _refreshAnalyticsUserProperties();
  }

  @override
  void onClose() {
    _httpClient.close();
    super.onClose();
  }

  /// Sincronização completa de todas as NRs (comportamento legado).
  ///
  /// Usado pelo botão "Baixar tudo para offline". Para o boot normal, use
  /// [syncMetadata], [syncSearchIndices] e [prefetchFavorites].
  Future<bool> sync() async {
    final result = await syncAllContent();
    return result.success;
  }

  /// Baixar manifest + app_meta (boot e "Verificar atualizações").
  Future<bool> syncMetadata() async {
    if (isSyncing.value) {
      AppLogger.warning('Sincronização já em andamento');
      return false;
    }

    isSyncing.value = true;
    lastError.value = null;
    unawaited(AnalyticsService.maybe?.logSyncMetadataStarted());

    var success = false;
    try {
      success = await runPerformanceTrace('sync_metadata', _fetchRemoteMetadata);
      return success;
    } catch (e, st) {
      lastError.value = UserMessages.syncFailed;
      AppLogger.error('Erro na sincronização de metadados', e, st);
      await reportUnexpectedError('sync_metadata', e, st);
      return false;
    } finally {
      isSyncing.value = false;
      initialSyncComplete.value = true;
      final updatesCount = updatedNrs.length;
      unawaited(
        AnalyticsService.maybe?.logSyncMetadataResult(
          success: success,
          updatesAvailableCount: updatesCount,
        ),
      );
      unawaited(
        LocalNotificationService.maybe?.onSyncMetadataCompleted(
          success: success,
          updatesAvailableCount: updatesCount,
        ),
      );
    }
  }

  /// Manifest com ao menos uma NR disponível.
  bool get hasManifest => manifest.value?.nrs.isNotEmpty ?? false;

  /// Carregamento inicial sem cache local — exibir shimmer até o primeiro sync.
  bool get isManifestLoading => !hasManifest && !initialSyncComplete.value;

  Future<bool> _fetchRemoteMetadata() async {
    AppLogger.info('Iniciando sincronização de manifest...');

    final remoteManifest = await _downloadManifest();
    if (remoteManifest == null) {
      AppLogger.warning(
        'Falha ao sincronizar manifest remoto. Usando cache local.',
      );
      if (manifest.value == null) {
        lastError.value = UserMessages.noNetworkNoLocal;
        return false;
      }
      return true;
    }

    manifest.value = remoteManifest;
    await _downloadAppMeta();
    await _saveManifestToCache(remoteManifest);

    _establishUpdatesBaselineIfNeeded();
    _pruneOrphanFavorites();

    lastSyncedAt.value = DateTime.now();
    GetStorage().write(
      StorageKeys.lastSyncedAt,
      lastSyncedAt.value!.toIso8601String(),
    );
    _updateUnreadCount();

    AppLogger.info('Metadados sincronizados com sucesso');
    _updateOfflineDownloadNeeded();
    return true;
  }

  /// Baixa search_index.json de NRs não revogadas (~4 MB total).
  ///
  /// Não roda no boot — acionado ao abrir a aba Buscar ou após sync manual.
  /// Chamadas concorrentes compartilham a mesma execução.
  Future<void> syncSearchIndices() async {
    final ongoing = _ongoingSearchIndexSync;
    if (ongoing != null) {
      await ongoing;
      return;
    }

    final future = _runSearchIndexSync();
    _ongoingSearchIndexSync = future;
    try {
      await future;
    } finally {
      if (identical(_ongoingSearchIndexSync, future)) {
        _ongoingSearchIndexSync = null;
      }
    }
  }

  Future<void> _runSearchIndexSync() async {
    final currentManifest = manifest.value;
    if (currentManifest == null) return;

    final entries = currentManifest.nrs
        .where((entry) => !entry.isRevoked)
        .toList();

    final pending = entries.where((entry) {
      final localHash = GetStorage().read(
        StorageKeys.nrSearchIndexSyncedHash(entry.id),
      );
      return entry.hash != localHash;
    }).length;

    if (pending == 0) {
      AppLogger.debug('Índices de busca já atualizados');
      return;
    }

    isSearchIndexSyncing.value = true;
    AppLogger.info(
      'Sincronizando índices de busca ($pending de ${entries.length} NRs)...',
    );

    try {
      await _forEachConcurrent(entries, (nrEntry) async {
        final localHash = GetStorage().read(
          StorageKeys.nrSearchIndexSyncedHash(nrEntry.id),
        );
        if (nrEntry.hash == localHash) {
          return;
        }

        try {
          final nrDir = Directory('${_cacheDir.path}/content/${nrEntry.id}');
          if (!nrDir.existsSync()) {
            nrDir.createSync(recursive: true);
          }

          await _downloadFile(
            url: '${AppConfig.contentBaseUrl}/${nrEntry.id}/search_index.json',
            savePath: '${nrDir.path}/search_index.json',
            retries: AppConfig.maxRetries,
          );

          GetStorage().write(
            StorageKeys.nrSearchIndexSyncedHash(nrEntry.id),
            nrEntry.hash,
          );
        } catch (e) {
          AppLogger.warning(
            'Falha ao baixar search_index de ${nrEntry.id}: $e',
          );
        }
      }, concurrency: _searchIndexDownloadConcurrency);

      AppLogger.info('Índices de busca sincronizados');
    } finally {
      isSearchIndexSyncing.value = false;
    }
  }

  /// Prefetch completo das NRs favoritas com hash desatualizado.
  Future<void> prefetchFavorites() async {
    if (favoriteIds.isEmpty) return;

    AppLogger.info('Prefetch de ${favoriteIds.length} favorita(s)...');

    for (final nrId in favoriteIds) {
      final entry = manifest.value?.findNr(nrId);
      if (entry == null || entry.isRevoked) continue;

      final localHash = GetStorage().read(StorageKeys.nrLastSyncedHash(nrId));
      if (entry.hash == localHash) continue;

      try {
        await _downloadNr(entry);
      } catch (e) {
        AppLogger.warning('Falha no prefetch de favorita $nrId: $e');
      }
    }

    AppLogger.info('Prefetch de favoritas concluído');
  }

  /// Solicita cancelamento do download em massa em andamento.
  void cancelBulkSync() {
    if (isSyncing.value && bulkSyncProgress.value != null) {
      _bulkSyncCancelRequested = true;
      AppLogger.info('Cancelamento de download em massa solicitado');
    }
  }

  /// Baixa todas as NRs não revogadas desatualizadas no cache local.
  Future<SyncAllContentResult> syncAllContent() async {
    final ongoing = _ongoingBulkSync;
    if (ongoing != null) return ongoing;

    if (isSyncing.value) {
      AppLogger.warning('Sincronização já em andamento');
      return const SyncAllContentResult(
        success: false,
        downloadedCount: 0,
        totalToDownload: 0,
        reachedNetwork: false,
      );
    }

    final future = _runBulkSyncAllContent();
    _ongoingBulkSync = future;
    try {
      return await future;
    } finally {
      if (identical(_ongoingBulkSync, future)) {
        _ongoingBulkSync = null;
      }
    }
  }

  Future<SyncAllContentResult> _runBulkSyncAllContent() async {
    isSyncing.value = true;
    lastError.value = null;
    _bulkSyncCancelRequested = false;
    bulkSyncProgress.value = const BulkSyncProgress(
      completed: 0,
      total: 0,
      phase: BulkSyncPhase.preparing,
    );

    final previousSyncedAt = lastSyncedAt.value;
    var downloadedCount = 0;
    var totalToDownload = 0;

    try {
      return await runPerformanceTrace('sync_all_content', () async {
        final metadataOk = await _fetchRemoteMetadata();
        if (_bulkSyncCancelRequested) {
          return SyncAllContentResult(
            success: true,
            downloadedCount: 0,
            totalToDownload: 0,
            reachedNetwork: lastSyncedAt.value != previousSyncedAt,
            cancelled: true,
          );
        }

        if (!metadataOk && manifest.value == null) {
          return const SyncAllContentResult(
            success: false,
            downloadedCount: 0,
            totalToDownload: 0,
            reachedNetwork: false,
          );
        }

        final remoteManifest = manifest.value;
        if (remoteManifest == null) {
          return const SyncAllContentResult(
            success: false,
            downloadedCount: 0,
            totalToDownload: 0,
            reachedNetwork: false,
          );
        }

        final toDownload = remoteManifest.nrs
            .where((entry) => _needsFullDownload(entry))
            .toList();
        totalToDownload = toDownload.length;

        bulkSyncProgress.value = BulkSyncProgress(
          completed: 0,
          total: totalToDownload,
          phase: BulkSyncPhase.downloading,
        );

        for (final nrEntry in toDownload) {
          if (_bulkSyncCancelRequested) {
            AppLogger.info(
              'Download em massa cancelado após $downloadedCount de '
              '$totalToDownload normas',
            );
            return SyncAllContentResult(
              success: true,
              downloadedCount: downloadedCount,
              totalToDownload: totalToDownload,
              reachedNetwork: lastSyncedAt.value != previousSyncedAt,
              cancelled: true,
            );
          }

          bulkSyncProgress.value = BulkSyncProgress(
            completed: downloadedCount,
            total: totalToDownload,
            currentNrLabel: nrEntry.nrLabel,
            phase: BulkSyncPhase.downloading,
          );

          AppLogger.info('Sincronizando NR ${nrEntry.id}...');
          await _downloadNr(nrEntry);
          downloadedCount++;

          if (_bulkSyncCancelRequested) {
            AppLogger.info(
              'Download em massa cancelado após $downloadedCount de '
              '$totalToDownload normas',
            );
            return SyncAllContentResult(
              success: true,
              downloadedCount: downloadedCount,
              totalToDownload: totalToDownload,
              reachedNetwork: lastSyncedAt.value != previousSyncedAt,
              cancelled: true,
            );
          }

          bulkSyncProgress.value = BulkSyncProgress(
            completed: downloadedCount,
            total: totalToDownload,
            currentNrLabel: nrEntry.nrLabel,
            phase: BulkSyncPhase.downloading,
          );
        }

        AppLogger.info('Sincronização completa concluída com sucesso');
        return SyncAllContentResult(
          success: true,
          downloadedCount: downloadedCount,
          totalToDownload: totalToDownload,
          reachedNetwork: lastSyncedAt.value != previousSyncedAt,
        );
      });
    } catch (e, st) {
      lastError.value = UserMessages.syncFailed;
      AppLogger.error('Erro na sincronização completa', e, st);
      await reportUnexpectedError('sync_all_content', e, st);
      return SyncAllContentResult(
        success: false,
        downloadedCount: downloadedCount,
        totalToDownload: totalToDownload,
        reachedNetwork: lastSyncedAt.value != previousSyncedAt,
      );
    } finally {
      isSyncing.value = false;
      bulkSyncProgress.value = null;
      _bulkSyncCancelRequested = false;
      _updateOfflineDownloadNeeded();
    }
  }

  void _updateOfflineDownloadNeeded() {
    final currentManifest = manifest.value;
    if (currentManifest == null || currentManifest.nrs.isEmpty) {
      offlineDownloadNeeded.value = false;
      _refreshAnalyticsUserProperties();
      return;
    }

    offlineDownloadNeeded.value = currentManifest.nrs.any(_needsFullDownload);
    _refreshAnalyticsUserProperties();
  }

  /// NRs não revogadas com pacote offline completo (para user properties).
  int get downloadedNrCount {
    final currentManifest = manifest.value;
    if (currentManifest == null) return 0;
    return currentManifest.nrs
        .where((entry) => !entry.isRevoked && isNrFullyCached(entry.id))
        .length;
  }

  void _refreshAnalyticsUserProperties() {
    final hasProfile = GetStorage().read(StorageKeys.companyProfile) != null;
    unawaited(
      AnalyticsService.maybe?.refreshUserProperties(
        downloadedNrCount: downloadedNrCount,
        favoriteCount: favoriteIds.length,
        hasCompanyProfile: hasProfile,
      ),
    );
  }

  /// NR precisa de download completo quando o pacote offline está ausente
  /// ou inconsistente com o hash do manifest.
  bool _needsFullDownload(ManifestEntry entry) {
    if (entry.isRevoked) return false;
    if (!isNrFullyCached(entry.id)) return true;
    if (!isNrContentCached(entry.id)) return true;
    return false;
  }

  /// Verifica se o texto da NR (.md) está em cache e atualizado.
  bool isNrContentCached(String nrId) {
    final entry = manifest.value?.findNr(nrId);
    if (entry == null) return false;

    final mdFile = File('${_cacheDir.path}/content/$nrId/$nrId.md');
    if (!mdFile.existsSync()) return false;

    final coreHash = GetStorage().read(StorageKeys.nrCoreSyncedHash(nrId));
    return entry.hash == coreHash;
  }

  /// Verifica se a NR está totalmente offline (texto + assets tentados).
  bool isNrFullyCached(String nrId) {
    final entry = manifest.value?.findNr(nrId);
    if (entry == null) return false;

    final syncedHash = GetStorage().read(StorageKeys.nrLastSyncedHash(nrId));
    return entry.hash == syncedHash;
  }

  /// Baixa uma NR para leitura: core bloqueante, depois assets até offline completo.
  Future<bool> downloadNrForReading(String nrId) async {
    final entry = manifest.value?.findNr(nrId);
    if (entry == null) {
      lastError.value = UserMessages.nrNotAvailable(nrId);
      return false;
    }
    if (entry.isRevoked) {
      lastError.value = UserMessages.nrRevoked;
      return false;
    }
    if (isNrFullyCached(nrId)) {
      return true;
    }

    final ongoing = _ongoingNrDownloads[nrId];
    if (ongoing != null) {
      return ongoing;
    }

    final future = _runDownloadForReading(entry);
    _ongoingNrDownloads[nrId] = future;
    try {
      return await future;
    } finally {
      if (identical(_ongoingNrDownloads[nrId], future)) {
        _ongoingNrDownloads.remove(nrId);
      }
    }
  }

  Future<bool> _runDownloadForReading(ManifestEntry entry) async {
    final nrId = entry.id;
    _trackNrDownloadStart(nrId);
    var succeeded = false;
    try {
      succeeded = await runPerformanceTrace('download_for_reading', () async {
        if (!isNrContentCached(nrId)) {
          await _downloadNrCore(entry);
        }
        if (!isNrFullyCached(nrId)) {
          await _downloadNrAssets(entry);
        }
        return isNrContentCached(nrId);
      }, attributes: {'nr_id': nrId});
      if (succeeded) {
        unawaited(AnalyticsService.maybe?.logNrDownloadSuccess(nrId));
        _refreshAnalyticsUserProperties();
      } else {
        unawaited(
          AnalyticsService.maybe?.logNrDownloadFail(
            nrId,
            errorCode: AnalyticsService.errorCodeUnknown,
          ),
        );
      }
      return succeeded;
    } catch (e, st) {
      lastError.value = UserMessages.nrDownloadFailed;
      AppLogger.error('Erro no download para leitura de $nrId', e, st);
      await reportUnexpectedError('download_for_reading:$nrId', e, st);
      unawaited(
        AnalyticsService.maybe?.logNrDownloadFail(
          nrId,
          errorCode: AnalyticsService.errorCodeUnknown,
        ),
      );
      return false;
    } finally {
      _trackNrDownloadEnd(nrId);
    }
  }

  void _trackNrDownloadStart(String nrId) {
    if (downloadingNrIds.contains(nrId)) return;
    downloadingNrIds.add(nrId);
    downloadingNrIds.refresh();
  }

  void _trackNrDownloadEnd(String nrId) {
    if (!downloadingNrIds.contains(nrId)) return;
    downloadingNrIds.remove(nrId);
    downloadingNrIds.refresh();
  }

  /// Baixa uma NR específica sob demanda (pacote completo).
  Future<bool> downloadNrIfNeeded(String nrId) async {
    final entry = manifest.value?.findNr(nrId);
    if (entry == null) {
      lastError.value = UserMessages.nrNotAvailable(nrId);
      unawaited(
        AnalyticsService.maybe?.logNrDownloadFail(
          nrId,
          errorCode: AnalyticsService.errorCodeNotFound,
        ),
      );
      return false;
    }
    if (entry.isRevoked) {
      lastError.value = UserMessages.nrRevoked;
      unawaited(
        AnalyticsService.maybe?.logNrDownloadFail(
          nrId,
          errorCode: AnalyticsService.errorCodeRevoked,
        ),
      );
      return false;
    }

    if (isNrFullyCached(nrId)) {
      _notifyAssetsUpdated(nrId);
      return true;
    }

    final ongoing = _ongoingNrDownloads[nrId];
    if (ongoing != null) {
      return ongoing;
    }

    if (downloadingNrIds.contains(nrId)) {
      return false;
    }

    _trackNrDownloadStart(nrId);
    try {
      await runPerformanceTrace(
        'download_nr',
        () => _downloadNr(entry),
        attributes: {'nr_id': nrId},
      );
      return true;
    } catch (e, st) {
      lastError.value = UserMessages.nrDownloadFailed;
      AppLogger.error('Erro no download sob demanda de $nrId', e, st);
      await reportUnexpectedError('download_nr:$nrId', e, st);
      return false;
    } finally {
      _trackNrDownloadEnd(nrId);
    }
  }

  bool isNrDownloading(String nrId) => downloadingNrIds.contains(nrId);

  /// Download completo de uma NR (.md + JSONs + assets).
  Future<void> _downloadNr(ManifestEntry entry) async {
    final nrId = entry.id;
    try {
      await _downloadNrCore(entry);
      final nrDir = Directory('${_cacheDir.path}/content/$nrId');
      await _downloadAssets(nrDir, nrId);
      GetStorage().write(StorageKeys.nrLastSyncedHash(nrId), entry.hash);
      _notifyAssetsUpdated(nrId);
      _updateOfflineDownloadNeeded();
      AppLogger.info('NR $nrId sincronizada com sucesso');
      unawaited(AnalyticsService.maybe?.logNrDownloadSuccess(nrId));
    } catch (e, st) {
      unawaited(
        AnalyticsService.maybe?.logNrDownloadFail(
          nrId,
          errorCode: AnalyticsService.errorCodeUnknown,
        ),
      );
      rethrow;
    }
  }

  /// Fase 1: texto e JSONs auxiliares (rápido — suficiente para abrir o leitor).
  Future<void> _downloadNrCore(ManifestEntry entry) async {
    try {
      final nrDir = Directory('${_cacheDir.path}/content/${entry.id}');
      final assetsDir = Directory('${nrDir.path}/assets');

      if (!nrDir.existsSync()) {
        nrDir.createSync(recursive: true);
      }
      if (!assetsDir.existsSync()) {
        assetsDir.createSync(recursive: true);
      }

      await _downloadFile(
        url: entry.url,
        savePath: '${nrDir.path}/${entry.id}.md',
        retries: AppConfig.maxRetries,
      );

      for (final jsonName in [
        'index.json',
        'search_index.json',
        'structure.json',
      ]) {
        try {
          await _downloadFile(
            url: '${AppConfig.contentBaseUrl}/${entry.id}/$jsonName',
            savePath: '${nrDir.path}/$jsonName',
            retries: AppConfig.maxRetries,
          );
        } catch (e) {
          AppLogger.warning('Falha ao baixar $jsonName de ${entry.id}: $e');
        }
      }

      GetStorage().write(StorageKeys.nrCoreSyncedHash(entry.id), entry.hash);
      GetStorage().write(
        StorageKeys.nrSearchIndexSyncedHash(entry.id),
        entry.hash,
      );
      _notifyAssetsUpdated(entry.id);
    } catch (e, st) {
      AppLogger.error('Erro ao baixar core de NR ${entry.id}', e, st);
      rethrow;
    }
  }

  Future<void> _downloadNrAssets(ManifestEntry entry) async {
    final nrId = entry.id;

    try {
      final nrDir = Directory('${_cacheDir.path}/content/$nrId');
      await _downloadAssets(nrDir, nrId);
      GetStorage().write(StorageKeys.nrLastSyncedHash(nrId), entry.hash);
      _notifyAssetsUpdated(nrId);
      _updateOfflineDownloadNeeded();
      AppLogger.info('Assets de $nrId sincronizados');
    } catch (e, st) {
      AppLogger.error('Erro ao baixar assets de $nrId', e, st);
      await reportUnexpectedError('download_nr_assets:$nrId', e, st);
    }
  }

  void _notifyAssetsUpdated(String nrId) {
    nrAssetVersions[nrId] = (nrAssetVersions[nrId] ?? 0) + 1;
    nrAssetVersions.refresh();
  }

  Future<void> _forEachConcurrent<T>(
    List<T> items,
    Future<void> Function(T item) action, {
    int concurrency = _downloadConcurrency,
  }) async {
    if (items.isEmpty) return;

    var index = 0;
    Future<void> worker() async {
      while (true) {
        final currentIndex = index++;
        if (currentIndex >= items.length) return;
        await action(items[currentIndex]);
      }
    }

    final workerCount = concurrency.clamp(1, items.length);
    await Future.wait(List.generate(workerCount, (_) => worker()));
  }

  /// Download dos assets (imagens/tabelas) referenciados no `.md` de uma NR.
  ///
  /// GitHub raw não suporta listing de diretório, então não há como descobrir
  /// os arquivos de assets de uma NR além do que o próprio `.md` referencia.
  /// Estratégia: ler o `.md` já baixado e extrair todo caminho relativo usado
  /// em sintaxe de imagem markdown `![alt](assets/...)`, baixando cada um.
  ///
  /// Falha em um asset individual não aborta a sincronização da NR — a NR
  /// deve ficar legível mesmo que uma imagem específica falhe.
  static final _mdImageRefPattern = RegExp(
    r'!\[[^\]]*\]\((?:\.\./)?(assets/[^)\s]+)\)',
  );

  static final _jsonAssetRefPattern = RegExp(
    r'"src"\s*:\s*"\.\./(assets/[^"]+)"',
  );

  /// Extrai caminhos `assets/...` referenciados no markdown e no structure.json.
  @visibleForTesting
  static Set<String> collectAssetPaths({
    required String markdown,
    String? structureJson,
  }) {
    final paths = _mdImageRefPattern
        .allMatches(markdown)
        .map((m) => m.group(1)!)
        .toSet();
    if (structureJson != null) {
      paths.addAll(
        _jsonAssetRefPattern.allMatches(structureJson).map((m) => m.group(1)!),
      );
    }
    return paths;
  }

  Future<void> _downloadAssets(Directory nrDir, String nrId) async {
    final mdFile = File('${nrDir.path}/$nrId.md');
    if (!mdFile.existsSync()) return;

    final content = await mdFile.readAsString();
    String? structureJson;
    final structureFile = File('${nrDir.path}/structure.json');
    if (structureFile.existsSync()) {
      structureJson = await structureFile.readAsString();
    }

    final relativePaths = collectAssetPaths(
      markdown: content,
      structureJson: structureJson,
    );

    await _forEachConcurrent(relativePaths.toList(), (relativePath) async {
      try {
        final savePath = '${nrDir.path}/$relativePath';
        final saveDir = File(savePath).parent;
        if (!saveDir.existsSync()) {
          saveDir.createSync(recursive: true);
        }

        await _downloadFile(
          url: '${AppConfig.contentBaseUrl}/$nrId/$relativePath',
          savePath: savePath,
          retries: AppConfig.maxRetries,
        );
      } catch (e) {
        AppLogger.warning('Falha ao baixar asset $relativePath de $nrId: $e');
      }
    });
  }

  /// Baixar um arquivo remoto para o cache local.
  ///
  /// Implementa retry com backoff exponencial.
  /// Se todas as tentativas falharem, lança exceção.
  Future<void> _downloadFile({
    required String url,
    required String savePath,
    required int retries,
  }) async {
    int attempt = 0;
    while (attempt < retries) {
      try {
        AppLogger.debug('Baixando: $url (tentativa $attempt)');

        final response = await _httpClient
            .get(Uri.parse(url))
            .timeout(Duration(seconds: AppConfig.syncTimeoutSeconds));

        if (response.statusCode == 200) {
          final file = File(savePath);
          await file.writeAsBytes(response.bodyBytes);
          AppLogger.debug('Arquivo salvo: $savePath');
          return; // Sucesso
        } else if (response.statusCode == 404) {
          throw HttpException('Arquivo não encontrado: $url (404)');
        } else {
          throw HttpException('HTTP ${response.statusCode}: $url');
        }
      } catch (e) {
        attempt++;
        if (attempt >= retries) {
          AppLogger.error('Falha permanente após $retries tentativas: $url');
          rethrow;
        }
        // Esperar antes de retentar
        await Future.delayed(Duration(seconds: AppConfig.retryDelaySeconds));
      }
    }
  }

  /// Baixar manifest.json do GitHub raw.
  ///
  /// Retorna null se falhar (erro de rede, timeout, etc).
  /// Lança ManifestParseException se o JSON for inválido.
  Future<Manifest?> _downloadManifest() async {
    try {
      AppLogger.debug('Baixando manifest de: ${AppConfig.manifestUrl}');

      final response = await _httpClient
          .get(Uri.parse(AppConfig.manifestUrl))
          .timeout(Duration(seconds: AppConfig.syncTimeoutSeconds));

      if (response.statusCode != 200) {
        AppLogger.warning(
          'Falha ao baixar manifest: HTTP ${response.statusCode}',
        );
        return null;
      }

      // Parse JSON
      final jsonMap =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final remoteManifest = Manifest.fromMap(jsonMap);

      AppLogger.info(
        'Manifest baixado: ${remoteManifest.nrs.length} NRs encontradas',
      );
      return remoteManifest;
    } on TimeoutException catch (e) {
      AppLogger.warning('Timeout ao baixar manifest: $e');
      return null;
    } on SocketException catch (e) {
      AppLogger.warning('Erro de rede ao baixar manifest: $e');
      return null;
    } catch (e, st) {
      AppLogger.error('Erro ao baixar manifest', e, st);
      await reportUnexpectedError('download_manifest', e, st);
      return null;
    }
  }

  /// Baixar app_meta.json do GitHub raw.
  ///
  /// Retorna silenciosamente em caso de falha (erro de rede, timeout, JSON inválido).
  /// Falha não deve interromper o sync do manifest, que é o dado essencial.
  /// Chama factory AppMeta.fromJson, que lança AppMetaParseException em caso de parse error.
  Future<void> _downloadAppMeta() async {
    try {
      AppLogger.debug('Baixando app_meta de: ${AppConfig.appMetaUrl}');

      final response = await _httpClient
          .get(Uri.parse(AppConfig.appMetaUrl))
          .timeout(Duration(seconds: AppConfig.syncTimeoutSeconds));

      if (response.statusCode != 200) {
        AppLogger.warning(
          'Falha ao baixar app_meta: HTTP ${response.statusCode}',
        );
        return;
      }

      // Parse JSON
      final jsonMap =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      appMeta.value = AppMeta.fromJson(jsonMap);

      AppLogger.info(
        'AppMeta baixado: ${appMeta.value?.updates.length ?? 0} atualizações encontradas',
      );
    } on TimeoutException catch (e) {
      AppLogger.warning('Timeout ao baixar app_meta: $e');
      // Continuar sem falhar
    } on SocketException catch (e) {
      AppLogger.warning('Erro de rede ao baixar app_meta: $e');
      // Continuar sem falhar
    } catch (e, st) {
      AppLogger.warning('Erro ao baixar/parsear app_meta: $e');
      AppLogger.debug('Stack trace: $st');
      // Continuar sem falhar — feed de atualizações é um "nice to have"
    }
  }

  static const _bundledManifestAsset = 'assets/seed/manifest.json';

  /// Carregar manifest do cache local ou do pacote (primeira execução offline).
  ///
  /// Executado no onInit() para restaurar estado anterior.
  /// Se cache estiver corrompido, tenta o manifest embutido no app.
  Future<void> _loadManifestFromCache() async {
    try {
      final manifestFile = File('${_cacheDir.path}/manifest.json');

      if (manifestFile.existsSync()) {
        final content = await manifestFile.readAsString();
        final jsonMap = jsonDecode(content) as Map<String, dynamic>;
        manifest.value = Manifest.fromMap(jsonMap);

        final lastSyncedStr =
            GetStorage().read(StorageKeys.lastSyncedAt) as String?;
        if (lastSyncedStr != null) {
          lastSyncedAt.value = DateTime.parse(lastSyncedStr);
        }

        AppLogger.info(
          'Manifest carregado do cache: ${manifest.value?.nrs.length ?? 0} NRs',
        );
        _establishUpdatesBaselineIfNeeded();
        return;
      }

      AppLogger.debug('Sem manifest.json em cache — tentando asset embutido');
      await _loadBundledManifest();
    } catch (e) {
      AppLogger.warning('Falha ao carregar manifest do cache: $e');
      await _loadBundledManifest();
    }
  }

  /// Carrega o manifest embutido no pacote do app (assets/seed) para exibir a
  /// lista de NRs offline antes da primeira sincronização real.
  ///
  /// Não estabelece o baseline de atualizações aqui: os hashes do seed são
  /// congelados na data do build e ficam desatualizados em relação ao
  /// conteúdo publicado no repositório, então usá-los como baseline marcaria
  /// NRs como "atualizadas" incorretamente assim que o primeiro sync real
  /// (via [_fetchRemoteMetadata]) trouxer os hashes verdadeiros. O baseline é
  /// estabelecido apenas com dados de cache/sync genuínos.
  Future<void> _loadBundledManifest() async {
    try {
      final content = await rootBundle.loadString(_bundledManifestAsset);
      final jsonMap = jsonDecode(content) as Map<String, dynamic>;
      manifest.value = Manifest.fromMap(jsonMap);
      AppLogger.info(
        'Manifest embutido carregado: ${manifest.value?.nrs.length ?? 0} NRs',
      );
    } catch (e) {
      AppLogger.warning('Falha ao carregar manifest embutido: $e');
    }
  }

  /// Salvar manifest no cache local.
  Future<void> _saveManifestToCache(Manifest manifest) async {
    try {
      final manifestFile = File('${_cacheDir.path}/manifest.json');

      if (!manifestFile.parent.existsSync()) {
        manifestFile.parent.createSync(recursive: true);
      }

      final jsonMap = manifest.toMap();
      await manifestFile.writeAsString(jsonEncode(jsonMap));

      AppLogger.debug('Manifest salvo em cache');
    } catch (e, st) {
      AppLogger.error('Erro ao salvar manifest em cache', e, st);
      rethrow;
    }
  }

  /// Ler conteúdo de uma NR (.md) do cache local.
  ///
  /// Retorna null se arquivo não existir (NR não foi sincronizada).
  /// Lança exceção se houver erro de I/O.
  Future<String?> readNrContent(String nrId) async {
    try {
      final mdFile = File('${_cacheDir.path}/content/$nrId/$nrId.md');

      if (!mdFile.existsSync()) {
        AppLogger.warning('NR $nrId não encontrada em cache');
        return null;
      }

      return await mdFile.readAsString();
    } catch (e, st) {
      AppLogger.error('Erro ao ler conteúdo de NR $nrId', e, st);
      rethrow;
    }
  }

  /// Obter caminho local de um asset (imagem, tabela, etc) de uma NR.
  ///
  /// [assetRef] é o valor do `src` no markdown/structure (ex.:
  /// `../assets/pages/page-001.png` ou `assets/pages/page-001.png`).
  /// Retorna caminho absoluto. Verificar com File(path).exists() antes de usar.
  String getAssetPath(String nrId, String assetRef) {
    final relative = assetRef.replaceFirst(RegExp(r'^\.\./'), '');
    return '${_cacheDir.path}/content/$nrId/$relative';
  }

  /// Na primeira sincronização do dispositivo, grava `last_seen_hash` com o hash
  /// atual de cada NR para que a instalação nova não mostre tudo como "atualizado".
  ///
  /// NRs sem `last_seen_hash` recebem o hash do manifest; hashes já gravados
  /// (ex.: atualização pendente) não são sobrescritos. NRs novas no manifest
  /// depois do baseline continuam com `last_seen_hash` nulo e aparecem como novidade.
  void _establishUpdatesBaselineIfNeeded() {
    if (GetStorage().read(StorageKeys.updatesBaselineEstablished) == true) {
      return;
    }

    final current = manifest.value;
    if (current == null || current.nrs.isEmpty) return;

    for (final entry in current.nrs) {
      final seen =
          GetStorage().read(StorageKeys.nrLastSeenHash(entry.id)) as String?;
      if (seen == null) {
        GetStorage().write(StorageKeys.nrLastSeenHash(entry.id), entry.hash);
      }
    }

    GetStorage().write(StorageKeys.updatesBaselineEstablished, true);
    AppLogger.debug(
      'Baseline de atualizações estabelecido (${current.nrs.length} NRs)',
    );
  }

  /// Verificar se há atualização para uma NR.
  ///
  /// Novo = (hash remoto no manifest) ≠ (last_seen_hash local)
  /// Usar isso para exibir badge 🆕 em favoritos/listas.
  bool hasUpdate(String nrId) {
    final entry = manifest.value?.findNr(nrId);
    if (entry == null) return false;

    final lastSeenHash =
        GetStorage().read(StorageKeys.nrLastSeenHash(nrId)) as String?;
    return entry.hash != lastSeenHash;
  }

  /// Marcar NR como revisada — grava `last_seen_hash` com o hash atual do manifest.
  ///
  /// Preferir [acknowledgeNrUpdate] na UI para registrar analytics e motivo.
  void markNrAsSeen(String nrId) {
    final entry = manifest.value?.findNr(nrId);
    if (entry != null) {
      GetStorage().write(StorageKeys.nrLastSeenHash(nrId), entry.hash);
      AppLogger.debug('NR $nrId marcada como revisada');
      _updateUnreadCount();
    }
  }

  /// Usuário concluiu a revisão do diff (ver `AcknowledgeUpdateReason`).
  void acknowledgeNrUpdate(
    String nrId, {
    required AcknowledgeUpdateReason reason,
  }) {
    if (!hasUpdate(nrId)) return;
    markNrAsSeen(nrId);
    unawaited(
      AnalyticsService.maybe?.logAcknowledgeUpdate(nrId, reason: reason),
    );
  }

  /// Obter lista de NRs com atualizações pendentes (não revogadas).
  ///
  /// Retorna lista vazia se nenhuma atualização disponível ou se manifest não está carregado.
  List<ManifestEntry> get updatedNrs {
    if (manifest.value == null) return [];
    return manifest.value!.nrs
        .where((entry) => !entry.isRevoked && hasUpdate(entry.id))
        .toList();
  }

  /// Atualizar contagem reativa de atualizações não lidas.
  ///
  /// Chamado internamente após marcar NR como vista ou carregar manifest.
  void _updateUnreadCount() {
    unreadUpdatesCount.value = updatedNrs.length;
    _refreshPendingUpdatesCardVisibility();
  }

  /// Snapshot ordenado dos IDs com atualização pendente (para dismiss do card).
  String pendingUpdatesSnapshot() {
    final ids = updatedNrs.map((entry) => entry.id).toList()..sort();
    return ids.join(',');
  }

  /// Atualiza visibilidade do card de atualizações na home.
  void _refreshPendingUpdatesCardVisibility() {
    if (updatedNrs.isEmpty) {
      pendingUpdatesCardVisible.value = false;
      return;
    }

    final current = pendingUpdatesSnapshot();
    final dismissed = GetStorage().read<String?>(
      StorageKeys.pendingUpdatesCardDismissedSnapshot,
    );
    final shouldShow = current != dismissed;
    final wasVisible = pendingUpdatesCardVisible.value;
    pendingUpdatesCardVisible.value = shouldShow;
    if (shouldShow && !wasVisible) {
      unawaited(
        AnalyticsService.maybe?.logUpdatesCardShown(updatedNrs.length),
      );
    }
  }

  /// Dispensar card de atualizações pendentes na home.
  void dismissPendingUpdatesCard() {
    final pendingCount = updatedNrs.length;
    GetStorage().write(
      StorageKeys.pendingUpdatesCardDismissedSnapshot,
      pendingUpdatesSnapshot(),
    );
    pendingUpdatesCardVisible.value = false;
    unawaited(
      AnalyticsService.maybe?.logUpdatesCardDismissed(pendingCount),
    );
  }

  /// Buscar entrada de atualização mais recente para uma NR.
  ///
  /// build_app_meta.py sempre acrescenta entradas novas ao final de `updates[]`
  /// (ordem cronológica de inserção) — não é preciso reordenar por `createdAt`,
  /// só pegar a última ocorrência da NR na lista. Retorna null se nenhuma
  /// entrada for encontrada.
  UpdateEntry? updateEntryFor(String nrId) {
    final entries = appMeta.value?.updates;
    if (entries == null) return null;

    for (var i = entries.length - 1; i >= 0; i--) {
      if (entries[i].nrId == nrId) return entries[i];
    }
    return null;
  }

  /// Comparação semver simples para determinar se atualização obrigatória é necessária.
  ///
  /// Formato esperado: major.minor.patch (ex: "1.2.0", "1.0.5")
  /// Retorna true se installedVersion < minVersion.
  bool _compareVersions(String installedVersion, String minVersion) {
    try {
      final installed = installedVersion.split('.');
      final minimum = minVersion.split('.');

      // Comparar major.minor.patch
      for (int i = 0; i < 3; i++) {
        final installedPart = i < installed.length
            ? int.tryParse(installed[i]) ?? 0
            : 0;
        final minimumPart = i < minimum.length
            ? int.tryParse(minimum[i]) ?? 0
            : 0;

        if (installedPart < minimumPart) return true;
        if (installedPart > minimumPart) return false;
      }

      return false; // Versões iguais, não requer update obrigatório
    } catch (e) {
      AppLogger.warning('Erro ao comparar versões: $e');
      return false; // Em caso de erro, não bloquear
    }
  }

  /// Verificar se atualização obrigatória é necessária.
  ///
  /// Compara a versão instalada do app (via PackageInfo) com
  /// minAppVersion do app_meta.json. Retorna false se app_meta
  /// ainda não foi baixado ou se a versão instalada >= min_app_version.
  Future<bool> get forcedUpdateRequired async {
    if (appMeta.value == null) return false;

    try {
      final packageInfo = await PackageInfo.fromPlatform();
      return _compareVersions(
        packageInfo.version,
        appMeta.value!.minAppVersion,
      );
    } catch (e) {
      AppLogger.warning('Erro ao verificar versão do app: $e');
      return false; // Em caso de erro, não bloquear o app
    }
  }

  /// Ler structure.json de uma NR do cache local.
  ///
  /// Retorna null se arquivo não existir ou estiver corrompido.
  Future<NrStructure?> readNrStructure(String nrId) async {
    try {
      final structureFile = File(
        '${_cacheDir.path}/content/$nrId/structure.json',
      );

      if (!structureFile.existsSync()) {
        AppLogger.debug('structure.json de $nrId não encontrado em cache');
        return null;
      }

      final content = await structureFile.readAsString();
      final jsonMap = jsonDecode(content) as Map<String, dynamic>;
      return NrStructure.fromMap(jsonMap);
    } catch (e, st) {
      AppLogger.error('Erro ao ler structure.json de NR $nrId', e, st);
      return null;
    }
  }

  /// Ler índice de navegação de uma NR (index.json) do cache local.
  ///
  /// Retorna NrIndex com headings vazios se arquivo não existir.
  /// Lança exceção se houver erro de I/O.
  Future<NrIndex> readNrIndex(String nrId) async {
    try {
      final indexFile = File('${_cacheDir.path}/content/$nrId/index.json');

      if (!indexFile.existsSync()) {
        AppLogger.debug('Índice de $nrId não encontrado em cache');
        return NrIndex(headings: []);
      }

      final content = await indexFile.readAsString();
      final jsonMap = jsonDecode(content) as Map<String, dynamic>;
      return NrIndex.fromMap(jsonMap);
    } catch (e, st) {
      AppLogger.error('Erro ao ler índice de NR $nrId', e, st);
      // Retornar índice vazio em caso de erro
      return NrIndex(headings: []);
    }
  }

  /// Ler índice de busca (search_index.json) de uma NR do cache local.
  ///
  /// Retorna lista vazia de SearchChunk se arquivo não existir.
  /// Lança exceção se houver erro de I/O.
  Future<List<SearchChunk>> readSearchIndex(String nrId) async {
    try {
      final searchFile = File(
        '${_cacheDir.path}/content/$nrId/search_index.json',
      );

      if (!searchFile.existsSync()) {
        AppLogger.debug('Índice de busca de $nrId não encontrado em cache');
        return [];
      }

      final content = await searchFile.readAsString();
      final jsonList = jsonDecode(content) as List<dynamic>;
      return jsonList
          .map(
            (e) => SearchChunk.fromMap(
              e is Map<String, dynamic> ? e : <String, dynamic>{},
            ),
          )
          .toList();
    } catch (e, st) {
      AppLogger.error('Erro ao ler índice de busca de NR $nrId', e, st);
      // Retornar lista vazia em caso de erro
      return [];
    }
  }

  /// Carregar lista de favoritos do storage local.
  void _loadFavorites() {
    try {
      final savedList = GetStorage().read<List>(StorageKeys.favoriteNrs);
      if (savedList != null) {
        favoriteIds.value = savedList.map((item) => item.toString()).toList();
        AppLogger.debug('Favoritos carregados: ${favoriteIds.length} NRs');
      }
    } catch (e) {
      AppLogger.warning('Erro ao carregar favoritos: $e');
      // Continuar com lista vazia
    }
  }

  /// Remove IDs que não existem mais no manifest (só com manifest carregado).
  void _pruneOrphanFavorites() {
    final manifestIds = manifest.value?.nrs.map((entry) => entry.id).toSet();
    if (manifestIds == null || manifestIds.isEmpty) return;

    final kept = favoriteIds.where((id) => manifestIds.contains(id)).toList();
    if (kept.length == favoriteIds.length) return;

    AppLogger.debug(
      'Removendo ${favoriteIds.length - kept.length} favorito(s) órfão(s)',
    );
    favoriteIds.assignAll(kept);
    favoritesVersion.value++;
    GetStorage().write(StorageKeys.favoriteNrs, kept);
  }

  /// Verificar se uma NR é favorita.
  bool isFavorite(String nrId) {
    return favoriteIds.contains(nrId);
  }

  /// Adicionar ou remover uma NR dos favoritos.
  ///
  /// Atualiza lista reativa e persiste em storage.
  void toggleFavorite(String nrId) {
    final updated = List<String>.from(favoriteIds);
    final wasFavorite = updated.contains(nrId);
    if (wasFavorite) {
      updated.remove(nrId);
      AppLogger.debug('NR $nrId removida dos favoritos');
    } else {
      updated.add(nrId);
      AppLogger.debug('NR $nrId adicionada aos favoritos');
      unawaited(_prefetchSingleFavorite(nrId));
    }
    favoriteIds.assignAll(updated);
    favoritesVersion.value++;
    GetStorage().write(StorageKeys.favoriteNrs, updated);
    unawaited(AnalyticsService.maybe?.logFavorite(nrId, added: !wasFavorite));
    _refreshAnalyticsUserProperties();
  }

  Future<void> _prefetchSingleFavorite(String nrId) async {
    final entry = manifest.value?.findNr(nrId);
    if (entry == null || entry.isRevoked) return;

    final localHash = GetStorage().read(StorageKeys.nrLastSyncedHash(nrId));
    if (entry.hash == localHash) return;

    try {
      await _downloadNr(entry);
    } catch (e) {
      AppLogger.warning('Falha no prefetch de favorita $nrId: $e');
    }
  }

  /// Reordenar favoritos (usado em ReorderableListView.onReorderItem).
  ///
  /// `newIndex` já vem ajustado pelo `onReorderItem` — não reajustar aqui.
  /// Atualiza ordem e persiste em storage.
  void reorderFavorites(int oldIndex, int newIndex) {
    final updated = List<String>.from(favoriteIds);
    final item = updated.removeAt(oldIndex);
    updated.insert(newIndex, item);
    favoriteIds.assignAll(updated);
    favoritesVersion.value++;
    GetStorage().write(StorageKeys.favoriteNrs, updated);
    AppLogger.debug('Favoritos reordenados: índice $oldIndex para $newIndex');
  }

  /// Obter ID da última NR aberta (para "Continuar leitura").
  ///
  /// Retorna null se nenhuma NR foi aberta.
  String? get lastOpenedNr => lastOpenedNrId.value;

  /// Registrar abertura de uma NR no histórico e como última lida.
  void recordNrOpened(String nrId) {
    setLastOpenedNr(nrId);
    addToReadingHistory(nrId);
  }

  /// Atualizar a última NR aberta (storage + estado reativo).
  void setLastOpenedNr(String nrId) {
    GetStorage().write(StorageKeys.lastOpenedNr, nrId);
    lastOpenedNrId.value = nrId;
  }

  void _notifyReadingHistoryChanged() {
    readingHistoryVersion.value++;
  }

  /// Adicionar ou atualizar entrada no histórico de leitura.
  ///
  /// Se a NR já existe no histórico, preserva progresso/heading salvos e só
  /// atualiza o timestamp (reposiciona no topo). Mantém as últimas ~20 NRs.
  void addToReadingHistory(
    String nrId, {
    double? scrollPosition,
    double? scrollMaxExtent,
    String? lastHeadingViewed,
    String? lastItemNumber,
    String? lastSectionId,
    int? lastBlockIndex,
    double? scrollRatio,
    int? progressPercent,
  }) {
    try {
      final savedList = GetStorage().read<List>(StorageKeys.readingHistory);
      final historyList = savedList ?? [];

      // Converter para ReadingHistoryEntry
      final history = historyList
          .map(
            (item) => ReadingHistoryEntry.fromMap(
              item is Map<String, dynamic> ? item : <String, dynamic>{},
            ),
          )
          .toList();

      final existingIndex = history.indexWhere((entry) => entry.nrId == nrId);
      final existing = existingIndex >= 0 ? history[existingIndex] : null;

      // Remover entrada anterior se existir (para reposicionar no topo)
      history.removeWhere((entry) => entry.nrId == nrId);

      // Adicionar nova entrada no topo
      history.insert(
        0,
        ReadingHistoryEntry(
          nrId: nrId,
          lastAccessedAt: DateTime.now(),
          scrollPosition: scrollPosition ?? existing?.scrollPosition ?? 0.0,
          scrollMaxExtent: scrollMaxExtent ?? existing?.scrollMaxExtent ?? 0.0,
          lastHeadingViewed: lastHeadingViewed ?? existing?.lastHeadingViewed,
          lastItemNumber: lastItemNumber ?? existing?.lastItemNumber,
          lastSectionId: lastSectionId ?? existing?.lastSectionId,
          lastBlockIndex: lastBlockIndex ?? existing?.lastBlockIndex,
          scrollRatio: scrollRatio ?? existing?.scrollRatio,
          progressPercent: progressPercent ?? existing?.progressPercent,
        ),
      );

      // Manter apenas as últimas 20 entradas
      if (history.length > 20) {
        history.removeRange(20, history.length);
      }

      // Salvar em storage
      final mapList = history.map((e) => e.toMap()).toList();
      GetStorage().write(StorageKeys.readingHistory, mapList);

      _notifyReadingHistoryChanged();
      AppLogger.debug('NR $nrId adicionada ao histórico de leitura');
    } catch (e, st) {
      AppLogger.error('Erro ao adicionar ao histórico de leitura', e, st);
      // Continuar sem falhar
    }
  }

  /// Obter histórico de leitura (ordenado por acesso recente).
  ///
  /// Retorna lista vazia se nada foi lido.
  List<ReadingHistoryEntry> getReadingHistory() {
    try {
      final savedList = GetStorage().read<List>(StorageKeys.readingHistory);
      if (savedList == null) return [];

      return savedList
          .map(
            (item) => ReadingHistoryEntry.fromMap(
              item is Map<String, dynamic> ? item : <String, dynamic>{},
            ),
          )
          .toList();
    } catch (e, st) {
      AppLogger.error('Erro ao carregar histórico de leitura', e, st);
      return [];
    }
  }

  /// Obter entrada de histórico para uma NR (ou null).
  ReadingHistoryEntry? getReadingHistoryEntry(String nrId) {
    try {
      final history = getReadingHistory();
      for (final entry in history) {
        if (entry.nrId == nrId) return entry;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Progresso de leitura em percentual (0–100), ou null se desconhecido.
  int? getReadingProgressPercent(String nrId) {
    return getReadingHistoryEntry(nrId)?.effectiveProgressPercent;
  }

  /// Label de posição salva (item ou seção) para "Continuar leitura".
  ///
  /// Usa [lastHeadingViewed] (label formatado pelo leitor) como fonte
  /// principal — [lastItemNumber] pode ficar obsoleto em entradas antigas.
  String? getContinueReadingPositionLabel(String nrId) {
    final heading = getLastHeadingViewed(nrId);
    if (heading != null && heading.isNotEmpty) return heading;
    final item = getLastItemNumber(nrId);
    if (item != null && item.isNotEmpty) return item;
    return null;
  }

  /// Última seção/heading visualizada no leitor.
  String? getLastHeadingViewed(String nrId) {
    return getReadingHistoryEntry(nrId)?.lastHeadingViewed;
  }

  /// Último item numerado visualizado no leitor.
  String? getLastItemNumber(String nrId) {
    return getReadingHistoryEntry(nrId)?.lastItemNumber;
  }

  /// Obter posição de scroll salva para uma NR.
  ///
  /// Retorna 0.0 se nenhuma posição foi salva.
  double getScrollPosition(String nrId) {
    try {
      final history = getReadingHistory();
      final entry = history.firstWhere(
        (e) => e.nrId == nrId,
        orElse: () =>
            ReadingHistoryEntry(nrId: nrId, lastAccessedAt: DateTime.now()),
      );
      return entry.scrollPosition;
    } catch (e) {
      AppLogger.debug('Sem posição de scroll salva para $nrId');
      return 0.0;
    }
  }

  /// Salvar posição de scroll para uma NR.
  ///
  /// Atualiza entrada existente no histórico.
  void saveScrollPosition(
    String nrId,
    double scrollPosition, {
    double? scrollMaxExtent,
    String? lastHeadingViewed,
    String? lastItemNumber,
    String? lastSectionId,
    int? lastBlockIndex,
    double? scrollRatio,
    int? progressPercent,
    bool replacePositionLabels = false,
  }) {
    try {
      final savedList = GetStorage().read<List>(StorageKeys.readingHistory);
      final historyList = savedList ?? [];

      final history = historyList
          .map(
            (item) => ReadingHistoryEntry.fromMap(
              item is Map<String, dynamic> ? item : <String, dynamic>{},
            ),
          )
          .toList();

      final index = history.indexWhere((e) => e.nrId == nrId);
      if (index >= 0) {
        final existing = history[index];
        var effectivePosition = scrollPosition;
        final effectiveMaxExtent = scrollMaxExtent ?? existing.scrollMaxExtent;
        final effectiveRatio =
            scrollRatio ??
            (effectiveMaxExtent > 0
                ? (effectivePosition / effectiveMaxExtent).clamp(0.0, 1.0)
                : existing.scrollRatio);

        // Conteúdo pode crescer entre sessões; preserva a razão de leitura quando
        // a posição absoluta não mudou (ex.: reabrir com jumpTo na posição antiga).
        if (scrollMaxExtent != null &&
            existing.scrollMaxExtent > 0 &&
            scrollMaxExtent > existing.scrollMaxExtent + 1 &&
            (scrollPosition - existing.scrollPosition).abs() < 4) {
          final ratio = (existing.scrollPosition / existing.scrollMaxExtent)
              .clamp(0.0, 1.0);
          effectivePosition = ratio * scrollMaxExtent;
        }

        history[index] = replacePositionLabels
            ? ReadingHistoryEntry(
                nrId: existing.nrId,
                lastAccessedAt: DateTime.now(),
                scrollPosition: effectivePosition,
                scrollMaxExtent: effectiveMaxExtent,
                lastHeadingViewed: lastHeadingViewed,
                lastItemNumber: lastItemNumber,
                lastSectionId: lastSectionId,
                lastBlockIndex: lastBlockIndex,
                scrollRatio: effectiveRatio,
                progressPercent: progressPercent ?? existing.progressPercent,
              )
            : existing.copyWith(
                scrollPosition: effectivePosition,
                scrollMaxExtent: effectiveMaxExtent,
                lastHeadingViewed:
                    lastHeadingViewed ?? existing.lastHeadingViewed,
                lastItemNumber: lastItemNumber ?? existing.lastItemNumber,
                lastSectionId: lastSectionId ?? existing.lastSectionId,
                lastBlockIndex: lastBlockIndex ?? existing.lastBlockIndex,
                scrollRatio: effectiveRatio,
                progressPercent: progressPercent ?? existing.progressPercent,
                lastAccessedAt: DateTime.now(),
              );
        final mapList = history.map((e) => e.toMap()).toList();
        GetStorage().write(StorageKeys.readingHistory, mapList);
        _notifyReadingHistoryChanged();
        AppLogger.debug('Posição de scroll salva para $nrId: $scrollPosition');
      } else {
        addToReadingHistory(
          nrId,
          scrollPosition: scrollPosition,
          scrollMaxExtent: scrollMaxExtent,
          lastHeadingViewed: lastHeadingViewed,
          lastItemNumber: lastItemNumber,
          lastSectionId: lastSectionId,
          lastBlockIndex: lastBlockIndex,
          scrollRatio: scrollRatio,
          progressPercent: progressPercent,
        );
      }
    } catch (e, st) {
      AppLogger.error('Erro ao salvar posição de scroll', e, st);
    }
  }
}
