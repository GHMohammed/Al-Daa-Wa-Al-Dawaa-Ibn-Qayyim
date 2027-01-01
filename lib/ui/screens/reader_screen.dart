import 'dart:async';
import 'dart:math' as math;

import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/core/utils/paragraph_runs.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:al_daa_wal_dawaa/data/models/reading_mark_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/lessons_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reading_marks_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/notebook_page_screen.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/page_message.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/quote_card.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/reading_mark_widgets.dart';
import 'package:flutter/gestures.dart' show kLongPressTimeout, kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// ألوان صفحة القراءة — مستقلة عن ثيم التطبيق (فاتح/ورقي/داكن)
class _ReaderPalette {
  const _ReaderPalette({
    required this.bg,
    required this.ink,
    required this.muted,
    required this.quran,
    required this.hadith,
    required this.speech,
    required this.reference,
    required this.accent,
    required this.line,
    required this.chip,
    required this.onChip,
    required this.dark,
  });

  final Color bg;
  final Color ink;
  final Color muted;
  final Color quran;

  /// الأحاديث والآثار بين «»
  final Color hadith;

  /// عبارات القول («قال:»)
  final Color speech;

  /// الإحالات بين [] — أهدأ من النص، بتباين لا يقل عن 4.5:1
  final Color reference;
  final Color accent;

  /// الذهبي للعناوين: [accent] أفتح من أن يُقرأ نصاً على الورق الفاتح
  Color get accentInk => dark ? accent : AppPalette.gold700Ink;
  final Color line;
  final Color chip;
  final Color onChip;
  final bool dark;

  static const light = _ReaderPalette(
    bg: Color(0xFFFBFBF8),
    ink: Color(0xFF1B2A22),
    muted: Color(0xFF5E6D65),
    quran: Color(0xFF17694A),
    hadith: Color(0xFF8A5310),
    speech: Color(0xFF1F5E85),
    reference: Color(0xFF56645C),
    accent: Color(0xFFA8862F),
    line: Color(0xFFE3E7E1),
    chip: Color(0xFFE6F0EA),
    onChip: Color(0xFF145C40),
    dark: false,
  );

  static const sepia = _ReaderPalette(
    bg: Color(0xFFF4ECDD),
    ink: Color(0xFF3B2F1E),
    muted: Color(0xFF74634A),
    quran: Color(0xFF2F6B4C),
    hadith: Color(0xFF7E4A0E),
    speech: Color(0xFF285879),
    reference: Color(0xFF6B5A40),
    accent: Color(0xFFA9822F),
    line: Color(0xFFE2D6BF),
    chip: Color(0xFFE8DCC4),
    onChip: Color(0xFF4A3B22),
    dark: false,
  );

  static const night = _ReaderPalette(
    bg: Color(0xFF0D1310),
    ink: Color(0xFFE3E9E5),
    muted: Color(0xFF8D9D95),
    quran: Color(0xFF7FCBA4),
    hadith: Color(0xFFE6B27A),
    speech: Color(0xFF85BEE3),
    reference: Color(0xFF8D9D95),
    accent: Color(0xFFD5B366),
    line: Color(0xFF1E2925),
    chip: Color(0xFF17302A),
    onChip: Color(0xFF93D1B2),
    dark: true,
  );

  static _ReaderPalette of(
    ReaderTheme? theme,
    Brightness app, [
    ReaderColors colors = ReaderColors.original,
  ]) {
    final t = theme ??
        (app == Brightness.dark ? ReaderTheme.dark : ReaderTheme.light);
    final base = switch (t) {
      ReaderTheme.light => light,
      ReaderTheme.sepia => sepia,
      ReaderTheme.dark => night,
    };
    return base._withColors(colors, t);
  }

  _ReaderPalette _copy({
    required Color quran,
    required Color hadith,
    required Color speech,
    required Color reference,
  }) =>
      _ReaderPalette(
        bg: bg,
        ink: ink,
        muted: muted,
        quran: quran,
        hadith: hadith,
        speech: speech,
        reference: reference,
        accent: accent,
        line: line,
        chip: chip,
        onChip: onChip,
        dark: dark,
      );

  /// ألوان نمط التلوين على هذه الصفحة. كل لون هنا بتباين لا يقل عن 4.5:1
  /// على خلفية صفحته (فاتح، ورقي، داكن بالترتيب)
  _ReaderPalette _withColors(ReaderColors colors, ReaderTheme theme) {
    Color pick(int light, int sepia, int night) => Color(switch (theme) {
          ReaderTheme.light => light,
          ReaderTheme.sepia => sepia,
          ReaderTheme.dark => night,
        });
    return switch (colors) {
      ReaderColors.original => this,
      ReaderColors.classic => _copy(
          quran: pick(0xFF9B1C1C, 0xFF8E1B1B, 0xFFF08A8A),
          hadith: pick(0xFF1E6B3A, 0xFF2F6B4C, 0xFF7FCBA4),
          speech: pick(0xFF8A5310, 0xFF7E4A0E, 0xFFE6B27A),
          reference: reference,
        ),
      ReaderColors.quranHadith =>
        _copy(quran: quran, hadith: hadith, speech: ink, reference: reference),
      ReaderColors.none =>
        _copy(quran: ink, hadith: ink, speech: ink, reference: ink),
    };
  }
}

class ReaderScreen extends ConsumerWidget {
  const ReaderScreen({
    super.key,
    required this.initial,
    this.resume = false,
    this.highlight = 0,
    this.passage = false,
    this.keepPosition = false,
  });

  final BookPosition initial;

  /// فُتح من «فائدة يومية»: تُميَّز الفقرة كلها ثلاث ثوانٍ
  final bool passage;

  /// لا يُحفظ موضع القراءة حتى يلمس القارئ النص أو يتنقل بنفسه
  final bool keepPosition;

  /// عودة إلى حيث توقف القارئ: نُظهر له الكلمة ونخبره
  final bool resume;

  /// طول المقطع المميَّز عند الفتح (علامة على جملة)؛ 0 = الكلمة فقط
  final int highlight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final indexAsync = ref.watch(readerIndexProvider);
    return indexAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        appBar: AppBar(),
        body: Center(
          child: PageMessage(
            'تعذّر فتح الكتاب',
            onRetry: () => reopenBook(ref),
          ),
        ),
      ),
      data: (index) => _Reader(
        index: index,
        initial: initial,
        resume: resume,
        highlight: highlight,
        passage: passage,
        keepPosition: keepPosition,
      ),
    );
  }
}

class _Reader extends ConsumerStatefulWidget {
  const _Reader({
    required this.index,
    required this.initial,
    this.resume = false,
    this.highlight = 0,
    this.passage = false,
    this.keepPosition = false,
  });

  final ReaderIndex index;
  final BookPosition initial;
  final bool resume;
  final int highlight;
  final bool passage;
  final bool keepPosition;

  @override
  ConsumerState<_Reader> createState() => _ReaderState();
}

class _ReaderState extends ConsumerState<_Reader> {
  final _scroll = ItemScrollController();
  final _positions = ItemPositionsListener.create();

  /// أعلى عنصر ظاهر — يحدّث الشريطين دون إعادة بناء النص
  late final ValueNotifier<int> _top;
  Timer? _saveDebounce;

  /// يُؤخذ مرة عند الفتح: ref ممنوع داخل dispose، وفيه نحفظ آخر موضع
  late final ReadingPositionNotifier _position;

  /// مفتاح نص كل فقرة ظاهرة (بفهرس عنصرها) — لمعرفة الكلمة تحت نقطة
  final _paragraphKeys = <int, GlobalKey>{};
  final _listKey = GlobalKey();

  /// الكلمة التي تومض بعد العودة إليها: (عنصر، بداية، نهاية) في النص الأصلي
  final _flash = ValueNotifier<(int, int, int)?>(null);
  Timer? _flashTimer;

  /// آخر لمسة على فقرة — الضغط المطوّل يحدد الكلمة التي تحتها
  (int, Offset)? _lastPress;

  /// ما يحدده القارئ في كل فقرة ظاهرة (بفهرس عنصرها)
  final _selections = <int, SelectionListenerNotifier>{};

  /// الموضع عند الإغلاق؛ يُحسب في deactivate والنص ما زال معروضاً
  BookPosition? _closing;

  /// تصفّح القارئ بنفسه (لمس النص أو الفهرس). مع keepPosition لا يُحفظ
  /// الموضع قبله، فالفتح للاطلاع لا يغيّر «أكمل القراءة»
  bool _touched = false;

  bool get _mayKeep => !widget.keepPosition || _touched;

  /// الأصابع على النص الآن — بإصبعين يتغيّر حجم الخط
  final _pointers = <int, Offset>{};

  /// عند بدء القرص: المسافة بين الإصبعين وحجم الخط. null حين لا قرص
  (double spread, double font)? _pinch;

  double get _spread {
    final p = _pointers.values.take(2).toList();
    return (p[0] - p[1]).distance;
  }

  void _pointerDown(PointerDownEvent e) {
    _touched = true;
    _pointers[e.pointer] = e.position;
    if (_pointers.length == 2) {
      // التمرير يتوقف أثناء القرص حتى لا تتحرك الصفحة مع الأصابع
      setState(
        () => _pinch = (_spread, ref.read(readerSettingsProvider).fontSize),
      );
    }
  }

  void _pointerMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    final pinch = _pinch;
    if (pinch == null || pinch.$1 < 1 || _pointers.length != 2) return;
    final size = ReaderSettings.pinched(pinch.$2, _spread / pinch.$1);
    if (size != ref.read(readerSettingsProvider).fontSize) {
      unawaited(ref.read(readerSettingsProvider.notifier).setFontSize(size));
    }
  }

  void _pointerUp(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (_pinch != null && _pointers.length < 2) setState(() => _pinch = null);
  }

  /// الشاشة تبقى مضاءة ما دام الكتاب ظاهراً، ثم تعود لمهلة الهاتف
  static void _keepScreenOn(bool on) => unawaited(
        WakelockPlus.toggle(enable: on).catchError((Object _) {}),
      );

  @override
  void initState() {
    super.initState();
    _keepScreenOn(true);
    _top = ValueNotifier(widget.index.indexOf(widget.initial));
    _position = ref.read(readingPositionProvider.notifier);
    _positions.itemPositions.addListener(_onScroll);
    // العودة إلى موضع القراءة تُظهر الكلمة حتى لو كانت أول الفقرة
    if (widget.passage) {
      // الفقرة كلها، فيعرف القارئ مكان الفائدة
      final item = widget.index.items[widget.index.indexOf(widget.initial)];
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _revealWord(
          widget.initial,
          length: item.text.length,
          flashFor: const Duration(seconds: 3),
        ),
      );
    } else if (widget.resume ||
        widget.initial.offset > 0 ||
        widget.highlight > 0) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _revealWord(
          widget.initial,
          length: widget.highlight,
          announce: widget.resume,
        ),
      );
    }
  }

  void _onScroll() {
    final visible =
        _positions.itemPositions.value.where((p) => p.itemTrailingEdge > 0.05);
    if (visible.isEmpty) return;
    final first = visible.reduce((a, b) => a.index < b.index ? a : b).index;
    if (first != _top.value) _top.value = first;
    // التمرير داخل فقرة طويلة يغيّر الكلمة دون تغيير العنصر
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 600), _save);
  }

  void _save() {
    if (_mayKeep) _position.save(_currentPosition());
  }

  void _jumpTo(int itemIndex) {
    _touched = true;
    _scroll.jumpTo(index: itemIndex);
    _top.value = itemIndex;
    _position.save(widget.index.positionAt(itemIndex));
  }

  RenderParagraph? _paragraphAt(int item) {
    // داخل SelectionArea يلفّ Text فقرته بـ MouseRegion، فنبحث تحته
    RenderParagraph? find(RenderObject? o) {
      if (o == null || o is RenderParagraph) return o as RenderParagraph?;
      RenderParagraph? found;
      o.visitChildren((c) => found ??= find(c));
      return found;
    }

    final box = find(_paragraphKeys[item]?.currentContext?.findRenderObject());
    return box != null && box.attached && box.hasSize ? box : null;
  }

  /// المقاطع كما تُعرض (دون التمييز، فهو لا يغيّر النص) — لتحويل المواضع
  List<TextRun> _runsOf(int item) {
    final it = widget.index.items[item];
    final section = widget.index.book.sections[it.section];
    final settings = ref.read(readerSettingsProvider);
    return paragraphRuns(
      it.text,
      speech: [for (final m in section.marksIn(it.paragraph)) (m.start, m.end)],
      tashkeel: settings.tashkeel,
      pageBreaks: section.pageBreaksIn(it.paragraph),
    );
  }

  /// موضع الكلمة الأولى في أول سطر ظاهر كاملاً أعلى الشاشة
  BookPosition _currentPosition() {
    final i = _top.value;
    final base = widget.index.positionAt(i);
    final item = widget.index.items[i];
    if (item.kind != ReaderItemKind.paragraph) return base;
    final para = _paragraphAt(i);
    final list = _listKey.currentContext?.findRenderObject();
    if (para == null || list is! RenderBox || !list.attached) return base;

    // كم اختفى من أعلى الفقرة فوق حافة القائمة
    final hidden =
        list.localToGlobal(Offset.zero).dy - para.localToGlobal(Offset.zero).dy;
    if (hidden <= 0) return base;
    // بداية السطر في العربية عند الحافة اليمنى
    final x = para.size.width - 1;
    var pos = para.getPositionForOffset(Offset(x, hidden + 1));
    final lineTop = para.getOffsetForCaret(pos, Rect.zero).dy;
    final lineHeight = para.getFullHeightForCaret(pos);
    // سطر ظهر أقل من نصفه: نأخذ الذي بعده
    if (lineTop < hidden - lineHeight * 0.4) {
      pos = para.getPositionForOffset(Offset(x, lineTop + lineHeight + 1));
    }
    final original = displayToOriginal(item.text, _runsOf(i), pos.offset);
    final (start, _) = wordAt(item.text, original);
    return BookPosition(base.section, base.paragraph, start);
  }

  /// يضع سطر الكلمة أعلى الشاشة ويومضها قليلاً
  void _revealWord(
    BookPosition pos, {
    int length = 0,
    bool announce = false,
    Duration flashFor = const Duration(seconds: 4),
    int attempt = 0,
  }) {
    if (!mounted) return;
    final items = widget.index.items;
    var i = widget.index.indexOf(pos);
    // موضع عند عنوان أو «فصل» أو زر درس: الكلمة هي أول الفقرة التي بعده
    final atParagraph = items[i].kind == ReaderItemKind.paragraph;
    if (!atParagraph) {
      final next = i +
          1 +
          items
              .skip(i + 1)
              .take(4)
              .toList()
              .indexWhere((it) => it.kind == ReaderItemKind.paragraph);
      if (next <= i) return;
      i = next;
      pos = BookPosition(items[i].section, items[i].paragraph);
      length = 0;
    }
    final item = items[i];
    final para = _paragraphAt(i);
    final list = _listKey.currentContext?.findRenderObject();
    if (para == null || list is! RenderBox) {
      // الفقرة لم تُرسم بعد: نحاول في الإطار التالي
      if (attempt < 3) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _revealWord(
            pos,
            length: length,
            announce: announce,
            flashFor: flashFor,
            attempt: attempt + 1,
          ),
        );
      }
      return;
    }
    final runs = _runsOf(i);
    final display = originalToDisplay(item.text, runs, pos.offset);
    final lineTop =
        para.getOffsetForCaret(TextPosition(offset: display), Rect.zero).dy;
    if (lineTop > 0) {
      // فراغ صغير فوق السطر حتى لا يلتصق بالحافة
      final target = lineTop - 8;
      _scroll.jumpTo(index: i, alignment: -target / list.size.height);
    }
    final (start, end) = length > 0
        ? (pos.offset, pos.offset + length)
        : wordAt(item.text, pos.offset);
    _flash.value = (i, start, end);
    _flashTimer?.cancel();
    _flashTimer = Timer(flashFor, () {
      if (mounted) _flash.value = null;
    });
    if (announce) {
      final word = stripTashkeel(item.text.substring(start, end));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('هنا توقفت: «$word»'),
            duration: const Duration(seconds: 3),
            persist: false,
          ),
        );
    }
  }

  /// الحرف (في النص الأصلي) تحت نقطة من الشاشة داخل فقرة
  int? _offsetAt(int item, Offset global) {
    final para = _paragraphAt(item);
    if (para == null) return null;
    final display = para.getPositionForOffset(para.globalToLocal(global));
    return displayToOriginal(
      widget.index.items[item].text,
      _runsOf(item),
      display.offset,
    );
  }

  /// المحدد الآن في كل فقرة يمتد عليها، بالترتيب. العناوين وعلامات
  /// «فصل» لا تدخل فيه
  List<(int, int, int)> _selectedRanges() {
    final ranges = <(int, int, int)>[];
    for (final i in _selections.keys.toList()..sort()) {
      if (widget.index.items[i].kind != ReaderItemKind.paragraph) continue;
      final notifier = _selections[i]!;
      if (!notifier.registered) continue;
      final range = notifier.selection.range;
      if (range == null || range.startOffset == range.endOffset) continue;
      final text = widget.index.items[i].text;
      final runs = _runsOf(i);
      final a = math.min(range.startOffset, range.endOffset);
      final b = math.max(range.startOffset, range.endOffset);
      final (start, end) = expandToWords(
        text,
        displayToOriginal(text, runs, a),
        displayToOriginal(text, runs, b - 1) + 1,
      );
      if (end > start) ranges.add((i, start, end));
    }
    return ranges;
  }

  /// الحديث أو الآية حول آخر ضغطة، إن كانت داخل أحدهما
  (int, ({int start, int end, RunKind kind}))? _quoteAtPress() {
    final press = _lastPress;
    if (press == null) return null;
    final offset = _offsetAt(press.$1, press.$2);
    if (offset == null) return null;
    final quote = enclosingQuote(widget.index.items[press.$1].text, offset);
    return quote == null ? null : (press.$1, quote);
  }

  List<ContextMenuButtonItem> _markButtons(SelectableRegionState region) {
    final ranges = _selectedRanges();
    final selected = ranges.isEmpty ? null : ranges.first;
    final quote = _quoteAtPress();
    void run(void Function() action) {
      region.hideToolbar();
      region.clearSelection();
      action();
    }

    final quoteDiffers = quote != null &&
        (selected == null ||
            selected.$1 != quote.$1 ||
            selected.$2 != quote.$2.start ||
            selected.$3 != quote.$2.end);
    final what = quote?.$2.kind == RunKind.quran ? 'الآية' : 'الحديث';
    // كلمة واحدة (ضغطة مطوّلة) لا تُشارك صورةً: يبقى «مشاركة الحديث»
    // ظاهراً في الشريط بدل أن ينزل إلى القائمة الإضافية
    final severalWords = ranges.length > 1 ||
        selected != null &&
            widget.index.items[selected.$1].text
                .substring(selected.$2, selected.$3)
                .contains(RegExp(r'\s'));
    return [
      if (selected != null)
        ContextMenuButtonItem(
          label: 'ضع علامة',
          onPressed: () =>
              run(() => _addMark(selected.$1, selected.$2, selected.$3)),
        ),
      if (severalWords)
        ContextMenuButtonItem(
          label: 'مشاركة كصورة',
          onPressed: () => run(() => _shareQuote(ranges)),
        ),
      if (quoteDiffers) ...[
        ContextMenuButtonItem(
          label: 'علامة على $what',
          onPressed: () =>
              run(() => _addMark(quote.$1, quote.$2.start, quote.$2.end)),
        ),
        ContextMenuButtonItem(
          label: 'مشاركة $what',
          onPressed: () => run(
            () => _shareQuote([(quote.$1, quote.$2.start, quote.$2.end)]),
          ),
        ),
      ],
    ];
  }

  /// يفتح معاينة صورة الاقتباس ثم يشاركها. [ranges]: (عنصر، بداية، نهاية)
  /// لكل فقرة بالترتيب. الطويل يُقصَّر عند نحو 900 حرف في المجموع
  void _shareQuote(List<(int, int, int)> ranges) {
    if (ranges.isEmpty) return;
    final book = widget.index.book;
    final settings = ref.read(readerSettingsProvider);
    const budget = 900;
    var used = 0;
    final paragraphs = <List<TextRun>>[];
    for (final (item, start, end) in ranges) {
      final left = budget - used;
      if (left < 40) {
        // لم يبق متسع لفقرة أخرى: علامة الحذف في آخر ما ظهر
        paragraphs.last.add(TextRun(RunKind.plain, ' …', end, end));
        break;
      }
      final it = widget.index.items[item];
      final section = book.sections[it.section];
      final quote = quoteRuns(
        it.text,
        start,
        end,
        speech: [
          for (final m in section.marksIn(it.paragraph)) (m.start, m.end),
        ],
        tashkeel: settings.tashkeel,
        max: left,
      );
      paragraphs.add(quote.runs);
      used += quote.runs.fold<int>(0, (n, r) => n + r.text.length);
      if (quote.truncated) break;
    }
    final (firstItem, firstStart, _) = ranges.first;
    final first = widget.index.items[firstItem];
    // بلا سنتي الميلاد والوفاة
    final author = book.author.replaceAll(RegExp(r'\s*\(.*?\)'), '').trim();
    final page =
        book.sections[first.section].pageAt(first.paragraph, firstStart);
    showQuoteShareSheet(
      context,
      paragraphs: paragraphs,
      title: book.title,
      author: author,
      place: 'ص $page',
      caption: quoteCaption(
        paragraphs,
        source: '${book.title} لـ$author، '
            '${book.sections[first.section].title}، ص $page',
      ),
      fileTag: '$page',
      font: settings.font,
    );
  }

  Future<void> _addMark(int item, int start, int end) async {
    final it = widget.index.items[item];
    if (end <= start) return;
    final existing = _markAt(it.section, it.paragraph, start);
    if (existing != null && existing.offset + existing.length >= end) {
      unawaited(_showMark(existing));
      return;
    }
    final mark = await ref.read(readingMarksProvider.notifier).add(
          section: it.section,
          paragraph: it.paragraph,
          offset: start,
          length: end - start,
          word: markSnippet(it.text.substring(start, end)),
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('وُضعت علامة على «${mark.word}»'),
          persist: false,
          action: SnackBarAction(
            label: 'تسمية',
            onPressed: () => _renameMark(mark),
          ),
        ),
      );
  }

  ReadingMark? _markAt(int section, int paragraph, int offset) {
    for (final m in ref.read(readingMarksProvider)) {
      if (m.section == section &&
          m.paragraph == paragraph &&
          offset >= m.offset &&
          offset < m.offset + m.length) {
        return m;
      }
    }
    return null;
  }

  /// لمسة قصيرة على كلمة معلَّمة تفتح علامتها
  void _onParagraphTap(int item, Offset global) {
    final offset = _offsetAt(item, global);
    if (offset == null) return;
    final it = widget.index.items[item];
    final mark = _markAt(it.section, it.paragraph, offset);
    if (mark != null) _showMark(mark);
  }

  Future<void> _showMark(ReadingMark mark) async {
    final action = await showModalBottomSheet<ReadingMarkAction>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final text = Theme.of(ctx).textTheme;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.sm,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(mark.label ?? 'علامة', style: text.titleMedium),
                        Text(
                          '«${mark.word}» — ${readingMarkPlace(widget.index, mark)}',
                          style: text.bodyMedium
                              ?.copyWith(color: ctx.colors.textMuted),
                        ),
                        if (mark.hasNote) ...[
                          const SizedBox(height: AppSpacing.xs),
                          ReadingMarkNote(mark: mark),
                        ],
                      ],
                    ),
                  ),
                  for (final a in ReadingMarkAction.of(mark))
                    ListTile(
                      leading: Icon(a.icon),
                      title: Text(a.label(mark)),
                      onTap: () => Navigator.pop(ctx, a),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (!mounted || action == null) return;
    await action.run(context, ref, mark);
  }

  Future<void> _renameMark(ReadingMark mark) async {
    // الاسم الحالي، فقد تتغير العلامة بعد إنشاء رسالة «تسمية»
    final current = ref
        .read(readingMarksProvider)
        .where((m) => m.id == mark.id)
        .firstOrNull;
    if (current == null || !mounted) return;
    await showReadingMarkNameDialog(context, ref, current);
  }

  @override
  void deactivate() {
    // آخر فرصة والنص ما زال مرسوماً لمعرفة الكلمة
    _closing = _currentPosition();
    super.deactivate();
  }

  @override
  void dispose() {
    _keepScreenOn(false);
    _saveDebounce?.cancel();
    _flashTimer?.cancel();
    // تعديل حالة مزوّد أثناء إغلاق الشجرة ممنوع، فنحفظ بعد انتهاء الإطار؛
    // الموضع نفسه يُحسب الآن قبل التخلص من _top
    final last = _closing ?? widget.index.positionAt(_top.value);
    if (_mayKeep) Future.microtask(() => _position.save(last));
    _positions.itemPositions.removeListener(_onScroll);
    _top.dispose();
    _flash.dispose();
    super.dispose();
  }

  Future<void> _openLesson(int lessonId) async {
    final lessons = ref.read(lessonsProvider).valueOrNull;
    final item = lessons?.where((l) => l.lesson.id == lessonId).firstOrNull;
    if (item == null) return;
    if (ref.read(playerProvider).currentLesson?.id != lessonId) {
      unawaited(ref.read(playerProvider.notifier).play(item.lesson));
    }
    if (!mounted) return;
    // المشغّل فوق القارئ: لا داعي لإبقاء الشاشة مضاءة حتى العودة
    _keepScreenOn(false);
    await context.push('/player/$lessonId');
    if (mounted) _keepScreenOn(true);
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(readerSettingsProvider);
    final pal = _ReaderPalette.of(
      settings.theme,
      Theme.of(context).brightness,
      settings.colors,
    );
    final index = widget.index;
    final marks = <(int, int), List<ReadingMark>>{};
    for (final m in ref.watch(readingMarksProvider)) {
      marks.putIfAbsent((m.section, m.paragraph), () => []).add(m);
    }

    final theme = Theme.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: pal.dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      // رسائل القارئ («هنا توقفت»، العلامات…) بلون صفحة القراءة لا ثيم التطبيق
      child: Theme(
        data: theme.copyWith(
          snackBarTheme: theme.snackBarTheme.copyWith(
            backgroundColor: pal.chip,
            contentTextStyle: theme.textTheme.bodyMedium?.copyWith(
              color: pal.ink,
            ),
            actionTextColor: pal.onChip,
            closeIconColor: pal.muted,
          ),
        ),
        child: Scaffold(
          backgroundColor: pal.bg,
          body: SafeArea(
            child: Column(
              children: [
                _TopBar(
                  pal: pal,
                  index: index,
                  top: _top,
                  onContents: () => _showContents(context, pal),
                  onSettings: () => _showSettings(context),
                  // صفحة مربوطة بالموضع الظاهر الآن
                  onWrite: () =>
                      openNotebookPage(context, book: _currentPosition()),
                ),
                Expanded(
                  child: Listener(
                    onPointerDown: _pointerDown,
                    onPointerMove: _pointerMove,
                    onPointerUp: _pointerUp,
                    onPointerCancel: _pointerUp,
                    child: SelectionArea(
                      key: _listKey,
                      contextMenuBuilder: (ctx, region) =>
                          AdaptiveTextSelectionToolbar.buttonItems(
                        anchors: region.contextMenuAnchors,
                        buttonItems: [
                          ..._markButtons(region),
                          ...region.contextMenuButtonItems,
                        ],
                      ),
                      child: ScrollablePositionedList.builder(
                        itemScrollController: _scroll,
                        itemPositionsListener: _positions,
                        initialScrollIndex: _top.value,
                        physics: _pinch != null
                            ? const NeverScrollableScrollPhysics()
                            : null,
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.lg + 2,
                          AppSpacing.sm,
                          AppSpacing.lg + 2,
                          AppSpacing.xxxl,
                        ),
                        itemCount: index.items.length,
                        itemBuilder: (_, i) {
                          final item = index.items[i];
                          if (item.kind != ReaderItemKind.paragraph) {
                            return _ItemView(
                              item: item,
                              section: index.book.sections[item.section],
                              pal: pal,
                              settings: settings,
                              onLesson: _openLesson,
                            );
                          }
                          return ValueListenableBuilder<(int, int, int)?>(
                            valueListenable: _flash,
                            builder: (_, flash, __) => _ItemView(
                              item: item,
                              section: index.book.sections[item.section],
                              pal: pal,
                              settings: settings,
                              onLesson: _openLesson,
                              textKey:
                                  _paragraphKeys.putIfAbsent(i, GlobalKey.new),
                              marks: marks[(item.section, item.paragraph)] ??
                                  const [],
                              flash: flash != null && flash.$1 == i
                                  ? (flash.$2, flash.$3)
                                  : null,
                              onPress: (global) => _lastPress = (i, global),
                              onTap: (global) => _onParagraphTap(i, global),
                              onSelection: (notifier) {
                                if (notifier == null) {
                                  _selections.remove(i);
                                } else {
                                  _selections[i] = notifier;
                                }
                              },
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),
                _BottomBar(pal: pal, index: index, top: _top),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showContents(BuildContext context, _ReaderPalette pal) {
    final book = widget.index.book;
    final current = widget.index.items[_top.value].section;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.92,
        builder: (ctx, scroll) => ListView.builder(
          controller: scroll,
          itemCount: book.sections.length,
          itemBuilder: (_, i) {
            final s = book.sections[i];
            final selected = i == current;
            return ListTile(
              selected: selected,
              selectedTileColor: ctx.colors.accentContainer,
              selectedColor: ctx.colors.onAccentContainer,
              title: Text(s.title, style: const TextStyle(fontSize: 14)),
              trailing: Text(
                '${s.page}',
                style: TextStyle(color: ctx.colors.textMuted, fontSize: 12),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _jumpTo(widget.index.sectionStart[i]);
              },
            );
          },
        ),
      ),
    );
  }

  void _showSettings(BuildContext context) {
    // isScrollControlled: بدونه تُقيَّد اللوحة بـ 9/16 من الشاشة فيُقصّ آخرها؛
    // معه تأخذ ارتفاع محتواها حتى 90% وتتمرّر إن زاد
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      builder: (_) => const _SettingsSheet(),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.pal,
    required this.index,
    required this.top,
    required this.onContents,
    required this.onSettings,
    required this.onWrite,
  });

  final _ReaderPalette pal;
  final ReaderIndex index;
  final ValueNotifier<int> top;
  final VoidCallback onContents;
  final VoidCallback onSettings;
  final VoidCallback onWrite;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: pal.line)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
      child: Row(
        children: [
          BackButton(color: pal.muted, onPressed: () => context.pop()),
          Expanded(
            child: ValueListenableBuilder<int>(
              valueListenable: top,
              builder: (_, i, __) => Text(
                index.book.sections[index.items[i].section].title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(color: pal.muted, fontSize: 12.5),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.edit_note_rounded),
            color: pal.muted,
            tooltip: 'اكتب في دفتري',
            onPressed: onWrite,
          ),
          IconButton(
            icon: const Icon(Icons.format_list_bulleted_rounded),
            color: pal.muted,
            tooltip: 'الفهرس',
            onPressed: onContents,
          ),
          IconButton(
            icon: const Icon(Icons.text_fields_rounded),
            color: pal.muted,
            tooltip: 'إعدادات القراءة',
            onPressed: onSettings,
          ),
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.pal, required this.index, required this.top});

  final _ReaderPalette pal;
  final ReaderIndex index;
  final ValueNotifier<int> top;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: top,
      builder: (_, i, __) {
        final pos = index.positionAt(i);
        final progress = index.progressOf(pos);
        final page = index.book.sections[pos.section].pageAt(pos.paragraph);
        final style = TextStyle(color: pal.muted, fontSize: 11);
        return Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: pal.line)),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              Text('ص $page', style: style),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 3,
                    color: pal.accent,
                    backgroundColor: pal.line,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text('${(progress * 100).round()}%', style: style),
            ],
          ),
        );
      },
    );
  }
}

class _ItemView extends StatelessWidget {
  const _ItemView({
    required this.item,
    required this.section,
    required this.pal,
    required this.settings,
    required this.onLesson,
    this.textKey,
    this.marks = const [],
    this.flash,
    this.onPress,
    this.onTap,
    this.onSelection,
  });

  final ReaderItem item;
  final BookSection section;
  final _ReaderPalette pal;
  final ReaderSettings settings;
  final ValueChanged<int> onLesson;
  final GlobalKey? textKey;

  /// علامات القارئ في هذه الفقرة
  final List<ReadingMark> marks;

  /// الكلمة التي تومض الآن [start, end)
  final (int, int)? flash;

  /// بداية كل لمسة (موضعها على الشاشة) ولمسة قصيرة كاملة
  final ValueChanged<Offset>? onPress;
  final ValueChanged<Offset>? onTap;

  /// مُبلِّغ التحديد داخل الفقرة عند ظهورها، وnull عند اختفائها
  final ValueChanged<SelectionListenerNotifier?>? onSelection;

  @override
  Widget build(BuildContext context) {
    final size = settings.fontSize;
    switch (item.kind) {
      case ReaderItemKind.heading:
        return Padding(
          padding: EdgeInsets.only(
            top: item.section == 0 ? AppSpacing.xs : AppSpacing.xxl,
            bottom: AppSpacing.sm,
          ),
          child: Text(
            item.text,
            style: TextStyle(
              color: pal.accentInk,
              fontSize: size * 0.82,
              fontWeight: AppTypography.medium,
              height: 1.5,
            ),
          ),
        );
      case ReaderItemKind.fasl:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Text(
            '✦  فصل  ✦',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: pal.accentInk,
              fontSize: size * 0.85,
              fontWeight: AppTypography.medium,
            ),
          ),
        );
      case ReaderItemKind.lesson:
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: Material(
            color: pal.chip,
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.md),
              onTap: () => onLesson(item.lesson!),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs + 2,
                ),
                child: Row(
                  children: [
                    Icon(Icons.headphones_rounded, size: 18, color: pal.onChip),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'استمع لشرح هذا الموضع — الدرس ${item.lesson}',
                        style: TextStyle(color: pal.onChip, fontSize: 13),
                      ),
                    ),
                    Icon(Icons.play_arrow_rounded, size: 20, color: pal.onChip),
                  ],
                ),
              ),
            ),
          ),
        );
      case ReaderItemKind.paragraph:
        return Padding(
          padding: EdgeInsets.only(bottom: size * 0.7),
          child: _TapListener(
            onPress: onPress,
            onTap: onTap,
            onSelection: onSelection,
            child: Text.rich(
              TextSpan(children: _spans()),
              key: textKey,
              textAlign: TextAlign.justify,
              style: TextStyle(
                color: pal.ink,
                fontFamily: settings.font.family,
                fontSize: settings.textSize,
                height: settings.spacing.height,
              ),
            ),
          ),
        );
    }
  }

  /// الآيات والأحاديث وعبارات القول والإحالات بألوانها
  List<InlineSpan> _spans() {
    final speech = [
      for (final m in section.marksIn(item.paragraph)) (m.start, m.end),
    ];
    return [
      for (final run in paragraphRuns(
        item.text,
        speech: speech,
        tashkeel: settings.tashkeel,
        marks: [for (final m in marks) (m.offset, m.offset + m.length)],
        flash: flash,
        pageBreaks: section.pageBreaksIn(item.paragraph),
      ))
        if (run.kind == RunKind.pageBreak) ...[
          if (run.text.length > 1) const TextSpan(text: '\n'),
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: _PageDivider(page: run.page!, pal: pal),
          ),
        ] else
          TextSpan(
            text: run.text,
            style: _withTag(_styleOf(run.kind), run.tag),
          ),
    ];
  }

  TextStyle? _withTag(TextStyle? style, RunTag tag) => switch (tag) {
        RunTag.none => style,
        RunTag.mark => (style ?? const TextStyle()).copyWith(
            backgroundColor: pal.accent.withValues(alpha: 0.28),
          ),
        RunTag.flash => (style ?? const TextStyle()).copyWith(
            backgroundColor: pal.accent.withValues(alpha: 0.55),
          ),
      };

  TextStyle? _styleOf(RunKind kind) => switch (kind) {
        RunKind.plain => null,
        RunKind.quran => TextStyle(color: pal.quran),
        RunKind.hadith => TextStyle(color: pal.hadith),
        RunKind.speech => TextStyle(color: pal.speech),
        RunKind.reference =>
          TextStyle(color: pal.reference, fontSize: settings.textSize * 0.8),
        RunKind.pageBreak => null,
      };
}

class _SettingsSheet extends ConsumerWidget {
  const _SettingsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(readerSettingsProvider);
    final notifier = ref.read(readerSettingsProvider.notifier);
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    final current = settings.theme;

    Widget label(String s) => Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
          child: Text(s,
              style: text.labelMedium?.copyWith(color: colors.textMuted)),
        );

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        // فوق شريط التنقل في الهاتف
        AppSpacing.xl + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('إعدادات القراءة', style: text.titleMedium),
          const SizedBox(height: AppSpacing.md),
          label('حجم الخط'),
          Row(
            children: [
              const Text('ا', style: TextStyle(fontSize: 14)),
              Expanded(
                child: Slider(
                  value: settings.fontSize,
                  min: ReaderSettings.minFont,
                  max: ReaderSettings.maxFont,
                  divisions: 15,
                  label: settings.fontSize.round().toString(),
                  onChanged: notifier.setFontSize,
                ),
              ),
              const Text('ا', style: TextStyle(fontSize: 24)),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          label('الخط'),
          _FontPicker(
            selected: settings.font,
            onSelected: notifier.setFont,
          ),
          const SizedBox(height: AppSpacing.md),
          label('تباعد الأسطر'),
          SegmentedButton<ReaderSpacing>(
            segments: [
              for (final s in ReaderSpacing.values)
                ButtonSegment(value: s, label: Text(s.label)),
            ],
            selected: {settings.spacing},
            showSelectedIcon: false,
            onSelectionChanged: (s) => notifier.setSpacing(s.first),
          ),
          const SizedBox(height: AppSpacing.xs),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('إظهار التشكيل'),
            subtitle: Text(
              'الآيات تبقى مشكولة دائماً',
              style: text.labelSmall?.copyWith(color: colors.textMuted),
            ),
            value: settings.tashkeel,
            onChanged: notifier.setTashkeel,
          ),
          const SizedBox(height: AppSpacing.xs),
          label('التلوين'),
          SegmentedButton<ReaderColors>(
            segments: [
              for (final c in ReaderColors.values)
                ButtonSegment(
                  value: c,
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(c.label, maxLines: 1, softWrap: false),
                  ),
                ),
            ],
            selected: {settings.colors},
            showSelectedIcon: false,
            onSelectionChanged: (s) => notifier.setColors(s.first),
          ),
          const SizedBox(height: AppSpacing.xs),
          _ColorsSample(
            pal: _ReaderPalette.of(
              settings.theme,
              Theme.of(context).brightness,
              settings.colors,
            ),
            settings: settings,
          ),
          const SizedBox(height: AppSpacing.md),
          label('لون الصفحة'),
          Row(
            children: [
              for (final t in ReaderTheme.values) ...[
                Expanded(
                  child: _ThemeSwatch(
                    theme: t,
                    selected: t == current,
                    onTap: () => notifier.setTheme(t),
                  ),
                ),
                if (t != ReaderTheme.values.last)
                  const SizedBox(width: AppSpacing.sm),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// اختيار خط القراءة بشكل «تباعد الأسطر»، واسم كل خط مكتوب به
class _FontPicker extends StatelessWidget {
  const _FontPicker({required this.selected, required this.onSelected});

  final ReaderFont selected;
  final ValueChanged<ReaderFont> onSelected;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<ReaderFont>(
      segments: [
        for (final f in ReaderFont.values)
          ButtonSegment(
            value: f,
            label: Semantics(
              label: 'خط ${f.label}',
              excludeSemantics: true,
              // الاسم الطويل (Scheherazade) يصغر ليتسع بدل أن يُقصّ
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  f.label,
                  maxLines: 1,
                  softWrap: false,
                  style:
                      TextStyle(fontFamily: f.family, fontSize: 14 * f.scale),
                ),
              ),
            ),
          ),
      ],
      selected: {selected},
      showSelectedIcon: false,
      onSelectionChanged: (s) => onSelected(s.first),
    );
  }
}

/// فاصل بداية صفحة مطبوعة: شرطات حول رقمها، بعرض النص كله
class _PageDivider extends StatelessWidget {
  const _PageDivider({required this.page, required this.pal});

  final int page;
  final _ReaderPalette pal;

  @override
  Widget build(BuildContext context) {
    Widget dashes() => Expanded(
          child: CustomPaint(
            size: const Size.fromHeight(1),
            painter: _DashPainter(pal.muted.withValues(alpha: 0.6)),
          ),
        );
    // ليس جزءاً من النص: لا يُحدَّد ولا يُنسخ مع الفقرة
    return SelectionContainer.disabled(
      child: Semantics(
        label: 'بداية الصفحة $page',
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: SizedBox(
            width: double.infinity,
            child: Row(
              children: [
                dashes(),
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                  child: Text(
                    '$page',
                    style: TextStyle(
                      color: pal.muted,
                      fontSize: 12,
                      height: 1.2,
                      fontFamily: AppTypography.fontFamily,
                    ),
                  ),
                ),
                dashes(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  const _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2;
    final y = size.height / 2;
    for (var x = 0.0; x < size.width; x += 9) {
      canvas.drawLine(Offset(x, y), Offset(x + 5, y), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

/// عيّنة سطر واحد تُظهر نمط التلوين على لون الصفحة الحالي
class _ColorsSample extends StatelessWidget {
  const _ColorsSample({required this.pal, required this.settings});

  final _ReaderPalette pal;
  final ReaderSettings settings;

  static const _text =
      'قَالَ: ﴿الْحَمْدُ لِلَّهِ﴾ «الدُّعَاءُ دَوَاءٌ» [الفاتحة: ٢]';

  @override
  Widget build(BuildContext context) {
    final size = 15.0 * settings.font.scale;
    Color colorOf(RunKind k) => switch (k) {
          RunKind.plain => pal.ink,
          RunKind.quran => pal.quran,
          RunKind.hadith => pal.hadith,
          RunKind.speech => pal.speech,
          RunKind.reference => pal.reference,
          RunKind.pageBreak => pal.muted,
        };
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: pal.bg,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            for (final run in paragraphRuns(
              _text,
              speech: const [(0, 6)],
              tashkeel: settings.tashkeel,
            ))
              TextSpan(
                text: run.text,
                style: TextStyle(
                  color: colorOf(run.kind),
                  fontSize: run.kind == RunKind.reference ? size * 0.8 : null,
                ),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.fade,
        softWrap: false,
        semanticsLabel: 'عيّنة التلوين',
        style: TextStyle(
          fontFamily: settings.font.family,
          fontSize: size,
          height: 1.7,
        ),
      ),
    );
  }
}

class _ThemeSwatch extends StatelessWidget {
  const _ThemeSwatch({
    required this.theme,
    required this.selected,
    required this.onTap,
  });

  final ReaderTheme theme;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final pal = switch (theme) {
      ReaderTheme.light => _ReaderPalette.light,
      ReaderTheme.sepia => _ReaderPalette.sepia,
      ReaderTheme.dark => _ReaderPalette.night,
    };
    final colors = context.colors;
    return Semantics(
      button: true,
      selected: selected,
      label: 'لون الصفحة ${theme.label}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Column(
          children: [
            Container(
              height: 48,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: pal.bg,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(
                  color:
                      selected ? colors.brand : Theme.of(context).dividerColor,
                  width: selected ? 2 : 1,
                ),
              ),
              child: Text('أ', style: TextStyle(color: pal.ink, fontSize: 18)),
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              theme.label,
              style: TextStyle(
                fontSize: 12,
                color: selected ? colors.brand : colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// يرصد اللمسات دون أن ينافس التحديد على الإيماءة: بداية كل لمسة،
/// واللمسة القصيرة الثابتة (نقرة)
class _TapListener extends StatefulWidget {
  const _TapListener({
    required this.child,
    this.onPress,
    this.onTap,
    this.onSelection,
  });

  final Widget child;
  final ValueChanged<Offset>? onPress;
  final ValueChanged<Offset>? onTap;
  final ValueChanged<SelectionListenerNotifier?>? onSelection;

  @override
  State<_TapListener> createState() => _TapListenerState();
}

class _TapListenerState extends State<_TapListener> {
  Offset? _down;
  DateTime? _at;
  final _selection = SelectionListenerNotifier();

  @override
  void initState() {
    super.initState();
    widget.onSelection?.call(_selection);
  }

  @override
  void didUpdateWidget(_TapListener old) {
    super.didUpdateWidget(old);
    // العنصر نفسه قد يُعاد استعماله لفقرة أخرى بعد التمرير
    if (old.onSelection != widget.onSelection) {
      old.onSelection?.call(null);
      widget.onSelection?.call(_selection);
    }
  }

  @override
  void dispose() {
    widget.onSelection?.call(null);
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (e) {
        _down = e.position;
        _at = DateTime.now();
        widget.onPress?.call(e.position);
      },
      onPointerUp: (e) {
        final down = _down;
        final at = _at;
        _down = null;
        if (down == null || at == null) return;
        final still = (e.position - down).distance < kTouchSlop;
        final quick = DateTime.now().difference(at) < kLongPressTimeout;
        if (still && quick) widget.onTap?.call(e.position);
      },
      onPointerCancel: (_) => _down = null,
      child: SelectionListener(
        selectionNotifier: _selection,
        child: widget.child,
      ),
    );
  }
}
