import 'package:al_daa_wal_dawaa/data/backup/backup_format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool restore(List<int>? local, List<int> incoming,
          {int localVersion = 2, int incomingVersion = 2}) =>
      shouldRestoreReadingPosition(
        local: local,
        localVersion: localVersion,
        incoming: incoming,
        incomingVersion: incomingVersion,
      );

  test('restores when the phone has no reading position', () {
    expect(restore(null, [12, 3, 40]), isTrue);
  });

  test('restores when the backup is further in the book', () {
    // فتح الكتاب في التطبيق الجديد قبل الاستعادة: موضعه في أوله
    expect(restore([0, 2], [12, 3, 40]), isTrue);
    expect(restore([12, 3, 10], [12, 3, 40]), isTrue);
    expect(restore([12, 1, 90], [12, 3]), isTrue);
  });

  test('keeps the phone position when it is further or the same', () {
    expect(restore([14, 0], [12, 3, 40]), isFalse);
    expect(restore([12, 3, 40], [12, 3, 40]), isFalse);
    expect(restore([12, 3, 41], [12, 3, 40]), isFalse);
  });

  test('positions on different text versions are not compared', () {
    expect(restore([0, 0], [12, 3], incomingVersion: 1), isFalse);
    expect(restore(null, [12, 3], incomingVersion: 1), isTrue);
  });

  test('a broken backup position is ignored', () {
    expect(restore(null, [12]), isFalse);
  });
}
