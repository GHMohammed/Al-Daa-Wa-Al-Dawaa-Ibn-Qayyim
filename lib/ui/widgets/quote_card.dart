import 'dart:io';
import 'dart:ui' as ui;

import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/core/utils/paragraph_runs.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// لون بطاقة الاقتباس
enum QuoteCardStyle {
  dark('داكن'),
  paper('فاتح');

  const QuoteCardStyle(this.label);
  final String label;
}

/// قالب بطاقة الاقتباس
enum QuoteCardDesign {
  /// قوس محراب يحتضن النص — للنصوص القصيرة
  arch('المحراب'),

  /// إطار مخطوطة مزدوج بزوايا — للمتوسطة
  frame('الإطار'),

  /// علامة اقتباس كبيرة وخط جانبي — يتسع للنصوص الطويلة
  ink('الحبر');

  const QuoteCardDesign(this.label);
  final String label;

  /// القالب المناسب لطول النص (عدد أحرفه)
  static QuoteCardDesign suggestFor(int length) => length <= 220
      ? arch
      : length <= 480
          ? frame
          : ink;
}

/// ألوان البطاقة. كل لون نص بتباين لا يقل عن 4.5:1 على خلفيته
class _Look {
  const _Look({
    required this.panel,
    required this.ink,
    required this.muted,
    required this.gold,
    required this.quran,
    required this.hadith,
  });

  final Color panel;
  final Color ink;
  final Color muted;

  /// لون الزخارف واسم الكتاب
  final Color gold;
  final Color quran;
  final Color hadith;

  static _Look of(QuoteCardDesign design, QuoteCardStyle style) =>
      switch ((design, style)) {
        // الحبر داكناً: أسود صافٍ
        (QuoteCardDesign.ink, QuoteCardStyle.dark) => _black,
        (_, QuoteCardStyle.dark) => _night,
        (_, QuoteCardStyle.paper) => _ivory,
      };

  static const _night = _Look(
    panel: Color(0xFF0E1311),
    ink: Color(0xFFEDE6D6),
    muted: Color(0xFF9A9384),
    gold: Color(0xFFC9A45C),
    quran: Color(0xFFB9D0BF),
    hadith: Color(0xFFE2C08A),
  );
  static const _black = _Look(
    panel: Color(0xFF0B0B0B),
    ink: Color(0xFFECE8E1),
    muted: Color(0xFF8C8780),
    gold: Color(0xFFC9A45C),
    quran: Color(0xFFB9D0BF),
    hadith: Color(0xFFE2C08A),
  );
  static const _ivory = _Look(
    panel: Color(0xFFF6EFE1),
    ink: Color(0xFF2B2118),
    muted: Color(0xFF6F6150),
    gold: Color(0xFF9A7632),
    quran: Color(0xFF2F5E46),
    hadith: Color(0xFF8A4B12),
  );
}

/// صورة اقتباس من الكتاب للمشاركة بأحد ثلاثة قوالب: المحراب، والإطار،
/// والحبر. فيها النص (ومعه ملاحظة القارئ إن شاركها)، وفي أسفلها اسم الكتاب
/// والمؤلف والموضع. الصورة هي البطاقة نفسها ويتبع ارتفاعها النص. زواياها
/// قائمة: الزوايا المستديرة تكون شفافة فتظهر بلون آخر في القصص والمحادثات
class QuoteCard extends StatelessWidget {
  const QuoteCard({
    super.key,
    required this.paragraphs,
    required this.title,
    required this.author,
    required this.place,
    required this.font,
    this.note,
    this.style = QuoteCardStyle.dark,
    this.design = QuoteCardDesign.frame,
  });

  /// عرض الصورة
  static const double width = 340;

  final List<List<TextRun>> paragraphs;
  final String title;
  final String author;

  /// الموضع: «ص 12» أو «الدرس 4»
  final String place;

  /// ملاحظة القارئ تحت النص المقتبس (أو وحدها إن لم يكن نص)
  final String? note;
  final ReaderFont font;
  final QuoteCardStyle style;
  final QuoteCardDesign design;

  /// عدد أحرف النص كله — لحجم الخط واقتراح القالب
  static int lengthOf(List<List<TextRun>> paragraphs, [String? note]) =>
      paragraphs.fold<int>(
        0,
        (n, runs) => n + runs.fold<int>(0, (m, r) => m + r.text.length),
      ) +
      (note?.length ?? 0);

  double get _fontSize {
    final length = lengthOf(paragraphs, note);
    final base = length <= 120
        ? 22.0
        : length <= 300
            ? 19.5
            : length <= 600
                ? 17.0
                : 15.5;
    return base * font.scale;
  }

  @override
  Widget build(BuildContext context) {
    final look = _Look.of(design, style);
    final size = _fontSize;
    final length = lengthOf(paragraphs, this.note);
    // التوسيط يجمّل النص القصير ويُتعب في الطويل
    final centered = design != QuoteCardDesign.ink && length <= 360;
    final align = centered ? TextAlign.center : TextAlign.start;
    final base = TextStyle(
      fontFamily: font.family,
      fontSize: size,
      height: 1.85,
      color: look.ink,
    );
    TextStyle styleOf(RunKind kind) => switch (kind) {
          RunKind.quran => base.copyWith(color: look.quran),
          RunKind.hadith => base.copyWith(color: look.hadith),
          RunKind.reference =>
            base.copyWith(color: look.muted, fontSize: size * 0.72),
          _ => base,
        };
    final ui = TextStyle(
      fontFamily: AppTypography.fontFamily,
      color: look.muted,
      fontSize: 11.5,
      height: 1.4,
    );

    final note = this.note;
    // مع الملاحظة يصغر النص المقتبس قليلاً وتكون الملاحظة هي الأبرز
    final quoteScale = note == null ? 1.0 : 0.85;
    TextStyle quoteStyle(RunKind kind) {
      final st = styleOf(kind);
      return st.copyWith(
        fontSize: (st.fontSize ?? size) * quoteScale,
        color: note != null && st.color == look.ink ? look.muted : st.color,
      );
    }

    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          centered ? CrossAxisAlignment.center : CrossAxisAlignment.stretch,
      children: [
        for (final (i, runs) in paragraphs.indexed) ...[
          if (i > 0) SizedBox(height: size * 0.6),
          Text.rich(
            TextSpan(
              children: [
                for (final r in runs)
                  TextSpan(text: r.text, style: quoteStyle(r.kind)),
              ],
            ),
            textAlign: align,
          ),
        ],
        if (note != null) ...[
          if (paragraphs.isNotEmpty) SizedBox(height: size * 0.9),
          Text(
            'فائدتي',
            textAlign: align,
            style: ui.copyWith(
              color: look.gold,
              fontWeight: AppTypography.bold,
            ),
          ),
          SizedBox(height: size * 0.2),
          Text(note.trim(), textAlign: align, style: base),
        ],
      ],
    );

    final titleStyle = TextStyle(
      fontFamily: ReaderFont.amiri.family,
      fontSize: 19,
      height: 1.3,
      color: look.gold,
    );
    final byline = [author, place].where((t) => t.isNotEmpty).join('  ·  ');

    // أسفل المحراب والإطار: فاصل بمعيّن، ثم اسم الكتاب، ثم المؤلف والموضع
    final centeredFooter = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _OrnamentDivider(color: look.gold),
        const SizedBox(height: 10),
        Text(title, textAlign: TextAlign.center, style: titleStyle),
        const SizedBox(height: 2),
        Text(byline, textAlign: TextAlign.center, style: ui),
      ],
    );

    final Widget card = switch (design) {
      QuoteCardDesign.arch => CustomPaint(
          painter: _ArchPainter(look.gold),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(36, 92, 36, 34),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [body, const SizedBox(height: 22), centeredFooter],
            ),
          ),
        ),
      QuoteCardDesign.frame => CustomPaint(
          painter: _FramePainter(look.gold),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(36, 40, 36, 30),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [body, const SizedBox(height: 22), centeredFooter],
            ),
          ),
        ),
      QuoteCardDesign.ink => Stack(
          children: [
            // علامة اقتباس كبيرة باهتة في الزاوية
            PositionedDirectional(
              top: -18,
              start: 14,
              child: Text(
                '«',
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  fontFamily: AppTypography.fontFamily,
                  fontWeight: AppTypography.bold,
                  fontSize: 110,
                  height: 1,
                  color: look.gold.withValues(alpha: 0.22),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(28, 64, 28, 26),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsetsDirectional.only(start: 14),
                    decoration: BoxDecoration(
                      border: BorderDirectional(
                        start: BorderSide(color: look.gold, width: 2),
                      ),
                    ),
                    child: body,
                  ),
                  const SizedBox(height: 24),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle.copyWith(fontSize: 18),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          height: 0.6,
                          color: look.muted.withValues(alpha: 0.6),
                        ),
                      ),
                      const SizedBox(width: 10),
                      // المؤلف والموضع كاملين عادةً؛ الخط بينهما هو الذي
                      // يقصر، ولا يُختصران إلا إن طالا جداً
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 180),
                        child: Text(
                          byline,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.copyWith(fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
    };

    // مستقلة عمّا حولها: نمط النص الافتراضي لا يتسرّب إلى الصورة
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTextStyle(
        style: const TextStyle(decoration: TextDecoration.none),
        child: SizedBox(
          width: width,
          child: ColoredBox(color: look.panel, child: card),
        ),
      ),
    );
  }
}

/// فاصل: خط — معيّن — خط
class _OrnamentDivider extends StatelessWidget {
  const _OrnamentDivider({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 120,
        height: 10,
        child: CustomPaint(painter: _DividerPainter(color)),
      );
}

Path _diamond(Offset c, double r) => Path()
  ..moveTo(c.dx, c.dy - r)
  ..lineTo(c.dx + r, c.dy)
  ..lineTo(c.dx, c.dy + r)
  ..lineTo(c.dx - r, c.dy)
  ..close();

class _DividerPainter extends CustomPainter {
  _DividerPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..strokeWidth = 0.8;
    final cy = size.height / 2;
    final cx = size.width / 2;
    canvas
      ..drawLine(Offset(0, cy), Offset(cx - 9, cy), line)
      ..drawLine(Offset(cx + 9, cy), Offset(size.width, cy), line)
      ..drawPath(_diamond(Offset(cx, cy), 4), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_DividerPainter old) => old.color != color;
}

/// إطار مخطوطة مزدوج، في زواياه معيّنات صغيرة
class _FramePainter extends CustomPainter {
  _FramePainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke;
    canvas
      ..drawRect(
        Rect.fromLTWH(12, 12, size.width - 24, size.height - 24),
        stroke..strokeWidth = 1.2,
      )
      ..drawRect(
        Rect.fromLTWH(17, 17, size.width - 34, size.height - 34),
        stroke..strokeWidth = 0.6,
      );
    final fill = Paint()..color = color;
    for (final corner in [
      const Offset(12, 12),
      Offset(size.width - 12, 12),
      Offset(12, size.height - 12),
      Offset(size.width - 12, size.height - 12),
    ]) {
      canvas.drawPath(_diamond(corner, 5), fill);
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.color != color;
}

/// محراب: قوس مدبّب فوق مستطيل، بخط مزدوج ومعيّن على رأسه
class _ArchPainter extends CustomPainter {
  _ArchPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 16.0;
    final width = size.width - inset * 2;
    final springY = inset + width * 0.42;
    Path arch(double d) {
      final left = inset + d;
      final right = size.width - inset - d;
      final bottom = size.height - inset - d;
      final top = inset + d;
      final cx = (left + right) / 2;
      final sy = springY + d * 0.4;
      return Path()
        ..moveTo(left, bottom)
        ..lineTo(left, sy)
        ..quadraticBezierTo(left, top + (sy - top) * 0.25, cx, top)
        ..quadraticBezierTo(right, top + (sy - top) * 0.25, right, sy)
        ..lineTo(right, bottom)
        ..close();
    }

    canvas
      ..drawPath(
        arch(0),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      )
      ..drawPath(
        arch(5),
        Paint()
          ..color = color.withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.6,
      )
      ..drawPath(
        _diamond(Offset(size.width / 2, inset), 6),
        Paint()..color = color,
      );
  }

  @override
  bool shouldRepaint(_ArchPainter old) => old.color != color;
}

/// النص المرافق لصورة الاقتباس: الملاحظة إن وُجدت، ثم المقتبس، ثم المصدر
String quoteCaption(
  List<List<TextRun>> paragraphs, {
  String? note,
  required String source,
}) {
  final quote = paragraphs
      .map((runs) => runs.map((r) => r.text).join().trim())
      .where((t) => t.isNotEmpty)
      .join('\n\n');
  return [
    if (note != null && note.trim().isNotEmpty) note.trim(),
    if (quote.isNotEmpty) note == null ? quote : '«$quote»',
    '— $source',
  ].join('\n\n');
}

/// يعرض البطاقة للمعاينة، مع اختيار قالبها ولونها، ثم يشاركها صورةً. [caption]
/// النص المرافق للصورة، و[fileTag] يميّز اسم ملفها
Future<void> showQuoteShareSheet(
  BuildContext context, {
  required List<List<TextRun>> paragraphs,
  required String title,
  required String author,
  required String place,
  required String caption,
  required String fileTag,
  required ReaderFont font,
  String? note,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _QuoteShareSheet(
        paragraphs: paragraphs,
        title: title,
        author: author,
        place: place,
        caption: caption,
        fileTag: fileTag,
        font: font,
        note: note,
      ),
    );

class _QuoteShareSheet extends StatefulWidget {
  const _QuoteShareSheet({
    required this.paragraphs,
    required this.title,
    required this.author,
    required this.place,
    required this.caption,
    required this.fileTag,
    required this.font,
    this.note,
  });

  final List<List<TextRun>> paragraphs;
  final String title;
  final String author;
  final String place;
  final String caption;
  final String fileTag;
  final ReaderFont font;
  final String? note;

  @override
  State<_QuoteShareSheet> createState() => _QuoteShareSheetState();
}

class _QuoteShareSheetState extends State<_QuoteShareSheet> {
  final _card = GlobalKey();
  var _style = QuoteCardStyle.dark;
  // القالب المقترح لطول النص، ويختار المستخدم غيره إن شاء
  late var _design = QuoteCardDesign.suggestFor(
    QuoteCard.lengthOf(widget.paragraphs, widget.note),
  );
  var _busy = false;

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final boundary =
          _card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      // عرض 1080 بكسل: مقاس القصص والمنشورات
      final image = await boundary.toImage(pixelRatio: 1080 / QuoteCard.width);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final dir = await getTemporaryDirectory();
      final file = File(p.join(dir.path, 'quote_${widget.fileTag}.png'));
      await file.writeAsBytes(png!.buffer.asUint8List(), flush: true);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          text: widget.caption,
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر إنشاء الصورة')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: height * 0.58),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Semantics(
                  label: 'معاينة صورة الاقتباس',
                  child: RepaintBoundary(
                    key: _card,
                    child: QuoteCard(
                      paragraphs: widget.paragraphs,
                      title: widget.title,
                      author: widget.author,
                      place: widget.place,
                      note: widget.note,
                      font: widget.font,
                      style: _style,
                      design: _design,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            SegmentedButton<QuoteCardDesign>(
              segments: [
                for (final d in QuoteCardDesign.values)
                  ButtonSegment(value: d, label: Text(d.label)),
              ],
              selected: {_design},
              showSelectedIcon: false,
              onSelectionChanged: (d) => setState(() => _design = d.first),
            ),
            const SizedBox(height: AppSpacing.xs),
            SegmentedButton<QuoteCardStyle>(
              segments: [
                for (final s in QuoteCardStyle.values)
                  ButtonSegment(value: s, label: Text(s.label)),
              ],
              selected: {_style},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _style = s.first),
            ),
            const SizedBox(height: AppSpacing.sm),
            FilledButton.icon(
              onPressed: _busy ? null : _share,
              icon: _busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.share_outlined),
              label: const Text('مشاركة الصورة'),
            ),
          ],
        ),
      ),
    );
  }
}
