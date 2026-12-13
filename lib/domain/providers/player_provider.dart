import 'dart:async';
import 'dart:io';

import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';
import 'package:al_daa_wal_dawaa/data/local/database_helper.dart';
import 'package:al_daa_wal_dawaa/data/local/download_manager.dart';
import 'package:al_daa_wal_dawaa/data/models/lesson_model.dart';
import 'package:al_daa_wal_dawaa/data/models/progress_model.dart';
import 'package:al_daa_wal_dawaa/data/remote/archive_service.dart';
import 'package:al_daa_wal_dawaa/data/services/app_audio_handler.dart';
import 'package:al_daa_wal_dawaa/data/services/device_service.dart';
import 'package:al_daa_wal_dawaa/domain/providers/download_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/listening_stats.dart';
import 'package:al_daa_wal_dawaa/domain/providers/progress_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/settings_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/sleep_timer_provider.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart'
    show PlayerException, ProcessingState;
import 'package:shared_preferences/shared_preferences.dart';

enum PlayerStatus { idle, loading, playing, paused, error }

class PlayerState {
  final LessonModel? currentLesson;
  final PlayerStatus status;
  final Duration position;
  final Duration duration;
  final double speed;
  final String? errorMessage;

  /// انقطع البث والمشغّل يعيد المحاولة تلقائياً
  final bool reconnecting;

  const PlayerState({
    this.currentLesson,
    this.status = PlayerStatus.idle,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.speed = 1.0,
    this.errorMessage,
    this.reconnecting = false,
  });

  bool get hasActiveLesson => currentLesson != null;

  PlayerState copyWith({
    LessonModel? currentLesson,
    PlayerStatus? status,
    Duration? position,
    Duration? duration,
    double? speed,
    String? errorMessage,
    bool? reconnecting,
  }) {
    return PlayerState(
      currentLesson: currentLesson ?? this.currentLesson,
      status: status ?? this.status,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      speed: speed ?? this.speed,
      errorMessage: errorMessage,
      reconnecting: reconnecting ?? this.reconnecting,
    );
  }
}

/// يُعيَّن من main بعد AudioService.init
final audioHandlerProvider = Provider<AppAudioHandler>(
  (ref) => throw UnimplementedError(
    'يجب تهيئة audioHandlerProvider من main عبر override',
  ),
);

final playerProvider =
    StateNotifierProvider<PlayerNotifier, PlayerState>((ref) {
  return PlayerNotifier(ref);
});

class PlayerNotifier extends StateNotifier<PlayerState> {
  PlayerNotifier(this._ref) : super(const PlayerState()) {
    _handler = _ref.read(audioHandlerProvider);
    _handler
      ..onSkipToNext = playNext
      ..onSkipToPrevious = playPrevious;
    _initListeners();
    _restoreSpeed();
    _listenTicker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  static const _speedKey = 'playback_speed';

  /// السرعة المختارة سابقاً تُطبّق على كل الدروس حتى يغيّرها المستخدم
  Future<void> _restoreSpeed() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getDouble(_speedKey);
    if (saved == null || !mounted) return;
    await _handler.setSpeed(saved);
    state = state.copyWith(speed: saved);
  }

  final Ref _ref;
  late final AppAudioHandler _handler;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<PlaybackState>? _playbackSub;
  StreamSubscription<ProcessingState>? _completionSub;
  StreamSubscription<PlayerException>? _errorSub;

  /// ثوانٍ استُمع إليها فعلاً (وقت حقيقي) ولم تُحفظ في السجل اليومي بعد
  Timer? _listenTicker;
  int _pendingListen = 0;

  void _tick() {
    // توقف من أي مكان (الإشعار، نهاية الدرس، انتظار التحميل…): نحفظ ما تجمّع.
    // just_audio يُبقي playing صحيحاً بعد انتهاء الملف، فنشترط ready أيضاً
    final player = _handler.player;
    if (!player.playing || player.processingState != ProcessingState.ready) {
      return _flushListening();
    }
    if (++_pendingListen >= 30) _flushListening();
  }

  void _flushListening() {
    if (_pendingListen == 0) return;
    final seconds = _pendingListen;
    _pendingListen = 0;
    _ref.read(listeningLogProvider.notifier).add(seconds);
  }

  DateTime _lastSave = DateTime.now();

  void _initListeners() {
    _positionSub = _handler.player.positionStream.listen((position) {
      final duration = _handler.player.duration ?? state.duration;
      state = state.copyWith(
        position: position,
        duration: duration,
        status: _liveStatus(_handler.player.playing),
        errorMessage: _stickyError(_handler.player.playing),
      );
      _maybeSaveProgress();
    });

    _playbackSub = _handler.playbackState.listen((playbackState) {
      if (state.currentLesson == null) return;
      final playing = playbackState.playing;
      // عاد البث فعلاً: تنتهي إعادة المحاولة ويبدأ عدّها من جديد عند انقطاع لاحق
      if (playing &&
          playbackState.processingState == AudioProcessingState.ready) {
        _retries = 0;
        if (state.reconnecting) state = state.copyWith(reconnecting: false);
      }
      state = state.copyWith(
        status: _liveStatus(playing),
        position: playbackState.updatePosition,
        errorMessage: _stickyError(playing),
      );
    });

    _completionSub = _handler.player.processingStateStream
        .where((s) => s == ProcessingState.completed)
        .listen((_) => _onLessonCompleted());

    // أخطاء أثناء التشغيل (انقطاع الشبكة مثلاً) — منذ just_audio 0.10 تأتي
    // من هنا لا من playbackEventStream، وبدونه يبقى المشغّل عالقاً بلا رسالة
    _errorSub = _handler.player.errorStream.listen((e) {
      if (state.currentLesson == null) return;
      _flushListening();
      _saveCurrentProgress();
      if (_scheduleRetry()) return;
      state = state.copyWith(
        status: PlayerStatus.error,
        errorMessage: 'توقف التشغيل، تحقق من الاتصال بالإنترنت ثم أعد المحاولة',
      );
    });
  }

  /// الخطأ يبقى ظاهراً حتى يعود التشغيل فعلاً، فلا يمحوه تحديث موضع عابر.
  /// وأثناء إعادة المحاولة يبقى «جارٍ التحميل» (just_audio يُبقي playing صحيحاً)
  PlayerStatus _liveStatus(bool playing) => state.reconnecting
      ? PlayerStatus.loading
      : playing
          ? PlayerStatus.playing
          : state.status == PlayerStatus.error
              ? PlayerStatus.error
              : PlayerStatus.paused;

  // ── إعادة المحاولة عند انقطاع البث ─────────────────────────────────────────

  /// فواصل المحاولات: نحو دقيقتين قبل أن يظهر الخطأ
  static const _retryDelays = [3, 5, 10, 15, 30, 60];
  int _retries = 0;
  Timer? _retryTimer;

  /// يجدول محاولة لدرس يُبث من الإنترنت. false: لا محاولة (ملف محلي أو نفدت)
  bool _scheduleRetry() {
    final lesson = state.currentLesson;
    if (lesson == null ||
        !_handler.isStreaming ||
        _retries >= _retryDelays.length) {
      _cancelRetry();
      return false;
    }
    final delay = Duration(seconds: _retryDelays[_retries++]);
    final position = state.position;
    state = state.copyWith(
      status: PlayerStatus.loading,
      reconnecting: true,
    );
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () async {
      if (!mounted || !state.reconnecting) return;
      if (state.currentLesson?.id != lesson.id) return;
      // بلا اتصال إطلاقاً: لا فائدة من المحاولة الآن، ننتظر الفاصل التالي
      if (await _ref.read(deviceServiceProvider).network() == NetworkKind.none) {
        if (mounted && state.reconnecting && !_scheduleRetry()) _giveUp();
        return;
      }
      if (!mounted || !state.reconnecting) return;
      await play(lesson, startPosition: position, retrying: true);
    });
    return true;
  }

  void _cancelRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _retries = 0;
    if (state.reconnecting) state = state.copyWith(reconnecting: false);
  }

  void _giveUp() {
    _cancelRetry();
    state = state.copyWith(
      status: PlayerStatus.error,
      errorMessage: 'توقف التشغيل، تحقق من الاتصال بالإنترنت ثم أعد المحاولة',
    );
  }

  String? _stickyError(bool playing) =>
      !playing && state.status == PlayerStatus.error
          ? state.errorMessage
          : null;

  /// انتهى الملف: نحفظه مكتملاً، ثم نشغّل التالي ما لم يمنع ذلك
  /// مؤقتُ «نهاية الدرس» أو إعدادُ التشغيل التلقائي
  Future<void> _onLessonCompleted() async {
    if (state.currentLesson == null) return;
    _flushListening();
    state = state.copyWith(position: state.duration);
    await _saveCurrentProgress();
    if (!mounted) return;

    final sleep = _ref.read(sleepTimerProvider);
    if (sleep != null && sleep.endOfLesson) {
      _ref.read(sleepTimerProvider.notifier).cancel();
    } else if (_ref.read(appSettingsProvider).autoplayNext) {
      final next = await _neighbour(1);
      if (next != null && mounted) return play(next);
    }
    await _handler.pause();
    if (mounted) state = state.copyWith(status: PlayerStatus.paused);
  }

  void _maybeSaveProgress() {
    final now = DateTime.now();
    if (now.difference(_lastSave).inSeconds >=
        AppConstants.positionSaveIntervalSeconds) {
      _lastSave = now;
      _saveCurrentProgress();
    }
  }

  Future<void> _saveCurrentProgress() async {
    final lesson = state.currentLesson;
    if (lesson == null) return;

    final position = state.position.inSeconds;
    final total = state.duration.inSeconds > 0
        ? state.duration.inSeconds
        : lesson.duration;
    // الإكمال لا يُسحب: إعادة الاستماع لدرس مكتمل من أوله تُبقيه مكتملاً
    final previous = _ref.read(progressMapProvider)[lesson.id];
    final completed = (previous != null && isProgressCompleted(previous)) ||
        AppConstants.isLessonCompleted(position, total);

    final progress = ProgressModel(
      lessonId: lesson.id,
      position: position,
      totalDuration: total,
      completed: completed,
      lastPlayed: DateTime.now(),
    );
    await DatabaseHelper.instance.saveProgress(progress);
    // نحدّث progressMapProvider فقط — invalidate(lessonsProvider) كان يُعيد
    // بناء القائمة الكاملة ويُفقد موضع التمرير
    if (mounted) _ref.read(progressMapProvider.notifier).update(progress);
  }

  Future<String> _resolveUri(LessonModel lesson) async {
    final local = await DatabaseHelper.instance.getDownloadPath(lesson.id);
    if (local != null && local.isNotEmpty) {
      if (await File(local).exists()) return local;
      // الملف حُذف من الجهاز — ننظّف السجل ونرجع للبث
      await DatabaseHelper.instance.deleteDownload(lesson.id);
      _ref
          .read(downloadStatusProvider.notifier)
          .setStatus(lesson.id, DownloadStatus.notDownloaded);
    }
    // نفس صيغة التحميل حتى لا تعترض صفحة تأكيد Google Drive البث
    return DownloadManager.normalizeDownloadUrl(lesson.fileUrl);
  }

  Future<void> play(
    LessonModel lesson, {
    Duration? startPosition,
    bool retrying = false,
  }) async {
    // اختيار المستخدم (لا إعادة محاولة) يلغي أي محاولة معلّقة
    if (!retrying) _cancelRetry();
    try {
      state = state.copyWith(
        currentLesson: lesson,
        status: PlayerStatus.loading,
        errorMessage: null,
      );

      final saved = await DatabaseHelper.instance.getProgress(lesson.id);
      // الدرس المكتمل يُعاد من أوله (وإلا انتهى فوراً وقفز التشغيل التلقائي)
      final start = startPosition ??
          (saved != null && !isProgressCompleted(saved)
              ? Duration(seconds: saved.position)
              : Duration.zero);

      final uri = await _resolveUri(lesson);
      await _handler.setLessonSource(
        lesson: lesson,
        uri: uri,
        startPosition: start,
      );
      state = state.copyWith(
        status: PlayerStatus.playing,
        // المدة الحقيقية من الملف؛ مدة JSON تقديرية فقط
        duration:
            _handler.player.duration ?? Duration(seconds: lesson.duration),
        position: start,
        speed: _handler.player.speed,
      );
      _startPlayback();
    } catch (e) {
      // محاولة لم تنجح (الاتصال لم يعد بعد): أخرى ما بقيت محاولات.
      // أما ضغط المستخدم بلا اتصال فيظهر خطؤه فوراً
      if (retrying) {
        if (!_scheduleRetry()) _giveUp();
        return;
      }
      state = state.copyWith(
        status: PlayerStatus.error,
        errorMessage: 'تعذّر تشغيل الدرس: $e',
      );
    }
  }

  Future<void> pause() async {
    _cancelRetry();
    await _handler.pause();
    _flushListening();
    await _saveCurrentProgress();
    state = state.copyWith(status: PlayerStatus.paused);
  }

  Future<void> resume() async {
    // درس انتهى: «تشغيل» يعيده من البداية
    if (_handler.player.processingState == ProcessingState.completed) {
      await _handler.seek(Duration.zero);
    }
    state = state.copyWith(status: PlayerStatus.playing);
    _startPlayback();
  }

  /// يبدأ التشغيل دون انتظار: Future الخاص بـ just_audio لا يكتمل إلا عند
  /// الإيقاف أو الانتهاء. انتظاره كان يؤخّر ما بعده إلى لحظة الإيقاف، فيضع
  /// موضعَ بدء الجلسة (أو موضع درس سابق) مكان الموضع الحقيقي ويحفظه
  void _startPlayback() {
    unawaited(
      _handler.play().catchError(
        (Object e) => debugPrint('[Player] play: $e'),
      ),
    );
  }

  Future<void> seek(Duration position) async {
    await _handler.seek(position);
    state = state.copyWith(position: position);
  }

  Future<void> setSpeed(double speed) async {
    await _handler.setSpeed(speed);
    state = state.copyWith(speed: speed);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_speedKey, speed);
  }

  /// يستخدمه مؤقت النوم لخفض الصوت تدريجياً قبل الإيقاف
  Future<void> setVolume(double volume) =>
      _handler.player.setVolume(volume.clamp(0.0, 1.0));

  Future<void> skipForward30() => _handler.skipForward30();

  Future<void> skipBackward30() => _handler.skipBackward30();

  /// الدرس المجاور للحالي (1 التالي، -1 السابق)، أو null عند الطرفين
  Future<LessonModel?> _neighbour(int step) async {
    final current = state.currentLesson;
    if (current == null) return null;
    final lessons = await ArchiveService.instance.loadLessons();
    final index = lessons.indexWhere((l) => l.id == current.id) + step;
    if (index < 0 || index >= lessons.length) return null;
    return lessons[index];
  }

  Future<void> playNext() async {
    final next = await _neighbour(1);
    if (next != null) await play(next);
  }

  Future<void> playPrevious() async {
    final previous = await _neighbour(-1);
    if (previous != null) await play(previous);
  }

  Future<void> togglePlayPause() async {
    if (state.reconnecting) {
      // أوقفه المستخدم أثناء إعادة المحاولة: يتوقف، ويعيد الضغطُ التالي المحاولة
      _cancelRetry();
      await _handler.pause();
      state = state.copyWith(
        status: PlayerStatus.error,
        errorMessage: 'توقف التشغيل، تحقق من الاتصال بالإنترنت ثم أعد المحاولة',
      );
    } else if (state.status == PlayerStatus.playing) {
      await pause();
    } else if (state.status == PlayerStatus.paused) {
      await resume();
    } else if (state.status == PlayerStatus.error) {
      // إعادة المحاولة من آخر موضع محفوظ
      final lesson = state.currentLesson;
      if (lesson != null) await play(lesson, startPosition: state.position);
    }
  }

  @override
  void dispose() {
    _handler
      ..onSkipToNext = null
      ..onSkipToPrevious = null;
    _positionSub?.cancel();
    _playbackSub?.cancel();
    _completionSub?.cancel();
    _errorSub?.cancel();
    _retryTimer?.cancel();
    _listenTicker?.cancel();
    _flushListening();
    _saveCurrentProgress();
    super.dispose();
  }
}
