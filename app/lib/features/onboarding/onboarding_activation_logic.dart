import 'package:nrfacil/core/services/compliance_service.dart';

/// NR mais usada como fallback para CTA e coachmark.
const String kDefaultPopularNrId = 'nr-06';

/// Pacote padrão quando o usuário não escolhe segmento.
const List<String> kDefaultStarterNrIds = ['nr-06', 'nr-01', 'nr-10'];

const List<String> kFavoriteCoachmarkNrPreference = ['nr-06', 'nr-01'];

/// Até [maxCount] NRs vigentes sugeridas para download no onboarding.
List<String> suggestOnboardingNrIds({
  required String? segmentoId,
  required List<Segment> segments,
  required Set<String> availableNrIds,
  int maxCount = 3,
}) {
  final picked = <String>[];

  if (segmentoId != null && segmentoId.isNotEmpty) {
    Segment? segment;
    for (final s in segments) {
      if (s.id == segmentoId) {
        segment = s;
        break;
      }
    }
    if (segment != null) {
      for (final id in segment.nrIdsBase) {
        if (!availableNrIds.contains(id)) continue;
        if (picked.contains(id)) continue;
        picked.add(id);
        if (picked.length >= maxCount) return picked;
      }
    }
  }

  for (final id in kDefaultStarterNrIds) {
    if (!availableNrIds.contains(id)) continue;
    if (picked.contains(id)) continue;
    picked.add(id);
    if (picked.length >= maxCount) return picked;
  }

  for (final id in availableNrIds) {
    if (picked.contains(id)) continue;
    picked.add(id);
    if (picked.length >= maxCount) break;
  }

  return picked;
}

/// NR para CTA de busca vazia e coachmark de favorito.
String resolvePopularNrId({
  required Set<String> availableNrIds,
  List<String> preference = kFavoriteCoachmarkNrPreference,
}) {
  for (final id in preference) {
    if (availableNrIds.contains(id)) return id;
  }
  if (availableNrIds.isEmpty) return kDefaultPopularNrId;
  return availableNrIds.first;
}
