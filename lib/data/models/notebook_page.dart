/// نوع صفحة الدفتر — يظهر نقطةً ملوّنة في الخط الزمني
enum PageKind {
  benefit('فائدة'),
  question('سؤال'),
  resolve('عزم على العمل');

  const PageKind(this.label);
  final String label;
}

/// صفحة حرّة في «دفتري»: يكتبها الطالب، مربوطة اختيارياً بدرس ودقيقته أو
/// بموضع في الكتاب
class NotebookPage {
  const NotebookPage({
    this.id,
    this.title,
    required this.body,
    this.kind,
    this.lessonId,
    this.lessonPosition,
    this.section,
    this.paragraph,
    required this.createdAt,
    required this.updatedAt,
  });

  final int? id;
  final String? title;
  final String body;
  final PageKind? kind;

  /// مربوطة بدرس: رقمه والثانية التي كُتبت عندها
  final int? lessonId;
  final int? lessonPosition;

  /// مربوطة بموضع في الكتاب
  final int? section;
  final int? paragraph;

  final DateTime createdAt;
  final DateTime updatedAt;

  bool get linkedToLesson => lessonId != null;
  bool get linkedToBook => section != null && paragraph != null;

  /// صفحة بلا عنوان ولا نص لا تُحفظ
  bool get isBlank =>
      (title == null || title!.trim().isEmpty) && body.trim().isEmpty;

  factory NotebookPage.fromJson(Map<String, dynamic> json) => NotebookPage(
        id: json['id'] as int?,
        title: json['title'] as String?,
        body: json['body'] as String? ?? '',
        kind: PageKind.values.asNameMap()[json['kind'] as String?],
        lessonId: json['lesson_id'] as int?,
        lessonPosition: json['lesson_position'] as int?,
        section: json['section'] as int?,
        paragraph: json['paragraph'] as int?,
        createdAt: DateTime.parse(json['created_at'] as String),
        updatedAt: DateTime.parse(json['updated_at'] as String),
      );

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'title': title,
        'body': body,
        'kind': kind?.name,
        'lesson_id': lessonId,
        'lesson_position': lessonPosition,
        'section': section,
        'paragraph': paragraph,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
      };

  NotebookPage copyWith({
    int? id,
    String? Function()? title,
    String? body,
    PageKind? Function()? kind,
    bool unlink = false,
    DateTime? updatedAt,
  }) =>
      NotebookPage(
        id: id ?? this.id,
        title: title != null ? title() : this.title,
        body: body ?? this.body,
        kind: kind != null ? kind() : this.kind,
        lessonId: unlink ? null : lessonId,
        lessonPosition: unlink ? null : lessonPosition,
        section: unlink ? null : section,
        paragraph: unlink ? null : paragraph,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
}
