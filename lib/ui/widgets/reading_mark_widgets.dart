import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/data/models/reading_mark_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reading_marks_provider.dart';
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

/// يحذف العلامة مع رسالة «تراجع»
Future<void> deleteReadingMarkWithUndo(
  BuildContext context,
  WidgetRef ref,
  ReadingMark mark,
) async {
  final notifier = ref.read(readingMarksProvider.notifier);
  final messenger = ScaffoldMessenger.of(context);
  final removed = await notifier.remove(mark);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: const Text('حُذفت العلامة'),
        persist: false,
        action: SnackBarAction(
          label: 'تراجع',
          onPressed: () => notifier.restore(removed),
        ),
      ),
    );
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
                  Text(
                    mark.label == null
                        ? 'علامة في الكتاب'
                        : 'عند «${mark.word}»',
                    style: text.labelMedium?.copyWith(color: colors.goldInk),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'خيارات',
              icon: Icon(Icons.more_vert_rounded, color: colors.textMuted),
              onSelected: (action) {
                if (action == 'delete') {
                  deleteReadingMarkWithUndo(context, ref, mark);
                } else {
                  showReadingMarkNameDialog(context, ref, mark);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('تسمية')),
                PopupMenuItem(value: 'delete', child: Text('حذف')),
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
