import 'dart:async';

import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/voice_note_player_provider.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/voice_recorder_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_audio_platform.dart';
import 'fakes.dart';

/// درس يُحمَّل، أو انقطع بثّه ويُعاد الاتصال: سيبدأ صوته وحده
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const at = Duration(minutes: 24);
  late FakePlayer player;
  setUp(() {
    player = FakePlayer(
      PlayerState(
        currentLesson: testLesson(7),
        status: PlayerStatus.loading,
        position: at,
      ),
    );
  });

  testWidgets('a lesson that is loading waits until the recorder is closed',
      (tester) async {
    const recorder = MethodChannel('com.llfbandit.record/messages');
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(recorder, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(recorder, null));
    await pumpApp(
      tester,
      player: player,
      overrides: [
        voiceNotePlayerProvider.overrideWith((_) => FakeVoicePlayer()),
      ],
      home: Scaffold(
        body: Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () =>
                showVoiceRecorder(context, ref, lessonId: 7, position: at),
            child: const Text('تسجيل'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('تسجيل'));
    await tester.pumpAndSettle();
    expect(player.now.status, PlayerStatus.paused);

    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    expect(player.now.status, PlayerStatus.playing);
  });

  test('a lesson that is loading does not start over a voice note', () async {
    FakeAudioPlatform();
    final container = ProviderContainer(
      overrides: [playerProvider.overrideWith((_) => player)],
    );
    final notes = container.read(voiceNotePlayerProvider.notifier);
    addTearDown(notes.stop);

    final started = Completer<void>();
    container.listen(voiceNotePlayerProvider, (_, note) {
      if (note.playing && !started.isCompleted) started.complete();
    });

    unawaited(notes.toggle('note.m4a'));
    await started.future;

    expect(player.now.status, PlayerStatus.paused);
  });
}
