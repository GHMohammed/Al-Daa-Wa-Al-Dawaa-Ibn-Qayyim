import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/core/utils/arabic_count.dart';
import 'package:al_daa_wal_dawaa/data/models/trash_item.dart';
import 'package:al_daa_wal_dawaa/domain/providers/trash_provider.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/annotation_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// «حُذف اليوم» وما بعدها
String deletedLabel(DateTime deletedAt, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(deletedAt.year, deletedAt.month, deletedAt.day);
  final days = today.difference(day).inDays;
  return switch (days) {
    <= 0 => 'حُذف اليوم',
    1 => 'حُذف أمس',
    _ => 'حُذف قبل ${counted(days, Noun.day, oblique: true)}',
  };
}

/// سلة المحذوفات: استرجاع ما حُذف أو حذفه نهائياً
class TrashScreen extends ConsumerWidget {
  const TrashScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(trashProvider);
    final colors = context.colors;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('سلة المحذوفات'),
        actions: [
          if (items.isNotEmpty)
            TextButton(
              onPressed: () => _confirmEmpty(context, ref, items.length),
              child: const Text('إفراغ'),
            ),
        ],
      ),
      body: items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.delete_outline_rounded,
                      size: 48,
                      color: colors.textMuted,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text('السلة فارغة', style: text.titleMedium),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'ما تحذفه من علامات وملاحظات يبقى هنا '
                      '${TrashNotifier.keepFor.inDays} يوماً، '
                      'تسترجعه متى شئت.',
                      textAlign: TextAlign.center,
                      style: text.bodyMedium?.copyWith(color: colors.textMuted),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.only(bottom: AppSpacing.xl),
              itemCount: items.length + 1,
              separatorBuilder: (_, i) =>
                  i == 0 ? const SizedBox.shrink() : const Divider(height: 1),
              itemBuilder: (_, i) => i == 0
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.sm,
                        AppSpacing.lg,
                        AppSpacing.sm,
                      ),
                      child: Text(
                        'تُحذف العناصر نهائياً بعد '
                        '${TrashNotifier.keepFor.inDays} يوماً من حذفها.',
                        style:
                            text.bodySmall?.copyWith(color: colors.textMuted),
                      ),
                    )
                  : _TrashTile(item: items[i - 1]),
            ),
    );
  }

  Future<void> _confirmEmpty(
    BuildContext context,
    WidgetRef ref,
    int count,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إفراغ السلة؟'),
        content: Text(
          count == 1
              ? 'سيُحذف العنصر نهائياً، ولا يمكن استرجاعه بعد ذلك.'
              : 'ستُحذف العناصر كلها ($count) نهائياً، '
                  'ولا يمكن استرجاعها بعد ذلك.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف نهائي'),
          ),
        ],
      ),
    );
    if (ok ?? false) await ref.read(trashProvider.notifier).empty();
  }
}

class _TrashTile extends ConsumerWidget {
  const _TrashTile({required this.item});

  final TrashItem item;

  IconData get _icon => switch (item.kind) {
        TrashKind.lessonBookmark => Icons.bookmark_rounded,
        TrashKind.lessonNote =>
          item.voice != null ? Icons.mic_rounded : Icons.edit_note_rounded,
        TrashKind.bookMark => Icons.menu_book_rounded,
        TrashKind.bookMarkNote => Icons.edit_note_rounded,
        TrashKind.bookMarkVoice => Icons.mic_rounded,
        TrashKind.notebookPage => Icons.auto_stories_outlined,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    final voice = item.voice;
    final trash = ref.read(trashProvider.notifier);

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        AppSpacing.lg - 2,
        AppSpacing.sm,
        AppSpacing.xs,
        AppSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.textMuted.withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(_icon, size: 19, color: colors.textSecondary),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.place,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelSmall?.copyWith(color: colors.textMuted),
                ),
                if (voice != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xxs,
                    ),
                    child: VoiceNotePlayback(path: voice),
                  )
                else
                  Text(
                    item.title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodyMedium,
                  ),
                Text(
                  deletedLabel(item.deletedAt, DateTime.now()),
                  style: text.labelMedium?.copyWith(color: colors.textMuted),
                ),
                const SizedBox(height: AppSpacing.xs),
                Row(
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        await trash.restore(item);
                        messenger
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            const SnackBar(content: Text('استُرجع إلى مكانه')),
                          );
                      },
                      icon: const Icon(Icons.restore_rounded, size: 18),
                      label: const Text('استرجاع'),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      ),
                      onPressed: () => _confirmDelete(context, trash),
                      child: const Text('حذف نهائي'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, TrashNotifier trash) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف نهائي؟'),
        content: const Text('لا يمكن استرجاعه بعد ذلك.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('حذف نهائي'),
          ),
        ],
      ),
    );
    if (ok ?? false) await trash.deleteForever(item);
  }
}
