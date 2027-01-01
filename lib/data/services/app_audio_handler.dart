import 'dart:async';

import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';
import 'package:al_daa_wal_dawaa/data/models/lesson_model.dart';
import 'package:al_daa_wal_dawaa/data/services/device_service.dart';
import 'package:al_daa_wal_dawaa/data/services/lesson_artwork.dart';
import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// أوامر الإشعار وشاشة القفل والسماعة، وما تقطعه المكالمات. ينفّذها
/// PlayerNotifier: هو من يعرف هل حُمّل الدرس، وأين توقف، وما الذي قبله وبعده
abstract interface class PlayerCommands {
  /// موضع الدرس، ولو انقطع أو لم يُحمَّل بعد
  Duration get position;

  /// يُسمع، أو سيُسمع وحده: حين يُحمَّل، أو يعود الاتصال، أو تنتهي المكالمة
  bool get isActive;

  Future<void> resume();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> skipForward30();
  Future<void> skipBackward30();
  Future<void> playNext();
  Future<void> playPrevious();

  /// نُزعت السماعة، أو أخذ الصوتَ غيرُنا. [temporary]: مكالمة أو نحوها، وسيعود
  /// بانتهائها
  void interrupt({required bool temporary});
  void endInterruption({required bool resume});
}

/// معالج الصوت للتشغيل في الخلفية مع just_audio
class AppAudioHandler extends BaseAudioHandler with SeekHandler {
  AppAudioHandler({Future<AudioSession>? session}) {
    _playbackEventSub = _player.playbackEventStream.listen((_) => publish());
    _positionSub = _player.positionStream.listen((_) => publish());
    unawaited((session ?? AudioSession.instance).then(_followSession));
  }

  /// المكالمات ونزع السماعة. لا نتركها لـ just_audio: هو لا يوقف درساً يُحمَّل،
  /// ويعيد الصوت بانتهاء المكالمة ولو أوقفه المستخدم أثناءها
  void _followSession(AudioSession session) {
    _noisySub = session.becomingNoisyEventStream
        .listen((_) => commands?.interrupt(temporary: false));
    _interruptionSub = session.interruptionEventStream.listen((event) {
      final temporary = event.type == AudioInterruptionType.pause;
      // تنبيه قصير: يخفض النظامُ الصوت ثم يعيده
      if (event.type == AudioInterruptionType.duck) return;
      if (event.begin) {
        commands?.interrupt(
          // لا يُعرف على iOS إلا عند انتهائها
          temporary: temporary || defaultTargetPlatform == TargetPlatform.iOS,
        );
      } else {
        commands?.endInterruption(resume: temporary);
      }
    });
  }

  StreamSubscription<void>? _noisySub;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;

  /// مخزن أكبر للبث: دقيقة على الأقل وحتى خمس، فلا يقطع ضعفُ الشبكة العابر
  /// الدرسَ (خمس دقائق من هذه الملفات نحو 3.5 م.ب)
  final AudioPlayer _player = AudioPlayer(
    handleInterruptions: false,
    audioLoadConfiguration: const AudioLoadConfiguration(
      androidLoadControl: AndroidLoadControl(
        minBufferDuration: Duration(minutes: 1),
        maxBufferDuration: Duration(minutes: 5),
        prioritizeTimeOverSizeThresholds: true,
      ),
    ),
  );

  /// الدرس الحالي يُبث من الإنترنت (لا من ملف محمّل)
  bool _streaming = false;
  bool get isStreaming => _streaming;
  bool _wifiLocked = false;

  /// قفل الواي فاي ما دام درس من الإنترنت يعمل، فلا ينام والشاشة مطفأة
  void _syncWifiLock() {
    final want = _streaming && _active;
    if (want == _wifiLocked) return;
    _wifiLocked = want;
    unawaited(const DeviceService().setWifiLock(want));
  }

  StreamSubscription<PlaybackEvent>? _playbackEventSub;
  StreamSubscription<Duration>? _positionSub;

  /// null قبل أول درس، وبعد الإيقاف التام
  LessonModel? _currentLesson;

  LessonModel? get currentLesson => _currentLesson;
  AudioPlayer get player => _player;

  PlayerCommands? commands;

  /// رقم آخر طلب تحميل: الأحدث يُلغي ما قبله
  int _request = 0;

  /// الطلب الذي يُحمَّل الآن، وإغلاقُ المشغّل إن كان يُغلق
  int? _loading;
  Future<void>? _closing;

  /// الدرس يعمل أو سيعمل وحده. تبقى الخدمة في المقدمة ما دام كذلك: يمنع
  /// أندرويد 12+ دخولها إليها والتطبيق في الخلفية، فلا يبدأ درس أُقفلت الشاشة
  /// وهو يُحمَّل، ولا يعود درس بعد مكالمة
  bool get _active => _currentLesson != null && (commands?.isActive ?? false);

  /// يُبلّغ الإشعارَ وشاشة القفل بحال الدرس
  void publish() {
    playbackState.add(_currentState());
    _syncWifiLock();
  }

  PlaybackState _currentState() {
    final state = _player.processingState;
    // درس يُحمَّل، أو انقطع بثّه أو تعذّر: يبقى إشعاره وأزرار شاشة القفل عند
    // موضعه، لتُعاد المحاولة منها. «خامل» يُغلقها، فلا يُرسل إلا بلا درس
    final absent = _currentLesson != null &&
        (state == ProcessingState.idle || state == ProcessingState.loading);
    return PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (_active) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
        MediaControl.rewind,
        MediaControl.fastForward,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: switch (state) {
        ProcessingState.idle when absent =>
          _active ? AudioProcessingState.loading : AudioProcessingState.ready,
        ProcessingState.idle => AudioProcessingState.idle,
        ProcessingState.loading => AudioProcessingState.loading,
        ProcessingState.buffering => AudioProcessingState.buffering,
        // ينتظر انتهاء المكالمة: «جاهز» تقدّم موضعه على شاشة القفل وهو متوقف
        ProcessingState.ready when _active && !_player.playing =>
          AudioProcessingState.buffering,
        ProcessingState.ready => AudioProcessingState.ready,
        ProcessingState.completed => AudioProcessingState.completed,
      },
      playing: _active,
      updatePosition:
          absent ? commands?.position ?? Duration.zero : _player.position,
      bufferedPosition: _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: 0,
    );
  }

  Future<void> setLessonSource({
    required LessonModel lesson,
    required String uri,
    Duration? startPosition,
  }) async {
    final request = ++_request;
    final item = MediaItem(
      id: lesson.id.toString(),
      title: lesson.title,
      artist: AppConstants.sheikhName,
      duration: Duration(seconds: lesson.duration),
      artUri: await LessonArtwork.uriFor(lesson.id),
    );
    // طُلب غيره والغلاف يُرسم
    if (request != _request) return;
    _currentLesson = lesson;
    mediaItem.add(item);

    // درس قبله يُحمَّل: يُغلق المشغّل أولاً. لو طُلب منه هذا وهو يُفتح لذاك
    // لتعطّل، فلا يعمل بعدها درس حتى يُغلق التطبيق (just_audio 0.10.6)
    if (_loading != null || _closing != null) {
      await (_closing ??= _player.stop().whenComplete(() => _closing = null));
      if (request != _request) return;
    }
    _loading = request;

    _streaming = uri.startsWith('http');
    final source =
        _streaming ? AudioSource.uri(Uri.parse(uri)) : AudioSource.file(uri);

    try {
      final realDuration = await _player.setAudioSource(
        source,
        initialPosition: startPosition ?? Duration.zero,
      );
      // المدة كما يقرؤها المشغّل من الملف أدق من مدة JSON بأجزاء من الثانية
      if (realDuration != null) {
        mediaItem.add(item.copyWith(duration: realDuration));
      }
    } finally {
      if (_loading == request) _loading = null;
    }
  }

  @override
  Future<void> play() async => commands?.resume();

  @override
  Future<void> pause() async => commands?.pause();

  @override
  Future<void> seek(Duration position) async => commands?.seek(position);

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> skipToNext() async => commands?.playNext();

  @override
  Future<void> skipToPrevious() async => commands?.playPrevious();

  @override
  Future<void> fastForward() async => commands?.skipForward30();

  @override
  Future<void> rewind() async => commands?.skipBackward30();

  /// يوقف المشغّل فعلياً ثم يُعلم audio_service لإنهاء الخدمة والإشعار
  @override
  Future<void> stop() async {
    // يحفظ الموضع، ويلغي درساً يُحمَّل فلا يبدأ بعد إغلاق التطبيق
    _request++;
    await commands?.pause();
    _currentLesson = null;
    await _player.stop();
    await super.stop();
  }

  Future<void> stopPlayer() async {
    await _player.stop();
    _currentLesson = null;
    _streaming = false;
    _syncWifiLock();
  }

  @override
  Future<void> onTaskRemoved() async {
    await stop();
  }

  Future<void> dispose() async {
    await _playbackEventSub?.cancel();
    await _positionSub?.cancel();
    await _noisySub?.cancel();
    await _interruptionSub?.cancel();
    await _player.dispose();
  }
}
