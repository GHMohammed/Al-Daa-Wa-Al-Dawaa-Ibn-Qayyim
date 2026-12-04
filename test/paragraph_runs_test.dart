import 'package:al_daa_wal_dawaa/core/utils/paragraph_runs.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('plain text is one run', () {
    final runs = paragraphRuns('نص عادي');
    expect(runs, hasLength(1));
    expect(runs.single.kind, RunKind.plain);
    expect(runs.single.start, 0);
  });

  test('quran, hadith and references get their own runs', () {
    const text = 'قال: ﴿آية﴾ [سورة: ١] ثم «حديث» انتهى';
    final runs = paragraphRuns(text);
    String of(RunKind k) => runs.where((r) => r.kind == k).single.text;
    expect(of(RunKind.quran), '﴿آية﴾');
    expect(of(RunKind.reference), '[سورة: ١]');
    expect(of(RunKind.hadith), '«حديث»');
    // المقاطع تغطي النص كله بالترتيب
    expect(runs.map((r) => r.text).join(), text);
    for (final r in runs) {
      expect(text.substring(r.start, r.start + r.text.length), r.text);
    }
  });

  test('speech inside a hadith takes the speech colour', () {
    const text = '«قالوا: نعم»';
    final start = text.indexOf('قالوا:');
    final runs = paragraphRuns(text, speech: [(start, start + 6)]);
    expect(runs.map((r) => r.kind), [
      RunKind.hadith,
      RunKind.speech,
      RunKind.hadith,
    ]);
    expect(runs[1].text, 'قالوا:');
  });

  test('unclosed brackets leave the rest plain', () {
    final runs = paragraphRuns('بداية «بلا إغلاق');
    expect(runs.single.kind, RunKind.plain);
  });

  test('hiding tashkeel keeps it on Quran verses only', () {
    const text = 'قَالَ: ﴿الْحَمْدُ لِلَّهِ﴾ «الدُّعَاءُ»';
    final runs = paragraphRuns(text, tashkeel: false);
    final quran = runs.firstWhere((r) => r.kind == RunKind.quran);
    expect(quran.text, '﴿الْحَمْدُ لِلَّهِ﴾');
    expect(runs.first.text, 'قال: ');
    expect(runs.last.text, '«الدعاء»');
    // الموضع الأصلي لا يتغير بحذف التشكيل
    expect(quran.start, text.indexOf('﴿'));
  });
}
