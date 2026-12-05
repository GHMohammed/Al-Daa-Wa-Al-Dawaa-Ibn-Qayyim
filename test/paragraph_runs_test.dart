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

  test('a selection grows to whole words', () {
    const text = 'إن الدعاء من أنفع الأدوية';
    final (s, e) =
        expandToWords(text, text.indexOf('عاء'), text.indexOf('فع') + 1);
    expect(text.substring(s, e), 'الدعاء من أنفع');
    // مسافات على الطرفين لا تُحسب
    final (s2, e2) = expandToWords(text, 2, 4);
    expect(text.substring(s2, e2), 'الدعاء');
  });

  test('the quote around a word: hadith or verse, the nearest one', () {
    const text = 'قال: «اللهم ﴿ربنا آتنا﴾ آمين» ثم سكت';
    final inHadith = enclosingQuote(text, text.indexOf('اللهم'))!;
    expect(text.substring(inHadith.start, inHadith.end),
        '«اللهم ﴿ربنا آتنا﴾ آمين»');
    expect(inHadith.kind, RunKind.hadith);
    final inVerse = enclosingQuote(text, text.indexOf('آتنا'))!;
    expect(text.substring(inVerse.start, inVerse.end), '﴿ربنا آتنا﴾');
    expect(inVerse.kind, RunKind.quran);
    expect(enclosingQuote(text, text.indexOf('سكت')), isNull);
    expect(enclosingQuote(text, 0), isNull);
  });

  test('a mark snippet drops quote brackets and shortens long text', () {
    expect(markSnippet('«الدُّعَاءُ مِنْ أَنْفَعِ الْأَدْوِيَةِ.»'),
        'الدعاء من أنفع الأدوية');
    expect(markSnippet('﴿الْحَمْدُ لِلَّهِ﴾'), 'الحمد لله');
    final long = markSnippet('كلمة ' * 30);
    expect(long.length, lessThanOrEqualTo(61));
    expect(long, endsWith('…'));
  });

  test('a page break adds a divider run that takes no original text', () {
    const text = 'قَالَ: «الدُّعَاءُ» نَافِعٌ جِدًّا';
    final at = text.indexOf('نَافِعٌ');
    for (final tashkeel in [true, false]) {
      final runs = paragraphRuns(
        text,
        tashkeel: tashkeel,
        pageBreaks: [(at, 12), (0, 11)],
      );
      expect(runs.first.kind, RunKind.pageBreak);
      expect(runs.first.page, 11);
      expect(runs.first.text.length, 1);
      final mid =
          runs.indexWhere((r) => r.kind == RunKind.pageBreak && r.page == 12);
      expect(runs[mid].start, at);
      expect(runs[mid].end, at);
      expect(runs[mid].text, pageBreakText);
      // الكلمة بعد الفاصل والتي قبله تعودان إلى موضعيهما في النص الأصلي
      for (final word in [at, text.indexOf('«')]) {
        final display = originalToDisplay(text, runs, word);
        expect(displayToOriginal(text, runs, display), word);
      }
      // ولمس الفاصل نفسه يعطي بداية الصفحة
      final shown = runs.map((r) => r.text).join();
      expect(
        displayToOriginal(text, runs, shown.indexOf('￼', 2)),
        at,
      );
    }
  });
}
