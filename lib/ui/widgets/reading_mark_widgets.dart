import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/core/utils/paragraph_runs.dart';
import 'package:al_daa_wal_dawaa/data/models/reading_mark_model.dart';
import 'package:al_daa_wal_dawaa/data/models/trash_item.dart';
import 'package:al_daa_wal_dawaa/domain/notebook.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reading_marks_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/trash_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/voice_note_player_provider.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/annotation_widgets.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/quote_card.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/voice_recorder_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// اسم اختياري لعلامة في الكتاب
Future<void> showReadingMarkNameDialog(
  BuildContext context,
  WidgetRef ref,
  ReadingMark mark,
) async {
  // يُقرأ قبل فتح النافذة: ظهور لوحة المفاتيح قد يعيد بناء من استدعانا
  final notifier = ref.read(readingMarksProvider.notifier);
  final label = await showDialog<String>(
    context: context,
    builder: (_) => _MarkNameDialog(word: mark.word, initial: mark.label ?? ''),
  );
  if (label == null || mark.id == null) return;
  await notifier.rename(mark.id!, label);
}

/// يكتب الملاحظة على العلامة أو يعدّلها
Future<void> showReadingMarkNoteEditor(
  BuildContext context,
  WidgetRef ref,
  ReadingMark mark,
) async {
  // يُقرأ قبل فتح اللوحة: ظهور لوحة المفاتيح قد يعيد بناء من استدعانا
  final notifier = ref.read(readingMarksProvider.notifier);
  final controller = TextEditingController(text: mark.note);
  final text = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        MediaQuery.viewInsetsOf(ctx).bottom + AppSpacing.lg,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            mark.note == null
                ? 'ملاحظة على «${mark.word}»'
                : 'تعديل الملاحظة على «${mark.word}»',
            style: Theme.of(ctx).textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: controller,
            autofocus: true,
            minLines: 3,
            maxLines: 8,
            textInputAction: TextInputAction.newline,
            decoration: InputDecoration(
              hintText: 'ما الذي استفدته من هذا الموضع؟',
              filled: true,
              fillColor: ctx.colors.accentContainer.withValues(alpha: 0.5),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('حفظ الملاحظة'),
          ),
        ],
      ),
    ),
  );
  if (text == null || mark.id == null) return;
  // مسح النص كله حذفٌ للملاحظة: تذهب إلى السلة لا إلى العدم
  if (text.trim().isEmpty && mark.note != null && context.mounted) {
    return deleteReadingMarkTextWithUndo(context, ref, mark);
  }
  await notifier.setNote(mark.id!, text);
}

/// ينقل العلامة بملاحظاتها إلى سلة المحذوفات، مع «تراجع»
Future<void> deleteReadingMarkWithUndo(
  BuildContext context,
  WidgetRef ref,
  ReadingMark mark,
) async {
  final notifier = ref.read(readingMarksProvider.notifier);
  final trash = ref.read(trashProvider.notifier);
  final messenger = ScaffoldMessenger.of(context);
  await _stopVoice(ref, mark.voiceNotes);
  await notifier.remove(mark);
  final trashed = await trash.add(TrashItem.bookMark(mark));
  showTrashedSnackBar(
    messenger,
    'نُقلت العلامة إلى المحذوفات',
    undo: () => trash.restore(trashed),
  );
}

/// ينقل الملاحظة المكتوبة إلى السلة ويُبقي العلامة وتسجيلاتها
Future<void> deleteReadingMarkTextWithUndo(
  BuildContext context,
  WidgetRef ref,
  ReadingMark mark,
) async {
  final id = mark.id;
  final note = mark.note;
  if (id == null || note == null) return;
  final notifier = ref.read(readingMarksProvider.notifier);
  final trash = ref.read(trashProvider.notifier);
  final messenger = ScaffoldMessenger.of(context);
  await notifier.setNote(id, '');
  final trashed = await trash.add(TrashItem.bookMarkNote(mark, note));
  showTrashedSnackBar(
    messenger,
    'نُقلت الملاحظة إلى المحذوفات',
    undo: () => trash.restore(trashed),
  );
}

/// ينقل تسجيلاً واحداً من تسجيلات العلامة إلى السلة
Future<void> deleteReadingMarkVoiceWithUndo(
  BuildContext context,
  WidgetRef ref,
  ReadingMark mark,
  String path,
) async {
  final id = mark.id;
  if (id == null) return;
  final notifier = ref.read(readingMarksProvider.notifier);
  final trash = ref.read(trashProvider.notifier);
  final messenger = ScaffoldMessenger.of(context);
  await _stopVoice(ref, [path]);
  await notifier.removeVoiceNote(id, path);
  final trashed = await trash.add(TrashItem.bookMarkVoice(mark, path));
  showTrashedSnackBar(
    messenger,
    'نُقل التسجيل إلى المحذوفات',
    undo: () => trash.restore(trashed),
  );
}

Future<void> _stopVoice(WidgetRef ref, List<String> paths) async {
  final playback = ref.read(voiceNotePlayerProvider);
  if (paths.any(playback.isActive)) {
    await ref.read(voiceNotePlayerProvider.notifier).stop();
  }
}

/// يشارك الملاحظة المكتوبة صورةً، ومعها الجملة التي علّمها من الكتاب
Future<void> shareReadingMarkNote(
  BuildContext context,
  WidgetRef ref,
  ReadingMark mark,
) async {
  final note = mark.note;
  if (note == null) return;
  final font = ref.read(readerSettingsProvider).font;
  final book = ref.read(readerIndexProvider).valueOrNull?.book;
  final section = book != null && mark.section < book.sections.length
      ? book.sections[mark.section]
      : null;
  final excerpt = section != null && mark.paragraph < section.paragraphs.length
      ? markExcerpt(
          section.paragraphs[mark.paragraph], mark.offset, mark.length)
      : mark.word;
  final paragraphs = [quoteRuns(excerpt, 0, excerpt.length).runs];
  final page = section?.pageAt(mark.paragraph, mark.offset);
  final title = book?.title ?? 'الداء والدواء';
  // بلا سنتي الميلاد والوفاة
  final author = (book?.author ?? 'ابن قيم الجوزية')
      .replaceAll(RegExp(r'\s*\(.*?\)'), '')
      .trim();
  await showQuoteShareSheet(
    context,
    paragraphs: paragraphs,
    note: note,
    title: title,
    author: author,
    place: page == null ? '' : 'ص $page',
    caption: quoteCaption(
      paragraphs,
      note: note,
      source: [
        '$title لـ$author',
        if (section != null) section.title,
        if (page != null) 'ص $page',
      ].join('، '),
    ),
    fileTag: 'note_${mark.id ?? 0}',
    font: font,
  );
}

/// ما يمكن فعله بعلامة في الكتاب — في القارئ وفي «علاماتي»
enum ReadingMarkAction {
  rename,
  writeNote,
  recordNote,
  shareNote,
  deleteNote,
  delete;

  static List<ReadingMarkAction> of(ReadingMark mark) => [
        rename,
        writeNote,
        recordNote,
        if (mark.note != null) shareNote,
        if (mark.note != null) deleteNote,
        delete,
      ];

  String label(ReadingMark mark) => switch (this) {
        rename => mark.label == null ? 'تسمية العلامة' : 'تعديل الاسم',
        writeNote => mark.note == null ? 'كتابة ملاحظة' : 'تعديل الملاحظة',
        recordNote =>
          mark.voiceNotes.isEmpty ? 'تسجيل ملاحظة صوتية' : 'إضافة ملاحظة صوتية',
        shareNote => 'مشاركة الملاحظة كصورة',
        deleteNote => 'حذف الملاحظة المكتوبة',
        delete => 'حذف العلامة',
      };

  IconData get icon => switch (this) {
        rename => Icons.label_outline_rounded,
        writeNote => Icons.edit_note_rounded,
        recordNote => Icons.mic_none_rounded,
        shareNote => Icons.image_outlined,
        deleteNote => Icons.backspace_outlined,
        delete => Icons.delete_outline_rounded,
      };

  Future<void> run(BuildContext context, WidgetRef ref, ReadingMark mark) =>
      switch (this) {
        rename => showReadingMarkNameDialog(context, ref, mark),
        writeNote => showReadingMarkNoteEditor(context, ref, mark),
        recordNote => showBookVoiceRecorder(context, ref, mark),
        shareNote => shareReadingMarkNote(context, ref, mark),
        deleteNote => deleteReadingMarkTextWithUndo(context, ref, mark),
        delete => deleteReadingMarkWithUndo(context, ref, mark),
      };
}

/// ملاحظات العلامة كما تُعرض تحتها: النص ثم التسجيلات، لكلٍّ منها زر حذف.
/// تتبع العلامة المحفوظة، فتتحدّث ولو فُتحت من لوحة
class ReadingMarkNote extends ConsumerWidget {
  const ReadingMarkNote({super.key, required this.mark, this.maxLines});

  final ReadingMark mark;

  /// null: النص كاملاً
  final int? maxLines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref
            .watch(readingMarksProvider)
            .where((m) => m.id == mark.id)
            .firstOrNull ??
        mark;
    final note = live.note;
    final voices = live.voiceNotes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text(
              note,
              maxLines: maxLines,
              overflow: maxLines == null ? null : TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        for (final path in voices)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Row(
              children: [
                Expanded(child: VoiceNotePlayback(path: path)),
                IconButton(
                  tooltip: 'حذف التسجيل',
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  color: context.colors.textMuted,
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () =>
                      deleteReadingMarkVoiceWithUndo(context, ref, live, path),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// «في فصل كذا — ص ١٢» لعلامة، إن كان الكتاب محمّلاً
String? readingMarkPlace(ReaderIndex? index, ReadingMark mark) {
  final sections = index?.book.sections;
  if (sections == null || mark.section >= sections.length) return null;
  final s = sections[mark.section];
  return '${s.title} — ص ${s.pageAt(mark.paragraph, mark.offset)}';
}

/// عنصر علامة الكتاب في «علاماتي»
class ReadingMarkTile extends ConsumerWidget {
  const ReadingMarkTile({super.key, required this.mark, required this.onTap});

  final ReadingMark mark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    final place = readingMarkPlace(
      ref.watch(readerIndexProvider).valueOrNull,
      mark,
    );

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpacing.lg - 2,
          AppSpacing.sm,
          AppSpacing.xxs,
          AppSpacing.sm,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: colors.gold.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.menu_book_rounded,
                size: 19,
                color: colors.goldInk,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (place != null)
                    Text(
                      place,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.labelSmall?.copyWith(color: colors.textMuted),
                    ),
                  Text(
                    mark.label ?? '«${mark.word}»',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodyMedium,
                  ),
                  if (mark.hasNote) ReadingMarkNote(mark: mark, maxLines: 3),
                  Text(
                    mark.label == null
                        ? 'علامة في الكتاب'
                        : 'عند «${mark.word}»',
                    style: text.labelMedium?.copyWith(color: colors.goldInk),
                  ),
                ],
              ),
            ),
            PopupMenuButton<ReadingMarkAction>(
              tooltip: 'خيارات',
              icon: Icon(Icons.more_vert_rounded, color: colors.textMuted),
              onSelected: (action) => action.run(context, ref, mark),
              itemBuilder: (_) => [
                for (final a in ReadingMarkAction.of(mark))
                  PopupMenuItem(value: a, child: Text(a.label(mark))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MarkNameDialog extends StatefulWidget {
  const _MarkNameDialog({required this.word, required this.initial});

  final String word;
  final String initial;

  @override
  State<_MarkNameDialog> createState() => _MarkNameDialogState();
}

class _MarkNameDialogState extends State<_MarkNameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('اسم العلامة عند «${widget.word}»'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 80,
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(hintText: 'مثال: علاج القلب'),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text),
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
