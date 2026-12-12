/// Regras visuais de retenção para o card "Continuar leitura".
library;

/// Intervalo mínimo sem abrir a mesma NR para destacar o card na home.
const Duration kContinueReadingRetentionHighlightThreshold = Duration(
  hours: 24,
);

/// Destaca o card quando a última leitura da NR foi há pelo menos [threshold].
bool shouldHighlightContinueReading({
  required DateTime lastAccessedAt,
  required DateTime now,
  Duration threshold = kContinueReadingRetentionHighlightThreshold,
}) {
  if (!lastAccessedAt.isBefore(now)) return false;
  return now.difference(lastAccessedAt) >= threshold;
}
