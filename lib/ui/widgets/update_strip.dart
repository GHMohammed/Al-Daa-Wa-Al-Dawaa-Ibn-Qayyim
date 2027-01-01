import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/data/remote/update_service.dart';
import 'package:al_daa_wal_dawaa/domain/providers/update_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// سطر هادئ في الرئيسية حين يصدر إصدار أحدث. الضغط عليه يعرض الجديد،
/// و«لاحقاً» تخفيه أسبوعاً
class UpdateStrip extends ConsumerWidget {
  const UpdateStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(updateProvider);
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      alignment: Alignment.topCenter,
      child: info == null
          ? const SizedBox(width: double.infinity)
          : _strip(context, ref, info),
    );
  }

  Widget _strip(BuildContext context, WidgetRef ref, UpdateInfo info) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.xxs,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showDetails(context, ref, info),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            AppSpacing.sm,
            AppSpacing.xs,
            AppSpacing.xxs,
            AppSpacing.xs,
          ),
          child: Row(
            children: [
              Icon(Icons.system_update_rounded, color: colors.brand),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الإصدار ${info.version} متاح',
                      style: text.bodyMedium,
                    ),
                    Text(
                      'ما الجديد؟',
                      style:
                          text.labelMedium?.copyWith(color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: ref.read(updateProvider.notifier).later,
                child: const Text('لاحقاً'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showDetails(
    BuildContext context,
    WidgetRef ref,
    UpdateInfo info,
  ) async {
    final updates = ref.read(updateProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final now = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('الإصدار ${info.version}'),
        content: info.notes.isEmpty ? null : Text(info.notes),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('لاحقاً'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تحديث الآن'),
          ),
        ],
      ),
    );
    // أُغلقت دون اختيار: يبقى الشريط
    if (now == null) return;
    if (!now) return updates.later();

    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse(info.apkUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (e) {
      debugPrint('[Update] $e');
    }
    if (!opened) {
      messenger.showSnackBar(
        const SnackBar(content: Text('تعذّر فتح رابط التحديث')),
      );
    }
  }
}
