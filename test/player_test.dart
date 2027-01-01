import 'dart:async';
import 'dart:io';

import 'package:al_daa_wal_dawaa/data/local/database_helper.dart';
import 'package:al_daa_wal_dawaa/data/models/progress_model.dart';
import 'package:al_daa_wal_dawaa/data/services/app_audio_handler.dart';
import 'package:al_daa_wal_dawaa/data/services/device_service.dart';
import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/settings_provider.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' show ProcessingState;
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_audio_platform.dart';
import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(useTempDatabase);

  late FakeAudioPlatform audio;
  late FakeAudioSession system;
  late AppAudioHandler handler;
  late ProviderContainer container;
  PlayerState state() => container.read(playerProvider);
  PlayerNotifier player() => container.read(playerProvider.notifier);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    audio = FakeAudioPlatform();
    system = FakeAudioSession();
    handler = AppAudioHandler(session: Future.value(system));
    container = ProviderContainer(
      overrides: [
        audioHandlerProvider.overrideWithValue(handler),
        deviceServiceProvider.overrideWithValue(const FakeDevice()),
        sharedPrefsProvider.overrideWithValue(prefs),
      ],
    );
    // لا تُغلق الحاوية: المشغّل في التطبيق يبقى ما بقي التطبيق
    addTearDown(() => player().pause());
  });

  const left = Duration(minutes: 24, seconds: 10);
  const elsewhere = Duration(minutes: 20);

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  /// رسم غلاف الدرس يطول [time]
  void slowArtwork(Future<Object?> Function() time) {
    const folders = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
      ..setMockMethodCallHandler(folders, (_) => time());
    addTearDown(() => messenger.setMockMethodCallHandler(folders, null));
  }

  Future<void> leaveAt(int lessonId, Duration position) =>
      DatabaseHelper.instance.saveProgress(
        ProgressModel(
          lessonId: lessonId,
          position: position.inSeconds,
          totalDuration: 3259,
          completed: false,
          lastPlayed: DateTime(2026, 12, 31),
        ),
      );

  Future<Duration> savedPlace(int lessonId) async {
    // الحفظ لا يُنتظر في المشغّل
    await wait(100);
    final saved = await DatabaseHelper.instance.getProgress(lessonId);
    return Duration(seconds: saved!.position);
  }

  void expectStopped() {
    expect(state().status, isNot(PlayerStatus.playing));
    expect(state().status, isNot(PlayerStatus.loading));
    expect(handler.player.playing, isFalse);
    // وإلا بقيت خدمته في المقدمة، وزرّ إشعاره «إيقاف»
    expect(handler.playbackState.value.playing, isFalse);
  }

  /// هل بقيت الخدمة في المقدمة منذ الآن؟ يُقرأ بعدها. أندرويد 12+ يمنع عودتها
  /// إليها والتطبيق في الخلفية، فيصمت الدرس أو يُغلق التطبيق
  List<bool> watchForeground() {
    final seen = <bool>[];
    final sub = handler.playbackState.listen((s) => seen.add(s.playing));
    addTearDown(sub.cancel);
    return seen;
  }

  test('a lesson goes on from the place it was left at', () async {
    await leaveAt(7, left);
    await player().play(testLesson(7));
    expect(audio.starts, [left]);
    expect(state().status, PlayerStatus.playing);
    expect(state().position, left);
  });

  group('a lesson that cannot start, for lack of a connection,', () {
    setUp(() async {
      await leaveAt(7, left);
      audio.offline = true;
      await player().play(testLesson(7));
    });

    test('keeps the place it was left at', () async {
      expect(state().status, PlayerStatus.error);
      expect(state().position, left);
      expect(await savedPlace(7), left);
    });

    test('says so in plain Arabic', () {
      expect(
        state().errorMessage,
        'تعذّر تشغيل الدرس، تحقق من الاتصال بالإنترنت ثم أعد المحاولة',
      );
    });

    test('still says so after the headphones are unplugged', () async {
      system.unplugHeadphones();
      await wait(50);
      expect(state().status, PlayerStatus.error);
      expect(state().errorMessage, isNotNull);
    });

    test('still says so after a change of speed', () async {
      final message = state().errorMessage;
      await player().setSpeed(1.5);
      expect(state().speed, 1.5);
      expect(state().errorMessage, message);
    });

    test('starts from there at the first press once it is back', () async {
      audio.offline = false;
      await player().togglePlayPause();
      expect(audio.starts.last, left);
      expect(state().status, PlayerStatus.playing);
    });

    test('starts from there by the button in the notification too', () async {
      audio.offline = false;
      unawaited(handler.play());
      await wait(300);
      expect(audio.starts.last, left);
      expect(state().status, PlayerStatus.playing);
      expect(state().errorMessage, isNull);
    });

    test('is followed once it plays, even if paused in between', () async {
      // أوقفه مؤقت النوم
      await player().pause();
      audio.offline = false;
      await player().togglePlayPause();
      await wait(1200);
      expect(audio.starts.last, left);
      expect(state().status, PlayerStatus.playing);
      expect(state().position, greaterThan(left));
    });

    test('starts from a place picked before the next press', () async {
      audio.offline = false;
      await player().seek(elsewhere);
      await wait(300);
      expect(audio.starts, hasLength(1));
      expect(state().status, PlayerStatus.error);
      expect(state().errorMessage, isNotNull);
      expect(state().position, elsewhere);

      await player().togglePlayPause();
      expect(audio.starts.last, elsewhere);
      expect(state().status, PlayerStatus.playing);
    });

    test('skips from the place shown, from the notification too', () async {
      await handler.fastForward();
      expect(state().position, left + const Duration(seconds: 30));
      await player().skipBackward30();
      expect(state().position, left);
    });
  });

  test('a lesson that cannot start stops the one before it', () async {
    await player().play(testLesson(8));
    await wait(200);
    audio.offline = true;
    await player().play(testLesson(9));
    await wait(100);
    expect(state().status, PlayerStatus.error);
    // وإلا عرض الإشعار «إيقاف» لدرس لا يعمل
    expect(handler.playbackState.value.playing, isFalse);
  });

  test('a broken downloaded file is not blamed on the connection', () async {
    final folder = await Directory.systemTemp.createTemp('lesson');
    addTearDown(() => folder.delete(recursive: true));
    final file = await File('${folder.path}/9.mp3').writeAsString('تالف');
    await DatabaseHelper.instance.saveDownload(9, file.path);
    addTearDown(() => DatabaseHelper.instance.deleteDownload(9));

    audio.offline = true;
    await player().play(testLesson(9));
    expect(audio.uri, startsWith('file:'));
    expect(
      state().errorMessage,
      'تعذّر تشغيل الملف المحمّل، احذفه من «إدارة الدروس» في الإعدادات '
      'ثم حمّله من جديد',
    );
  });

  group('a lesson not heard yet is not marked as heard by the one before it',
      () {
    test('while it is being prepared', () async {
      // رسم غلاف الدرس التالي يطول، والدرس السابق ما زال يعمل
      slowArtwork(() => Future.delayed(const Duration(milliseconds: 1500)));
      // بعد ثانيتين يبلغ الدرس 90% فيُعدّ مكتملاً
      await leaveAt(5, const Duration(seconds: 2932));
      await player().play(testLesson(5));
      // الحفظ كل خمس ثوانٍ، فيقع موعده والدرس التالي يُجهَّز
      await wait(2800);

      final next = player().play(testLesson(6));
      await wait(1000);
      expect(state().currentLesson?.id, 6);
      expect(state().status, PlayerStatus.loading);
      expect(state().position, Duration.zero);
      await next;
      final saved = await DatabaseHelper.instance.getProgress(6);
      expect(saved?.completed ?? false, isFalse);
    });

    test('when paused the moment it is picked', () async {
      await leaveAt(10, const Duration(seconds: 3000));
      await player().play(testLesson(10));
      await wait(300);
      await Future.wait([player().play(testLesson(11)), player().pause()]);
      await wait(200);
      expect(await DatabaseHelper.instance.getProgress(11), isNull);
      if (state().currentLesson?.id == 11) {
        expect(state().position, Duration.zero);
      }
    });
  });

  group('of two lessons picked in a row, the last one plays', () {
    test('though the first is ready after it', () async {
      final waits = [300, 0];
      slowArtwork(() => wait(waits.removeAt(0)));
      final first = player().play(testLesson(6));
      await wait(100);
      await Future.wait([first, player().play(testLesson(7))]);
      expect(audio.uri, contains('id=lesson7'));
      expect(state().currentLesson?.id, 7);
      expect(state().status, PlayerStatus.playing);
    });

    test('though the player is still opening for the first', () async {
      audio.opening = const Duration(milliseconds: 200);
      final first = player().play(testLesson(6));
      await wait(100);
      await Future.wait([first, player().play(testLesson(7))]);
      expect(state().errorMessage, isNull);
      expect(audio.uri, contains('id=lesson7'));
      expect(state().status, PlayerStatus.playing);
    });

    // كان يتعطّل المشغّل بعدها، فلا يعمل درس حتى يُغلق التطبيق
    test('though several are picked while the player is opening', () async {
      // رسالة أولى تُرسل مرة واحدة في عمر التطبيق
      await player().play(testLesson(4));
      await handler.stop();

      audio.latency = const Duration(milliseconds: 200);
      unawaited(player().play(testLesson(5)));
      // فُتح، ولم يُطلب منه الدرس بعد
      await wait(300);
      unawaited(player().play(testLesson(6)));
      // فشل الأول، والمشغّل يُغلق
      await wait(200);
      unawaited(player().play(testLesson(7)));
      // ويُفتح من جديد
      await wait(200);
      unawaited(player().play(testLesson(8)));
      await wait(600);
      audio.latency = Duration.zero;
      await wait(600);
      expect(state().errorMessage, isNull);
      expect(audio.uri, contains('id=lesson8'));
      expect(state().status, PlayerStatus.playing);
    });

    test('without waiting for the first to load', () async {
      audio.loading = const Duration(seconds: 3);
      final first = player().play(testLesson(6));
      await wait(200);
      audio.loading = Duration.zero;
      await player().play(testLesson(7)).timeout(const Duration(seconds: 1));
      expect(audio.uri, contains('id=lesson7'));
      expect(state().status, PlayerStatus.playing);
      await first;
      expect(state().currentLesson?.id, 7);
      expect(state().status, PlayerStatus.playing);
    });
  });

  test('a place picked while the lesson loads is kept', () async {
    slowArtwork(() => wait(400));
    final start = player().play(testLesson(12));
    await wait(200);
    await player().seek(elsewhere);
    await start;
    await wait(300);
    expect(state().status, PlayerStatus.playing);
    expect(state().position, greaterThanOrEqualTo(elsewhere));
    expect(handler.player.position, greaterThanOrEqualTo(elsewhere));
  });

  test('a speed picked while a lesson loads is shown at once, and kept',
      () async {
    audio.loading = const Duration(seconds: 1);
    unawaited(player().play(testLesson(7)));
    await wait(200);
    unawaited(player().setSpeed(1.5));
    await wait(50);
    expect(state().speed, 1.5);

    // ثم اختير غيره، فأُلغي ما كان يُحمَّل
    await player().play(testLesson(8));
    expect(state().speed, 1.5);
    final saved = await SharedPreferences.getInstance();
    expect(saved.getDouble('playback_speed'), 1.5);
  });

  // مؤقت النوم ينتهي والدرس التالي يُحمَّل
  test('a lesson paused while it loads does not start', () async {
    await player().play(testLesson(5));
    slowArtwork(() => wait(600));
    final next = player().play(testLesson(6));
    await wait(200);
    await player().pause();
    await next;
    await wait(300);
    expect(state().currentLesson?.id, 6);
    expectStopped();
  });

  test('a lesson goes on from its place after the app was swiped away',
      () async {
    await leaveAt(7, left);
    await player().play(testLesson(7));
    await wait(2200);
    await handler.onTaskRemoved();
    expectStopped();
    final place = state().position;
    expect(place, greaterThan(left + const Duration(seconds: 1)));
    expect(await savedPlace(7), Duration(seconds: place.inSeconds));

    // أُعيد فتحه بلا اتصال، ثم عاد الاتصال
    audio.offline = true;
    await player().togglePlayPause();
    await wait(200);
    expect(state().position, place);
    audio.offline = false;
    await player().togglePlayPause();
    await wait(200);
    expect(audio.starts.last, place);
    expect(state().status, PlayerStatus.playing);
  });

  test('a lesson being prepared shows no notification after that', () async {
    slowArtwork(() => wait(300));
    final start = player().play(testLesson(7));
    await wait(100);
    await handler.onTaskRemoved();
    await start;
    await wait(300);
    expectStopped();
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.idle,
    );
  });

  test('a lesson that is loading does not start once the app is swiped away',
      () async {
    audio.loading = const Duration(milliseconds: 500);
    final start = player().play(testLesson(7));
    await wait(200);
    await handler.onTaskRemoved();
    await start;
    await wait(700);
    expectStopped();
    expect(state().errorMessage, isNull);
  });

  group('a lesson cut off midway', () {
    /// الموضع الذي بلغه الاستماع حين انقطع
    final cut = left + const Duration(seconds: 2);

    setUp(() async {
      await leaveAt(7, left);
      await player().play(testLesson(7));
      await wait(2200);
      audio.loseConnection();
      await wait(100);
      expect(state().status, PlayerStatus.loading);
      expect(state().reconnecting, isTrue);
    });

    test('keeps the place it reached', () async {
      expect(state().position, greaterThanOrEqualTo(cut));
      await player().pause();
      expect(state().position, greaterThanOrEqualTo(cut));
      expect(await savedPlace(7), greaterThanOrEqualTo(cut));
    });

    test('goes on by itself from there', () async {
      audio.offline = false;
      await wait(3200);
      expect(audio.starts, hasLength(2));
      expect(audio.starts.last, greaterThanOrEqualTo(cut));
      expect(state().status, PlayerStatus.playing);
      expect(state().reconnecting, isFalse);
      expect(await savedPlace(7), greaterThanOrEqualTo(cut));
    });

    // «خامل» يُغلق الخدمة وإشعارها وأزرار شاشة القفل، ولا تعود بعودة الاتصال
    test('keeps its notification meanwhile, at the place it reached', () {
      final shown = handler.playbackState.value;
      expect(shown.processingState, isNot(AudioProcessingState.idle));
      expect(shown.playing, isTrue);
      expect(shown.updatePosition, greaterThanOrEqualTo(cut));
    });

    test('can be tried again from its notification after giving up', () async {
      await player().togglePlayPause();
      await wait(100);
      expect(state().status, PlayerStatus.error);
      final shown = handler.playbackState.value;
      expect(shown.processingState, isNot(AudioProcessingState.idle));
      expect(shown.playing, isFalse);
      expect(shown.updatePosition, greaterThanOrEqualTo(cut));

      audio.offline = false;
      await handler.play();
      await wait(100);
      expect(state().status, PlayerStatus.playing);
      expect(audio.starts.last, greaterThanOrEqualTo(cut));
    });

    test('closes its notification if the app is swiped away after giving up',
        () async {
      await player().togglePlayPause();
      await wait(100);
      await handler.onTaskRemoved();
      // ولا يعيده تغييرٌ في المشغّل بعدها
      await player().setSpeed(1.25);
      await wait(100);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
    });

    test('goes on from a place picked meanwhile', () async {
      await player().seek(elsewhere);
      audio.offline = false;
      await wait(3200);
      expect(audio.starts.last, elsewhere);
      expect(state().status, PlayerStatus.playing);
    });

    test('is over if it was moved to its end meanwhile', () async {
      await player().seek(state().duration);
      audio.offline = false;
      await wait(3500);
      expect(state().currentLesson?.id, 8);
      expect(state().status, PlayerStatus.playing);
      expect(handler.player.processingState, ProcessingState.ready);
    });

    test('stays stopped if paused from the notification', () async {
      await handler.pause();
      audio.offline = false;
      await wait(3300);
      expectStopped();
      expect(audio.starts, hasLength(1));
      expect(state().position, greaterThanOrEqualTo(cut));
    });

    test('stays stopped if the headphones are unplugged', () async {
      system.unplugHeadphones();
      audio.offline = false;
      await wait(3300);
      expectStopped();
      expect(audio.starts, hasLength(1));
    });

    test('stays stopped if stopped while it loads again', () async {
      slowArtwork(() => wait(1000));
      audio.offline = false;
      await wait(3300);
      expect(state().reconnecting, isTrue);
      await player().togglePlayPause();
      await wait(1200);
      expectStopped();
    });

    test('stays stopped if the app is swiped away while it loads again',
        () async {
      audio
        ..offline = false
        ..loading = const Duration(seconds: 2);
      await wait(3300);
      expect(state().reconnecting, isTrue);
      await handler.onTaskRemoved().timeout(const Duration(seconds: 1));
      await wait(2300);
      expectStopped();
      expect(state().position, greaterThanOrEqualTo(cut));
    });

    test('goes on from there after a call that came meanwhile', () async {
      final foreground = watchForeground();
      system.callStarts();
      await wait(200);
      audio.offline = false;
      system.callEnds();
      await wait(1500);
      expect(state().status, PlayerStatus.playing);
      expect(audio.starts.last, greaterThanOrEqualTo(cut));
      expect(state().position, greaterThan(audio.starts.last));
      expect(foreground, isNot(contains(false)));
    });

    test('is tried again if still offline when a call ends', () async {
      system.callStarts();
      await wait(100);
      system.callEnds();
      await wait(200);
      expect(state().reconnecting, isTrue);
      audio.offline = false;
      await wait(3200);
      expect(state().status, PlayerStatus.playing);
      expect(audio.starts.last, greaterThanOrEqualTo(cut));
    });
  });

  group('a call', () {
    setUp(() async {
      await leaveAt(7, left);
      await player().play(testLesson(7));
      await wait(1200);
    });

    test('stops the lesson, and brings it back as it ends', () async {
      final foreground = watchForeground();
      system.callStarts();
      await wait(100);
      expect(handler.player.playing, isFalse);
      expect(state().status, isNot(PlayerStatus.playing));
      final place = state().position;
      expect(place, greaterThan(left));

      system.callEnds();
      await wait(300);
      expect(handler.player.playing, isTrue);
      expect(state().status, PlayerStatus.playing);
      expect(state().position, greaterThanOrEqualTo(place));
      expect(audio.starts, hasLength(1));
      expect(foreground, isNot(contains(false)));
    });

    test('shows the lesson waiting at its place meanwhile', () async {
      system.callStarts();
      await wait(100);
      final shown = handler.playbackState.value;
      // «يعمل» تجعل شاشة القفل تقدّم موضعه وهو متوقف
      expect(shown.processingState, AudioProcessingState.buffering);
      expect(shown.updatePosition, greaterThan(left));
    });

    // انتهى مؤقت النوم، أو أوقفه المستخدم من الإشعار
    test('does not bring back a lesson paused meanwhile', () async {
      system.callStarts();
      await wait(100);
      await handler.pause();
      await wait(50);
      expectStopped();
      system.callEnds();
      await wait(300);
      expectStopped();
    });

    test('does not bring back a lesson that could not start meanwhile',
        () async {
      system.callStarts();
      await wait(100);
      audio.offline = true;
      await player().play(testLesson(8));
      audio.offline = false;
      system.callEnds();
      await wait(300);
      expectStopped();
      expect(state().errorMessage, isNotNull);
    });

    test('holds back a lesson that is loading, until it ends', () async {
      audio.loading = const Duration(milliseconds: 300);
      unawaited(player().play(testLesson(8)));
      await wait(100);
      final foreground = watchForeground();
      system.callStarts();
      await wait(500);
      expect(handler.player.playing, isFalse);
      system.callEnds();
      await wait(600);
      expect(state().currentLesson?.id, 8);
      expect(state().status, PlayerStatus.playing);
      expect(handler.player.playing, isTrue);
      expect(foreground, isNot(contains(false)));
    });
  });

  test('another app that takes the sound for good stops the lesson', () async {
    await player().play(testLesson(7));
    await wait(200);
    system.soundTaken();
    await wait(100);
    expectStopped();
  });

  test('unplugged headphones stop a lesson that is still loading', () async {
    audio.loading = const Duration(milliseconds: 300);
    final start = player().play(testLesson(7));
    await wait(100);
    system.unplugHeadphones();
    await start;
    await wait(200);
    expect(state().currentLesson?.id, 7);
    expectStopped();
  });

  // يرفض أندرويد إعطاءه الصوت أثناء مكالمة، فيرجع المشغّل عن التشغيل وحده
  test('a lesson that the system keeps silent is not shown as playing',
      () async {
    await player().play(testLesson(7));
    await wait(200);
    audio.stall();
    await player().pause();
    unawaited(player().togglePlayPause());
    audio.refuseSound();
    await wait(50);
    expectStopped();
  });

  group('the service', () {
    // من أقفل الشاشة قبل أن يبدأ الدرس على شبكة بطيئة لم يكن يسمع شيئاً
    test('takes the foreground as soon as a lesson is picked', () async {
      await leaveAt(7, left);
      audio.loading = const Duration(milliseconds: 500);
      final start = player().play(testLesson(7));
      await wait(300);
      final shown = handler.playbackState.value;
      expect(shown.playing, isTrue);
      expect(shown.processingState, AudioProcessingState.loading);
      expect(shown.updatePosition, left);
      expect(handler.mediaItem.value?.id, '7');

      final foreground = watchForeground();
      await start;
      await wait(100);
      expect(handler.player.playing, isTrue);
      expect(foreground, isNot(contains(false)));
    });

    test('leaves it if the lesson cannot start', () async {
      audio.offline = true;
      await player().play(testLesson(7));
      await wait(50);
      expectStopped();
    });
  });

  test('a lesson paused before its connection drops does not start by itself',
      () async {
    await leaveAt(7, left);
    await player().play(testLesson(7));
    await wait(1200);
    await player().pause();
    audio.loseConnection();
    audio.offline = false;
    await wait(3300);
    expectStopped();
    expect(audio.starts, hasLength(1));

    await player().togglePlayPause();
    await wait(200);
    expect(
      audio.starts.last,
      greaterThanOrEqualTo(left + const Duration(seconds: 1)),
    );
    expect(state().status, PlayerStatus.playing);
  });

  test('a paused lesson moved to its end does not start the next one',
      () async {
    await player().play(testLesson(7));
    await wait(200);
    await player().pause();
    await player().seek(state().duration);
    await wait(500);
    expect(state().currentLesson?.id, 7);
    expectStopped();
  });

  test('a finished lesson is tried again when played offline', () async {
    container.read(appSettingsProvider.notifier).setAutoplayNext(false);
    await player().play(testLesson(7));
    await wait(200);
    audio.finish();
    await wait(200);
    expectStopped();

    audio.offline = true;
    unawaited(player().togglePlayPause());
    await wait(200);
    expect(state().position, Duration.zero);
    expect(state().reconnecting, isTrue);
  });

  group('the next lesson', () {
    setUp(() async {
      await player().play(testLesson(30));
      await wait(200);
    });

    test('waits out a short gap in the connection', () async {
      // انتهى الدرس مما في المخزن والشبكة منقطعة
      audio
        ..offline = true
        ..finish();
      await wait(600);
      expect(state().currentLesson?.id, 31);
      expect(state().reconnecting, isTrue);

      audio.offline = false;
      await wait(3200);
      expect(state().currentLesson?.id, 31);
      expect(state().status, PlayerStatus.playing);
    });

    test('gives way to one picked as the last one ends', () async {
      var picked = false;
      container.listen(playerProvider, (_, now) {
        if (picked || now.position < const Duration(seconds: 3259)) return;
        picked = true;
        unawaited(player().play(testLesson(50)));
      });
      audio.finish();
      await wait(800);
      expect(picked, isTrue);
      expect(state().currentLesson?.id, 50);
      expect(audio.uri, contains('id=lesson50'));
    });
  });
}
