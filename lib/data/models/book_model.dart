/// نص الكتاب: طبعة دار المعرفة كما في المكتبة الشاملة (الإصدار 2 من النص).
/// الإصدار 1 كان طبعة عطاءات العلم؛ مواضع القراءة المحفوظة منه تُحوَّل
/// عبر book_legacy_map.json (انظر tools/convert_shamela.py)
class BookModel {
  const BookModel({
    this.textVersion = 1,
    required this.title,
    required this.author,
    required this.edition,
    required this.source,
    required this.sections,
    required this.anchors,
  });

  /// يتغير عند استبدال النص، فتُحوَّل المواضع المحفوظة إليه
  final int textVersion;
  final String title;
  final String author;
  final String edition;
  final String source;
  final List<BookSection> sections;

  /// مواضع بدء شرح الدروس في النص
  final List<LessonAnchor> anchors;

  factory BookModel.fromJson(Map<String, dynamic> json) => BookModel(
        textVersion: json['textVersion'] as int? ?? 1,
        title: json['title'] as String,
        author: json['author'] as String,
        edition: json['edition'] as String,
        source: json['source'] as String,
        sections: [
          for (final s in json['sections'] as List)
            BookSection.fromJson(s as Map<String, dynamic>),
        ],
        anchors: [
          for (final a in json['anchors'] as List)
            LessonAnchor.fromJson(a as Map<String, dynamic>),
        ],
      );

  LessonAnchor? anchorForLesson(int lessonId) {
    for (final a in anchors) {
      if (a.lesson == lessonId) return a;
    }
    return null;
  }

  /// الدروس التي يبدأ شرحها داخل قسم معيّن
  List<int> lessonsInSection(int section) => [
        for (final a in anchors)
          if (a.section == section) a.lesson,
      ];
}

class BookSection {
  const BookSection({
    required this.title,
    required this.page,
    required this.paragraphs,
    this.marks = const [],
    this.pageBreaks = const [],
  });

  /// عنوان القسم (للفهرس)
  final String title;

  /// رقم الصفحة في الطبعة المطبوعة عند بداية القسم
  final int page;
  final List<String> paragraphs;

  /// عبارات القول («قال:») الملوّنة في الشاملة
  final List<TextMark> marks;

  /// مواضع بداية الصفحات المطبوعة داخل القسم، بالترتيب
  final List<PageBreak> pageBreaks;

  factory BookSection.fromJson(Map<String, dynamic> json) => BookSection(
        title: json['title'] as String,
        page: json['page'] as int,
        paragraphs: [for (final p in json['paragraphs'] as List) p as String],
        marks: [
          for (final m in json['marks'] as List? ?? const [])
            TextMark(m[0] as int, m[1] as int, m[2] as int),
        ],
        pageBreaks: [
          for (final b in json['pages'] as List? ?? const [])
            PageBreak(b[0] as int, b[1] as int, b[2] as int),
        ],
      );

  /// رقم الصفحة المطبوعة عند حرف معيّن من فقرة
  int pageAt(int paragraph, [int offset = 0]) {
    var result = page;
    for (final b in pageBreaks) {
      if (b.paragraph < paragraph ||
          (b.paragraph == paragraph && b.offset <= offset)) {
        result = b.page;
      } else {
        break;
      }
    }
    return result;
  }

  /// بدايات الصفحات داخل فقرة: (حرف، صفحة). بداية القسم نفسه لا تُعدّ،
  /// فرقم صفحته ظاهر في الفهرس وعنوانه فوقها مباشرة
  List<(int, int)> pageBreaksIn(int paragraph) => [
        for (final b in pageBreaks)
          if (b.paragraph == paragraph && !(b.paragraph == 0 && b.offset == 0))
            (b.offset, b.page),
      ];

  /// عبارات القول في فقرة معيّنة
  Iterable<TextMark> marksIn(int paragraph) =>
      marks.where((m) => m.paragraph == paragraph);
}

/// مدى نصي داخل فقرة: [start, end)
class TextMark {
  const TextMark(this.paragraph, this.start, this.end);

  final int paragraph;
  final int start;
  final int end;
}

/// بداية صفحة مطبوعة عند حرف [offset] من الفقرة [paragraph]
class PageBreak {
  const PageBreak(this.paragraph, this.offset, this.page);

  final int paragraph;
  final int offset;
  final int page;
}

class LessonAnchor {
  const LessonAnchor({
    required this.lesson,
    required this.section,
    required this.paragraph,
  });

  final int lesson;
  final int section;
  final int paragraph;

  factory LessonAnchor.fromJson(Map<String, dynamic> json) => LessonAnchor(
        lesson: json['lesson'] as int,
        section: json['section'] as int,
        paragraph: json['paragraph'] as int,
      );
}

/// موضع في الكتاب: قسم + فقرة، و[offset] أول حرف الكلمة داخل الفقرة
/// (في النص الأصلي بالتشكيل) — ليعود القارئ إلى الكلمة لا إلى الفقرة فقط
class BookPosition {
  const BookPosition(this.section, this.paragraph, [this.offset = 0]);

  final int section;
  final int paragraph;
  final int offset;

  /// الموضع نفسه عند بداية فقرته
  BookPosition get atParagraph =>
      offset == 0 ? this : BookPosition(section, paragraph);

  @override
  bool operator ==(Object other) =>
      other is BookPosition &&
      other.section == section &&
      other.paragraph == paragraph &&
      other.offset == offset;

  @override
  int get hashCode => Object.hash(section, paragraph, offset);

  @override
  String toString() => 'BookPosition($section, $paragraph, $offset)';
}
