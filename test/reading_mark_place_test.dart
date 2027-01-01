import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:al_daa_wal_dawaa/core/utils/paragraph_runs.dart';
import 'package:al_daa_wal_dawaa/data/local/database_helper.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:al_daa_wal_dawaa/data/models/reading_mark_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reading_marks_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// رقم آية الطور في هذه الفقرة كان «٧٧» وصار «٧»، فتقدّم ما بعده حرفاً.
/// العلامات المحفوظة قبل التصحيح تبقى على كلماتها
const _section = 15;
const _paragraph = 18;

void main() {
  late BookModel book;
  late String text;
  late Completer<BookModel> loading;
  late ProviderContainer app;

  setUpAll(() async {
    await useTempDatabase();
    book = BookModel.fromJson(
      jsonDecode(File('assets/data/book.json').readAsStringSync())
          as Map<String, dynamic>,
    );
    text = book.sections[_section].paragraphs[_paragraph];
  });

  setUp(() {
    loading = Completer();
    app = ProviderContainer(
      overrides: [bookProvider.overrideWith((_) => loading.future)],
    );
    addTearDown(app.dispose);
  });

  tearDown(() async {
    for (final m in await DatabaseHelper.instance.getAllReadingMarks()) {
      await DatabaseHelper.instance.deleteReadingMark(m.id!);
    }
  });

  ReadingMark markOn(String word, {int savedAt = 0, String? note}) =>
      ReadingMark(
        section: _section,
        paragraph: _paragraph,
        offset: text.indexOf(word) + savedAt,
        length: word.length,
        word: markSnippet(word),
        note: note,
        textVersion: currentBookTextVersion,
        createdAt: DateTime(2026, 12, 20),
      );

  /// ما تقع عليه كل علامة من نص الكتاب
  List<String> marked() => [
        for (final m in app.read(readingMarksProvider))
          text.substring(m.offset, m.offset + m.length),
      ];

  Future<void> settle() => Future.delayed(const Duration(milliseconds: 50));

  test('a mark saved before the correction stays on its word', () async {
    await DatabaseHelper.instance
        .insertReadingMark(markOn('فَبَكَى', savedAt: 1));
    loading.complete(book);
    app.read(readingMarksProvider);
    await settle();
    expect(marked(), ['فَبَكَى']);
  });

  test('so does a longer one, up to the end of the paragraph', () async {
    const phrase = 'حَتَّى مَرِضَ وَعَادُوهُ.';
    await DatabaseHelper.instance.insertReadingMark(markOn(phrase, savedAt: 1));
    loading.complete(book);
    app.read(readingMarksProvider);
    await settle();
    expect(marked(), [phrase]);
  });

  test('the marks are there before the book is, and move when it comes',
      () async {
    await DatabaseHelper.instance
        .insertReadingMark(markOn('فَبَكَى', savedAt: 1));
    app.read(readingMarksProvider);
    await settle();
    expect(app.read(readingMarksProvider).single.word, 'فبكى');
    loading.complete(book);
    await settle();
    expect(marked(), ['فَبَكَى']);
  });

  test('a mark before the number, or saved after the correction, stays',
      () async {
    for (final word in ['عُمَرُ', 'وَاشْتَدَّ']) {
      await DatabaseHelper.instance.insertReadingMark(markOn(word));
    }
    loading.complete(book);
    app.read(readingMarksProvider);
    await settle();
    expect(marked(), unorderedEquals(['عُمَرُ', 'وَاشْتَدَّ']));
  });

  test('a note restored from the trash goes back to its mark', () async {
    await DatabaseHelper.instance
        .insertReadingMark(markOn('فَبَكَى', savedAt: 1));
    loading.complete(book);
    final marks = app.read(readingMarksProvider.notifier);
    await settle();
    await marks.restoreOrMerge(markOn('فَبَكَى', savedAt: 1, note: 'خشيته'));
    expect(app.read(readingMarksProvider).single.note, 'خشيته');
  });
}
