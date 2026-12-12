/// Strings do onboarding e ativação (pt_BR).
///
/// SSOT de copy: `spec/standards/ui/copy_voice.md`.
class OnboardingCopy {
  OnboardingCopy._();

  static const welcomeTitle = 'Normas no bolso, offline';
  static const welcomeBody =
      'Baixe as NRs no aparelho e consulte sem internet quando precisar.';

  static const segmentTitle = 'Qual é o seu foco?';
  static const segmentBody =
      'Escolha um segmento para sugerirmos normas úteis. Você pode ajustar depois no Checklist.';

  static const downloadsTitle = 'Baixar para começar';
  static const downloadsBody =
      'Marque as normas que quer salvar agora. Outras podem ser baixadas depois em Normas.';

  static const next = 'Próximo';
  static const skip = 'Pular';
  static const startWithoutDownload = 'Começar sem baixar';
  static const downloadAndStart = 'Baixar e começar';
  static const downloading = 'Baixando…';

  static const searchNoDownloadsTitle = 'Baixe uma norma para buscar';
  static const searchNoDownloadsBody =
      'A busca funciona nas normas salvas no aparelho.';

  static String searchDownloadCta(String nrLabel) => 'Baixar $nrLabel';

  static const favoriteTooltipTitle = 'Salve suas normas favoritas';
  static const favoriteTooltipBody =
      'Toque na estrela ao lado da norma para acessar mais rápido na aba Favoritos.';
  static const favoriteTooltipDismiss = 'Entendi';
}
