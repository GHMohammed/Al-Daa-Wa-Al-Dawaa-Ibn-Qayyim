import 'dart:io';

import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';
import 'package:al_daa_wal_dawaa/data/backup/backup_format.dart';
import 'package:al_daa_wal_dawaa/data/local/database_helper.dart';
import 'package:al_daa_wal_dawaa/data/models/notebook_page.dart';
import 'package:al_daa_wal_dawaa/data/models/trash_item.dart';
import 'package:al_daa_wal_dawaa/domain/providers/notebook_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

NotebookPage _page({
  String body = 'الذنب كلما صغر في عين العبد عظم عند الله',
  String? title,
  PageKind? kind = PageKind.benefit,
  int? lessonId = 13,
  int? lessonPosition = 760,
  DateTime? at,
}) {
  final when = at ?? DateTime(2026, 12, 14, 9, 30);
  return NotebookPage(
    title: title,
    body: body,
    kind: kind,
    lessonId: lessonId,
    lessonPosition: lessonPosition,
    createdAt: when,
    updatedAt: when,
  );
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('a page survives the database row with its kind and link', () {
    final page = _page(title: 'تعظيم الذنب');
    final back = NotebookPage.fromJson(page.toJson());
    expect(back.title, 'تعظيم الذنب');
    expect(back.kind, PageKind.benefit);
    expect((back.lessonId, back.lessonPosition), (13, 760));
    expect(back.linkedToLesson, isTrue);
    expect(back.linkedToBook, isFalse);
    expect(back.createdAt, page.createdAt);
  });

  test('unlinking clears both lesson and book links', () {
    final page = NotebookPage(
      body: 'نص',
      section: 3,
      paragraph: 4,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );
    expect(page.linkedToBook, isTrue);
    final bare = page.copyWith(unlink: true);
    expect(bare.linkedToBook, isFalse);
    expect(bare.linkedToLesson, isFalse);
  });

  test('a page with no title and no text is blank', () {
    expect(_page(body: '  ').isBlank, isTrue);
    expect(_page(body: '', title: 'عنوان').isBlank, isFalse);
  });

  group('database', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('notebook_db');
    });

    tearDown(() async {
      await dir.delete(recursive: true);
    });

    test('upgrading a v6 database adds the notebook table', () async {
      final path = p.join(dir.path, 'app.db');
      final v6 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 6,
          onCreate: (db, _) => DatabaseHelper.onUpgrade(db, 0, 6),
        ),
      );
      await v6.close();
      final v7 = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: AppConstants.dbVersion,
          onUpgrade: DatabaseHelper.onUpgrade,
        ),
      );
      await v7.insert(AppConstants.tableNotebook, _page().toJson());
      expect(await v7.query(AppConstants.tableNotebook), hasLength(1));
      await v7.close();
    });

    test('a backup restores pages once, however often it is imported',
        () async {
      final db = await databaseFactoryFfi.openDatabase(
        p.join(dir.path, 'app.db'),
        options: OpenDatabaseOptions(
          version: AppConstants.dbVersion,
          onCreate: DatabaseHelper.onCreate,
        ),
      );
      final data = BackupData.decode(
        BackupData(
          pages: [
            _page(),
            _page(body: 'سؤال', kind: PageKind.question, at: DateTime(2026)),
          ],
        ).encode(),
      );
      String voicePath(String n) => n;
      final first =
          await DatabaseHelper.mergeBackupInto(db, data, voicePath: voicePath);
      final again =
          await DatabaseHelper.mergeBackupInto(db, data, voicePath: voicePath);
      expect(first.pagesAdded, 2);
      expect(again.pagesAdded, 0);
      expect(again.isEmpty, isTrue);
      final rows = await db.query(AppConstants.tableNotebook);
      expect(rows.map(NotebookPage.fromJson).map((p) => p.kind).toSet(),
          {PageKind.benefit, PageKind.question});
      await db.close();
    });
  });

  test('an older backup without pages still decodes', () {
    final data = BackupData.decode('{"progress": []}');
    expect(data.pages, isEmpty);
  });

  test('a deleted page goes to the trash and comes back as it was', () {
    final page = _page(title: 'تعظيم الذنب');
    final item = TrashItem.notebookPage(page);
    final back = TrashItem.fromJson(item.toJson());
    expect(back.kind, TrashKind.notebookPage);
    expect(back.title, 'تعظيم الذنب');
    expect(back.place, 'صفحة في الدفتر');
    expect(back.page.body, page.body);
    expect(TrashItem.notebookPage(_page()).title, _page().body);
  });

  test('saving adds, updates, ignores blank pages; restore keeps order',
      () async {
    final notebook = NotebookNotifier.inMemory();
    expect(await notebook.save(_page(body: ' ')), isNull);
    final older =
        await notebook.save(_page(body: 'أقدم', at: DateTime(2026, 12, 1)));
    final newer = await notebook.save(_page(body: 'أحدث'));
    expect(notebook.state.map((p) => p.body), ['أحدث', 'أقدم']);

    await notebook.save(newer!.copyWith(body: 'أحدث بعد التعديل'));
    expect(notebook.state.first.body, 'أحدث بعد التعديل');

    await notebook.remove(older!);
    expect(notebook.state, hasLength(1));
    await notebook.restore(older);
    expect(notebook.state.map((p) => p.body), ['أحدث بعد التعديل', 'أقدم']);
  });
}
