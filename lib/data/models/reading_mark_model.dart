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

  /// إصدار نص الكتاب الذي وُضعت عليه العلامة
  final int textVersion;
  final DateTime createdAt;

  BookPosition get position => BookPosition(section, paragraph, offset);

  factory ReadingMark.fromJson(Map<String, dynamic> json) => ReadingMark(
        id: json['id'] as int?,
        section: json['section'] as int,
        paragraph: json['paragraph'] as int,
        offset: json['char_offset'] as int,
        length: json['length'] as int,
        word: json['word'] as String,
        label: json['label'] as String?,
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
        'text_version': textVersion,
        'created_at': createdAt.toIso8601String(),
      };

  ReadingMark copyWith({int? id, String? Function()? label}) => ReadingMark(
        id: id ?? this.id,
        section: section,
        paragraph: paragraph,
        offset: offset,
        length: length,
        word: word,
        label: label == null ? this.label : label(),
        textVersion: textVersion,
        createdAt: createdAt,
      );
}
