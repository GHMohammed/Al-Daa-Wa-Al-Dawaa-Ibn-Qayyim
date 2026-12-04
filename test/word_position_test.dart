import 'dart:convert';
import 'dart:io';

import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';
import 'package:al_daa_wal_dawaa/core/utils/paragraph_runs.dart';
import 'package:al_daa_wal_dawaa/data/backup/backup_format.dart';
import 'package:al_daa_wal_dawaa/data/local/database_helper.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:al_daa_wal_dawaa/data/models/reading_mark_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

ReadingMark _mark({int offset = 12, String? label}) => ReadingMark(
      section: 3,
      paragraph: 2,
      offset: offset,
      length: 5,
      word: 'الدعاء',
      label: label,
      textVersion: currentBookTextVersion,
      createdAt: DateTime(2026, 12, 1, 9),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('display and original offsets', () {
    const text = 'قَالَ: ﴿الْحَمْدُ لِلَّهِ﴾ «الدُّعَاءُ» نَافِعٌ';

    test('with tashkeel shown they are the same', () {
      final runs = paragraphRuns(text);
      for (var i = 0; i < text.length; i++) {
        expect(displayToOriginal(text, runs, i), i);
        expect(originalToDisplay(text, runs, i), i);
      }
    });

    test('with tashkeel hidden every word maps back to itself', () {
      final runs = paragraphRuns(text, tashkeel: false);
      final shown = runs.map((r) => r.text).join();
      for (final word in ['قال', 'الدعاء', 'نافع']) {
        final display = shown.indexOf(word);
        final original = displayToOriginal(text, runs, display);
        final (start, end) = wordAt(text, original);
        expect(stripTashkeel(text.substring(start, end)), word);
        // والعودة إلى العرض تعطي الموضع نفسه
        expect(originalToDisplay(text, runs, start), display);
      }
      // الآية تبقى بتشكيلها، فموضعها لا يتغير داخلها
      final verse = shown.indexOf('الْحَمْدُ');
      expect(
        displayToOriginal(text, runs, verse),
        text.indexOf('الْحَمْدُ'),
      );
    });

    test('marks and flash split runs without changing the text', () {
      final start = text.indexOf('نَافِعٌ');
      final runs = paragraphRuns(
        text,
        tashkeel: false,
        marks: [(start, text.length)],
        flash: (0, 5),
      );
      expect(runs.first.tag, RunTag.flash);
      expect(runs.last.tag, RunTag.mark);
      expect(runs.last.text, 'نافع');
      expect(
        runs.map((r) => r.text).join(),
        paragraphRuns(text, tashkeel: false).map((r) => r.text).join(),
      );
    });
  });

  group('wordAt', () {
    const text = 'قال: «الدعاء» من أنفع الأدوية.';

    test('drops punctuation on both edges', () {
      final at = text.indexOf('الدعاء') + 2;
      final (s, e) = wordAt(text, at);
      expect(text.substring(s, e), 'الدعاء');
      final (s2, e2) = wordAt(text, text.length - 2);
      expect(text.substring(s2, e2), 'الأدوية');
    });

    test('a space or a mark before a word takes that word', () {
      final (s, e) = wordAt(text, text.indexOf(' من'));
      expect(text.substring(s, e), 'من');
      final (s2, e2) = wordAt(text, text.indexOf('«'));
      expect(text.substring(s2, e2), 'الدعاء');
    });
  });

  group('word-level reading position', () {
    late ReaderIndex index;

    setUpAll(() {
      final raw = File('assets/data/book.json').readAsStringSync();
      index = ReaderIndex(
        BookModel.fromJson(jsonDecode(raw) as Map<String, dynamic>),
      );
    });

    test('the word offset finds its paragraph and moves progress', () {
      const para = BookPosition(5, 3);
      const word = BookPosition(5, 3, 40);
      expect(index.indexOf(word), index.indexOf(para));
      expect(index.progressOf(word), greaterThan(index.progressOf(para)));
    });

    Future<BookPosition?> loaded(ProviderContainer c) async {
      c.read(readingPositionProvider);
      for (var i = 0; i < 4; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      return c.read(readingPositionProvider);
    }

    test('saves the word and reads it back', () async {
      SharedPreferences.setMockInitialValues({});
      final first = ProviderContainer();
      await loaded(first);
      await first
          .read(readingPositionProvider.notifier)
          .save(const BookPosition(7, 2, 55));
      first.dispose();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(readingPositionKey), ['7', '2', '55']);

      final second = ProviderContainer();
      expect(await loaded(second), const BookPosition(7, 2, 55));
      second.dispose();
    });

    test('a position saved before words were tracked still opens', () async {
      SharedPreferences.setMockInitialValues({
        readingPositionKey: ['7', '2'],
        readingTextVersionKey: currentBookTextVersion,
      });
      final c = ProviderContainer();
      expect(await loaded(c), const BookPosition(7, 2));
      c.dispose();
    });
  });

  group('reading marks in backups', () {
    test('survive encode and decode', () {
      final data = BackupData(readingMarks: [_mark(label: 'علاج')]);
      final back = BackupData.decode(data.encode()).readingMarks.single;
      expect(back.position, const BookPosition(3, 2, 12));
      expect(back.word, 'الدعاء');
      expect(back.label, 'علاج');
      expect(back.id, isNull);
    });

    test('a backup made before marks existed has none', () {
      final old = jsonEncode({'progress': [], 'bookmarks': [], 'notes': []});
      expect(BackupData.decode(old).readingMarks, isEmpty);
      final manifest = BackupManifest.fromJson({
        'app': kBackupApp,
        'format': 1,
        'created_at': '2026-11-01T10:00:00.000',
        'counts': {'bookmarks': 2},
      });
      expect(manifest.readingMarks, 0);
    });

    group('merging', () {
      late Directory dir;
      late Database db;

      setUpAll(sqfliteFfiInit);

      setUp(() async {
        dir = await Directory.systemTemp.createTemp('reading_marks_test');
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

      test('adds each mark once, however often it is imported', () async {
        final data = BackupData(readingMarks: [_mark(), _mark(offset: 30)]);
        final first = await DatabaseHelper.mergeBackupInto(
          db,
          data,
          voicePath: (n) => n,
        );
        expect(first.readingMarksAdded, 2);
        expect(first.isEmpty, isFalse);

        final again = await DatabaseHelper.mergeBackupInto(
          db,
          data,
          voicePath: (n) => n,
        );
        expect(again.readingMarksAdded, 0);
        expect(again.isEmpty, isTrue);

        final rows = await db.query(AppConstants.tableReadingMarks);
        expect(rows, hasLength(2));
        expect(ReadingMark.fromJson(rows.first).word, 'الدعاء');
      });
    });
  });

  test('upgrading a v3 database adds the reading marks table', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('v3_upgrade');
    final path = p.join(dir.path, 'app.db');
    final v3 = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, v) async {
          // جداول الإصدار 1 ثم ترقيتها إلى 3 كما في التطبيق قبل هذه الإضافة
          await db.execute(
            'CREATE TABLE progress (lesson_id INTEGER PRIMARY KEY, '
            'position INTEGER NOT NULL, total_duration INTEGER NOT NULL, '
            'completed INTEGER NOT NULL, last_played TEXT NOT NULL)',
          );
          await DatabaseHelper.onUpgrade(db, 1, 3);
        },
      ),
    );
    expect(
      await v3.query('sqlite_master', where: 'name = ?', whereArgs: [
        AppConstants.tableReadingMarks,
      ]),
      isEmpty,
    );
    await v3.close();

    final v4 = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: AppConstants.dbVersion,
        onCreate: DatabaseHelper.onCreate,
        onUpgrade: DatabaseHelper.onUpgrade,
      ),
    );
    await v4.insert(
      AppConstants.tableReadingMarks,
      _mark().toJson()..remove('id'),
    );
    expect(await v4.query(AppConstants.tableReadingMarks), hasLength(1));
    await v4.close();
    await dir.delete(recursive: true);
  });
}
