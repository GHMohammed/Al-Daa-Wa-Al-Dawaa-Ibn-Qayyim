import 'package:al_daa_wal_dawaa/data/local/database_helper.dart';
import 'package:al_daa_wal_dawaa/data/models/notebook_page.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// صفحات «دفتري» الحرّة، الأحدث أولاً
final notebookProvider =
    StateNotifierProvider<NotebookNotifier, List<NotebookPage>>(
  (ref) => NotebookNotifier(DatabaseHelper.instance),
);

class NotebookNotifier extends StateNotifier<List<NotebookPage>> {
  NotebookNotifier(DatabaseHelper this._db) : super(const []) {
    _load();
  }

  /// بلا قاعدة بيانات — للاختبارات
  @visibleForTesting
  NotebookNotifier.inMemory()
      : _db = null,
        super(const []);

  final DatabaseHelper? _db;
  var _nextId = 1;

  Future<void> _load() async {
    final pages = await _db!.getAllPages();
    if (mounted) state = [...state, ...pages];
  }

  /// يحفظ الصفحة: جديدة تُضاف، وموجودة تُحدَّث. الفارغة لا تُحفظ
  Future<NotebookPage?> save(NotebookPage page) async {
    if (page.isBlank) return null;
    final db = _db;
    if (page.id == null) {
      final saved =
          db == null ? page.copyWith(id: _nextId++) : await db.insertPage(page);
      state = [saved, ...state];
      return saved;
    }
    await db?.updatePage(page);
    state = [for (final p in state) p.id == page.id ? page : p];
    return page;
  }

  /// يحذف الصفحة ويعيدها كما كانت — للسلة
  Future<NotebookPage> remove(NotebookPage page) async {
    await _db?.deletePage(page.id!);
    state = state.where((p) => p.id != page.id).toList();
    return page;
  }

  /// يعيد صفحة محذوفة (بمعرّف جديد) في مكانها من الترتيب
  Future<void> restore(NotebookPage page) async {
    final db = _db;
    final bare = NotebookPage.fromJson(page.toJson()..remove('id'));
    final saved =
        db == null ? bare.copyWith(id: _nextId++) : await db.insertPage(bare);
    state = [...state, saved]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }
}
