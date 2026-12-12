import 'package:flutter_test/flutter_test.dart';
import 'package:nrfacil/features/home/utils/continue_reading_highlight.dart';

void main() {
  group('shouldHighlightContinueReading', () {
    final now = DateTime(2026, 6, 1, 12);

    test('false quando última leitura há menos de 24 h', () {
      expect(
        shouldHighlightContinueReading(
          lastAccessedAt: now.subtract(const Duration(hours: 23, minutes: 59)),
          now: now,
        ),
        isFalse,
      );
    });

    test('true quando última leitura há exatamente 24 h', () {
      expect(
        shouldHighlightContinueReading(
          lastAccessedAt: now.subtract(const Duration(hours: 24)),
          now: now,
        ),
        isTrue,
      );
    });

    test('true quando última leitura há mais de 24 h', () {
      expect(
        shouldHighlightContinueReading(
          lastAccessedAt: now.subtract(const Duration(days: 3)),
          now: now,
        ),
        isTrue,
      );
    });

    test('false quando timestamp no futuro', () {
      expect(
        shouldHighlightContinueReading(
          lastAccessedAt: now.add(const Duration(minutes: 1)),
          now: now,
        ),
        isFalse,
      );
    });
  });
}
