import 'package:al_daa_wal_dawaa/core/utils/arabic_count.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('المذكّر', () {
    expect(
      [
        for (final n in [0, 1, 2, 3, 10, 11, 83, 99, 100, 102, 103, 111, 200])
          counted(n, Noun.lesson),
      ],
      [
        '0 درس',
        'درس واحد',
        'درسان',
        '3 دروس',
        '10 دروس',
        '11 درساً',
        '83 درساً',
        '99 درساً',
        '100 درس',
        '102 درس',
        '103 دروس',
        '111 درساً',
        '200 درس',
      ],
    );
  });

  test('المؤنّث', () {
    expect(
      [
        for (final n in [1, 2, 3, 11, 61, 100]) counted(n, Noun.hour),
      ],
      ['ساعة واحدة', 'ساعتان', '3 ساعات', '11 ساعة', '61 ساعة', '100 ساعة'],
    );
  });

  test('المثنى بعد حرف الجر والمضاف: «قبل يومين»، «نحو ساعتين»', () {
    expect(counted(2, Noun.day, oblique: true), 'يومين');
    expect(counted(2, Noun.hour, oblique: true), 'ساعتين');
    expect(counted(5, Noun.day, oblique: true), '5 أيام');
  });
}
