import 'package:flutter_test/flutter_test.dart';
import 'package:nrfacil/core/services/compliance_service.dart';
import 'package:nrfacil/features/onboarding/onboarding_activation_logic.dart';

void main() {
  group('suggestOnboardingNrIds', () {
    final segments = [
      Segment(
        id: 'industria',
        label: 'Indústria',
        nrIdsBase: ['nr-01', 'nr-05', 'nr-07', 'nr-24', 'nr-17'],
      ),
    ];

    test('usa nr_ids_base do segmento até 3', () {
      final ids = suggestOnboardingNrIds(
        segmentoId: 'industria',
        segments: segments,
        availableNrIds: {'nr-01', 'nr-05', 'nr-07', 'nr-24', 'nr-17'},
      );
      expect(ids, ['nr-01', 'nr-05', 'nr-07']);
    });

    test('sem segmento usa pacote padrão', () {
      final ids = suggestOnboardingNrIds(
        segmentoId: null,
        segments: segments,
        availableNrIds: {'nr-06', 'nr-01', 'nr-10', 'nr-99'},
      );
      expect(ids, ['nr-06', 'nr-01', 'nr-10']);
    });

    test('ignora NRs fora do manifest', () {
      final ids = suggestOnboardingNrIds(
        segmentoId: 'industria',
        segments: segments,
        availableNrIds: {'nr-01', 'nr-24'},
      );
      expect(ids, ['nr-01', 'nr-24']);
    });
  });

  group('resolvePopularNrId', () {
    test('prefere nr-06', () {
      expect(
        resolvePopularNrId(availableNrIds: {'nr-10', 'nr-06', 'nr-01'}),
        'nr-06',
      );
    });

    test('fallback para nr-01', () {
      expect(
        resolvePopularNrId(availableNrIds: {'nr-10', 'nr-01'}),
        'nr-01',
      );
    });
  });
}