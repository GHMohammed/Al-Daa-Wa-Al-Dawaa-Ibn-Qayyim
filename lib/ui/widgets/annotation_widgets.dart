import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';
import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/data/models/annotation_model.dart';
import 'package:al_daa_wal_dawaa/data/models/trash_item.dart';
import 'package:al_daa_wal_dawaa/domain/providers/annotations_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/lessons_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/trash_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/voice_note_player_provider.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/playback_direction.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/quote_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

String _at(int seconds) => AppConstants.formatSeconds(seconds);

/// يضيف علامة عند الموضع الحالي ويعرض رسالة تتيح تسميتها
Future<void> addBookmarkWithFeedback(
  BuildContext context,
  WidgetRef ref, {
  required int lessonId,
  required Duration position,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final saved = await ref
      .read(annotationsProvider.notifier)
      .addBookmark(lessonId, position);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('أُضيفت علامة عند ${_at(saved.position)}'),
        // منذ Flutter 3.29 تبقى الرسالة ذات الزر حتى تُغلق؛ هنا تختفي وحدها
        persist: false,
        action: SnackBarAction(
          label: 'تسمية',
          onPressed: () {
            if (context.mounted) showBookmarkLabelDialog(context, ref, saved);
          },
        ),
      ),
    );
}

Future<void> showBookmarkLabelDialog(
  BuildContext context,
  WidgetRef ref,
  BookmarkModel bookmark,
) async {
  // يُقرأ قبل فتح النافذة: ظهور لوحة المفاتيح قد يعيد بناء الأداة التي
  // استدعتنا فيبطل ref قبل الحفظ
  final notifier = ref.read(annotationsProvider.notifier);
  final controller = TextEditingController(text: bookmark.label);
  final label = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('عنوان العلامة عند ${_at(bookmark.position)}'),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLength: 80,
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(hintText: 'مثال: تعريف الدعاء'),
        onSubmitted: (v) => Navigator.pop(ctx, v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('إلغاء'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, controller.text),
          child: const Text('حفظ'),
        ),
      ],
    ),
  );
  if (label == null || bookmark.id == null) return;
  await notifier.renameBookmark(bookmark.id!, label);
}

/// محرّر ملاحظة: جديدة عند موضع، أو تعديل ملاحظة موجودة
Future<void> showNoteEditor(
  BuildContext context,
  WidgetRef ref, {
  required int lessonId,
  required Duration position,
  NoteModel? existing,
}) async {
  // يُقرأ قبل فتح اللوحة: ظهور لوحة المفاتيح يعيد بناء أدوات المشغّل
  // فيبطل ref قبل الحفظ وتضيع الملاحظة
  final notifier = ref.read(annotationsProvider.notifier);
  final messenger = ScaffoldMessenger.of(context);
  final controller = TextEditingController(text: existing?.text);
  final seconds = existing?.position ?? position.inSeconds;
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
            existing == null
                ? 'ملاحظة عند ${_at(seconds)}'
                : 'تعديل الملاحظة عند ${_at(seconds)}',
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
  if (text == null || text.trim().isEmpty) return;
  if (existing?.id != null) {
    await notifier.editNote(existing!.id!, text);
  } else {
    await notifier.addNote(lessonId, Duration(seconds: seconds), text);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('حُفظت الملاحظة عند ${_at(seconds)}')),
      );
  }
}

/// يشارك ملاحظة الدرس المكتوبة صورةً، باسم الشيخ ورقم الدرس
Future<void> shareLessonNote(
  BuildContext context,
  WidgetRef ref,
  NoteModel note,
) async {
  final text = note.text;
  if (text == null || text.trim().isEmpty) return;
  final lesson = ref
      .read(lessonsProvider)
      .valueOrNull
      ?.map((l) => l.lesson)
      .where((l) => l.id == note.lessonId)
      .firstOrNull;
  const title = 'الداء والدواء';
  const sheikh = 'الشيخ ${AppConstants.sheikhName}';
  // الاسم كاملاً لا يتسع في أسفل البطاقة
  await showQuoteShareSheet(
    context,
    paragraphs: const [],
    note: text,
    title: title,
    author: 'الشيخ عبد الرزاق البدر',
    place: 'الدرس ${note.lessonId}',
    caption: quoteCaption(
      const [],
      note: text,
      source: [
        'من شرح $sheikh لكتاب $title',
        [
          'الدرس ${note.lessonId}',
          if (lesson != null) lesson.title,
        ].join(': '),
        'عند ${_at(note.position)}',
      ].join('، '),
    ),
    fileTag: 'lesson_note_${note.id ?? 0}',
    font: ref.read(readerSettingsProvider).font,
  );
}

/// ينقل العنصر إلى سلة المحذوفات، مع «تراجع» في الرسالة
Future<void> deleteAnnotationWithUndo(
  BuildContext context,
  WidgetRef ref,
  AnnotationItem item,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final notifier = ref.read(annotationsProvider.notifier);
  final trash = ref.read(trashProvider.notifier);
  final audioPath = item.note?.audioPath;
  if (audioPath != null &&
      ref.read(voiceNotePlayerProvider).isActive(audioPath)) {
    await ref.read(voiceNotePlayerProvider.notifier).stop();
  }
  await notifier.remove(item);
  final trashed = await trash.add(
    item.isNote
        ? TrashItem.lessonNote(item.note!)
        : TrashItem.lessonBookmark(item.bookmark!),
  );
  showTrashedSnackBar(
    messenger,
    item.isNote
        ? 'نُقلت الملاحظة إلى المحذوفات'
        : 'نُقلت العلامة إلى المحذوفات',
    undo: () => trash.restore(trashed),
  );
}

/// رسالة الحذف مع «تراجع» يُعيد ما نُقل إلى السلة
void showTrashedSnackBar(
  ScaffoldMessengerState messenger,
  String message, {
  required VoidCallback undo,
}) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        persist: false,
        action: SnackBarAction(label: 'تراجع', onPressed: undo),
      ),
    );
}

/// صف علامة أو ملاحظة — يُستخدم في قائمة المشغّل وشاشة «علاماتي»
class AnnotationTile extends ConsumerWidget {
  const AnnotationTile({
    super.key,
    required this.item,
    required this.onTap,
    this.lessonTitle,
  });

  final AnnotationItem item;
  final VoidCallback onTap;

  /// يُعرض في شاشة «علاماتي» حيث تختلط الدروس
  final String? lessonTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    final body = item.text;
    final when = 'عند ${_at(item.position)}';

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
                color: item.isNote
                    ? colors.accentContainer
                    : colors.gold.withValues(alpha: 0.16),
                shape: BoxShape.circle,
              ),
              child: Icon(
                item.isVoice
                    ? Icons.mic_rounded
                    : item.isNote
                        ? Icons.edit_note_rounded
                        : Icons.bookmark_rounded,
                size: 19,
                color: item.isNote ? colors.onAccentContainer : colors.goldInk,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (lessonTitle != null)
                    Text(
                      'الدرس ${item.lessonId}: $lessonTitle',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.labelSmall?.copyWith(color: colors.textMuted),
                    ),
                  if (item.isVoice)
                    VoiceNotePlayback(path: item.note!.audioPath!)
                  else
                    Text(
                      body?.isNotEmpty == true
                          ? body!
                          : (item.isNote ? 'ملاحظة' : 'علامة بلا عنوان'),
                      maxLines: item.isNote ? 3 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(
                        color: body?.isNotEmpty == true
                            ? null
                            : colors.textSecondary,
                      ),
                    ),
                  Text(
                    when,
                    style: text.labelMedium?.copyWith(
                      color: item.isNote ? colors.brand : colors.goldInk,
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'خيارات',
              icon: Icon(Icons.more_vert_rounded, color: colors.textMuted),
              onSelected: (action) {
                if (action == 'delete') {
                  deleteAnnotationWithUndo(context, ref, item);
                } else if (action == 'share') {
                  shareLessonNote(context, ref, item.note!);
                } else if (item.isNote) {
                  showNoteEditor(
                    context,
                    ref,
                    lessonId: item.lessonId,
                    position: Duration(seconds: item.position),
                    existing: item.note,
                  );
                } else {
                  showBookmarkLabelDialog(context, ref, item.bookmark!);
                }
              },
              itemBuilder: (_) => [
                if (!item.isVoice)
                  PopupMenuItem(
                    value: 'edit',
                    child: Text(item.isNote ? 'تعديل' : 'تسمية'),
                  ),
                if (item.isNote && !item.isVoice)
                  const PopupMenuItem(
                    value: 'share',
                    child: Text('مشاركة كصورة'),
                  ),
                const PopupMenuItem(value: 'delete', child: Text('حذف')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// زر تشغيل الملاحظة الصوتية مع شريط تقدمها ومدتها
class VoiceNotePlayback extends ConsumerWidget {
  const VoiceNotePlayback({super.key, required this.path});

  final String path;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final playback = ref.watch(voiceNotePlayerProvider);
    final active = playback.isActive(path);
    final playing = active && playback.playing;
    final fraction = active && playback.duration.inMilliseconds > 0
        ? playback.position.inMilliseconds / playback.duration.inMilliseconds
        : 0.0;

    return Row(
      children: [
        IconButton(
          // الدائرة 36، ومساحة لمسها 48
          style: IconButton.styleFrom(
            backgroundColor: colors.brand,
            foregroundColor: colors.onBrand,
            fixedSize: const Size.square(36),
            minimumSize: const Size.square(36),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          iconSize: 22,
          icon: Icon(
            playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
            semanticLabel: playing ? 'إيقاف مؤقت' : 'استمع للملاحظة',
          ),
          onPressed: () =>
              ref.read(voiceNotePlayerProvider.notifier).toggle(path),
        ),
        const SizedBox(width: AppSpacing.xxs),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: PlaybackDirection(
              child: LinearProgressIndicator(
                value: fraction.clamp(0.0, 1.0),
                minHeight: 3,
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Text(
          active
              ? AppConstants.formatDuration(
                  playing ? playback.position : playback.duration,
                )
              : 'ملاحظة صوتية',
          style: Theme.of(context)
              .textTheme
              .labelMedium
              ?.copyWith(color: colors.textSecondary),
        ),
      ],
    );
  }
}
