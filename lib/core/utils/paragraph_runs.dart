import 'dart:math' as math;
import 'dart:typed_data';

/// نوع المقطع داخل فقرة من الكتاب — يحدد لونه في القارئ
enum RunKind {
  plain,

  /// آية بين ﴿﴾
  quran,

  /// حديث أو أثر بين «»
  hadith,

  /// عبارة القول («قال:») كما تلوّنها الشاملة
  speech,

  /// إحالة بين [] مثل [سورة النساء: ٣١]
  reference,

  /// فاصل بداية صفحة مطبوعة — يُعرض ولا يقابله شيء في النص الأصلي
  pageBreak,
}

/// نص مقطع الفاصل: سطر جديد ثم عنصر الفاصل (حرف واحد كما يعدّه Flutter
/// لعنصر مضمَّن). في أول الفقرة بلا سطر جديد
const pageBreakText = '\n￼';

/// تمييز فوق اللون: علامة حفظها القارئ، أو وميض الكلمة التي عاد إليها
enum RunTag { none, mark, flash }

/// مقطع متصل من نوع واحد. [start] و[end] موضعه في نص الفقرة الأصلي
/// (بالتشكيل)، ليبقى ثابتاً مهما تغيّر العرض؛ [text] هو المعروض
class TextRun {
  const TextRun(
    this.kind,
    this.text,
    this.start, [
    int? end,
    this.tag = RunTag.none,
    this.page,
  ]) : end = end ?? start + text.length;

  final RunKind kind;
  final String text;
  final int start;
  final int end;
  final RunTag tag;

  /// رقم الصفحة المطبوعة لمقطع الفاصل
  final int? page;

  @override
  String toString() => '$kind($text)';
}

final _diacritics = RegExp(r'[ً-ٰٟ]');

/// يحذف الحركات والتنوين والشدة (دون الحروف)
String stripTashkeel(String text) => text.replaceAll(_diacritics, '');

/// يقسّم الفقرة إلى مقاطع ملوّنة.
///
/// الأولوية عند التداخل: الآية، ثم الإحالة، ثم عبارة القول، ثم الحديث —
/// فعبارة «قالوا:» داخل حديث تأخذ لون القول كما في الشاملة.
/// مع [tashkeel] = false يُحذف التشكيل من كل شيء عدا الآيات.
/// [marks] و[flash] مدى [start, end) في النص الأصلي يُميَّز فوق لونه.
List<TextRun> paragraphRuns(
  String text, {
  Iterable<(int, int)> speech = const [],
  bool tashkeel = true,
  Iterable<(int, int)> marks = const [],
  (int, int)? flash,
  Iterable<(int, int)> pageBreaks = const [],
}) {
  if (text.isEmpty) return const [];
  // (موضع، صفحة): يبدأ عنده مقطع جديد يسبقه الفاصل
  final breaks = {
    for (final (offset, page) in pageBreaks)
      if (offset >= 0 && offset < text.length) offset: page,
  };
  final kinds = Uint8List(text.length);
  final tags = Uint8List(text.length);

  void tag(int start, int end, RunTag t) {
    final s = start.clamp(0, text.length);
    final e = end.clamp(0, text.length);
    for (var i = s; i < e; i++) {
      tags[i] = t.index;
    }
  }

  for (final (start, end) in marks) {
    tag(start, end, RunTag.mark);
  }
  if (flash != null) tag(flash.$1, flash.$2, RunTag.flash);

  void paint(int start, int end, RunKind kind) {
    final s = start.clamp(0, text.length);
    final e = end.clamp(0, text.length);
    for (var i = s; i < e; i++) {
      kinds[i] = kind.index;
    }
  }

  void paintPairs(String open, String close, RunKind kind) {
    var from = 0;
    while (true) {
      final a = text.indexOf(open, from);
      if (a < 0) return;
      final b = text.indexOf(close, a + 1);
      if (b < 0) return;
      paint(a, b + 1, kind);
      from = b + 1;
    }
  }

  paintPairs('«', '»', RunKind.hadith);
  for (final (start, end) in speech) {
    paint(start, end, RunKind.speech);
  }
  paintPairs('[', ']', RunKind.reference);
  paintPairs('﴿', '﴾', RunKind.quran);

  final runs = <TextRun>[];
  void pageBreak(int at) => runs.add(
        TextRun(
          RunKind.pageBreak,
          at == 0 ? pageBreakText.substring(1) : pageBreakText,
          at,
          at,
          RunTag.none,
          breaks[at],
        ),
      );

  if (breaks.containsKey(0)) pageBreak(0);
  var start = 0;
  for (var i = 1; i <= text.length; i++) {
    if (i < text.length &&
        kinds[i] == kinds[start] &&
        tags[i] == tags[start] &&
        !breaks.containsKey(i)) {
      continue;
    }
    final kind = RunKind.values[kinds[start]];
    var piece = text.substring(start, i);
    if (!tashkeel && kind != RunKind.quran) piece = stripTashkeel(piece);
    runs.add(TextRun(kind, piece, start, i, RunTag.values[tags[start]]));
    if (breaks.containsKey(i)) pageBreak(i);
    start = i;
  }
  return runs;
}

/// مقاطع جزء [start, end) من فقرة، بألوانه كما في الفقرة كاملة — فاقتباس
/// يبدأ داخل حديث يبقى بلون الحديث. يُقصَّر عند كلمة إن جاوز [max] حرفاً
/// ويُضاف «…»؛ [truncated] يخبر بذلك.
({List<TextRun> runs, bool truncated}) quoteRuns(
  String text,
  int start,
  int end, {
  Iterable<(int, int)> speech = const [],
  bool tashkeel = true,
  int max = 900,
}) {
  var s = start.clamp(0, text.length);
  var e = end.clamp(s, text.length);
  var truncated = false;
  if (e - s > max) {
    final cut = text.lastIndexOf(' ', s + max);
    e = cut > s + max ~/ 2 ? cut : s + max;
    truncated = true;
  }
  final runs = <TextRun>[];
  for (final r in paragraphRuns(text, speech: speech)) {
    final a = math.max(r.start, s);
    final b = math.min(r.end, e);
    if (a >= b) continue;
    var piece = text.substring(a, b);
    if (!tashkeel && r.kind != RunKind.quran) piece = stripTashkeel(piece);
    runs.add(TextRun(r.kind, piece, a, b));
  }
  if (truncated) runs.add(TextRun(RunKind.plain, ' …', e, e));
  return (runs: runs, truncated: truncated);
}

bool _isDiacritic(String text, int i) => _diacritics.hasMatch(text[i]);

/// موضع حرف معروض ([display]) في نص الفقرة الأصلي — يختلفان حين يُخفى التشكيل
int displayToOriginal(String text, List<TextRun> runs, int display) {
  var d = 0;
  for (final r in runs) {
    final len = r.text.length;
    if (display < d + len) {
      final within = display - d;
      if (len == r.end - r.start) return r.start + within;
      var seen = 0;
      for (var i = r.start; i < r.end; i++) {
        if (_isDiacritic(text, i)) continue;
        if (seen == within) return i;
        seen++;
      }
      return r.end;
    }
    d += len;
  }
  return runs.isEmpty ? 0 : runs.last.end;
}

/// عكس [displayToOriginal]: موضع حرف من النص الأصلي فيما يُعرض
int originalToDisplay(String text, List<TextRun> runs, int original) {
  var d = 0;
  for (final r in runs) {
    if (original < r.end) {
      final upTo = original < r.start ? r.start : original;
      if (r.text.length == r.end - r.start) return d + upTo - r.start;
      var count = 0;
      for (var i = r.start; i < upTo; i++) {
        if (!_isDiacritic(text, i)) count++;
      }
      return d + count;
    }
    d += r.text.length;
  }
  return d;
}

/// حروف تُستبعد من طرفي الكلمة عند تحديدها
final _edgePunctuation = RegExp(r'[\s.,،؛;:؟?!«»()\[\]﴿﴾"\-–—…]');

/// حدود الكلمة التي تشمل الحرف [offset] من [text]: [start, end)،
/// بلا علامات الترقيم على طرفيها. إن وقع على مسافة تُؤخذ الكلمة التالية.
(int, int) wordAt(String text, int offset) {
  if (text.isEmpty) return (0, 0);
  var i = offset.clamp(0, text.length - 1);
  while (i < text.length - 1 && _edgePunctuation.hasMatch(text[i])) {
    i++;
  }
  var start = i;
  while (start > 0 && !_isSpace(text[start - 1])) {
    start--;
  }
  var end = i;
  while (end < text.length && !_isSpace(text[end])) {
    end++;
  }
  while (start < end - 1 && _edgePunctuation.hasMatch(text[start])) {
    start++;
  }
  while (end > start + 1 && _edgePunctuation.hasMatch(text[end - 1])) {
    end--;
  }
  return (start, end);
}

bool _isSpace(String c) => c.trim().isEmpty;

/// يوسّع مدى [start, end) إلى كلمات كاملة، ويحذف المسافات على طرفيه
(int, int) expandToWords(String text, int start, int end) {
  var s = start.clamp(0, text.length);
  var e = end.clamp(s, text.length);
  while (s < e && _isSpace(text[s])) {
    s++;
  }
  while (e > s && _isSpace(text[e - 1])) {
    e--;
  }
  if (s == e) return wordAt(text, s);
  while (s > 0 && !_isSpace(text[s - 1])) {
    s--;
  }
  while (e < text.length && !_isSpace(text[e])) {
    e++;
  }
  return (s, e);
}

/// أي مقطع مقتبس يحيط بالحرف [offset]: حديث بين «» أو آية بين ﴿﴾،
/// بقوسيه. الأقرب (الأقصر) إن تداخلا، وnull إن لم يكن الحرف داخل أحدهما.
({int start, int end, RunKind kind})? enclosingQuote(String text, int offset) {
  ({int start, int end, RunKind kind})? best;
  for (final (open, close, kind) in const [
    ('«', '»', RunKind.hadith),
    ('﴿', '﴾', RunKind.quran),
  ]) {
    final a = text.lastIndexOf(open, offset.clamp(0, text.length - 1));
    if (a < 0) continue;
    final closedBefore = text.indexOf(close, a + 1);
    if (closedBefore < 0) continue;
    // القوس المفتوح أُغلق قبل الحرف: الحرف خارجه
    if (closedBefore < offset) continue;
    final range = (start: a, end: closedBefore + 1, kind: kind);
    if (best == null || range.end - range.start < best.end - best.start) {
      best = range;
    }
  }
  return best;
}

/// نص العلامة للعرض: بلا تشكيل، ومختصر إن طال
String markSnippet(String text, {int max = 60}) {
  // أقواس الحديث والآية على الطرفين تُحذف: العرض يضع النص بين «» أصلاً
  final plain = stripTashkeel(text)
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[\s«﴿]+|[\s»﴾.،]+$'), '');
  if (plain.length <= max) return plain;
  final cut = plain.lastIndexOf(' ', max);
  return '${plain.substring(0, cut > max ~/ 2 ? cut : max)}…';
}
