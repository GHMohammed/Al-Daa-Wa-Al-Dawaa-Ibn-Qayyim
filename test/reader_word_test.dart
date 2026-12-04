import 'dart:convert';
import 'dart:io';

import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/core/utils/paragraph_runs.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:al_daa_wal_dawaa/data/models/reading_mark_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reading_marks_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/reader_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late ReaderIndex index;
  late BookPosition target;

  setUpAll(() {
    final raw = File('assets/data/book.json').readAsStringSync();
    index = ReaderIndex(
      BookModel.fromJson(jsonDecode(raw) as Map<String, dynamic>),
    );
    // فقرة طويلة، وكلمة في منتصفها — لا تظهر إلا بالتمرير داخل الفقرة
    final sections = index.book.sections;
    outer:
    for (var s = 0; s < sections.length; s++) {
      for (var p = 0; p < sections[s].paragraphs.length; p++) {
        final text = sections[s].paragraphs[p];
        if (text.length > 2500) {
          final (start, _) = wordAt(text, text.length ~/ 2);
          target = BookPosition(s, p, start);
          break outer;
        }
      }
    }
  });

  Future<void> openReader(
    WidgetTester tester,
    BookPosition at, {
    List<ReadingMark> marks = const [],
    bool resume = false,
  }) async {
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          readerIndexProvider.overrideWith((ref) async => index),
          readingMarksProvider
              .overrideWith((ref) => ReadingMarksNotifier.inMemory(marks)),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: ReaderScreen(initial: at, resume: resume),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Iterable<TextSpan> highlighted(WidgetTester tester) sync* {
    for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
      final spans = <TextSpan>[];
      rich.text.visitChildren((s) {
        if (s is TextSpan && s.style?.backgroundColor != null) spans.add(s);
        return true;
      });
      yield* spans;
    }
  }

  testWidgets('opens at the saved word, flashes it, and saves it back',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await openReader(tester, target);

    final text =
        index.book.sections[target.section].paragraphs[target.paragraph];
    final (start, end) = wordAt(text, target.offset);
    final word = text.substring(start, end);

    // الكلمة مميَّزة
    expect(highlighted(tester).map((s) => s.text), contains(word));

    // بعد الوميض يختفي التمييز
    await tester.pump(const Duration(seconds: 5));
    expect(highlighted(tester), isEmpty);

    // الخروج يحفظ أول كلمة في السطر الظاهر أعلى الشاشة: سطر الكلمة نفسه
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(readingPositionKey)!;
    expect(saved.sublist(0, 2), ['${target.section}', '${target.paragraph}']);
    final offset = int.parse(saved[2]);
    expect(offset, lessThanOrEqualTo(target.offset));
    // في السطر نفسه (أقصر من 120 حرفاً على هاتف بعرض 360)
    expect(target.offset - offset, lessThan(120));

    // وفتحه من جديد عند ما حُفظ لا يغيّره
    await openReader(
      tester,
      BookPosition(target.section, target.paragraph, offset),
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(
      (await SharedPreferences.getInstance()).getStringList(readingPositionKey),
      saved,
    );
  });

  testWidgets('a reader mark is drawn on its word', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final text =
        index.book.sections[target.section].paragraphs[target.paragraph];
    final (start, end) = wordAt(text, target.offset);
    final mark = ReadingMark(
      id: 1,
      section: target.section,
      paragraph: target.paragraph,
      offset: start,
      length: end - start,
      word: stripTashkeel(text.substring(start, end)),
      textVersion: currentBookTextVersion,
      createdAt: DateTime(2026, 12, 1),
    );
    await openReader(tester, target, marks: [mark]);
    await tester.pump(const Duration(seconds: 5));
    expect(
      highlighted(tester).map((s) => s.text),
      [text.substring(start, end)],
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('returning to the start of a paragraph still shows the word',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final at = BookPosition(target.section, target.paragraph);
    await openReader(tester, at, resume: true);
    final text = index.book.sections[at.section].paragraphs[at.paragraph];
    final (s, e) = wordAt(text, 0);
    expect(highlighted(tester).map((x) => x.text), [text.substring(s, e)]);
    expect(find.textContaining('هنا توقفت'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('returning to a «فصل» marker shows the first word after it',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final i = index.items.indexWhere((it) => it.kind == ReaderItemKind.fasl);
    final at = index.positionAt(i);
    expect(index.items[index.indexOf(at)].kind, ReaderItemKind.fasl);
    await openReader(tester, at, resume: true);
    expect(highlighted(tester), isNotEmpty);
    expect(find.textContaining('هنا توقفت'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('word position works after a page divider in the paragraph',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    // فقرة طويلة فيها بداية صفحة في وسطها، وكلمة بعيدة بعد الفاصل
    BookPosition? at;
    final sections = index.book.sections;
    for (var s = 0; s < sections.length && at == null; s++) {
      for (final b in sections[s].pageBreaks) {
        final text = sections[s].paragraphs[b.paragraph];
        if (b.offset > 0 && text.length - b.offset > 1200) {
          final (start, _) = wordAt(text, b.offset + 900);
          at = BookPosition(s, b.paragraph, start);
          break;
        }
      }
    }
    expect(at, isNotNull);
    await openReader(tester, at!, resume: true);
    final text = sections[at.section].paragraphs[at.paragraph];
    final (start, end) = wordAt(text, at.offset);
    expect(
      highlighted(tester).map((s) => s.text),
      contains(text.substring(start, end)),
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    final saved = (await SharedPreferences.getInstance())
        .getStringList(readingPositionKey)!;
    final offset = int.parse(saved[2]);
    expect(offset, lessThanOrEqualTo(at.offset));
    expect(at.offset - offset, lessThan(120));
  });
}
