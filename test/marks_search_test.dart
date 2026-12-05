import 'package:al_daa_wal_dawaa/ui/screens/bookmarks_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('searching my marks', () {
    test('an empty query matches everything', () {
      expect(matchesQuery('  ', ['أي شيء']), isTrue);
      expect(matchesQuery('', const []), isTrue);
    });

    test('every word must appear, across any of the fields', () {
      final fields = ['حسن الظن بالله', 'حديث نبوي', null];
      expect(matchesQuery('الظن', fields), isTrue);
      expect(matchesQuery('حديث الظن', fields), isTrue);
      expect(matchesQuery('الظن التوبة', fields), isFalse);
    });

    test('tashkeel, hamza forms, taa marbuta and alif maqsura are ignored',
        () {
      expect(matchesQuery('الدعاء', ['الدُّعَاءُ']), isTrue);
      expect(matchesQuery('اهمية', ['لأهميّة الدعاء']), isTrue);
      expect(matchesQuery('موسي', ['قال موسى']), isTrue);
      expect(matchesQuery('صوتيه', ['ملاحظة صوتية']), isTrue);
    });

    test('a lesson is found by its number', () {
      expect(matchesQuery('الدرس 7', ['الدرس 7', 'المقدمة']), isTrue);
      expect(matchesQuery('الدرس 8', ['الدرس 7']), isFalse);
    });
  });
}
