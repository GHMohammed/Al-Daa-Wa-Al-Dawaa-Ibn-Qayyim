import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/data/local/download_manager.dart';
import 'package:al_daa_wal_dawaa/data/services/device_service.dart';
import 'package:al_daa_wal_dawaa/domain/providers/bulk_download_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/download_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/lessons_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/progress_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// «1.9 غ.ب» أو «240 م.ب»
String formatBytes(num bytes) {
  const mb = 1024 * 1024;
  if (bytes >= 1024 * mb) {
    return '${(bytes / (1024 * mb)).toStringAsFixed(1)} غ.ب';
  }
  return '${(bytes / mb).round()} م.ب';
}

/// ما بقي تحميله، وحجمه التقريبي، والمساحة الحرة في الهاتف
@immutable
class BulkEstimate {
  const BulkEstimate({
    required this.count,
    required this.bytes,
    required this.freeBytes,
  });

  final int count;
  final int bytes;
  final int? freeBytes;

  bool get fits => freeBytes == null || freeBytes! >= bytes + bulkSpaceMargin;
}

final bulkEstimateProvider = FutureProvider<BulkEstimate>((ref) async {
  final statuses = ref.watch(downloadStatusProvider);
  final lessons = await ref.watch(lessonsProvider.future);
  final remaining = lessons
      .where((l) => statuses[l.lesson.id] != DownloadStatus.downloaded)
      .toList();
  final perSecond = await DownloadManager.instance.bytesPerSecond({
    for (final l in lessons) l.lesson.id: l.lesson.duration,
  });
  final seconds = remaining.fold<int>(0, (sum, l) => sum + l.lesson.duration);
  return BulkEstimate(
    count: remaining.length,
    bytes: (seconds * perSecond).round(),
    freeBytes: await ref.read(deviceServiceProvider).freeBytes(),
  );
});

/// داخل بطاقة التخزين: تحميل الدروس الباقية، والواي فاي فقط، وحذف المكتملة
class BulkDownloadSection extends ConsumerWidget {
  const BulkDownloadSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bulk = ref.watch(bulkDownloadProvider);
    final estimate = ref.watch(bulkEstimateProvider).valueOrNull;
    final settings = ref.watch(appSettingsProvider);
    final muted =
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (bulk.active)
          _BulkProgress(state: bulk)
        else ...[
          if (estimate != null && estimate.count > 0)
            FilledButton.tonalIcon(
              onPressed: () => _confirmStart(context, ref, estimate),
              icon: const Icon(Icons.download_for_offline_outlined, size: 20),
              label: const Text('تحميل الدروس الباقية'),
            ),
          if (estimate != null) ...[
            const SizedBox(height: 6),
            Text(
              _summary(bulk, estimate),
              style: TextStyle(fontSize: 12, color: muted),
            ),
          ],
        ],
        const SizedBox(height: 4),
        Row(
          children: [
            Icon(Icons.wifi_rounded, size: 20, color: muted),
            const SizedBox(width: 10),
            const Expanded(
              child: Text(
                'التحميل عبر الواي فاي فقط',
                style: TextStyle(fontSize: 13),
              ),
            ),
            Switch(
              value: settings.downloadWifiOnly,
              onChanged: (on) {
                ref.read(appSettingsProvider.notifier).setDownloadWifiOnly(on);
                ref.read(bulkDownloadProvider.notifier).retryNow();
              },
            ),
          ],
        ),
      ],
    );
  }

  String _summary(BulkDownloadState bulk, BulkEstimate estimate) {
    final free = estimate.freeBytes == null
        ? ''
        : '، والمتاح في هاتفك ${formatBytes(estimate.freeBytes!)}';
    if (estimate.count == 0) {
      return 'كل الدروس محمّلة للاستماع بدون إنترنت$free';
    }
    final last = bulk.total > 0
        ? 'حُمّل ${bulk.done} من ${bulk.total}'
            '${bulk.failed > 0 ? '، وتعذّر ${bulk.failed}' : ''}. '
        : '';
    return '$last${_lessons(estimate.count)}، نحو ${formatBytes(estimate.bytes)}$free';
  }

  Future<void> _confirmStart(
    BuildContext context,
    WidgetRef ref,
    BulkEstimate estimate,
  ) async {
    final wifiOnly = ref.read(appSettingsProvider).downloadWifiOnly;
    final free = estimate.freeBytes;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('تحميل الدروس الباقية'),
        content: Text(
          'سيُحمَّل ${_lessons(estimate.count)}، نحو ${formatBytes(estimate.bytes)}'
          '${free == null ? '' : '، والمتاح في هاتفك ${formatBytes(free)}'}.'
          '${estimate.fits ? '' : '\n\nالمساحة لا تكفي لكل الدروس، فيتوقف التحميل قبل أن تمتلئ.'}'
          '${wifiOnly ? '\n\nيُحمَّل عبر الواي فاي فقط.' : ''}'
          '\n\nيستمر التحميل والتطبيق مفتوح أو في الخلفية، وإن أُغلق يكمل من حيث توقف عند فتحه.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('تحميل'),
          ),
        ],
      ),
    );
    if (ok == true) await ref.read(bulkDownloadProvider.notifier).start();
  }
}

String _lessons(int n) => switch (n) {
      1 => 'درس واحد',
      2 => 'درسان',
      >= 3 && <= 10 => '$n دروس',
      _ => '$n درساً',
    };

class _BulkProgress extends ConsumerWidget {
  const _BulkProgress({required this.state});

  final BulkDownloadState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final muted =
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6);
    final current = state.currentId;
    final lessonProgress =
        current == null ? 0.0 : ref.watch(downloadProgressProvider(current));
    final value = state.total == 0
        ? 0.0
        : ((state.done + lessonProgress) / state.total).clamp(0.0, 1.0);

    final title = switch (state.wait) {
      BulkWait.wifi => 'بانتظار الواي فاي',
      BulkWait.offline => 'بانتظار الاتصال بالإنترنت',
      BulkWait.space => 'توقف: المساحة في الهاتف لا تكفي',
      BulkWait.none =>
        current == null ? 'جارٍ التحضير…' : 'جارٍ تحميل الدرس $current',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 13,
                  color: state.wait == BulkWait.space ? colors.danger : null,
                ),
              ),
            ),
            TextButton(
              onPressed: () => ref.read(bulkDownloadProvider.notifier).stop(),
              child: const Text('إيقاف'),
            ),
          ],
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: value,
            minHeight: 6,
            color: colors.accent,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '${state.done} من ${state.total}'
          '${state.failed > 0 ? '، وتعذّر ${state.failed}' : ''}',
          style: TextStyle(fontSize: 12, color: muted),
        ),
      ],
    );
  }
}

/// الدروس المكتملة المحمّلة، عدا الدرس الذي في المشغّل
List<int> completedDownloadedIds(WidgetRef ref) {
  final statuses = ref.watch(downloadStatusProvider);
  final progress = ref.watch(progressMapProvider);
  final playing = ref.watch(playerProvider.select((s) => s.currentLesson?.id));
  return [
    for (final e in statuses.entries)
      if (e.value == DownloadStatus.downloaded &&
          e.key != playing &&
          progress[e.key] != null &&
          isProgressCompleted(progress[e.key]!))
        e.key,
  ];
}
