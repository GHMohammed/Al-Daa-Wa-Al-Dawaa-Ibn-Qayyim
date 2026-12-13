import 'package:al_daa_wal_dawaa/core/utils/arabic_dates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 14, 10);

  test('full date in Arabic with 0-9 digits', () {
    expect(fullArabicDate(DateTime(2026, 12, 14)), 'الاثنين 14 ديسمبر 2026');
    expect(fullArabicDate(DateTime(2027, 1, 1)), 'الجمعة 1 يناير 2027');
  });

  test('day headings: today, yesterday, then the date', () {
    expect(dayHeading(DateTime(2026, 12, 14, 23, 59), now),
        'اليوم · الاثنين 14 ديسمبر');
    expect(dayHeading(DateTime(2026, 12, 13), now), 'أمس · الأحد 13 ديسمبر');
    expect(dayHeading(DateTime(2026, 12, 1), now), 'الثلاثاء 1 ديسمبر');
  });

  test('another year shows its year', () {
    expect(dayHeading(DateTime(2025, 12, 31), now), 'الأربعاء 31 ديسمبر 2025');
  });
}
