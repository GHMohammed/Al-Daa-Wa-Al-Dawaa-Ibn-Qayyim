import 'dart:convert';
import 'dart:io';

import 'package:al_daa_wal_dawaa/core/utils/paragraph_runs.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/quote_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('quoteRuns', () {
    const text =
        'قال النبي: «الدعاء هو العبادة» ثم قرأ ﴿ادعوني أستجب لكم﴾ [غافر: ٦٠]';

    test('a quote inside a hadith keeps the hadith colour', () {
      final start = text.indexOf('هو');
      final end = text.indexOf('»');
      final q = quoteRuns(text, start, end);
      expect(q.truncated, isFalse);
      expect(q.runs.map((r) => r.text).join(), text.substring(start, end));
      expect(q.runs.single.kind, RunKind.hadith);
    });

    test('keeps every kind in a longer quote', () {
      final q = quoteRuns(text, 0, text.length);
      expect(q.runs.map((r) => r.text).join(), text);
      expect(
        q.runs.map((r) => r.kind).toSet(),
        containsAll([RunKind.hadith, RunKind.quran, RunKind.reference]),
      );
    });

    test('hidden tashkeel stays on verses only', () {
      const voweled = 'قَالَ ﴿الْحَمْدُ لِلَّهِ﴾';
      final q = quoteRuns(voweled, 0, voweled.length, tashkeel: false);
      expect(q.runs.first.text, 'قال ');
      expect(q.runs.last.text, '﴿الْحَمْدُ لِلَّهِ﴾');
    });

    test('a long quote is cut at a word and ends with an ellipsis', () {
      final long = List.filled(400, 'كلمة').join(' ');
      final q = quoteRuns(long, 0, long.length, max: 100);
      expect(q.truncated, isTrue);
      final shown = q.runs.map((r) => r.text).join();
      expect(shown.endsWith(' …'), isTrue);
      expect(shown.length, lessThanOrEqualTo(103));
      expect(shown.replaceAll(' …', '').split(' '), everyElement('كلمة'));
    });
  });

  group('QuoteCard', () {
    late BookModel book;
    setUpAll(() {
      book = BookModel.fromJson(
        jsonDecode(File('assets/data/book.json').readAsStringSync())
            as Map<String, dynamic>,
      );
    });

    List<TextRun> runsOf(String text) => quoteRuns(text, 0, text.length).runs;

    Future<Size> render(
      WidgetTester tester,
      List<String> texts,
      QuoteCardStyle style,
      ReaderFont font, {
      QuoteCardDesign design = QuoteCardDesign.frame,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SingleChildScrollView(
              child: QuoteCard(
                paragraphs: [for (final t in texts) runsOf(t)],
                title: book.title,
                author: 'ابن قيم الجوزية',
                place: 'ص 9',
                font: font,
                style: style,
                design: design,
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      return tester.getSize(find.byType(QuoteCard));
    }

    testWidgets('short and long quotes fit in every design and font',
        (tester) async {
      final paragraphs = book.sections.expand((s) => s.paragraphs).toList();
      final short = paragraphs.firstWhere((p) => p.length < 80);
      final long = paragraphs.firstWhere((p) => p.length > 1200);
      for (final design in QuoteCardDesign.values) {
        for (final style in QuoteCardStyle.values) {
          for (final font in ReaderFont.values) {
            final s =
                await render(tester, [short], style, font, design: design);
            expect(s.width, QuoteCard.width);
            final l = await render(tester, [long], style, font, design: design);
            expect(l.height, greaterThan(s.height));
          }
        }
      }
    });

    testWidgets('every selected paragraph is on the card', (tester) async {
      const first = 'الفقرة الأولى من الاقتباس';
      const second = 'والفقرة الثانية بعدها';
      await render(
        tester,
        [first, second],
        QuoteCardStyle.dark,
        ReaderFont.scheherazade,
      );
      expect(find.text(first, findRichText: true), findsOneWidget);
      expect(find.text(second, findRichText: true), findsOneWidget);
    });
  });

  group('note card', () {
    testWidgets('shows the quote, then the note under a label', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SingleChildScrollView(
              child: QuoteCard(
                paragraphs: [quoteRuns('الدعاء دواء', 0, 11).runs],
                note: 'فائدة مكتوبة',
                title: 'الداء والدواء',
                author: 'ابن قيم الجوزية',
                place: 'ص 10',
                font: ReaderFont.scheherazade,
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('فائدتي'), findsOneWidget);
      expect(find.text('فائدة مكتوبة'), findsOneWidget);
      expect(find.textContaining('ص 10'), findsOneWidget);
    });

    testWidgets('a lesson note alone fits the card', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SingleChildScrollView(
              child: QuoteCard(
                paragraphs: const [],
                note: List.filled(80, 'كلمة').join(' '),
                title: 'الداء والدواء',
                author: 'الشيخ عبد الرزاق بن عبد المحسن البدر',
                place: 'الدرس 4',
                font: ReaderFont.amiri,
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(QuoteCard)).width, QuoteCard.width);
    });

    test('the caption puts the note first and quotes the excerpt', () {
      final runs = [quoteRuns('الدعاء دواء', 0, 11).runs];
      expect(
        quoteCaption(runs, note: ' فائدتي ', source: 'الكتاب، ص 10'),
        'فائدتي\n\n«الدعاء دواء»\n\n— الكتاب، ص 10',
      );
      expect(
        quoteCaption(runs, source: 'الكتاب'),
        'الدعاء دواء\n\n— الكتاب',
      );
      expect(
        quoteCaption(const [], note: 'وحدها', source: 'الدرس 4'),
        'وحدها\n\n— الدرس 4',
      );
    });
  });

  test('the suggested template follows the length of the text', () {
    expect(QuoteCardDesign.suggestFor(80), QuoteCardDesign.arch);
    expect(QuoteCardDesign.suggestFor(300), QuoteCardDesign.frame);
    expect(QuoteCardDesign.suggestFor(900), QuoteCardDesign.ink);
  });
}
