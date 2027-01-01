import 'package:al_daa_wal_dawaa/data/backup/backup_format.dart'
    show readingMarkKey;
import 'package:al_daa_wal_dawaa/data/local/database_helper.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:al_daa_wal_dawaa/data/models/reading_mark_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// علامات القارئ على كلمات الكتاب، الأحدث أولاً.
/// علامات نص سابق (textVersion أقدم) لا تُعرض: مواضعها لا تطابق النص الحالي.
final readingMarksProvider =
    StateNotifierProvider<ReadingMarksNotifier, List<ReadingMark>>((ref) {
  final marks = ReadingMarksNotifier(DatabaseHelper.instance);
  ref.listen(
    bookProvider,
    (_, book) => book.whenData(marks.placeIn),
    fireImmediately: true,
  );
  return marks;
});

class ReadingMarksNotifier extends StateNotifier<List<ReadingMark>> {
  ReadingMarksNotifier(DatabaseHelper this._db) : super(const []) {
    _load();
  }

  /// بلا قاعدة بيانات — للاختبارات
  @visibleForTesting
  ReadingMarksNotifier.inMemory([super.marks = const []]) : _db = null;

  final DatabaseHelper? _db;
  var _nextId = -1;
  BookModel? _book;

  /// حُمّل الكتاب: كل علامة إلى كلمتها فيه. المحفوظ نفسه لا يتغير
  void placeIn(BookModel book) {
    _book = book;
    state = [for (final m in state) _placed(m)];
  }

  ReadingMark _placed(ReadingMark m) {
    final text = _book?.sections
        .elementAtOrNull(m.section)
        ?.paragraphs
        .elementAtOrNull(m.paragraph);
    return text == null ? m : m.placedIn(text);
  }

  Future<void> _load() async {
    final marks = await _db!.getAllReadingMarks();
    if (!mounted) return;
    state = [
      ...state,
      for (final m in marks)
        if (m.textVersion == currentBookTextVersion) _placed(m),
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

  /// الملاحظة المكتوبة على العلامة؛ النص الفارغ يحذفها
  Future<void> setNote(int id, String text) async {
    final value = text.trim().isEmpty ? null : text.trim();
    await _updateNote(id, (m) => m.copyWith(note: () => value));
  }

  /// يضيف ملاحظة صوتية إلى العلامة بعد ما سبقها
  Future<void> addVoiceNote(int id, String path) => _updateNote(
        id,
        (m) => m.copyWith(voiceNotes: [...m.voiceNotes, path]),
      );

  /// يزيل ملاحظة صوتية من العلامة دون حذف ملفها — للحذف القابل للتراجع
  Future<void> removeVoiceNote(int id, String path) => _updateNote(
        id,
        (m) => m.copyWith(
          voiceNotes: [
            for (final v in m.voiceNotes)
              if (v != path) v,
          ],
        ),
      );

  /// يضع الملاحظات كما هي دون حذف أي ملف — للحذف القابل للتراجع
  Future<void> replaceNote(
    int id, {
    String? note,
    List<String> voiceNotes = const [],
  }) =>
      _updateNote(
        id,
        (m) => m.copyWith(note: () => note, voiceNotes: voiceNotes),
      );

  ReadingMark? _byId(int id) {
    for (final m in state) {
      if (m.id == id) return m;
    }
    return null;
  }

  Future<void> _updateNote(
    int id,
    ReadingMark Function(ReadingMark) change,
  ) async {
    final mark = _byId(id);
    if (mark == null) return;
    final updated = change(mark);
    await _db?.updateReadingMarkNote(
      id,
      note: updated.note,
      voiceNotes: updated.voiceNotes,
    );
    if (!mounted) return;
    state = [
      for (final m in state)
        if (m.id == id) updated else m,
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

  /// يسترجع علامة من السلة. إن كانت العلامة نفسها موجودة (استُرجعت
  /// ملاحظة منها قبلها مثلاً) تُضاف إليها ملاحظاتها بدل علامة مكررة
  Future<void> restoreOrMerge(ReadingMark deleted) async {
    final mark = _placed(deleted);
    final key = readingMarkKey(mark);
    final local = state.where((m) => readingMarkKey(m) == key).firstOrNull;
    if (local == null) return restore(mark);
    final incoming = mark.note;
    final note = switch ((local.note, incoming)) {
      (null, _) => incoming,
      (final a?, final b?) when a != b => '$a\n\n$b',
      (final a, _) => a,
    };
    await _updateNote(
      local.id!,
      (m) => m.copyWith(
        note: () => note,
        label: () => m.label ?? mark.label,
        voiceNotes: [
          ...m.voiceNotes,
          for (final v in mark.voiceNotes)
            if (!m.voiceNotes.contains(v)) v,
        ],
      ),
    );
    if (local.label == null && mark.label != null) {
      await rename(local.id!, mark.label!);
    }
  }

  Future<ReadingMark> _insert(ReadingMark mark) async {
    final db = _db;
    if (db == null) return mark.copyWith(id: _nextId--);
    return db.insertReadingMark(mark);
  }
}
