import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/data/local/download_manager.dart';
import 'package:al_daa_wal_dawaa/data/models/lesson_model.dart';
import 'package:al_daa_wal_dawaa/data/services/device_service.dart';
import 'package:al_daa_wal_dawaa/domain/providers/download_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/settings_provider.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/bulk_download_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// زر تحميل الدرس، وأثناء التحميل عدّاد بالنسبة المئوية داخل حلقة
class DownloadButton extends ConsumerWidget {
  const DownloadButton({
    super.key,
    required this.lesson,
    this.compact = false,
  });

  final LessonModel lesson;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(downloadStatusProvider)[lesson.id] ??
        DownloadStatus.notDownloaded;
    final progress = ref.watch(downloadProgressProvider(lesson.id));

    if (status == DownloadStatus.downloaded) {
      final colors = context.colors;
      return compact
          // بمساحة زر التحميل، فلا يتغير الصف حين يكتمل
          ? SizedBox.square(
              dimension: AppSizes.minTapTarget,
              child: Icon(
                Icons.check_circle,
                color: colors.success,
                size: 20,
                semanticLabel: 'محمّل',
              ),
            )
          : Chip(
              label: const Text('محمّل'),
              backgroundColor: colors.successContainer,
              labelStyle: TextStyle(color: colors.success, fontSize: 12),
              visualDensity: VisualDensity.compact,
            );
    }

    if (status == DownloadStatus.downloading) {
      return DownloadProgressRing(
        progress: progress,
        onCancel: () => _cancel(context, ref),
      );
    }

    final size = formatBytes(lesson.sizeBytes);

    if (compact) {
      return IconButton(
        onPressed: () => _startDownload(context, ref),
        icon: const Icon(Icons.download, size: 20),
        tooltip: 'تحميل ($size)',
      );
    }

    return TextButton.icon(
      onPressed: () => _startDownload(context, ref),
      icon: const Icon(Icons.download, size: 20),
      label: Text(size),
    );
  }

  /// «الواي فاي فقط» مفعّل والهاتف على بيانات الجوال: نسأل قبل التحميل
  Future<bool> _allowedOnThisNetwork(
      BuildContext context, WidgetRef ref) async {
    if (!ref.read(appSettingsProvider).downloadWifiOnly) return true;
    final network = await ref.read(deviceServiceProvider).network();
    if (network != NetworkKind.metered || !context.mounted) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('أنت على بيانات الجوال'),
        content: Text(
          'التحميل عبر الواي فاي فقط مفعّل في الإعدادات. '
          'هل تحمّل هذا الدرس (نحو ${formatBytes(lesson.sizeBytes)}) عبر بيانات الجوال؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تحميل'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _startDownload(BuildContext context, WidgetRef ref) async {
    if (!await _allowedOnThisNetwork(context, ref)) return;
    if (!context.mounted) return;
    try {
      await ref.read(downloadStatusProvider.notifier).downloadLesson(lesson);
      if (!context.mounted) return;
      // أُوقف قبل اكتماله: لا رسالة
      if (ref.read(downloadStatusProvider)[lesson.id] !=
          DownloadStatus.downloaded) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('حُمّل الدرس، ويمكنك الاستماع إليه بدون إنترنت'),
        ),
      );
    } catch (e) {
      if (!context.mounted) return;

      final failure = DownloadFailure.of(e);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            switch (failure) {
              DownloadFailure.noSpace => 'لا تكفي مساحة هاتفك لهذا الدرس',
              DownloadFailure.refused =>
                'تعذّر تحميل الدرس داخل التطبيق، ويمكنك تحميله عبر المتصفح',
              DownloadFailure.connection =>
                'تعذّر تحميل الدرس، تحقق من الاتصال بالإنترنت ثم أعد المحاولة',
            },
          ),
          duration: const Duration(seconds: 6),
          persist: false,
          action: failure == DownloadFailure.refused
              ? SnackBarAction(
                  label: 'المتصفح',
                  onPressed: () => _openInBrowser(context),
                )
              : null,
        ),
      );
    }
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    await ref.read(downloadStatusProvider.notifier).cancelDownload(lesson.id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('أُوقف التحميل')));
  }

  Future<void> _openInBrowser(BuildContext context) async {
    final opened = await DownloadManager.instance.openInBrowser(lesson.fileUrl);
    if (!context.mounted) return;
    if (!opened) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر فتح المتصفح')),
      );
    }
  }
}

/// حلقة التحميل وفي وسطها النسبة المئوية. الضغط عليها يوقف التحميل.
/// قبل أن يُعرف حجم الملف تدور الحلقة بلا نسبة
class DownloadProgressRing extends StatelessWidget {
  const DownloadProgressRing({
    super.key,
    required this.progress,
    required this.onCancel,
  });

  /// من 0 إلى 1
  final double progress;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final known = progress > 0;
    final percent = (progress * 100).clamp(0, 100).floor();
    return Tooltip(
      message: 'إيقاف التحميل',
      child: Semantics(
        label: known ? 'جارٍ التحميل $percent بالمئة' : 'جارٍ التحميل',
        button: true,
        child: InkResponse(
          onTap: onCancel,
          radius: 24,
          child: SizedBox.square(
            dimension: AppSizes.minTapTarget,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.square(
                  dimension: 38,
                  child: CircularProgressIndicator(
                    value: known ? progress.clamp(0.0, 1.0) : null,
                    strokeWidth: 2.5,
                    backgroundColor: colors.ringTrack,
                    color: colors.brand,
                    strokeCap: StrokeCap.round,
                  ),
                ),
                if (known)
                  Text(
                    '$percent%',
                    // «45%» لا «%45» في سياق عربي
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      fontSize: percent == 100 ? 9.5 : 11,
                      fontWeight: AppTypography.bold,
                      color: colors.brand,
                      height: 1,
                      fontFeatures: const [FontFeature.tabularFigures()],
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
