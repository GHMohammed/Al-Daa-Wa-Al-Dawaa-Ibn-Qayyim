import 'dart:convert';

import 'package:al_daa_wal_dawaa/data/models/annotation_model.dart';
import 'package:al_daa_wal_dawaa/data/models/notebook_page.dart';
import 'package:al_daa_wal_dawaa/data/models/reading_mark_model.dart';

/// نوع ما حُذف
enum TrashKind {
  /// علامة في درس
  lessonBookmark,

  /// ملاحظة في درس، مكتوبة أو صوتية
  lessonNote,

  /// علامة في الكتاب بملاحظاتها
  bookMark,

  /// الملاحظة المكتوبة على علامة في الكتاب
  bookMarkNote,

  /// تسجيل واحد على علامة في الكتاب
  bookMarkVoice,

  /// صفحة حرّة في «دفتري»
  notebookPage,
}

/// عنصر في سلة المحذوفات: نسخة مما حُذف كما كان، تكفي لاسترجاعه
class TrashItem {
  const TrashItem({
    this.id,
    required this.kind,
    required this.payload,
    required this.deletedAt,
  });

  factory TrashItem.lessonBookmark(BookmarkModel b) => TrashItem(
        kind: TrashKind.lessonBookmark,
        payload: b.toJson()..remove('id'),
        deletedAt: DateTime.now(),
      );

  factory TrashItem.lessonNote(NoteModel n) => TrashItem(
        kind: TrashKind.lessonNote,
        payload: n.toJson()..remove('id'),
        deletedAt: DateTime.now(),
      );

  factory TrashItem.bookMark(ReadingMark m) => TrashItem(
        kind: TrashKind.bookMark,
        payload: m.toJson()..remove('id'),
        deletedAt: DateTime.now(),
      );

  factory TrashItem.notebookPage(NotebookPage p) => TrashItem(
        kind: TrashKind.notebookPage,
        payload: p.toJson()..remove('id'),
        deletedAt: DateTime.now(),
      );

  /// [mark] تُحفظ بلا ملاحظاتها: الاسترجاع يُعيد هذه الملاحظة وحدها
  factory TrashItem.bookMarkNote(ReadingMark mark, String note) => TrashItem(
        kind: TrashKind.bookMarkNote,
        payload: {'mark': _bare(mark), 'note': note},
        deletedAt: DateTime.now(),
      );

  factory TrashItem.bookMarkVoice(ReadingMark mark, String path) => TrashItem(
        kind: TrashKind.bookMarkVoice,
        payload: {'mark': _bare(mark), 'path': path},
        deletedAt: DateTime.now(),
      );

  static Map<String, dynamic> _bare(ReadingMark m) =>
      (m.copyWith(note: () => null, voiceNotes: const []).toJson()
        ..remove('id'));

  final int? id;
  final TrashKind kind;
  final Map<String, dynamic> payload;
  final DateTime deletedAt;

  factory TrashItem.fromJson(Map<String, dynamic> json) => TrashItem(
        id: json['id'] as int?,
        kind: TrashKind.values.byName(json['kind'] as String),
        payload: jsonDecode(json['payload'] as String) as Map<String, dynamic>,
        deletedAt: DateTime.parse(json['deleted_at'] as String),
      );

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'kind': kind.name,
        'payload': jsonEncode(payload),
        'deleted_at': deletedAt.toIso8601String(),
      };

  TrashItem withId(int id) =>
      TrashItem(id: id, kind: kind, payload: payload, deletedAt: deletedAt);

  BookmarkModel get bookmark => BookmarkModel.fromJson(payload);
  NoteModel get note => NoteModel.fromJson(payload);
  NotebookPage get page => NotebookPage.fromJson(payload);

  /// العلامة في الكتاب: كلها، أو التي كانت عليها الملاحظة أو التسجيل
  ReadingMark get mark => ReadingMark.fromJson(
        kind == TrashKind.bookMark
            ? payload
            : payload['mark'] as Map<String, dynamic>,
      );

  /// الدرس للعلامة أو الملاحظة في درس
  int? get lessonId => switch (kind) {
        TrashKind.lessonBookmark ||
        TrashKind.lessonNote =>
          payload['lesson_id'] as int,
        _ => null,
      };

  /// ملفات التسجيل التي تُحذف عند الحذف النهائي
  List<String> get voiceFiles => switch (kind) {
        TrashKind.lessonNote => [if (note.audioPath case final p?) p],
        TrashKind.bookMark => mark.voiceNotes,
        TrashKind.bookMarkVoice => [payload['path'] as String],
        _ => const [],
      };

  /// التسجيل الذي يمكن الاستماع إليه قبل الاسترجاع، إن كان العنصر تسجيلاً
  String? get voice => switch (kind) {
        TrashKind.lessonNote => note.audioPath,
        TrashKind.bookMarkVoice => payload['path'] as String,
        _ => null,
      };

  /// النص الظاهر في السلة
  String get title => switch (kind) {
        TrashKind.lessonBookmark => bookmark.label ?? 'علامة بلا عنوان',
        TrashKind.lessonNote => note.text ?? 'ملاحظة صوتية',
        TrashKind.bookMark => mark.label ?? '«${mark.word}»',
        TrashKind.bookMarkNote => payload['note'] as String,
        TrashKind.bookMarkVoice => 'ملاحظة صوتية',
        TrashKind.notebookPage => _pageTitle,
      };

  String get _pageTitle {
    final p = page;
    final title = p.title?.trim() ?? '';
    return title.isNotEmpty ? title : p.body.trim();
  }

  /// ما كان العنصر وأين
  String get place => switch (kind) {
        TrashKind.lessonBookmark => 'علامة في الدرس $lessonId',
        TrashKind.lessonNote => 'ملاحظة في الدرس $lessonId',
        TrashKind.bookMark => 'علامة في الكتاب',
        TrashKind.bookMarkNote => 'ملاحظة على «${mark.word}»',
        TrashKind.bookMarkVoice => 'تسجيل على «${mark.word}»',
        TrashKind.notebookPage => 'صفحة في الدفتر',
      };
}
