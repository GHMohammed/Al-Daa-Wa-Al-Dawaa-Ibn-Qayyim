import 'dart:async';

import 'package:al_daa_wal_dawaa/data/local/download_manager.dart';
import 'package:al_daa_wal_dawaa/data/models/lesson_model.dart';
import 'package:al_daa_wal_dawaa/data/remote/archive_service.dart';
import 'package:al_daa_wal_dawaa/data/services/device_service.dart';
import 'package:al_daa_wal_dawaa/domain/providers/download_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/lessons_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/settings_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// سبب انتظار «تحميل الكل» قبل الدرس التالي
enum BulkWait { none, wifi, offline, space }

/// ما يفعله «تحميل الكل» قبل كل درس، بحسب الشبكة والمساحة
BulkWait bulkWaitFor({
  required NetworkKind network,
  required bool wifiOnly,
  required int? freeBytes,
  required int neededBytes,
}) {
  if (network == NetworkKind.none) return BulkWait.offline;
  if (wifiOnly && network == NetworkKind.metered) return BulkWait.wifi;
  if (freeBytes != null && freeBytes < neededBytes + bulkSpaceMargin) {
    return BulkWait.space;
  }
  return BulkWait.none;
}

/// ما يُترك حراً في الهاتف بعد كل درس (300 م.ب)
const bulkSpaceMargin = 300 * 1024 * 1024;

@immutable
class BulkDownloadState {
  const BulkDownloadState({
    this.active = false,
    this.total = 0,
    this.done = 0,
    this.failed = 0,
    this.currentId,
    this.wait = BulkWait.none,
  });

  /// «تحميل الكل» يعمل (أو ينتظر واي فاي/اتصالاً)
  final bool active;

  /// عدد الدروس التي كانت باقية عند البدء
  final int total;
  final int done;
  final int failed;
  final int? currentId;
  final BulkWait wait;

  BulkDownloadState copyWith({
    bool? active,
    int? total,
    int? done,
    int? failed,
    int? Function()? currentId,
    BulkWait? wait,
  }) =>
      BulkDownloadState(
        active: active ?? this.active,
        total: total ?? this.total,
        done: done ?? this.done,
        failed: failed ?? this.failed,
        currentId: currentId != null ? currentId() : this.currentId,
        wait: wait ?? this.wait,
      );
}

final bulkDownloadProvider =
    StateNotifierProvider<BulkDownloadNotifier, BulkDownloadState>(
  BulkDownloadNotifier.new,
);

/// يحمّل الدروس الباقية واحداً تلو الآخر. يعمل والتطبيق مفتوح أو في الخلفية،
/// وإن أغلقه النظام يكمل من حيث توقف عند فتح التطبيق
class BulkDownloadNotifier extends StateNotifier<BulkDownloadState> {
  BulkDownloadNotifier(this._ref) : super(const BulkDownloadState());

  final Ref _ref;
  static const _activeKey = 'bulk_download_active';

  /// الفحص الدوري للشبكة أثناء الانتظار، وأثناء تحميل درس
  Timer? _timer;
  bool _running = false;

  /// دروس فشلت أو أوقفها المستخدم بيده في هذه الجولة: لا نعيدها فيها
  final Set<int> _skipped = {};

  /// أوقفنا الدرس الجاري لأن الواي فاي انقطع (لا المستخدم)
  bool _interruptedForWifi = false;

  DeviceService get _device => _ref.read(deviceServiceProvider);

  Future<void> start() async {
    if (state.active) return;
    _skipped.clear();
    await _ref.read(sharedPrefsProvider).setBool(_activeKey, true);
    final remaining = await _remaining();
    state = BulkDownloadState(active: true, total: remaining.length);
    unawaited(_run());
  }

  /// عند بدء التطبيق: يكمل جولة لم تنتهِ
  Future<void> resumeIfActive() async {
    if (state.active) return;
    if (_ref.read(sharedPrefsProvider).getBool(_activeKey) != true) return;
    final remaining = await _remaining();
    state = BulkDownloadState(active: true, total: remaining.length);
    unawaited(_run());
  }

  /// عاد التطبيق إلى الواجهة: لا ننتظر الفحص الدوري
  void retryNow() {
    if (state.active && state.wait != BulkWait.none) unawaited(_run());
  }

  Future<void> stop() async {
    _timer?.cancel();
    final current = state.currentId;
    state = const BulkDownloadState();
    await _ref.read(sharedPrefsProvider).setBool(_activeKey, false);
    if (current != null) {
      await _ref.read(downloadStatusProvider.notifier).cancelDownload(current);
    }
  }

  Future<List<LessonModel>> _remaining() async {
    // ننتظر حالات التحميل الأولى: تحميلها يمسح الذاكرة المؤقتة ويستبدل الحالات
    await _ref.read(lessonsProvider.future);
    final lessons = await ArchiveService.instance.loadLessons();
    final statuses = _ref.read(downloadStatusProvider);
    return lessons
        .where((l) =>
            statuses[l.id] != DownloadStatus.downloaded &&
            !_skipped.contains(l.id))
        .toList();
  }

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    _timer?.cancel();
    try {
      while (mounted && state.active) {
        final remaining = await _remaining();
        if (!mounted || !state.active) return;
        if (remaining.isEmpty) return _finish();

        final lesson = remaining.first;
        final bytesPerSecond = await DownloadManager.instance.bytesPerSecond({
          for (final l in remaining) l.id: l.duration,
        });
        final wait = bulkWaitFor(
          network: await _device.network(),
          wifiOnly: _ref.read(appSettingsProvider).downloadWifiOnly,
          freeBytes: await _device.freeBytes(),
          neededBytes: (lesson.duration * bytesPerSecond).round(),
        );
        if (!mounted || !state.active) return;
        if (wait != BulkWait.none) {
          state = state.copyWith(wait: wait, currentId: () => null);
          // لا مساحة: ينتظر حتى يفرّغ المستخدم ويعود للتطبيق، لا فحص دوري
          if (wait != BulkWait.space) {
            _timer = Timer(const Duration(seconds: 15), () => unawaited(_run()));
          }
          return;
        }

        state = state.copyWith(wait: BulkWait.none, currentId: () => lesson.id);
        await _download(lesson);
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _download(LessonModel lesson) async {
    final notifier = _ref.read(downloadStatusProvider.notifier);
    _interruptedForWifi = false;
    // انقطع الواي فاي أثناء التحميل: نوقف الدرس وننتظر بدل بيانات الجوال
    final watch = Timer.periodic(const Duration(seconds: 10), (_) async {
      if (!_ref.read(appSettingsProvider).downloadWifiOnly) return;
      if (await _device.network() == NetworkKind.metered) {
        _interruptedForWifi = true;
        await notifier.cancelDownload(lesson.id);
      }
    });
    try {
      await notifier.downloadLesson(lesson);
    } catch (e) {
      debugPrint('[Bulk] lesson ${lesson.id} failed: $e');
    } finally {
      watch.cancel();
    }
    if (!mounted || !state.active) return;

    final status = notifier.statusFor(lesson.id);
    if (status == DownloadStatus.downloaded) {
      state = state.copyWith(done: state.done + 1);
    } else if (status == DownloadStatus.error) {
      _skipped.add(lesson.id);
      state = state.copyWith(failed: state.failed + 1);
    } else if (!_interruptedForWifi) {
      // أوقفه المستخدم من حلقة الدرس نفسه: نتجاوزه في هذه الجولة
      _skipped.add(lesson.id);
    }
  }

  Future<void> _finish() async {
    _timer?.cancel();
    await _ref.read(sharedPrefsProvider).setBool(_activeKey, false);
    if (!mounted) return;
    state = state.copyWith(
      active: false,
      wait: BulkWait.none,
      currentId: () => null,
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
