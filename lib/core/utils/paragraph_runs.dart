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
}

/// مقطع متصل من نوع واحد. [start] موضعه في نص الفقرة الأصلي (بالتشكيل)،
/// ليبقى ثابتاً مهما تغيّر العرض
class TextRun {
  const TextRun(this.kind, this.text, this.start);

  final RunKind kind;
  final String text;
  final int start;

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
List<TextRun> paragraphRuns(
  String text, {
  Iterable<(int, int)> speech = const [],
  bool tashkeel = true,
}) {
  if (text.isEmpty) return const [];
  final kinds = Uint8List(text.length);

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
  var start = 0;
  for (var i = 1; i <= text.length; i++) {
    if (i < text.length && kinds[i] == kinds[start]) continue;
    final kind = RunKind.values[kinds[start]];
    var piece = text.substring(start, i);
    if (!tashkeel && kind != RunKind.quran) piece = stripTashkeel(piece);
    runs.add(TextRun(kind, piece, start));
    start = i;
  }
  return runs;
}
