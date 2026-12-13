import 'package:al_daa_wal_dawaa/data/local/database_helper.dart';
import 'package:al_daa_wal_dawaa/data/local/voice_note_storage.dart';
import 'package:al_daa_wal_dawaa/data/models/trash_item.dart';
import 'package:al_daa_wal_dawaa/domain/providers/annotations_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/notebook_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reading_marks_provider.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// سلة المحذوفات، الأحدث أولاً. ما يبقى فيها أكثر من [TrashNotifier.keepFor]
/// يُحذف نهائياً عند فتح التطبيق
final trashProvider = StateNotifierProvider<TrashNotifier, List<TrashItem>>(
  (ref) => TrashNotifier(ref, DatabaseHelper.instance),
);

class TrashNotifier extends StateNotifier<List<TrashItem>> {
  TrashNotifier(this._ref, DatabaseHelper this._db) : super(const []) {
    _load();
  }

  /// بلا قاعدة بيانات — للاختبارات
  @visibleForTesting
  TrashNotifier.inMemory(this._ref)
      : _db = null,
        super(const []);

  static const keepFor = Duration(days: 30);

  final Ref _ref;
  final DatabaseHelper? _db;
  var _nextId = -1;

  Future<void> _load() async {
    final items = await _db!.getTrash();
    final cutoff = DateTime.now().subtract(keepFor);
    final kept = <TrashItem>[];
    for (final item in items) {
      if (item.deletedAt.isBefore(cutoff)) {
        await _purge(item);
      } else {
        kept.add(item);
      }
    }
    if (!mounted) return;
    state = [...state, ...kept];
  }

  /// يضع ما حُذف في السلة ويُعيده بمعرّفه — للتراجع
  Future<TrashItem> add(TrashItem item) async {
    final db = _db;
    final saved =
        db == null ? item.withId(_nextId--) : await db.insertTrash(item);
    if (mounted) state = [saved, ...state];
    return saved;
  }

  /// يُعيد العنصر إلى مكانه ويُخرجه من السلة
  Future<void> restore(TrashItem item) async {
    final marks = _ref.read(readingMarksProvider.notifier);
    final annotations = _ref.read(annotationsProvider.notifier);
    switch (item.kind) {
      case TrashKind.lessonBookmark:
        await annotations.restore(AnnotationItem.bookmark(item.bookmark));
      case TrashKind.lessonNote:
        await annotations.restore(AnnotationItem.note(item.note));
      case TrashKind.bookMark:
        await marks.restoreOrMerge(item.mark);
      case TrashKind.bookMarkNote:
        await marks.restoreOrMerge(
          item.mark.copyWith(note: () => item.payload['note'] as String),
        );
      case TrashKind.bookMarkVoice:
        await marks.restoreOrMerge(
          item.mark.copyWith(voiceNotes: [item.payload['path'] as String]),
        );
      case TrashKind.notebookPage:
        await _ref.read(notebookProvider.notifier).restore(item.page);
    }
    await _drop(item);
  }

  /// يحذف العنصر نهائياً مع ملفات تسجيله
  Future<void> deleteForever(TrashItem item) async {
    await _purge(item);
    if (mounted) state = state.where((i) => i.id != item.id).toList();
  }

  /// يفرغ السلة كلها نهائياً
  Future<void> empty() async {
    for (final item in [...state]) {
      await _purge(item);
    }
    if (mounted) state = const [];
  }

  Future<void> _drop(TrashItem item) async {
    await _db?.deleteTrash(item.id!);
    if (mounted) state = state.where((i) => i.id != item.id).toList();
  }

  Future<void> _purge(TrashItem item) async {
    // ملف ما زال مستخدماً (استُرجع ما يشير إليه بطريق آخر) لا يُحذف
    final inUse = {
      for (final n in _ref.read(annotationsProvider).notes)
        if (n.audioPath != null) n.audioPath!,
      for (final m in _ref.read(readingMarksProvider)) ...m.voiceNotes,
    };
    for (final path in item.voiceFiles) {
      if (!inUse.contains(path)) await VoiceNoteStorage.delete(path);
    }
    if (item.id != null) await _db?.deleteTrash(item.id!);
  }
}
