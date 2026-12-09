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
  paper('ورقي');

  const QuoteCardStyle(this.label);
  final String label;
}

/// ألوان البطاقة. كل لون نص بتباين لا يقل عن 4.5:1 على خلفيته
class _Look {
  const _Look({
    required this.panel,
    required this.ink,
    required this.muted,
    required this.line,
    required this.quran,
    required this.hadith,
  });

  /// لون البطاقة
  final Color panel;
  final Color ink;
  final Color muted;
  final Color line;
  final Color quran;
  final Color hadith;

  static _Look of(QuoteCardStyle style) => switch (style) {
        QuoteCardStyle.dark => const _Look(
            // أسود X: نص E7E9EA ورمادي 71767B (تباين 4.6) وفاصل 2F3336
            panel: Color(0xFF000000),
            ink: Color(0xFFE7E9EA),
            muted: Color(0xFF71767B),
            line: Color(0xFF2F3336),
            quran: Color(0xFFB9D0BF),
            hadith: Color(0xFFDCC28E),
          ),
        QuoteCardStyle.paper => const _Look(
            panel: Color(0xFFFBF8F2),
            ink: Color(0xFF1C1B19),
            muted: Color(0xFF6E6A62),
            line: Color(0xFFE6DFD2),
            quran: Color(0xFF2F5E46),
            hadith: Color(0xFF7A4D16),
          ),
      };
}

/// صورة اقتباس من الكتاب للمشاركة: بطاقة فيها النص (ومعه ملاحظة القارئ إن
/// شاركها)، وفي أسفلها اسم الكتاب في طرف ومؤلفه في الطرف الآخر والموضع بينهما. الصورة هي البطاقة نفسها، يتبع ارتفاعها
/// النص. زواياها قائمة: الزوايا المستديرة تكون شفافة فتظهر بلون آخر في
/// القصص والمحادثات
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
  });

  /// عرض الصورة
  static const double width = 320;

  final List<List<TextRun>> paragraphs;
  final String title;
  final String author;

  /// الموضع في وسط أسفل البطاقة: «ص 12» أو «الدرس 4»
  final String place;

  /// ملاحظة القارئ تحت النص المقتبس (أو وحدها إن لم يكن نص)
  final String? note;
  final ReaderFont font;
  final QuoteCardStyle style;

  int get _length =>
      paragraphs.fold<int>(
        0,
        (n, runs) => n + runs.fold<int>(0, (m, r) => m + r.text.length),
      ) +
      (note?.length ?? 0);

  double get _fontSize {
    final length = _length;
    final base = length <= 120
        ? 21.0
        : length <= 300
            ? 18.5
            : length <= 600
                ? 16.5
                : 15.0;
    return base * font.scale;
  }

  @override
  Widget build(BuildContext context) {
    final look = _Look.of(style);
    final size = _fontSize;
    final base = TextStyle(
      fontFamily: font.family,
      fontSize: size,
      height: 1.8,
      color: look.ink,
    );
    TextStyle styleOf(RunKind kind) => switch (kind) {
          RunKind.quran => base.copyWith(color: look.quran),
          RunKind.hadith => base.copyWith(color: look.hadith),
          RunKind.reference =>
            base.copyWith(color: look.muted, fontSize: size * 0.75),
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
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
          ),
        ],
        if (note != null) ...[
          if (paragraphs.isNotEmpty) SizedBox(height: size * 0.9),
          Text(
            'فائدتي',
            style: ui.copyWith(
              color: look.hadith,
              fontWeight: AppTypography.bold,
            ),
          ),
          SizedBox(height: size * 0.2),
          Text(note.trim(), style: base),
        ],
      ],
    );

    final footer = Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: ui.copyWith(
              color: look.ink,
              fontSize: 13.5,
              fontWeight: AppTypography.bold,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(place, style: ui),
        ),
        Expanded(
          child: Text(
            author,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: ui,
          ),
        ),
      ],
    );

    // مستقلة عمّا حولها: نمط النص الافتراضي لا يتسرّب إلى الصورة
    return Directionality(
      textDirection: TextDirection.rtl,
      child: DefaultTextStyle(
        style: const TextStyle(decoration: TextDecoration.none),
        child: SizedBox(
          width: width,
          child: ColoredBox(
            color: look.panel,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  body,
                  const SizedBox(height: 20),
                  Container(height: 1, color: look.line),
                  const SizedBox(height: 12),
                  footer,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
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

/// يعرض البطاقة للمعاينة، مع اختيار لونها، ثم يشاركها صورةً. [caption]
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
  var _busy = false;

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final boundary =
          _card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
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
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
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
