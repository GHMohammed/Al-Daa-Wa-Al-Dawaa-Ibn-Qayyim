import 'dart:math' as math;

import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';
import 'package:al_daa_wal_dawaa/core/utils/paragraph_runs.dart';
import 'package:al_daa_wal_dawaa/data/models/reading_mark_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/annotations_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';

/// عنصر في «دفتر فوائدي»
class NotebookEntry {
  const NotebookEntry({
    required this.place,
    this.title,
    this.quote,
    this.note,
    this.voiceNotes = 0,
  });

  /// «ص 12» للكتاب، أو وقت الموضع في الدرس
  final String place;

  /// اسم العلامة إن سُمّيت
  final String? title;

  /// النص المقتبس من الكتاب حول الكلمة المعلَّمة
  final String? quote;

  /// الملاحظة المكتوبة
  final String? note;

  /// عدد الملاحظات الصوتية (لا تُصدَّر، يُذكر عددها فقط)
  final int voiceNotes;
}

/// فصل من الكتاب أو درس، بعناصره مرتبة كما تقع فيه
class NotebookGroup {
  const NotebookGroup(this.heading, this.entries);

  final String heading;
  final List<NotebookEntry> entries;
}

/// «دفتر فوائدي»: كل العلامات والملاحظات مرتبة، الكتاب بفصوله ثم الدروس
class Notebook {
  const Notebook({
    required this.book,
    required this.lessons,
    required this.createdAt,
  });

  final List<NotebookGroup> book;
  final List<NotebookGroup> lessons;
  final DateTime createdAt;

  bool get isEmpty => book.isEmpty && lessons.isEmpty;

  int get count =>
      [...book, ...lessons].fold(0, (n, g) => n + g.entries.length);
}

/// الجملة التي فيها الكلمة [offset, offset + length) من [text]، بلا تشكيل،
/// ومختصرة حولها إن طالت
String markExcerpt(String text, int offset, int length, {int max = 240}) {
  if (text.isEmpty) return '';
  final s = offset.clamp(0, text.length);
  final e = (offset + length).clamp(s, text.length);
  const ends = '.!؟?\n';
  var start = s;
  while (start > 0 && !ends.contains(text[start - 1])) {
    start--;
  }
  var end = e;
  while (end < text.length && !ends.contains(text[end])) {
    end++;
  }
  if (end < text.length) end++; // علامة نهاية الجملة
  if (end - start > max) {
    final half = max ~/ 2;
    final from = math.max(start, s - half);
    final to = math.min(end, e + half);
    var a = from == start ? from : text.indexOf(' ', from) + 1;
    var b = to == end ? to : text.lastIndexOf(' ', to);
    if (a <= 0 || a > s) a = from;
    if (b < e) b = to;
    return '${a > start ? '… ' : ''}'
        '${stripTashkeel(text.substring(a, b)).trim()}'
        '${b < end ? ' …' : ''}';
  }
  return stripTashkeel(text.substring(start, end)).trim();
}

/// يبني الدفتر. بلا [index] (الكتاب لم يُحمَّل) تُجمع علامات الكتاب
/// تحت عنوان واحد بكلماتها فقط
Notebook buildNotebook({
  required List<ReadingMark> marks,
  required List<AnnotationItem> lessonItems,
  required Map<int, String> lessonTitles,
  ReaderIndex? index,
  DateTime? now,
}) {
  final sections = index?.book.sections;

  final bySection = <int, List<ReadingMark>>{};
  for (final m in marks) {
    bySection.putIfAbsent(m.section, () => []).add(m);
  }
  final book = <NotebookGroup>[
    for (final s in bySection.keys.toList()..sort())
      () {
        final section =
            sections != null && s < sections.length ? sections[s] : null;
        final list = bySection[s]!
          ..sort(
            (a, b) => a.paragraph != b.paragraph
                ? a.paragraph.compareTo(b.paragraph)
                : a.offset.compareTo(b.offset),
          );
        return NotebookGroup(section?.title ?? 'الكتاب', [
          for (final m in list)
            NotebookEntry(
              place: section == null
                  ? '«${m.word}»'
                  : 'ص ${section.pageAt(m.paragraph, m.offset)}',
              title: m.label,
              quote: section != null && m.paragraph < section.paragraphs.length
                  ? markExcerpt(
                      section.paragraphs[m.paragraph],
                      m.offset,
                      m.length,
                    )
                  : m.word,
              note: m.note,
              voiceNotes: m.voiceNotes.length,
            ),
        ]);
      }(),
  ];

  final byLesson = <int, List<AnnotationItem>>{};
  for (final i in lessonItems) {
    byLesson.putIfAbsent(i.lessonId, () => []).add(i);
  }
  final lessons = <NotebookGroup>[
    for (final id in byLesson.keys.toList()..sort())
      NotebookGroup(
        [
          'الدرس $id',
          if (lessonTitles[id] case final t?) t,
        ].join(': '),
        [
          for (final i
              in byLesson[id]!
                ..sort((a, b) => a.position.compareTo(b.position)))
            NotebookEntry(
              place: AppConstants.formatSeconds(i.position),
              title: i.isNote ? null : i.bookmark!.label,
              note: i.isNote ? i.note!.text : null,
              voiceNotes: i.isVoice ? 1 : 0,
            ),
        ],
      ),
  ];

  return Notebook(
    book: book,
    lessons: lessons,
    createdAt: now ?? DateTime.now(),
  );
}

String _voiceLabel(int n) => switch (n) {
      1 => 'ملاحظة صوتية في التطبيق',
      2 => 'ملاحظتان صوتيتان في التطبيق',
      <= 10 => '$n ملاحظات صوتية في التطبيق',
      _ => '$n ملاحظة صوتية في التطبيق',
    };

/// سطر الملاحظات الصوتية لعنصر، أو null إن لم تكن له
String? voiceLine(NotebookEntry e) =>
    e.voiceNotes == 0 ? null : _voiceLabel(e.voiceNotes);

/// تاريخ الدفتر: 5/12/2026
String notebookDate(DateTime d) => '${d.day}/${d.month}/${d.year}';

/// الدفتر نصاً، للنسخ أو المشاركة في تيليجرام والملاحظات
String notebookText(Notebook nb) {
  final out = StringBuffer()
    ..writeln('دفتر فوائدي — شرح كتاب الداء والدواء')
    ..writeln(notebookDate(nb.createdAt));

  void section(String title, List<NotebookGroup> groups) {
    if (groups.isEmpty) return;
    out
      ..writeln()
      ..writeln('━━ $title ━━');
    for (final g in groups) {
      out
        ..writeln()
        ..writeln('◆ ${g.heading}');
      for (final e in g.entries) {
        out.writeln(
          '• ${e.place}${e.title != null ? ' — ${e.title}' : ''}',
        );
        if (e.quote != null) out.writeln('  «${e.quote}»');
        if (e.note case final note?) {
          out.writeln('  ${note.replaceAll('\n', '\n  ')}');
        }
        if (voiceLine(e) case final v?) out.writeln('  ($v)');
      }
    }
  }

  section('من الكتاب', nb.book);
  section('من الدروس', nb.lessons);
  return out.toString().trimRight();
}
