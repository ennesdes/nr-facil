import 'package:flutter_test/flutter_test.dart';
import 'package:nrfacil/features/home/utils/pending_updates_card_copy.dart';

void main() {
  test('pendingUpdatesHomeCountLabel', () {
    expect(pendingUpdatesHomeCountLabel(0), '');
    expect(pendingUpdatesHomeCountLabel(1), '1 norma');
    expect(pendingUpdatesHomeCountLabel(2), '2 normas');
  });
}
