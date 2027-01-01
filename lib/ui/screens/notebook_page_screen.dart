import 'dart:async';

import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';
import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/core/utils/arabic_dates.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:al_daa_wal_dawaa/data/models/notebook_page.dart';
import 'package:al_daa_wal_dawaa/data/models/trash_item.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/notebook_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/trash_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/book_screen.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/annotation_widgets.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/quote_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// يفتح صفحة الدفتر: موجودة بـ[id]، أو جديدة مربوطة بدرس أو بموضع في الكتاب
void openNotebookPage(
  BuildContext context, {
  int? id,
  int? lessonId,
  int? lessonPosition,
  BookPosition? book,
}) =>
    context.push(
      Uri(
        path: '/notebook/page',
        queryParameters: {
          if (id != null) 'id': '$id',
          if (lessonId != null) 'l': '$lessonId',
          if (lessonPosition != null) 't': '$lessonPosition',
          if (book != null) ...{
            's': '${book.section}',
            'p': '${book.paragraph}'
          },
        },
      ).toString(),
    );

/// ألوان الورقة العاجية: ثابتة في الوضعين الفاتح والداكن
abstract final class _Paper {
  static const bg = Color(0xFFF6EFE1);
  static const ink = Color(0xFF2A241A);
  static const muted = Color(0xFF73654A);
  static const gold = AppPalette.gold700Ink;
  static const line = Color(0xFFE2D6BE);
  static const chip = Color(0xFFEADFC8);
  static const onChip = Color(0xFF6B5524);
}

/// صفحة الكتابة: ورقة عاجية بسطور وخط أميري، وتاريخ كبير، وحفظ تلقائي
class NotebookPageScreen extends ConsumerStatefulWidget {
  const NotebookPageScreen({
    super.key,
    this.id,
    this.lessonId,
    this.lessonPosition,
    this.section,
    this.paragraph,
  });

  final int? id;
  final int? lessonId;
  final int? lessonPosition;
  final int? section;
  final int? paragraph;

  @override
  ConsumerState<NotebookPageScreen> createState() => _NotebookPageScreenState();
}

class _NotebookPageScreenState extends ConsumerState<NotebookPageScreen> {
  late NotebookPage _page;
  late final TextEditingController _title;
  late final TextEditingController _body;
  late final NotebookNotifier _notebook;
  Timer? _debounce;
  bool _deleted = false;

  static const _fontSize = 19.0;
  static const _lineHeight = 34.0;

  @override
  void initState() {
    super.initState();
    _notebook = ref.read(notebookProvider.notifier);
    final existing = widget.id == null
        ? null
        : ref
            .read(notebookProvider)
            .where((p) => p.id == widget.id)
            .firstOrNull;
    final now = DateTime.now();
    _page = existing ??
        NotebookPage(
          body: '',
          lessonId: widget.lessonId,
          lessonPosition:
              widget.lessonId == null ? null : widget.lessonPosition,
          section: widget.section,
          paragraph: widget.section == null ? null : widget.paragraph,
          createdAt: now,
          updatedAt: now,
        );
    _title = TextEditingController(text: _page.title ?? '');
    _body = TextEditingController(text: _page.body);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    if (!_deleted) unawaited(_persist());
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  NotebookPage get _current => _page.copyWith(
        title: () => _title.text.trim().isEmpty ? null : _title.text.trim(),
        body: _body.text,
      );

  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), _persist);
  }

  /// يحفظ ما كُتب. صفحة محفوظة أُفرغت تُحذف، وجديدة فارغة لا تُحفظ
  Future<void> _persist() async {
    final page = _current.copyWith(updatedAt: DateTime.now());
    if (page.isBlank) {
      if (page.id != null) await _notebook.remove(page);
      _page = page.id == null
          ? page
          : NotebookPage.fromJson(page.toJson()..remove('id'));
      return;
    }
    final saved = await _notebook.save(page);
    if (saved != null) _page = saved;
  }

  void _setKind(PageKind? kind) {
    setState(() => _page = _page.copyWith(kind: () => kind));
    _changed();
  }

  void _unlink() {
    setState(() => _page = _page.copyWith(unlink: true));
    _changed();
  }

  Future<void> _delete() async {
    final messenger = ScaffoldMessenger.of(context);
    final trash = ref.read(trashProvider.notifier);
    _debounce?.cancel();
    final page = _current;
    _deleted = true;
    if (page.id != null) {
      await _notebook.remove(page);
      final trashed = await trash.add(TrashItem.notebookPage(page));
      showTrashedSnackBar(
        messenger,
        'نُقلت الصفحة إلى المحذوفات',
        undo: () => trash.restore(trashed),
      );
    }
    if (mounted) context.pop();
  }

  Future<void> _share() async {
    final page = _current;
    if (page.isBlank) return;
    final text = [
      if (page.title != null) page.title!,
      page.body.trim(),
    ].where((t) => t.isNotEmpty).join('\n\n');
    final place = _linkLabel(page) ?? fullArabicDate(page.createdAt);
    await showQuoteShareSheet(
      context,
      paragraphs: const [],
      note: text,
      title: page.kind?.label ?? 'من دفتري',
      author: 'الداء والدواء',
      place: place,
      caption: quoteCaption(
        const [],
        note: text,
        source: 'من دفتري في مدارسة كتاب الداء والدواء، $place',
      ),
      fileTag: 'notebook_${page.id ?? 0}',
      font: ref.read(readerSettingsProvider).font,
    );
  }

  /// «الدرس 13 · 12:40» أو «ص 46»، أو null بلا ربط
  String? _linkLabel(NotebookPage page) {
    if (page.linkedToLesson) {
      final at = page.lessonPosition;
      return 'الدرس ${page.lessonId}'
          '${at == null ? '' : ' · ${AppConstants.formatSeconds(at)}'}';
    }
    if (page.linkedToBook) {
      final sections = ref.read(readerIndexProvider).valueOrNull?.book.sections;
      if (sections == null || page.section! >= sections.length) return 'الكتاب';
      return 'ص ${sections[page.section!].pageAt(page.paragraph!)}';
    }
    return null;
  }

  void _openLink() {
    final page = _page;
    if (page.linkedToLesson) {
      context.push('/player/${page.lessonId}');
    } else if (page.linkedToBook) {
      openReader(
        context,
        BookPosition(page.section!, page.paragraph!),
        keepPosition: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(readerIndexProvider);
    final date = _page.createdAt;
    final link = _linkLabel(_page);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: _Paper.bg,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
                child: Row(
                  children: [
                    BackButton(
                      color: _Paper.muted,
                      onPressed: () => context.pop(),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.ios_share_rounded),
                      color: _Paper.gold,
                      tooltip: 'مشاركة صورةً',
                      onPressed: _share,
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded),
                      color: _Paper.muted,
                      tooltip: 'حذف الصفحة',
                      onPressed: _delete,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.xl,
                    AppSpacing.xs,
                    AppSpacing.xl,
                    AppSpacing.xl,
                  ),
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${date.day}',
                          style: const TextStyle(
                            color: _Paper.ink,
                            fontSize: 44,
                            height: 1,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '${weekdayName(date)}، ${monthName(date)} ${date.year}',
                            style: const TextStyle(
                              color: _Paper.muted,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    const Text(
                      '✦  ✦  ✦',
                      style: TextStyle(color: _Paper.gold, fontSize: 12),
                    ),
                    TextField(
                      controller: _title,
                      onChanged: (_) => _changed(),
                      textInputAction: TextInputAction.next,
                      maxLines: 1,
                      cursorColor: _Paper.gold,
                      style: const TextStyle(
                        fontFamily: 'Amiri',
                        fontSize: 24,
                        color: _Paper.ink,
                      ),
                      decoration: const InputDecoration(
                        hintText: 'عنوان (اختياري)',
                        hintStyle: TextStyle(color: _Paper.muted),
                        border: InputBorder.none,
                        filled: false,
                        contentPadding: EdgeInsets.symmetric(vertical: 8),
                      ),
                    ),
                    CustomPaint(
                      painter: _RuledLines(_lineHeight),
                      child: ConstrainedBox(
                        // السطور تملأ الورقة حتى أسفل الشاشة
                        constraints: BoxConstraints(
                          minHeight: _lineHeight *
                              (MediaQuery.sizeOf(context).height *
                                      0.62 /
                                      _lineHeight)
                                  .floorToDouble(),
                        ),
                        child: TextField(
                          controller: _body,
                          onChanged: (_) => _changed(),
                          autofocus: widget.id == null,
                          maxLines: null,
                          keyboardType: TextInputType.multiline,
                          cursorColor: _Paper.gold,
                          strutStyle: const StrutStyle(
                            fontFamily: 'Amiri',
                            fontSize: _fontSize,
                            height: _lineHeight / _fontSize,
                            forceStrutHeight: true,
                          ),
                          style: const TextStyle(
                            fontFamily: 'Amiri',
                            fontSize: _fontSize,
                            color: _Paper.ink,
                          ),
                          decoration: const InputDecoration(
                            hintText: 'ما الذي تعلّمته؟',
                            hintStyle: TextStyle(color: _Paper.muted),
                            border: InputBorder.none,
                            filled: false,
                            isCollapsed: true,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _BottomBar(
                kind: _page.kind,
                onKind: _setKind,
                link: link,
                onOpenLink: _openLink,
                onUnlink: _unlink,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// سطور الورقة: خط تحت كل سطر من سطور الكتابة
class _RuledLines extends CustomPainter {
  _RuledLines(this.lineHeight);

  final double lineHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _Paper.line
      ..strokeWidth = 1;
    for (var y = lineHeight; y <= size.height; y += lineHeight) {
      canvas.drawLine(Offset(0, y - 1), Offset(size.width, y - 1), paint);
    }
  }

  @override
  bool shouldRepaint(_RuledLines old) => old.lineHeight != lineHeight;
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.kind,
    required this.onKind,
    required this.link,
    required this.onOpenLink,
    required this.onUnlink,
  });

  final PageKind? kind;
  final ValueChanged<PageKind?> onKind;
  final String? link;
  final VoidCallback onOpenLink;
  final VoidCallback onUnlink;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: _Paper.line)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: AppSpacing.xs,
            children: [
              for (final k in PageKind.values)
                _PaperChip(
                  label: k.label,
                  dot: pageKindColor(k),
                  selected: kind == k,
                  onTap: () => onKind(kind == k ? null : k),
                ),
            ],
          ),
          if (link != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Material(
              color: _Paper.chip,
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: onOpenLink,
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(start: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.link_rounded,
                          size: 16, color: _Paper.onChip),
                      const SizedBox(width: 4),
                      Text(
                        link!,
                        style: const TextStyle(
                          color: _Paper.onChip,
                          fontSize: 13,
                        ),
                      ),
                      IconButton(
                        iconSize: 16,
                        color: _Paper.onChip,
                        tooltip: 'إزالة الربط',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: onUnlink,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PaperChip extends StatelessWidget {
  const _PaperChip({
    required this.label,
    required this.dot,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color dot;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        // الشكل 33، ومساحة لمسه 48
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Ink(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: ShapeDecoration(
                color: selected ? _Paper.gold : null,
                shape: StadiumBorder(
                  side: BorderSide(color: selected ? _Paper.gold : _Paper.line),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: selected ? _Paper.bg : dot,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: selected ? _Paper.bg : _Paper.onChip,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// لون نقطة النوع في الخط الزمني والورقة
Color pageKindColor(PageKind kind) => switch (kind) {
      PageKind.benefit => const Color(0xFFC9A45C),
      PageKind.question => const Color(0xFF3FAE8C),
      PageKind.resolve => const Color(0xFFD9874A),
    };

/// بطاقة صفحة في الخط الزمني: نقطة نوعها، ومصدرها، ونصها بخط أميري
class NotebookPageTile extends ConsumerWidget {
  const NotebookPageTile({super.key, required this.page});

  final NotebookPage page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    final sections = ref.watch(readerIndexProvider).valueOrNull?.book.sections;
    final source = page.linkedToLesson
        ? 'الدرس ${page.lessonId}'
            '${page.lessonPosition == null ? '' : ' · ${AppConstants.formatSeconds(page.lessonPosition!)}'}'
        : page.linkedToBook &&
                sections != null &&
                page.section! < sections.length
            ? 'ص ${sections[page.section!].pageAt(page.paragraph!)}'
            : 'صفحة حرّة';
    final title = page.title?.trim();
    final dot =
        page.kind == null ? colors.textMuted : pageKindColor(page.kind!);

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.sm,
        AppSpacing.xxs,
        AppSpacing.md,
        AppSpacing.xxs,
      ),
      child: Material(
        color: colors.accentContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(AppRadius.md),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openNotebookPage(context, id: page.id),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.sm,
              AppSpacing.xs,
              AppSpacing.sm,
              AppSpacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration:
                          BoxDecoration(color: dot, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      page.kind?.label ?? 'صفحة',
                      style: text.labelSmall?.copyWith(color: colors.textMuted),
                    ),
                    const Spacer(),
                    Text(
                      source,
                      style: text.labelSmall?.copyWith(color: colors.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxs),
                if (title != null && title.isNotEmpty)
                  Text(
                    title,
                    style: const TextStyle(
                      fontFamily: 'Amiri',
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                if (page.body.trim().isNotEmpty)
                  Text(
                    page.body.trim(),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Amiri',
                      fontSize: 17,
                      height: 1.6,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
