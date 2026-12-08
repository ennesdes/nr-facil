/// Chaves centralizadas para armazenamento local (GetStorage + path_provider).
///
/// Nunca usar string literal solta — sempre referenciar constante daqui.
class StorageKeys {
  // Prefixo para todas as chaves GetStorage
  static const String _prefix = 'nr_facil_';

  // Metadados de sincronização
  static const String lastSyncedAt = '${_prefix}last_synced_at';
  static const String manifestHash = '${_prefix}manifest_hash';

  /// Primeira sincronização já gravou `last_seen_hash` como baseline local.
  static const String updatesBaselineEstablished =
      '${_prefix}updates_baseline_established';

  // Por NR: hash sincronizado vs. hash visto
  static String nrLastSyncedHash(String nrId) =>
      '${_prefix}nr_${nrId}_synced_hash';
  static String nrCoreSyncedHash(String nrId) =>
      '${_prefix}nr_${nrId}_core_synced_hash';
  static String nrSearchIndexSyncedHash(String nrId) =>
      '${_prefix}nr_${nrId}_search_index_synced_hash';
  static String nrLastSeenHash(String nrId) => '${_prefix}nr_${nrId}_seen_hash';

  // Favoritos
  static const String favoriteNrs = '${_prefix}favorite_nrs';

  // Histórico
  static const String readingHistory = '${_prefix}reading_history';

  static const String lastOpenedNr = '${_prefix}last_opened_nr';
  static const String lastOpenedNrScroll = '${_prefix}last_opened_nr_scroll';

  // Preferências do leitor
  static const String readerFontSize = '${_prefix}reader_font_size';

  /// Legado — migrado para [appThemeMode] na inicialização do [ThemeController].
  static const String readerDarkMode = '${_prefix}reader_dark_mode';

  // Tema global (system | light | dark)
  static const String appThemeMode = '${_prefix}app_theme_mode';

  /// Snapshot das NRs pendentes quando o card da home foi dispensado.
  static const String pendingUpdatesCardDismissedSnapshot =
      '${_prefix}pending_updates_card_dismissed_snapshot';

  // Onboarding / ativação
  static const String hasSeenOnboarding = '${_prefix}has_seen_onboarding';
  static const String hasSeenFavoriteTooltip =
      '${_prefix}has_seen_favorite_tooltip';

  /// Prompt de permissão de notificação do sistema já exibido (grant ou deny).
  static const String notificationPermissionPromptCompleted =
      '${_prefix}notification_permission_prompt_completed';

  // Compliance
  static const String companyProfile = '${_prefix}company_profile';
  static String complianceItemChecked(String nrId, String itemNumber) =>
      '${_prefix}compliance_${nrId}_${itemNumber}_checked';
}
