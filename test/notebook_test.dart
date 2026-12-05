import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:al_daa_wal_dawaa/data/models/annotation_model.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:al_daa_wal_dawaa/data/models/reading_mark_model.dart';
import 'package:al_daa_wal_dawaa/data/services/notebook_pdf.dart';
import 'package:al_daa_wal_dawaa/domain/notebook.dart';
import 'package:al_daa_wal_dawaa/domain/providers/annotations_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:flutter_test/flutter_test.dart';

final _t = DateTime(2026, 12, 1);

ReadingMark _mark(int s, int p, int offset, {String? note, int voices = 0}) =>
    ReadingMark(
      section: s,
      paragraph: p,
      offset: offset,
      length: 4,
      word: 'كلمة',
      note: note,
      voiceNotes: [for (var i = 0; i < voices; i++) 'v$i.m4a'],
      textVersion: currentBookTextVersion,
      createdAt: _t,
    );

AnnotationItem _bookmark(int lesson, int at, [String? label]) =>
    AnnotationItem.bookmark(
      BookmarkModel(
          lessonId: lesson, position: at, label: label, createdAt: _t),
    );

AnnotationItem _note(int lesson, int at, {String? text, String? audio}) =>
    AnnotationItem.note(
      NoteModel(
        lessonId: lesson,
        position: at,
        text: text,
        audioPath: audio,
        createdAt: _t,
        updatedAt: _t,
      ),
    );

void main() {
  group('excerpt', () {
    test('takes the sentence around the word, without tashkeel', () {
      const text = 'قَالَ الشيخ. الدُّعَاءُ دواء نافع! ثم ماذا';
      final at = text.indexOf('دواء');
      expect(markExcerpt(text, at, 4), 'الدعاء دواء نافع!');
    });

    test('a long sentence is cut around the word with ellipses', () {
      final words = List.generate(200, (i) => 'ك$i');
      final text = words.join(' ');
      final at = text.indexOf('ك100 ');
      final ex = markExcerpt(text, at, 4, max: 60);
      expect(ex, contains('ك100'));
      expect(ex.startsWith('… '), isTrue);
      expect(ex.endsWith(' …'), isTrue);
      expect(ex.length, lessThan(80));
    });
  });

  group('building the notebook', () {
    late ReaderIndex index;
    setUpAll(() {
      index = ReaderIndex(
        BookModel.fromJson(
          jsonDecode(File('assets/data/book.json').readAsStringSync())
              as Map<String, dynamic>,
        ),
      );
    });

    test('book marks follow the chapters, lessons their order and time', () {
      final nb = buildNotebook(
        marks: [
          _mark(10, 2, 0),
          _mark(4, 3, 30, note: 'فائدة'),
          _mark(4, 1, 5)
        ],
        lessonItems: [
          _note(4, 900, audio: 'a.m4a'),
          _bookmark(1, 585, 'دعاء الحاجة'),
          _note(4, 838, text: 'سبب قوي'),
        ],
        lessonTitles: {1: 'المقدمة'},
        index: index,
      );
      expect(nb.count, 6);
      expect(
        nb.book.map((g) => g.heading),
        [index.book.sections[4].title, index.book.sections[10].title],
      );
      // داخل الفصل: بترتيب الفقرات
      expect(nb.book.first.entries.last.note, 'فائدة');
      expect(nb.book.first.entries.first.place, startsWith('ص '));
      expect(nb.lessons.map((g) => g.heading), ['الدرس 1: المقدمة', 'الدرس 4']);
      final l4 = nb.lessons.last.entries;
      expect(l4.map((e) => e.place), ['13:58', '15:00']);
      expect(l4.first.note, 'سبب قوي');
      expect(l4.last.voiceNotes, 1);
    });

    test('without the book loaded, marks keep their words', () {
      final nb = buildNotebook(
        marks: [_mark(4, 3, 30)],
        lessonItems: const [],
        lessonTitles: const {},
      );
      expect(nb.book.single.heading, 'الكتاب');
      expect(nb.book.single.entries.single.quote, 'كلمة');
      expect(nb.lessons, isEmpty);
    });

    test('the text lists everything with voice notes counted', () {
      final nb = buildNotebook(
        marks: [_mark(4, 3, 30, note: 'سطر\nوسطر', voices: 2)],
        lessonItems: [_bookmark(1, 585, 'دعاء الحاجة')],
        lessonTitles: {1: 'المقدمة'},
        index: index,
        now: DateTime(2026, 12, 5),
      );
      final text = notebookText(nb);
      expect(text, startsWith('دفتر فوائدي'));
      expect(text, contains('5/12/2026'));
      expect(text, contains('━━ من الكتاب ━━'));
      expect(text, contains('  سطر\n  وسطر'));
      expect(text, contains('(ملاحظتان صوتيتان في التطبيق)'));
      expect(text, contains('• 09:45 — دعاء الحاجة'));
    });

    test('the PDF is written with the Arabic font', () async {
      final nb = buildNotebook(
        marks: [_mark(4, 3, 30, note: 'فائدة')],
        lessonItems: [_bookmark(1, 585, 'دعاء الحاجة')],
        lessonTitles: {1: 'المقدمة'},
        index: index,
      );
      final font = File(notebookFontAsset).readAsBytesSync();
      final pdf = await notebookPdf(nb, ByteData.view(font.buffer));
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
      expect(pdf.length, greaterThan(10000));
    });
  });
}
