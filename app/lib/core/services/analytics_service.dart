import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

import '../models/acknowledge_update_reason.dart';
import '../utils/app_logger.dart';

/// Coleta desligada em debug (inclui `flutter test`); ligada em profile/release.
Future<void> configureAnalytics() async {
  if (kIsWeb) return;
  await FirebaseAnalytics.instance.setAnalyticsCollectionEnabled(!kDebugMode);
}

/// Firebase Analytics — telas e eventos-chave de produto.
///
/// Catálogo de eventos: `spec/standards/core/analytics.md`.
/// Nunca logar texto normativo ou dado pessoal. Todos os métodos são
/// fail-safe: no-op sem Firebase inicializado e nunca lançam.
class AnalyticsService extends GetxService {
  static const screenHomeNormas = 'home_normas';
  static const screenHomeFavoritos = 'home_favoritos';
  static const screenHomeBusca = 'home_busca';
  static const screenHomeChecklist = 'home_checklist';
  static const screenReader = 'reader';
  static const screenUpdates = 'updates';
  static const screenSettings = 'settings';
  static const screenCompanyProfile = 'company_profile';
  static const screenRevokedNr = 'revoked_nr';
  static const screenOnboardingWelcome = 'onboarding_welcome';
  static const screenOnboardingSegment = 'onboarding_segment';
  static const screenOnboardingDownloads = 'onboarding_downloads';

  static const eventOpenNr = 'open_nr';
  static const eventSearch = 'search';
  static const eventFavoriteAdd = 'favorite_add';
  static const eventFavoriteRemove = 'favorite_remove';
  static const eventOpenOfficialPdf = 'open_official_pdf';
  static const eventOpenUpdates = 'open_updates';
  static const eventAcknowledgeUpdate = 'acknowledge_update';
  static const eventSyncMetadataStarted = 'sync_metadata_started';
  static const eventSyncMetadataResult = 'sync_metadata_result';
  static const eventNrDownloadSuccess = 'nr_download_success';
  static const eventNrDownloadFail = 'nr_download_fail';
  static const eventVerifyUpdatesTap = 'verify_updates_tap';
  static const eventUpdatesCardShown = 'updates_card_shown';
  static const eventUpdatesCardTapped = 'updates_card_tapped';
  static const eventUpdatesCardDismissed = 'updates_card_dismissed';
  static const eventCompanyProfileSaved = 'company_profile_saved';
  static const eventChecklistItemToggle = 'checklist_item_toggle';
  static const eventChecklistInfoOpen = 'checklist_info_open';
  static const eventReaderInDocSearch = 'reader_in_doc_search';
  static const eventSettingsChanged = 'settings_changed';
  static const eventAdImpression = 'ad_impression';
  static const eventOnboardingComplete = 'onboarding_complete';
  static const eventOnboardingSkipSegment = 'onboarding_skip_segment';
  static const eventSearchEmptyDownloadCta = 'search_empty_download_cta';
  static const eventFavoriteTooltipShown = 'favorite_tooltip_shown';
  static const eventFavoriteTooltipDismiss = 'favorite_tooltip_dismiss';
  static const eventNotificationPrompt = 'notification_prompt';

  static const paramDownloadsRequested = 'downloads_requested';
  static const paramAction = 'action';

  static const notificationPromptShown = 'shown';
  static const notificationPromptGranted = 'granted';
  static const notificationPromptDenied = 'denied';

  static const paramAcknowledgeReason = 'reason';

  static const paramNrId = 'nr_id';
  static const paramSource = 'source';
  static const paramSearchTerm = 'search_term';
  static const paramResultCount = 'result_count';
  static const paramSuccess = 'success';
  static const paramUpdatesAvailableCount = 'updates_available_count';
  static const paramErrorCode = 'error_code';
  static const paramPendingCount = 'pending_count';
  static const paramSegmentoId = 'segmento_id';
  static const paramPorte = 'porte';
  static const paramRiskFactorCount = 'risk_factor_count';
  static const paramItemNumber = 'item_number';
  static const paramChecked = 'checked';
  static const paramSetting = 'setting';
  static const paramSettingValue = 'value';
  static const paramAdFormat = 'ad_format';

  static const settingTheme = 'theme';
  static const settingReaderFontSize = 'reader_font_size';

  static const adFormatBanner = 'banner';
  static const adFormatInterstitial = 'interstitial';

  /// Alinhado à ordem de [CompanyProfileController.porteOptions].
  static const _companyPorteLabels = [
    'Até 10 funcionários',
    '11 a 50 funcionários',
    '51 a 100 funcionários',
    '101 a 500 funcionários',
    'Acima de 500 funcionários',
  ];

  static const _companyPorteSlugs = [
    'ate_10',
    '11_50',
    '51_100',
    '101_500',
    'above_500',
  ];

  static const userPropDownloadedNrBucket = 'downloaded_nr_bucket';
  static const userPropFavoriteCountBucket = 'favorite_count_bucket';
  static const userPropHasCompanyProfile = 'has_company_profile';
  static const userPropAdsRemoved = 'ads_removed';

  static const errorCodeNotFound = 'not_found';
  static const errorCodeRevoked = 'revoked';
  static const errorCodeUnknown = 'unknown';

  static const sourceNormas = 'normas';
  static const sourceFavoritos = 'favoritos';
  static const sourceBusca = 'busca';
  static const sourceAtualizacoes = 'atualizacoes';
  static const sourceChecklist = 'checklist';
  static const sourceRevogada = 'revogada';
  static const sourceContinuarLeitura = 'continuar_leitura';
  static const sourceSearchEmptyCta = 'busca_empty_cta';

  /// Limite de valor de parâmetro do GA4.
  static const maxParamLength = 100;

  /// Instância registrada, ou `null` (testes com bindings parciais).
  static AnalyticsService? get maybe => Get.isRegistered<AnalyticsService>()
      ? Get.find<AnalyticsService>()
      : null;

  Future<void> logScreen(String name) => sendScreen(name);

  Future<void> logOpenNr(String nrId, {required String source}) =>
      sendEvent(eventOpenNr, {paramNrId: nrId, paramSource: source});

  Future<void> logSearch(String term, int resultCount) {
    final trimmed = term.trim();
    if (trimmed.isEmpty) return Future.value();
    final clipped = trimmed.length > maxParamLength
        ? trimmed.substring(0, maxParamLength)
        : trimmed;
    return sendEvent(eventSearch, {
      paramSearchTerm: clipped,
      paramResultCount: resultCount,
    });
  }

  Future<void> logFavorite(String nrId, {required bool added}) => sendEvent(
    added ? eventFavoriteAdd : eventFavoriteRemove,
    {paramNrId: nrId},
  );

  Future<void> logOpenOfficialPdf(String nrId) =>
      sendEvent(eventOpenOfficialPdf, {paramNrId: nrId});

  Future<void> logOpenUpdates() => sendEvent(eventOpenUpdates, const {});

  Future<void> logAcknowledgeUpdate(
    String nrId, {
    required AcknowledgeUpdateReason reason,
  }) => sendEvent(eventAcknowledgeUpdate, {
    paramNrId: nrId,
    paramAcknowledgeReason: reason.name,
  });

  Future<void> logSyncMetadataStarted() =>
      sendEvent(eventSyncMetadataStarted, const {});

  Future<void> logSyncMetadataResult({
    required bool success,
    required int updatesAvailableCount,
  }) => sendEvent(eventSyncMetadataResult, {
    paramSuccess: success,
    paramUpdatesAvailableCount: updatesAvailableCount,
  });

  Future<void> logNrDownloadSuccess(String nrId) =>
      sendEvent(eventNrDownloadSuccess, {paramNrId: nrId});

  Future<void> logNrDownloadFail(String nrId, {required String errorCode}) =>
      sendEvent(eventNrDownloadFail, {
        paramNrId: nrId,
        paramErrorCode: errorCode,
      });

  Future<void> logVerifyUpdatesTap() =>
      sendEvent(eventVerifyUpdatesTap, const {});

  Future<void> logUpdatesCardShown(int pendingCount) => sendEvent(
    eventUpdatesCardShown,
    {paramPendingCount: pendingCount},
  );

  Future<void> logUpdatesCardTapped(int pendingCount) => sendEvent(
    eventUpdatesCardTapped,
    {paramPendingCount: pendingCount},
  );

  Future<void> logUpdatesCardDismissed(int pendingCount) => sendEvent(
    eventUpdatesCardDismissed,
    {paramPendingCount: pendingCount},
  );

  Future<void> logCompanyProfileSaved({
    required String segmentoId,
    required String porteLabel,
    required int riskFactorCount,
  }) => sendEvent(eventCompanyProfileSaved, {
    paramSegmentoId: segmentoId,
    paramPorte: companyPorteSlug(porteLabel),
    paramRiskFactorCount: riskFactorCount,
  });

  Future<void> logChecklistItemToggle({
    required String nrId,
    required String itemNumber,
    required bool checked,
  }) => sendEvent(eventChecklistItemToggle, {
    paramNrId: nrId,
    paramItemNumber: itemNumber,
    paramChecked: checked,
  });

  Future<void> logChecklistInfoOpen() =>
      sendEvent(eventChecklistInfoOpen, const {});

  Future<void> logReaderInDocSearch(String nrId, int resultCount) => sendEvent(
    eventReaderInDocSearch,
    {paramNrId: nrId, paramResultCount: resultCount},
  );

  Future<void> logSettingsChanged({
    required String setting,
    required String value,
  }) => sendEvent(eventSettingsChanged, {
    paramSetting: setting,
    paramSettingValue: clipParam(value),
  });

  Future<void> logAdImpression({required String adFormat}) => sendEvent(
    eventAdImpression,
    {paramAdFormat: adFormat},
  );

  Future<void> logOnboardingComplete({
    required String segmentoId,
    required int downloadsRequested,
  }) => sendEvent(eventOnboardingComplete, {
    if (segmentoId.isNotEmpty) paramSegmentoId: segmentoId,
    paramDownloadsRequested: downloadsRequested,
  });

  Future<void> logOnboardingSkipSegment() =>
      sendEvent(eventOnboardingSkipSegment, const {});

  Future<void> logSearchEmptyDownloadCta(String nrId) =>
      sendEvent(eventSearchEmptyDownloadCta, {paramNrId: nrId});

  Future<void> logFavoriteTooltipShown(String nrId) =>
      sendEvent(eventFavoriteTooltipShown, {paramNrId: nrId});

  Future<void> logFavoriteTooltipDismiss(String nrId) =>
      sendEvent(eventFavoriteTooltipDismiss, {paramNrId: nrId});

  Future<void> logNotificationPrompt(String action) => sendEvent(
    eventNotificationPrompt,
    {paramAction: action},
  );

  /// Slug de porte para GA4 (sem texto livre do formulário).
  @visibleForTesting
  static String companyPorteSlug(String porteLabel) {
    final idx = _companyPorteLabels.indexOf(porteLabel);
    if (idx < 0 || idx >= _companyPorteSlugs.length) return 'unknown';
    return _companyPorteSlugs[idx];
  }

  @visibleForTesting
  static String readerFontSizeValue(double px) {
    final normalized = px.round();
    if (!kReaderFontSizesForAnalytics.contains(normalized)) {
      return 'unknown';
    }
    return 'size_$normalized';
  }

  /// Valores de fonte do leitor ([kReaderFontSizes]) como enums analytics.
  static const kReaderFontSizesForAnalytics = [14, 16, 18, 20];

  static String clipParam(String value) {
    final trimmed = value.trim();
    if (trimmed.length <= maxParamLength) return trimmed;
    return trimmed.substring(0, maxParamLength);
  }

  /// Faixas agregadas para coortes no GA4 (sem PII).
  @visibleForTesting
  static String countBucket(int count) {
    if (count <= 0) return '0';
    if (count == 1) return '1';
    if (count <= 5) return '2_5';
    if (count <= 10) return '6_10';
    return '11_plus';
  }

  /// [adsRemoved] permanece `false` até a Fase 6 (IAP) — sem paywall neste ciclo.
  Future<void> refreshUserProperties({
    required int downloadedNrCount,
    required int favoriteCount,
    required bool hasCompanyProfile,
    bool adsRemoved = false,
  }) async {
    await sendUserProperty(
      userPropDownloadedNrBucket,
      countBucket(downloadedNrCount),
    );
    await sendUserProperty(
      userPropFavoriteCountBucket,
      countBucket(favoriteCount),
    );
    await sendUserProperty(
      userPropHasCompanyProfile,
      hasCompanyProfile ? 'true' : 'false',
    );
    await sendUserProperty(
      userPropAdsRemoved,
      adsRemoved ? 'true' : 'false',
    );
  }

  /// Ponto único de envio de evento — sobrescrito pelo fake nos testes.
  @protected
  Future<void> sendEvent(String name, Map<String, Object> parameters) async {
    if (!_enabled) return;
    try {
      await FirebaseAnalytics.instance.logEvent(
        name: name,
        parameters: parameters.isEmpty ? null : parameters,
      );
    } catch (e, st) {
      AppLogger.error('Falha ao enviar evento $name', e, st);
    }
  }

  /// Ponto único de envio de screen_view — sobrescrito pelo fake nos testes.
  @protected
  Future<void> sendScreen(String name) async {
    if (!_enabled) return;
    try {
      await FirebaseAnalytics.instance.logScreenView(
        screenName: name,
        screenClass: name,
      );
    } catch (e, st) {
      AppLogger.error('Falha ao enviar screen_view $name', e, st);
    }
  }

  /// Ponto único de user property — sobrescrito pelo fake nos testes.
  @protected
  Future<void> sendUserProperty(String name, String value) async {
    if (!_enabled) return;
    try {
      await FirebaseAnalytics.instance.setUserProperty(
        name: name,
        value: value,
      );
    } catch (e, st) {
      AppLogger.error('Falha ao enviar user property $name', e, st);
    }
  }

  bool get _enabled {
    if (kIsWeb) return false;
    try {
      return Firebase.apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }
}