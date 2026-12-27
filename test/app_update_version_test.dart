import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/utils/version.dart';

void main() {
  group('needAppUpdate', () {
    test('detects a newer PSP revision', () {
      expect(
        needAppUpdate('2.5.1', 'v2.5.1-psp.4', localForkRevision: 3),
        isTrue,
      );
    });

    test('does not offer the installed PSP revision again', () {
      expect(
        needAppUpdate('2.5.1', 'v2.5.1-psp.3', localForkRevision: 3),
        isFalse,
      );
    });

    test('newer upstream version wins regardless of PSP revision', () {
      expect(
        needAppUpdate('2.5.1', 'v2.6.0-psp.1', localForkRevision: 3),
        isTrue,
      );
      expect(
        needAppUpdate('2.6.0', 'v2.6.0-psp.3', localForkRevision: 3),
        isFalse,
      );
    });

    test('older upstream version is ignored', () {
      expect(
        needAppUpdate('2.6.0', 'v2.5.1-psp.9', localForkRevision: 1),
        isFalse,
      );
    });
  });
}
