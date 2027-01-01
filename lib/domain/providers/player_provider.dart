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
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart'
    show PlayerException, ProcessingState;
import 'package:shared_preferences/shared_preferences.dart';

enum PlayerStatus {
  idle,
  loading,
  playing,
  paused,

  /// أسكتته مكالمة أو نحوها، ويعود بانتهائها
  interrupted,
  error,
}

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

  /// يُسمع، أو سيُسمع وحده: يُوقف قبل أي صوت آخر
  bool get isActive => switch (status) {
        PlayerStatus.playing ||
        PlayerStatus.loading ||
        PlayerStatus.interrupted =>
          true,
        _ => false,
      };

  /// بلغ الدرس آخره
  bool get hasEnded => duration > Duration.zero && position >= duration;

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

class PlayerNotifier extends StateNotifier<PlayerState>
    implements PlayerCommands {
  PlayerNotifier(this._ref) : super(const PlayerState()) {
    _handler = _ref.read(audioHandlerProvider)..commands = this;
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
    _applySpeed(saved);
  }

  final Ref _ref;
  late final AppAudioHandler _handler;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<ProcessingState>? _completionSub;
  StreamSubscription<PlayerException>? _errorSub;
  StreamSubscription<bool>? _playingSub;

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

  /// حُمّل الدرس الحالي ولم ينقطع بعدها
  bool _loaded = false;

  /// ما يصل من المشغّل يخصّ الدرس الحالي. في غير ذلك يصل موضع الدرس السابق،
  /// أو صفر، أو آخر موضع بدأ منه، فلا يُعرض ولا يُحفظ
  bool get _live =>
      _loaded && _handler.player.processingState != ProcessingState.idle;

  /// رقم آخر طلب تشغيل أو إيقاف: الأحدث يُلغي درساً ما زال يُجهَّز
  int _request = 0;

  void _initListeners() {
    _positionSub = _handler.player.positionStream.listen((position) {
      if (!_live) return;
      state = state.copyWith(
        position: position,
        duration: _handler.player.duration,
        status: _liveStatus,
      );
      _maybeSaveProgress();
    });

    _completionSub = _handler.player.processingStateStream
        .where((s) => s == ProcessingState.completed)
        .listen((_) => _onLessonCompleted());

    // أخطاء أثناء التشغيل (انقطاع الشبكة مثلاً) — منذ just_audio 0.10 تأتي
    // من هنا لا من playbackEventStream، وبدونه يبقى المشغّل عالقاً بلا رسالة
    // وخطأ البدء نفسه يتولاه play
    _errorSub = _handler.player.errorStream.listen((e) {
      if (!_loaded) return;
      _flushListening();
      _saveCurrentProgress();
      _loaded = false;
      // أُوقف قبل أن يصل الخطأ: لا يُعاد، ويُحمَّل من موضعه عند «تشغيل»
      if (!_handler.player.playing) return;
      if (!_scheduleRetry()) _fail(_connectionLost);
    });

    // رفض أندرويد إعطاءه الصوت (أثناء مكالمة مثلاً)، فرجع عن التشغيل وحده
    _playingSub = _handler.player.playingStream.listen((_) {
      if (state.status == PlayerStatus.playing && !_handler.player.playing) {
        state = state.copyWith(status: PlayerStatus.paused);
      }
    });
  }

  PlayerStatus get _liveStatus => _handler.player.playing
      ? PlayerStatus.playing
      : state.status == PlayerStatus.interrupted
          ? PlayerStatus.interrupted
          : PlayerStatus.paused;

  /// الإشعار والخدمة يتبعان حال الدرس من لحظة اختياره، لا من أول صوته
  @override
  set state(PlayerState value) {
    final wasActive = state.isActive;
    super.state = value;
    if (value.isActive != wasActive) _handler.publish();
  }

  /// إيقافٌ يشمل درساً يُجهَّز ومحاولةً معلّقة، فلا يبدأ الصوت بعده وحده
  void _cancelStart() {
    _request++;
    _cancelRetry();
  }

  // ── إعادة المحاولة عند انقطاع البث ─────────────────────────────────────────

  /// فواصل المحاولات: نحو دقيقتين قبل أن يظهر الخطأ
  static const _retryDelays = [3, 5, 10, 15, 30, 60];
  int _retries = 0;
  Timer? _retryTimer;

  static const _connectionLost =
      'توقف التشغيل، تحقق من الاتصال بالإنترنت ثم أعد المحاولة';

  /// يجدول محاولة لدرس يُبث من الإنترنت. false: لا محاولة (ملف محلي أو نفدت)
  bool _scheduleRetry() {
    final lesson = state.currentLesson;
    if (lesson == null ||
        !_handler.isStreaming ||
        _retries >= _retryDelays.length) {
      return false;
    }
    final delay = Duration(seconds: _retryDelays[_retries++]);
    state = state.copyWith(
      status: PlayerStatus.loading,
      reconnecting: true,
    );
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () async {
      if (!mounted || !state.reconnecting) return;
      if (state.currentLesson?.id != lesson.id) return;
      // بلا اتصال إطلاقاً: لا فائدة من المحاولة الآن، ننتظر الفاصل التالي
      if (await _ref.read(deviceServiceProvider).network() ==
          NetworkKind.none) {
        if (!mounted || !state.reconnecting) return;
        if (!_scheduleRetry()) _fail(_connectionLost);
        return;
      }
      if (!mounted || !state.reconnecting) return;
      await play(lesson, startPosition: state.position, keepTrying: true);
    });
    return true;
  }

  void _cancelRetry() {
    _retryTimer?.cancel();
    _retryTimer = null;
    _retries = 0;
    if (state.reconnecting) state = state.copyWith(reconnecting: false);
  }

  /// يظهر الخطأ ويتوقف المشغّل. لولا إيقافه ظل «يعمل» عند just_audio، فعرضت
  /// السماعة والإشعار «إيقاف» لدرس لا يُسمع
  void _fail(String message) {
    _cancelStart();
    unawaited(_silence());
    state = state.copyWith(status: PlayerStatus.error, errorMessage: message);
  }

  /// انتهى الملف: نحفظه مكتملاً، ثم نشغّل التالي ما لم يمنع ذلك
  /// مؤقتُ «نهاية الدرس» أو إعدادُ التشغيل التلقائي
  Future<void> _onLessonCompleted() async {
    if (!_loaded) return;
    final request = _request;
    // أو نُقل إلى آخره وهو متوقف، فلا يبدأ ما بعده
    final listening = state.isActive;
    _flushListening();
    state = state.copyWith(position: state.duration);
    await _saveCurrentProgress();
    // أوقفه المستخدم أو اختار غيره في هذه اللحظة
    if (!mounted || request != _request) return;

    final sleep = _ref.read(sleepTimerProvider);
    if (sleep != null && sleep.endOfLesson) {
      _ref.read(sleepTimerProvider.notifier).cancel();
    } else if (listening && _ref.read(appSettingsProvider).autoplayNext) {
      final next = await _neighbour(1);
      if (!mounted || request != _request) return;
      // يبدأ وحده: انقطاع عابر لا يوقف الاستماع عند نهاية الدرس
      if (next != null) return play(next, keepTrying: true);
    }
    state = state.copyWith(status: PlayerStatus.paused);
    await _silence();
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
    // ما لم يُحمَّل لم يُسمع منه شيء، وموضعه المحفوظ صحيح
    if (lesson == null || !_loaded) return;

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

  /// الدرس المكتمل يُعاد من أوله (وإلا انتهى فوراً وقفز التشغيل التلقائي)
  Future<Duration> _savedPlace(LessonModel lesson) async {
    final saved = await DatabaseHelper.instance.getProgress(lesson.id);
    return saved == null || isProgressCompleted(saved)
        ? Duration.zero
        : Duration(seconds: saved.position);
  }

  /// [keepTrying]: بدأ وحده (بعد انقطاع أو مكالمة، أو بانتهاء الدرس الذي قبله)،
  /// فيُعاد إن تعذّر. أما ضغط المستخدم بلا اتصال فيظهر خطؤه فوراً
  Future<void> play(
    LessonModel lesson, {
    Duration? startPosition,
    bool keepTrying = false,
  }) async {
    // اختيار المستخدم يلغي أي محاولة معلّقة
    if (!keepTrying) _cancelRetry();
    final request = ++_request;
    _loaded = false;
    String? uri;
    try {
      final start = startPosition ?? await _savedPlace(lesson);
      if (request != _request) return;
      // الدرس وموضعه معاً، فلا يُنسب إليه موضع الذي قبله. وقبل التحميل: إن
      // تعذّر بقي الموضع، وبدأت منه المحاولة التالية
      state = state.copyWith(
        currentLesson: lesson,
        status: PlayerStatus.loading,
        position: start,
        duration: Duration(seconds: lesson.duration),
      );

      uri = await _resolveUri(lesson);
      if (request != _request) return;
      final from = state.position;
      await _handler.setLessonSource(
        lesson: lesson,
        uri: uri,
        startPosition: from,
      );
      if (request != _request) return;
      _loaded = true;
      _cancelRetry();
      // نُقل إلى آخره وهو منقطع: ينتهي قبل أن يُعرف أنه حُمّل
      if (_handler.player.processingState == ProcessingState.completed) {
        return _onLessonCompleted();
      }
      // غيّر المستخدم الموضع والدرس يُحمَّل
      if (state.position != from) unawaited(seek(state.position));
      state = state.copyWith(
        status: PlayerStatus.playing,
        // كما يقرؤها المشغّل من الملف، ومدة JSON قبل أن تُعرف
        duration:
            _handler.player.duration ?? Duration(seconds: lesson.duration),
        speed: _handler.player.speed,
      );
      _startPlayback();
    } catch (e) {
      debugPrint('[Player] lesson ${lesson.id} failed: $e');
      if (request != _request) return;
      if (keepTrying && _scheduleRetry()) return;
      _fail(
        uri == null || uri.startsWith('http')
            ? 'تعذّر تشغيل الدرس، تحقق من الاتصال بالإنترنت ثم أعد المحاولة'
            : 'تعذّر تشغيل الملف المحمّل، احذفه من «إدارة الدروس» في الإعدادات '
                'ثم حمّله من جديد',
      );
    }
  }

  @override
  Duration get position => state.position;

  @override
  bool get isActive => state.isActive;

  @override
  void interrupt({required bool temporary}) {
    if (!isActive) return;
    unawaited(
      _stopAs(temporary ? PlayerStatus.interrupted : PlayerStatus.paused),
    );
  }

  @override
  void endInterruption({required bool resume}) {
    // أوقفه المستخدم أثناءها، أو اختار غيره
    if (state.status != PlayerStatus.interrupted) return;
    unawaited(resume ? _resume(keepTrying: true) : pause());
  }

  @override
  Future<void> pause() => _stopAs(PlayerStatus.paused);

  Future<void> _stopAs(PlayerStatus status) async {
    _cancelStart();
    final silenced = _silence();
    state = state.copyWith(status: status);
    _flushListening();
    await _saveCurrentProgress();
    if (_loaded) await silenced;
  }

  /// يسري الأمر فوراً، أما ردّ أندرويد فيتأخر إلى أن ينتهي تحميل الدرس إن كان
  /// يُحمَّل، ويأتي خطأً إن أُلغي تحميله. فلا يُنتظر حينها
  Future<void> _order(Future<void> reply) =>
      reply.catchError((Object e) => debugPrint('[Player] $e'));

  Future<void> _silence() => _order(_handler.player.pause());

  /// «تشغيل»: من التطبيق، أو من الإشعار والسماعة
  @override
  Future<void> resume() => _resume();

  Future<void> _resume({bool keepTrying = false}) async {
    final lesson = state.currentLesson;
    // ما زال يُحمَّل: سيعمل وحده
    if (lesson == null || state.status == PlayerStatus.loading) return;
    // لم يُحمَّل، أو انقطع، أو أُغلق المشغّل: يُحمَّل من موضعه
    if (!_live) {
      return play(
        lesson,
        startPosition: state.position,
        keepTrying: keepTrying,
      );
    }
    // درس انتهى: «تشغيل» يعيده من البداية
    if (_handler.player.processingState == ProcessingState.completed) {
      // لا يُنتظر: بلا اتصال لا يجيب أندرويد
      unawaited(seek(Duration.zero));
    }
    state = state.copyWith(status: PlayerStatus.playing);
    _startPlayback();
  }

  /// يبدأ التشغيل دون انتظار: Future الخاص بـ just_audio لا يكتمل إلا عند
  /// الإيقاف أو الانتهاء. انتظاره كان يؤخّر ما بعده إلى لحظة الإيقاف، فيضع
  /// موضعَ بدء الجلسة (أو موضع درس سابق) مكان الموضع الحقيقي ويحفظه
  void _startPlayback() => unawaited(_order(_handler.player.play()));

  /// في درس لم يُحمَّل بعد، أو توقف بخطأ: هو الموضع الذي يبدأ منه
  @override
  Future<void> seek(Duration position) async {
    state = state.copyWith(
      position: position,
      errorMessage: state.errorMessage,
    );
    if (_live) await _handler.player.seek(position);
  }

  Future<void> setSpeed(double speed) async {
    _applySpeed(speed);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_speedKey, speed);
  }

  void _applySpeed(double speed) {
    unawaited(_order(_handler.setSpeed(speed)));
    state = state.copyWith(speed: speed, errorMessage: state.errorMessage);
  }

  /// يستخدمه مؤقت النوم لخفض الصوت تدريجياً قبل الإيقاف
  Future<void> setVolume(double volume) =>
      _order(_handler.player.setVolume(volume.clamp(0.0, 1.0)));

  @override
  Future<void> skipForward30() => _skip(const Duration(seconds: 30));

  @override
  Future<void> skipBackward30() => _skip(const Duration(seconds: -30));

  Future<void> _skip(Duration step) {
    final target = state.position + step;
    if (target.isNegative) return seek(Duration.zero);
    return seek(target > state.duration ? state.duration : target);
  }

  /// الدرس المجاور للحالي (1 التالي، -1 السابق)، أو null عند الطرفين
  Future<LessonModel?> _neighbour(int step) async {
    final current = state.currentLesson;
    if (current == null) return null;
    final lessons = await ArchiveService.instance.loadLessons();
    final index = lessons.indexWhere((l) => l.id == current.id) + step;
    if (index < 0 || index >= lessons.length) return null;
    return lessons[index];
  }

  @override
  Future<void> playNext() async {
    final next = await _neighbour(1);
    if (next != null) await play(next);
  }

  @override
  Future<void> playPrevious() async {
    final previous = await _neighbour(-1);
    if (previous != null) await play(previous);
  }

  Future<void> togglePlayPause() async {
    if (state.reconnecting) {
      // أوقفه المستخدم أثناء إعادة المحاولة: يتوقف، ويعيد الضغطُ التالي المحاولة
      _fail(_connectionLost);
    } else if (state.status == PlayerStatus.playing) {
      await pause();
    } else {
      await resume();
    }
  }

  @override
  void dispose() {
    _handler.commands = null;
    _positionSub?.cancel();
    _completionSub?.cancel();
    _errorSub?.cancel();
    _playingSub?.cancel();
    _retryTimer?.cancel();
    _listenTicker?.cancel();
    _flushListening();
    _saveCurrentProgress();
    super.dispose();
  }
}
