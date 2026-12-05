import 'dart:io';

import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';
import 'package:al_daa_wal_dawaa/data/backup/backup_format.dart';
import 'package:al_daa_wal_dawaa/data/local/database_helper.dart';
import 'package:al_daa_wal_dawaa/data/models/reading_mark_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reading_marks_provider.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/reading_mark_widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final _t0 = DateTime(2026, 12, 1, 10);

ReadingMark _mark({String? note, List<String> voices = const [], int? id}) =>
    ReadingMark(
      id: id,
      section: 4,
      paragraph: 3,
      offset: 12,
      length: 6,
      word: 'الدعاء',
      note: note,
      voiceNotes: voices,
      textVersion: currentBookTextVersion,
      createdAt: _t0,
    );

void main() {
  setUpAll(sqfliteFfiInit);

  test('a mark keeps its notes through the database row', () {
    final m = _mark(note: 'فائدة', voices: ['/v/1.m4a', '/v/2.m4a']);
    final back = ReadingMark.fromJson(m.toJson());
    expect(back.note, 'فائدة');
    expect(back.voiceNotes, ['/v/1.m4a', '/v/2.m4a']);
    expect(back.hasNote, isTrue);
    expect(_mark().hasNote, isFalse);
    expect(_mark().toJson()['note_audio'], isNull);
  });

  test('a single recording saved before lists were used is still read', () {
    expect(decodeVoiceNotes('/v/old.m4a'), ['/v/old.m4a']);
    expect(decodeVoiceNotes(null), isEmpty);
  });

  group('notes on a mark', () {
    test('writing, clearing with empty text, and restoring', () async {
      final notifier = ReadingMarksNotifier.inMemory([_mark(id: 1)]);
      await notifier.setNote(1, '  الدعاء دواء  ');
      expect(notifier.state.single.note, 'الدعاء دواء');
      await notifier.setNote(1, '   ');
      expect(notifier.state.single.note, isNull);
    });

    test('recordings are added in order and removed one at a time', () async {
      final notifier = ReadingMarksNotifier.inMemory([_mark(id: 1)]);
      await notifier.addVoiceNote(1, '/v/a.m4a');
      await notifier.addVoiceNote(1, '/v/b.m4a');
      await notifier.addVoiceNote(1, '/v/c.m4a');
      expect(notifier.state.single.voiceNotes,
          ['/v/a.m4a', '/v/b.m4a', '/v/c.m4a']);

      await notifier.removeVoiceNote(1, '/v/b.m4a');
      expect(notifier.state.single.voiceNotes, ['/v/a.m4a', '/v/c.m4a']);

      // التراجع يعيده إلى مكانه
      await notifier.replaceNote(
        1,
        voiceNotes: ['/v/a.m4a', '/v/b.m4a', '/v/c.m4a'],
      );
      expect(notifier.state.single.voiceNotes[1], '/v/b.m4a');
    });

    test('the menu adds recordings and deletes only a written note', () {
      expect(
        ReadingMarkAction.of(_mark(voices: ['/v/a.m4a'])),
        isNot(contains(ReadingMarkAction.deleteNote)),
      );
      final noted = _mark(note: 'x');
      expect(
          ReadingMarkAction.of(noted), contains(ReadingMarkAction.deleteNote));
      expect(ReadingMarkAction.writeNote.label(noted), 'تعديل الملاحظة');
      expect(ReadingMarkAction.recordNote.label(_mark()), 'تسجيل ملاحظة صوتية');
      expect(
        ReadingMarkAction.recordNote.label(_mark(voices: ['/v/a.m4a'])),
        'إضافة ملاحظة صوتية',
      );
    });
  });

  test('upgrading a v4 database keeps marks and adds the note columns',
      () async {
    final dir = await Directory.systemTemp.createTemp('mark_note_v4');
    addTearDown(() => dir.delete(recursive: true));
    final path = p.join(dir.path, 'app.db');
    final v4 = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (db, v) async {
          await DatabaseHelper.onUpgrade(db, 1, 4);
        },
      ),
    );
    await v4.insert(AppConstants.tableReadingMarks, {
      'section': 4,
      'paragraph': 3,
      'char_offset': 12,
      'length': 6,
      'word': 'الدعاء',
      'text_version': currentBookTextVersion,
      'created_at': _t0.toIso8601String(),
    });
    await v4.close();

    final v5 = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: AppConstants.dbVersion,
        onCreate: DatabaseHelper.onCreate,
        onUpgrade: DatabaseHelper.onUpgrade,
      ),
    );
    final rows = await v5.query(AppConstants.tableReadingMarks);
    expect(rows, hasLength(1));
    expect(ReadingMark.fromJson(rows.single).hasNote, isFalse);
    await v5.update(
      AppConstants.tableReadingMarks,
      {'note': 'فائدة', 'note_audio': '/v/a.m4a'},
    );
    final noted = ReadingMark.fromJson(
        (await v5.query(AppConstants.tableReadingMarks)).single);
    expect(noted.note, 'فائدة');
    await v5.close();
  });

  group('backup', () {
    late Directory dir;
    late Database db;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('mark_note_backup');
      db = await databaseFactoryFfi.openDatabase(
        p.join(dir.path, 'app.db'),
        options: OpenDatabaseOptions(
          version: AppConstants.dbVersion,
          onCreate: DatabaseHelper.onCreate,
        ),
      );
    });

    tearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });

    String voicePath(String name) => '/data/voice_notes/$name';

    test('a noted mark is restored with its recording on this phone', () async {
      final data = BackupData(
        readingMarks: [
          _mark(
              note: 'فائدة',
              voices: ['book_mark_1_9.m4a', 'book_mark_1_10.m4a']),
        ],
      );
      final decoded = BackupData.decode(data.encode());
      await DatabaseHelper.mergeBackupInto(db, decoded, voicePath: voicePath);
      final m = ReadingMark.fromJson(
        (await db.query(AppConstants.tableReadingMarks)).single,
      );
      expect(m.note, 'فائدة');
      expect(m.voiceNotes, [
        '/data/voice_notes/book_mark_1_9.m4a',
        '/data/voice_notes/book_mark_1_10.m4a',
      ]);
    });

    test('an existing mark keeps its note and gains recordings it lacks',
        () async {
      await db.insert(
        AppConstants.tableReadingMarks,
        _mark(note: 'ملاحظتي', voices: ['/data/voice_notes/a.m4a']).toJson()
          ..remove('id'),
      );
      final result = await DatabaseHelper.mergeBackupInto(
        db,
        BackupData(
          readingMarks: [
            _mark(note: 'من النسخة', voices: ['a.m4a', 'b.m4a']),
          ],
        ),
        voicePath: voicePath,
      );
      final rows = await db.query(AppConstants.tableReadingMarks);
      expect(rows, hasLength(1));
      final m = ReadingMark.fromJson(rows.single);
      expect(m.note, 'ملاحظتي');
      // تسجيله باقٍ، ويُضاف من النسخة ما ليس عنده فقط
      expect(m.voiceNotes, [
        '/data/voice_notes/a.m4a',
        '/data/voice_notes/b.m4a',
      ]);
      expect(result.readingMarksAdded, 1);

      final again = await DatabaseHelper.mergeBackupInto(
        db,
        BackupData(
          readingMarks: [
            _mark(note: 'من النسخة', voices: ['a.m4a', 'b.m4a']),
          ],
        ),
        voicePath: voicePath,
      );
      expect(again.isEmpty, isTrue);
    });
  });
}
