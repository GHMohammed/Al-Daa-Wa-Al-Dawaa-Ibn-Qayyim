import 'package:al_daa_wal_dawaa/data/local/database_helper.dart';
import 'package:al_daa_wal_dawaa/data/models/reading_mark_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// علامات القارئ على كلمات الكتاب، الأحدث أولاً.
/// علامات نص سابق (textVersion أقدم) لا تُعرض: مواضعها لا تطابق النص الحالي.
final readingMarksProvider =
    StateNotifierProvider<ReadingMarksNotifier, List<ReadingMark>>(
  (ref) => ReadingMarksNotifier(DatabaseHelper.instance),
);

class ReadingMarksNotifier extends StateNotifier<List<ReadingMark>> {
  ReadingMarksNotifier(DatabaseHelper this._db) : super(const []) {
    _load();
  }

  /// بلا قاعدة بيانات — للاختبارات
  @visibleForTesting
  ReadingMarksNotifier.inMemory([super.marks = const []]) : _db = null;

  final DatabaseHelper? _db;
  var _nextId = -1;

  Future<void> _load() async {
    final marks = await _db!.getAllReadingMarks();
    if (!mounted) return;
    state = [
      ...state,
      for (final m in marks)
        if (m.textVersion == currentBookTextVersion) m,
    ];
  }

  Future<ReadingMark> add({
    required int section,
    required int paragraph,
    required int offset,
    required int length,
    required String word,
  }) async {
    final saved = await _insert(
      ReadingMark(
        section: section,
        paragraph: paragraph,
        offset: offset,
        length: length,
        word: word,
        textVersion: currentBookTextVersion,
        createdAt: DateTime.now(),
      ),
    );
    if (mounted) state = [saved, ...state];
    return saved;
  }

  Future<void> rename(int id, String label) async {
    final value = label.trim().isEmpty ? null : label.trim();
    await _db?.updateReadingMarkLabel(id, value);
    if (!mounted) return;
    state = [
      for (final m in state)
        if (m.id == id) m.copyWith(label: () => value) else m,
    ];
  }

  /// يحذف العلامة ويُعيدها — لإتاحة «تراجع»
  Future<ReadingMark> remove(ReadingMark mark) async {
    await _db?.deleteReadingMark(mark.id!);
    if (mounted) state = state.where((m) => m.id != mark.id).toList();
    return mark;
  }

  /// يعيد علامة محذوفة (بمعرّف جديد)
  Future<void> restore(ReadingMark mark) async {
    final saved = await _insert(mark);
    if (!mounted) return;
    state = [saved, ...state]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  Future<ReadingMark> _insert(ReadingMark mark) async {
    final db = _db;
    if (db == null) return mark.copyWith(id: _nextId--);
    return db.insertReadingMark(mark);
  }
}
