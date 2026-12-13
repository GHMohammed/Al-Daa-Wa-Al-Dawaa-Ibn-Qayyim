import 'dart:async';

import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';
import 'package:al_daa_wal_dawaa/data/models/lesson_model.dart';
import 'package:al_daa_wal_dawaa/data/services/device_service.dart';
import 'package:al_daa_wal_dawaa/data/services/lesson_artwork.dart';
import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

/// معالج الصوت للتشغيل في الخلفية مع just_audio
class AppAudioHandler extends BaseAudioHandler with SeekHandler {
  AppAudioHandler() {
    _playbackEventSub = _player.playbackEventStream.listen((event) {
      playbackState.add(_transformEvent(event));
    });
    _positionSub = _player.positionStream.listen((_) {
      playbackState.add(_transformEvent(_player.playbackEvent));
    });
    // قفل الواي فاي ما دام درس من الإنترنت يُشغَّل، فلا ينام والشاشة مطفأة
    _wifiLockSub = _player.playingStream.listen((_) => _syncWifiLock());
  }

  /// مخزن أكبر للبث: دقيقة على الأقل وحتى خمس، فلا يقطع ضعفُ الشبكة العابر
  /// الدرسَ (خمس دقائق من هذه الملفات نحو 3.5 م.ب)
  final AudioPlayer _player = AudioPlayer(
    audioLoadConfiguration: const AudioLoadConfiguration(
      androidLoadControl: AndroidLoadControl(
        minBufferDuration: Duration(minutes: 1),
        maxBufferDuration: Duration(minutes: 5),
        prioritizeTimeOverSizeThresholds: true,
      ),
    ),
  );
  StreamSubscription<bool>? _wifiLockSub;

  /// الدرس الحالي يُبث من الإنترنت (لا من ملف محمّل)
  bool _streaming = false;
  bool get isStreaming => _streaming;
  bool _wifiLocked = false;

  void _syncWifiLock() {
    final want = _streaming && _player.playing;
    if (want == _wifiLocked) return;
    _wifiLocked = want;
    unawaited(const DeviceService().setWifiLock(want));
  }
  StreamSubscription<PlaybackEvent>? _playbackEventSub;
  StreamSubscription<Duration>? _positionSub;
  LessonModel? _currentLesson;

  LessonModel? get currentLesson => _currentLesson;
  AudioPlayer get player => _player;

  PlaybackState _transformEvent(PlaybackEvent event) {
    return PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (_player.playing) MediaControl.pause else MediaControl.play,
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
      processingState: const {
        ProcessingState.idle: AudioProcessingState.idle,
        ProcessingState.loading: AudioProcessingState.loading,
        ProcessingState.buffering: AudioProcessingState.buffering,
        ProcessingState.ready: AudioProcessingState.ready,
        ProcessingState.completed: AudioProcessingState.completed,
      }[_player.processingState]!,
      playing: _player.playing,
      updatePosition: _player.position,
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
    _currentLesson = lesson;
    final item = MediaItem(
      id: lesson.id.toString(),
      title: lesson.title,
      artist: AppConstants.sheikhName,
      duration: Duration(seconds: lesson.duration),
      artUri: await LessonArtwork.uriFor(lesson.id),
    );
    mediaItem.add(item);

    _streaming = uri.startsWith('http');
    _syncWifiLock();
    final source = _streaming
        ? AudioSource.uri(Uri.parse(uri))
        : AudioSource.file(uri);

    final realDuration = await _player.setAudioSource(
      source,
      initialPosition: startPosition ?? Duration.zero,
    );
    // مدة JSON تقديرية — نستبدلها بالمدة الحقيقية في الإشعار حين تُعرف
    if (realDuration != null) {
      mediaItem.add(item.copyWith(duration: realDuration));
    }
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  Future<void> skipForward30() async {
    final target = _player.position + const Duration(seconds: 30);
    final max = _player.duration ?? Duration.zero;
    await seek(target > max ? max : target);
  }

  Future<void> skipBackward30() async {
    final target = _player.position - const Duration(seconds: 30);
    await seek(target.isNegative ? Duration.zero : target);
  }

  /// أزرار التالي/السابق من الإشعار — يعيّنها PlayerNotifier لأن قائمة الدروس عنده
  Future<void> Function()? onSkipToNext;
  Future<void> Function()? onSkipToPrevious;

  @override
  Future<void> skipToNext() async => onSkipToNext?.call();

  @override
  Future<void> skipToPrevious() async => onSkipToPrevious?.call();

  @override
  Future<void> fastForward() => skipForward30();

  @override
  Future<void> rewind() => skipBackward30();

  /// يوقف المشغّل فعلياً ثم يُعلم audio_service لإنهاء الخدمة والإشعار
  @override
  Future<void> stop() async {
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
    await _wifiLockSub?.cancel();
    await _player.dispose();
  }
}
