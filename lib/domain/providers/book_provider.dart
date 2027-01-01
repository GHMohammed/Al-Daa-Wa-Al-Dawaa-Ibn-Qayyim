import 'dart:convert';

import 'package:al_daa_wal_dawaa/core/utils/arabic_text.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const bookAssetPath = 'assets/data/book.json';

/// تحويل مواضع القراءة من نص الطبعة السابقة (الإصدار 1) إلى الحالي
const bookLegacyMapAssetPath = 'assets/data/book_legacy_map.json';

/// إصدار نص الكتاب في assets/data/book.json (textVersion)
const currentBookTextVersion = 2;

const readingPositionKey = 'reading_position';

/// إصدار النص الذي حُفظ عليه موضع القراءة؛ غيابه يعني الإصدار 1
const readingTextVersionKey = 'reading_text_version';

/// يحوّل موضعاً محفوظاً على النص السابق إلى موضعه في النص الحالي
BookPosition migrateLegacyPosition(
  Map<String, dynamic> legacyMap,
  BookPosition old,
) {
  final sections = legacyMap['sections'] as List;
  if (sections.isEmpty) return const BookPosition(0, 0);
  final row = sections[old.section.clamp(0, sections.length - 1)] as List;
  if (row.isEmpty) return const BookPosition(0, 0);
  final pair = row[old.paragraph.clamp(0, row.length - 1)] as List;
  return BookPosition(pair[0] as int, pair[1] as int);
}

BookModel _parse(String raw) =>
    BookModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);

/// الكتاب كاملاً — يُحلَّل في Isolate لأن الملف ~0.7 ميغابايت
final bookProvider = FutureProvider<BookModel>((ref) async {
  final raw = await rootBundle.loadString(bookAssetPath);
  return compute(_parse, raw);
});

// ── عناصر القارئ ─────────────────────────────────────────────────────

enum ReaderItemKind { heading, fasl, paragraph, lesson }

/// عنصر واحد في قائمة القارئ المسطّحة
class ReaderItem {
  const ReaderItem.heading(this.section, this.text)
      : kind = ReaderItemKind.heading,
        paragraph = -1,
        lesson = null;
  const ReaderItem.fasl(this.section, this.paragraph)
      : kind = ReaderItemKind.fasl,
        text = 'فصل',
        lesson = null;
  const ReaderItem.paragraph(this.section, this.paragraph, this.text)
      : kind = ReaderItemKind.paragraph,
        lesson = null;
  const ReaderItem.lesson(this.section, this.paragraph, int this.lesson)
      : kind = ReaderItemKind.lesson,
        text = '';

  final ReaderItemKind kind;
  final int section;
  final int paragraph;
  final String text;
  final int? lesson;
}

class ReaderIndex {
  ReaderIndex(this.book) {
    final faslPattern = RegExp(r'^فصل\s*[:.]?$');
    final anchorsAt = <BookPosition, List<int>>{};
    for (final a in book.anchors) {
      anchorsAt
          .putIfAbsent(BookPosition(a.section, a.paragraph), () => [])
          .add(a.lesson);
    }
    var chars = 0;
    for (var s = 0; s < book.sections.length; s++) {
      final section = book.sections[s];
      sectionStart.add(items.length);
      items.add(ReaderItem.heading(s, section.title));
      for (var p = 0; p < section.paragraphs.length; p++) {
        final text = section.paragraphs[p];
        for (final lesson in anchorsAt[BookPosition(s, p)] ?? const <int>[]) {
          items.add(ReaderItem.lesson(s, p, lesson));
        }
        _positionIndex[BookPosition(s, p)] = items.length;
        items.add(
          // «فصل» وحده في سطر — مشكولاً («فَصْلٌ») أو بلا تشكيل
          faslPattern.hasMatch(normalizeArabic(text).trim())
              ? ReaderItem.fasl(s, p)
              : ReaderItem.paragraph(s, p, text),
        );
        chars += text.length;
      }
      charsBefore.add(chars);
    }
    totalChars = chars;
  }

  final BookModel book;
  final items = <ReaderItem>[];

  /// فهرس أول عنصر (العنوان) لكل قسم
  final sectionStart = <int>[];

  /// عدد الأحرف حتى نهاية كل قسم — لحساب نسبة التقدم
  final charsBefore = <int>[];
  late final int totalChars;
  final _positionIndex = <BookPosition, int>{};

  int indexOf(BookPosition pos) =>
      _positionIndex[pos.atParagraph] ??
      (pos.section < sectionStart.length ? sectionStart[pos.section] : 0);

  BookPosition positionAt(int index) {
    final item = items[index.clamp(0, items.length - 1)];
    return BookPosition(item.section, item.paragraph < 0 ? 0 : item.paragraph);
  }

  /// نسبة التقدم التقريبية في الكتاب (بالأحرف)
  double progressOf(BookPosition pos) {
    if (totalChars == 0) return 0;
    final before = pos.section == 0 ? 0 : charsBefore[pos.section - 1];
    final paras = book.sections[pos.section].paragraphs;
    var inSection = 0;
    for (var p = 0; p < pos.paragraph && p < paras.length; p++) {
      inSection += paras[p].length;
    }
    if (pos.paragraph < paras.length) {
      inSection += pos.offset.clamp(0, paras[pos.paragraph].length);
    }
    return ((before + inSection) / totalChars).clamp(0.0, 1.0);
  }

  /// بحث في النص بعد توحيد الهمزات والتشكيل
  List<BookSearchHit> search(String query, {int limit = 100}) {
    final q = normalizeArabic(query.trim());
    if (q.length < 2) return const [];
    final hits = <BookSearchHit>[];
    for (var s = 0; s < book.sections.length; s++) {
      final paras = book.sections[s].paragraphs;
      for (var p = 0; p < paras.length; p++) {
        final at = normalizeArabic(paras[p]).indexOf(q);
        if (at < 0) continue;
        hits.add(
          BookSearchHit(
            BookPosition(s, p),
            _snippet(plainArabic(paras[p]), at, q.length),
          ),
        );
        if (hits.length >= limit) return hits;
      }
    }
    return hits;
  }

  /// ما حول الموضع، بكلمات كاملة
  static String _snippet(String text, int at, int len) {
    final from = at - 40;
    final to = at + len + 60;
    final start = from <= 0 ? 0 : text.indexOf(' ', from - 1) + 1;
    final end = to >= text.length ? text.length : text.lastIndexOf(' ', to);
    return '${start > 0 ? '… ' : ''}${text.substring(start, end)}${end < text.length ? ' …' : ''}';
  }
}

class BookSearchHit {
  const BookSearchHit(this.position, this.snippet);

  final BookPosition position;
  final String snippet;
}

final readerIndexProvider = FutureProvider<ReaderIndex>((ref) async {
  final book = await ref.watch(bookProvider.future);
  return ReaderIndex(book);
});

/// يعيد فتح الكتاب بعد خطأ
void reopenBook(WidgetRef ref) => ref
  ..invalidate(bookProvider)
  ..invalidate(readerIndexProvider);

// ── موضع القراءة ────────────────────────────────────────────────────

final readingPositionProvider =
    StateNotifierProvider<ReadingPositionNotifier, BookPosition?>(
  (ref) => ReadingPositionNotifier(),
);

class ReadingPositionNotifier extends StateNotifier<BookPosition?> {
  ReadingPositionNotifier() : super(null) {
    _load();
  }

  static const _key = readingPositionKey;

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_key);
    // [قسم، فقرة] قديماً، و[قسم، فقرة، حرف] منذ حفظ الموضع بالكلمة
    if (saved == null || saved.length < 2 || !mounted) return;
    var pos = BookPosition(
      int.parse(saved[0]),
      int.parse(saved[1]),
      saved.length > 2 ? int.tryParse(saved[2]) ?? 0 : 0,
    );
    final version = prefs.getInt(readingTextVersionKey) ?? 1;
    if (version < currentBookTextVersion) {
      // موضع من نص الطبعة السابقة: نحوّله إلى ما يقابله في النص الحالي
      try {
        final raw = await rootBundle.loadString(bookLegacyMapAssetPath);
        pos = migrateLegacyPosition(
          jsonDecode(raw) as Map<String, dynamic>,
          pos,
        );
      } catch (_) {
        pos = const BookPosition(0, 0);
      }
      await _persist(prefs, pos);
    }
    if (!mounted) return;
    state ??= pos;
  }

  Future<void> save(BookPosition pos) async {
    // القارئ يحفظ بعد إغلاقه بإطار؛ قد يكون المزوّد قد أُغلق قبله
    if (!mounted || pos == state) return;
    state = pos;
    await _persist(await SharedPreferences.getInstance(), pos);
  }

  static Future<void> _persist(
      SharedPreferences prefs, BookPosition pos) async {
    await prefs.setStringList(
      _key,
      ['${pos.section}', '${pos.paragraph}', '${pos.offset}'],
    );
    await prefs.setInt(readingTextVersionKey, currentBookTextVersion);
  }
}

// ── إعدادات القراءة ─────────────────────────────────────────────────

enum ReaderTheme {
  light('فاتح'),
  sepia('ورقي'),
  dark('داكن');

  const ReaderTheme(this.label);
  final String label;
}

enum ReaderSpacing {
  compact('ضيّق', 1.7),
  normal('متوسط', 2.0),
  wide('واسع', 2.35);

  const ReaderSpacing(this.label, this.height);
  final String label;
  final double height;
}

/// خط نص الكتاب. [scale] يقارب الأحجام الظاهرة بين الخطوط عند الحجم نفسه.
/// لإضافة خط: سجّله في pubspec.yaml ثم أضف قيمة هنا
enum ReaderFont {
  thmanyah('ثمانية', 'Thmanyah Sans', 1.0),
  amiri('Amiri', 'Amiri', 1.08),
  notoNaskh('Noto Naskh', 'Noto Naskh Arabic', 1.0),
  scheherazade('Scheherazade', 'Scheherazade New', 1.2);

  const ReaderFont(this.label, this.family, this.scale);
  final String label;
  final String family;
  final double scale;
}

/// نمط تلوين النص: الآيات والأحاديث وعبارات القول والإحالات.
/// الألوان نفسها في القارئ (_ReaderPalette)، مضبوطة لكل لون صفحة
enum ReaderColors {
  original('الأصلي'),
  classic('كلاسيكي'),
  quranHadith('الآيات والأحاديث'),
  none('بلا تلوين');

  const ReaderColors(this.label);
  final String label;
}

@immutable
class ReaderSettings {
  const ReaderSettings({
    this.fontSize = 19,
    this.spacing = ReaderSpacing.normal,
    this.theme = ReaderTheme.dark,
    this.tashkeel = true,
    this.font = ReaderFont.scheherazade,
    this.colors = ReaderColors.classic,
  });

  static const double minFont = 15;
  static const double maxFont = 30;

  /// حجم الخط بعد التكبير بإصبعين: [start] حجمه عند بدء القرص، و[scale]
  /// نسبة المسافة بين الإصبعين الآن إلى أولها. بخطوات نصف نقطة، ضمن الحدّين
  static double pinched(double start, double scale) =>
      ((start * scale * 2).round() / 2).clamp(minFont, maxFont);

  final double fontSize;
  final ReaderSpacing spacing;

  /// لون الصفحة — الداكن افتراضياً
  final ReaderTheme theme;

  /// إظهار التشكيل (الحركات) — الآيات تبقى مشكولة دائماً
  final bool tashkeel;

  final ReaderFont font;

  final ReaderColors colors;

  /// حجم نص الكتاب الفعلي بعد معامل الخط
  double get textSize => fontSize * font.scale;

  ReaderSettings copyWith({
    double? fontSize,
    ReaderSpacing? spacing,
    ReaderTheme? theme,
    bool? tashkeel,
    ReaderFont? font,
    ReaderColors? colors,
  }) =>
      ReaderSettings(
        fontSize: fontSize ?? this.fontSize,
        spacing: spacing ?? this.spacing,
        theme: theme ?? this.theme,
        tashkeel: tashkeel ?? this.tashkeel,
        font: font ?? this.font,
        colors: colors ?? this.colors,
      );
}

final readerSettingsProvider =
    StateNotifierProvider<ReaderSettingsNotifier, ReaderSettings>(
  (ref) => ReaderSettingsNotifier(),
);

class ReaderSettingsNotifier extends StateNotifier<ReaderSettings> {
  ReaderSettingsNotifier() : super(const ReaderSettings()) {
    _load();
  }

  static const _font = 'reader_font_size';
  static const _spacing = 'reader_spacing';
  static const _theme = 'reader_theme';
  static const _tashkeel = 'reader_tashkeel';
  static const _fontKey = 'reader_font';
  static const _colors = 'reader_colors';

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final theme = prefs.getString(_theme);
    final spacing = prefs.getString(_spacing);
    state = ReaderSettings(
      fontSize: prefs.getDouble(_font) ?? state.fontSize,
      spacing:
          ReaderSpacing.values.where((s) => s.name == spacing).firstOrNull ??
              state.spacing,
      theme: ReaderTheme.values.where((t) => t.name == theme).firstOrNull ??
          state.theme,
      tashkeel: prefs.getBool(_tashkeel) ?? state.tashkeel,
      font: ReaderFont.values
              .where((f) => f.name == prefs.getString(_fontKey))
              .firstOrNull ??
          state.font,
      colors: ReaderColors.values
              .where((c) => c.name == prefs.getString(_colors))
              .firstOrNull ??
          state.colors,
    );
  }

  Future<void> setColors(ReaderColors colors) async {
    state = state.copyWith(colors: colors);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_colors, colors.name);
  }

  Future<void> setFont(ReaderFont font) async {
    state = state.copyWith(font: font);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_fontKey, font.name);
  }

  Future<void> setTashkeel(bool show) async {
    state = state.copyWith(tashkeel: show);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_tashkeel, show);
  }

  Future<void> setFontSize(double size) async {
    state = state.copyWith(
      fontSize: size.clamp(ReaderSettings.minFont, ReaderSettings.maxFont),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_font, state.fontSize);
  }

  Future<void> setSpacing(ReaderSpacing spacing) async {
    state = state.copyWith(spacing: spacing);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_spacing, spacing.name);
  }

  Future<void> setTheme(ReaderTheme theme) async {
    state = state.copyWith(theme: theme);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_theme, theme.name);
  }
}
