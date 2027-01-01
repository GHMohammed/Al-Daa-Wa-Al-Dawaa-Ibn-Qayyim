import 'dart:convert';

import 'package:al_daa_wal_dawaa/core/utils/paragraph_runs.dart'
    show markSnippet;
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';

/// علامة وضعها القارئ على كلمة في نص الكتاب
class ReadingMark {
  const ReadingMark({
    this.id,
    required this.section,
    required this.paragraph,
    required this.offset,
    required this.length,
    required this.word,
    this.label,
    this.note,
    this.voiceNotes = const [],
    required this.textVersion,
    required this.createdAt,
  });

  final int? id;
  final int section;
  final int paragraph;

  /// أول حرف الكلمة في نص الفقرة الأصلي (بالتشكيل)
  final int offset;

  /// طول الكلمة بالأحرف في النص الأصلي
  final int length;

  /// الكلمة نفسها — للعرض في «علاماتي»
  final String word;
  final String? label;

  /// ملاحظة مكتوبة على العلامة
  final String? note;

  /// مسارات الملاحظات الصوتية على العلامة بترتيب تسجيلها (أسماء الملفات
  /// فقط داخل النسخة الاحتياطية)
  final List<String> voiceNotes;

  bool get hasNote => note != null || voiceNotes.isNotEmpty;

  /// إصدار نص الكتاب الذي وُضعت عليه العلامة
  final int textVersion;
  final DateTime createdAt;

  BookPosition get position => BookPosition(section, paragraph, offset);

  /// العلامة على كلمتها في [text]، نص فقرتها الحالي. رقم آية صُحّح قبلها
  /// («٧٧» صار «٧») يقدّم الكلمة حرفاً عن موضعها المحفوظ
  ReadingMark placedIn(String text) {
    bool isAt(int start) =>
        start >= 0 &&
        start + length <= text.length &&
        markSnippet(text.substring(start, start + length)) == word;
    return !isAt(offset) && isAt(offset - 1)
        ? copyWith(offset: offset - 1)
        : this;
  }

  factory ReadingMark.fromJson(Map<String, dynamic> json) => ReadingMark(
        id: json['id'] as int?,
        section: json['section'] as int,
        paragraph: json['paragraph'] as int,
        offset: json['char_offset'] as int,
        length: json['length'] as int,
        word: json['word'] as String,
        label: json['label'] as String?,
        note: json['note'] as String?,
        voiceNotes: decodeVoiceNotes(json['note_audio'] as String?),
        textVersion: json['text_version'] as int,
        createdAt: DateTime.parse(json['created_at'] as String),
      );

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'section': section,
        'paragraph': paragraph,
        'char_offset': offset,
        'length': length,
        'word': word,
        'label': label,
        'note': note,
        'note_audio': encodeVoiceNotes(voiceNotes),
        'text_version': textVersion,
        'created_at': createdAt.toIso8601String(),
      };

  ReadingMark copyWith({
    int? id,
    int? offset,
    String? Function()? label,
    String? Function()? note,
    List<String>? voiceNotes,
  }) =>
      ReadingMark(
        id: id ?? this.id,
        section: section,
        paragraph: paragraph,
        offset: offset ?? this.offset,
        length: length,
        word: word,
        label: label == null ? this.label : label(),
        note: note == null ? this.note : note(),
        voiceNotes: voiceNotes ?? this.voiceNotes,
        textVersion: textVersion,
        createdAt: createdAt,
      );
}

/// عمود note_audio: قائمة JSON بالمسارات، أو مسار واحد كما في أول إصدار
List<String> decodeVoiceNotes(String? value) {
  if (value == null || value.isEmpty) return const [];
  if (!value.startsWith('[')) return [value];
  return (jsonDecode(value) as List).cast<String>();
}

String? encodeVoiceNotes(List<String> paths) =>
    paths.isEmpty ? null : jsonEncode(paths);
