import 'dart:convert';
import 'dart:io';

import 'package:al_daa_wal_dawaa/core/utils/arabic_text.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late BookModel book;
  late Map<String, dynamic> legacy;

  setUpAll(() {
    book = BookModel.fromJson(
      jsonDecode(File('assets/data/book.json').readAsStringSync())
          as Map<String, dynamic>,
    );
    legacy = jsonDecode(
      File('assets/data/book_legacy_map.json').readAsStringSync(),
    ) as Map<String, dynamic>;
  });

  test('asset text version matches the app constant', () {
    expect(book.textVersion, currentBookTextVersion);
  });

  test('legacy map points at real paragraphs, in reading order', () {
    var last = const BookPosition(0, 0);
    for (final row in legacy['sections'] as List) {
      for (final pair in row as List) {
        final pos = BookPosition(pair[0] as int, pair[1] as int);
        expect(pos.section, lessThan(book.sections.length));
        expect(
          pos.paragraph,
          lessThan(book.sections[pos.section].paragraphs.length),
        );
        final notBefore = pos.section > last.section ||
            (pos.section == last.section && pos.paragraph >= last.paragraph);
        expect(notBefore, isTrue, reason: 'legacy map must not go backwards');
        last = pos;
      }
    }
  });

  test('migrateLegacyPosition clamps out-of-range positions', () {
    final map = {
      'sections': [
        [
          [0, 0],
          [0, 3],
        ],
        [
          [2, 5],
        ],
      ],
    };
    expect(
      migrateLegacyPosition(map, const BookPosition(0, 1)),
      const BookPosition(0, 3),
    );
    expect(
      migrateLegacyPosition(map, const BookPosition(1, 9)),
      const BookPosition(2, 5),
    );
    expect(
      migrateLegacyPosition(map, const BookPosition(7, 0)),
      const BookPosition(2, 5),
    );
  });

  test('printed page numbers increase through the book', () {
    var last = 0;
    for (final s in book.sections) {
      expect(s.page, greaterThanOrEqualTo(last));
      for (final b in s.pageBreaks) {
        expect(b.page, greaterThanOrEqualTo(last));
        expect(b.paragraph, lessThan(s.paragraphs.length));
        expect(b.offset, lessThanOrEqualTo(s.paragraphs[b.paragraph].length));
        last = b.page;
      }
    }
    expect(last, 243);
  });

  test('pageAt follows page breaks inside a section', () {
    const s = BookSection(
      title: 't',
      page: 10,
      paragraphs: ['a', 'b', 'c'],
      pageBreaks: [PageBreak(1, 5, 11), PageBreak(2, 0, 12)],
    );
    expect(s.pageAt(0), 10);
    expect(s.pageAt(1), 10);
    expect(s.pageAt(1, 5), 11);
    expect(s.pageAt(2), 12);
  });

  test('speech marks stay inside their paragraph', () {
    for (final s in book.sections) {
      for (final m in s.marks) {
        final text = s.paragraphs[m.paragraph];
        expect(m.start, lessThan(m.end));
        expect(m.end, lessThanOrEqualTo(text.length));
      }
    }
  });

  // أرقامها في الشاملة خاطئة (٨٣ و٧٧ و٥٥ و٦٦ و٧٧ و٢٧ و٩١ - ٩٣)، وصُحّحت
  // بموافقة صاحب التطبيق. بناء النص من جديد يعيدها فتُصحَّح بعده
  test('seven wrong verse numbers of the Shamela text are corrected', () {
    const references = [
      (10, 28, 'بِمَا كَسَبَا﴾ [الْمَائِدَةِ: ٣٨]'),
      (10, 37, 'الْأَغْنِيَاءِ مِنْكُمْ﴾ [سُورَةُ الْحَشْرِ: ٧]'),
      (11, 19, 'رَبُّكَ فَتَرْضَى﴾ [سُورَةُ الضُّحَى: ٥]'),
      (11, 24, 'بِرَبِّكَ الْكَرِيمِ﴾ [سُورَةُ الِانْفِطَارِ: ٦]'),
      (15, 18, 'رَبِّكَ لَوَاقِعٌ﴾ [سُورَةُ الطُّورِ: ٧]'),
      (90, 23, 'سَكْرَتِهِمْ يَعْمَهُونَ﴾ [سُورَةُ الْحِجْرِ: ٧٢]'),
      (104, 6, 'عَمَّا يُشْرِكُونَ﴾ [سُورَةُ الْمُؤْمِنُونَ: ٩١ - ٩٢]'),
    ];
    final wrong = [
      for (final (section, paragraph, text) in references)
        if (!book.sections[section].paragraphs[paragraph].contains(text)) text,
    ];
    expect(wrong, isEmpty);
  });

  test('speech marks cover whole phrases, up to the colon', () {
    for (final s in book.sections) {
      for (final m in s.marks) {
        final text = s.paragraphs[m.paragraph];
        final phrase = text.substring(m.start, m.end);
        expect(m.start == 0 || text[m.start - 1] == ' ', isTrue,
            reason: phrase);
        expect(phrase, allOf(isNot(startsWith(' ')), endsWith(':')));
      }
    }
  });

  test('search ignores full diacritics of the Shamela text', () {
    expect(normalizeArabic('فَصْلٌ'), 'فصل');
    expect(normalizeArabic('الدُّعَاءُ مِنْ أَنْفَعِ الْأَدْوِيَةِ'),
        'الدعاء من انفع الادويه');
  });
}
