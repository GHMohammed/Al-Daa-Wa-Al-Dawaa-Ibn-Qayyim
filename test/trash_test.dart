import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';
import 'package:al_daa_wal_dawaa/data/local/database_helper.dart';
import 'package:al_daa_wal_dawaa/data/models/annotation_model.dart';
import 'package:al_daa_wal_dawaa/data/models/reading_mark_model.dart';
import 'package:al_daa_wal_dawaa/data/models/trash_item.dart';
import 'package:al_daa_wal_dawaa/domain/providers/annotations_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reading_marks_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/trash_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/trash_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _t0 = DateTime(2026, 12, 1, 10);

ReadingMark _mark({
  int? id,
  String? label,
  String? note,
  List<String> voices = const [],
}) =>
    ReadingMark(
      id: id,
      section: 4,
      paragraph: 3,
      offset: 12,
      length: 6,
      word: 'الدعاء',
      label: label,
      note: note,
      voiceNotes: voices,
      textVersion: currentBookTextVersion,
      createdAt: _t0,
    );

/// سلة ومزوّدا العلامات في الذاكرة
(ProviderContainer, TrashNotifier) _setup(List<ReadingMark> marks) {
  final c = ProviderContainer(
    overrides: [
      readingMarksProvider
          .overrideWith((_) => ReadingMarksNotifier.inMemory(marks)),
      annotationsProvider.overrideWith((_) => AnnotationsNotifier.empty()),
      trashProvider.overrideWith(TrashNotifier.inMemory),
    ],
  );
  addTearDown(c.dispose);
  return (c, c.read(trashProvider.notifier));
}

void main() {
  group('trash item', () {
    test('survives the database row', () {
      final item = TrashItem.bookMark(
        _mark(label: 'دواء', note: 'فائدة', voices: ['/v/a.m4a']),
      ).withId(3);
      final back = TrashItem.fromJson(item.toJson());
      expect(back.id, 3);
      expect(back.kind, TrashKind.bookMark);
      expect(back.mark.note, 'فائدة');
      expect(back.voiceFiles, ['/v/a.m4a']);
      expect(back.title, 'دواء');
      expect(back.place, 'علامة في الكتاب');
    });

    test('a removed note or recording keeps the mark without its notes', () {
      final mark = _mark(note: 'فائدة', voices: ['/v/a.m4a', '/v/b.m4a']);
      final note = TrashItem.bookMarkNote(mark, 'فائدة');
      expect(note.mark.hasNote, isFalse);
      expect(note.title, 'فائدة');
      expect(note.voiceFiles, isEmpty);
      final voice = TrashItem.bookMarkVoice(mark, '/v/b.m4a');
      expect(voice.voice, '/v/b.m4a');
      expect(voice.voiceFiles, ['/v/b.m4a']);
      expect(voice.place, 'تسجيل على «الدعاء»');
    });

    test('lesson items say which lesson they came from', () {
      final b = TrashItem.lessonBookmark(
        BookmarkModel(lessonId: 7, position: 90, createdAt: _t0),
      );
      expect(b.place, 'علامة في الدرس 7');
      expect(b.title, 'علامة بلا عنوان');
      final n = TrashItem.lessonNote(
        NoteModel(
          lessonId: 2,
          position: 5,
          audioPath: '/v/n.m4a',
          createdAt: _t0,
          updatedAt: _t0,
        ),
      );
      expect(n.voice, '/v/n.m4a');
      expect(n.voiceFiles, ['/v/n.m4a']);
    });
  });

  test('deleted label', () {
    final now = DateTime(2026, 12, 10, 9);
    expect(deletedLabel(DateTime(2026, 12, 10, 1), now), 'حُذف اليوم');
    expect(deletedLabel(DateTime(2026, 12, 9, 23), now), 'حُذف أمس');
    expect(deletedLabel(DateTime(2026, 12, 8), now), 'حُذف قبل يومين');
    expect(deletedLabel(DateTime(2026, 12, 5), now), 'حُذف قبل 5 أيام');
    expect(deletedLabel(DateTime(2026, 11, 20), now), 'حُذف قبل 20 يوماً');
  });

  group('restoring', () {
    test('a deleted mark comes back with its notes', () async {
      final mark = _mark(id: 1, note: 'فائدة', voices: ['/v/a.m4a']);
      final (c, trash) = _setup([mark]);
      final marks = c.read(readingMarksProvider.notifier);
      await marks.remove(mark);
      final item = await trash.add(TrashItem.bookMark(mark));
      expect(c.read(trashProvider), hasLength(1));

      await trash.restore(item);
      final back = c.read(readingMarksProvider).single;
      expect(back.note, 'فائدة');
      expect(back.voiceNotes, ['/v/a.m4a']);
      expect(c.read(trashProvider), isEmpty);
    });

    test('a recording goes back onto its mark', () async {
      final mark = _mark(id: 1, voices: ['/v/a.m4a', '/v/b.m4a']);
      final (c, trash) = _setup([mark]);
      final marks = c.read(readingMarksProvider.notifier);
      await marks.removeVoiceNote(1, '/v/a.m4a');
      final item = await trash.add(TrashItem.bookMarkVoice(mark, '/v/a.m4a'));

      await trash.restore(item);
      expect(
        c.read(readingMarksProvider).single.voiceNotes,
        containsAll(['/v/a.m4a', '/v/b.m4a']),
      );
    });

    test('a note whose mark was deleted brings the mark back once', () async {
      final mark =
          _mark(id: 1, label: 'دواء', note: 'فائدة', voices: ['/v/a.m4a']);
      final (c, trash) = _setup([mark]);
      final marks = c.read(readingMarksProvider.notifier);

      // حُذفت الملاحظة ثم العلامة
      await marks.setNote(1, '');
      final note = await trash.add(TrashItem.bookMarkNote(mark, 'فائدة'));
      final withoutNote = c.read(readingMarksProvider).single;
      await marks.remove(withoutNote);
      final whole = await trash.add(TrashItem.bookMark(withoutNote));

      await trash.restore(note);
      expect(c.read(readingMarksProvider).single.note, 'فائدة');
      // ثم العلامة نفسها: تُدمج ولا تتكرر
      await trash.restore(whole);
      final back = c.read(readingMarksProvider);
      expect(back, hasLength(1));
      expect(back.single.note, 'فائدة');
      expect(back.single.label, 'دواء');
      expect(back.single.voiceNotes, ['/v/a.m4a']);
    });

    test('deleting forever only empties the trash', () async {
      final (c, trash) = _setup([]);
      final a = await trash.add(TrashItem.bookMark(_mark()));
      await trash.add(TrashItem.bookMark(_mark(label: 'ب')));
      await trash.deleteForever(a);
      expect(c.read(trashProvider), hasLength(1));
      await trash.empty();
      expect(c.read(trashProvider), isEmpty);
      expect(c.read(readingMarksProvider), isEmpty);
    });
  });

  test('a fresh install and a v5 upgrade both have the trash table', () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 5,
        onCreate: (db, _) => DatabaseHelper.onUpgrade(db, 1, 5),
      ),
    );
    await DatabaseHelper.onUpgrade(db, 5, AppConstants.dbVersion);
    await db.insert(
      AppConstants.tableTrash,
      TrashItem.bookMark(_mark()).toJson(),
    );
    final rows = await db.query(AppConstants.tableTrash);
    expect(TrashItem.fromJson(rows.single).kind, TrashKind.bookMark);
    await db.close();
  });
}
