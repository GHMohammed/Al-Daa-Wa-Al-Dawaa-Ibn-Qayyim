import 'dart:async';

import 'package:al_daa_wal_dawaa/domain/providers/lessons_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/player_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  Future<void> open(
    WidgetTester tester, {
    required FakePlayer player,
    Future<List<LessonWithProgress>>? lessons,
    int lessonId = 7,
    bool startPlaying = false,
  }) =>
      pumpApp(
        tester,
        home: PlayerScreen(lessonId: lessonId, startPlaying: startPlaying),
        player: player,
        lessons: lessons,
      );

  PlayerState paused(int lessonId) => PlayerState(
        currentLesson: testLesson(lessonId),
        status: PlayerStatus.paused,
        position: const Duration(minutes: 24, seconds: 10),
        duration: const Duration(seconds: 3259),
      );

  group('opening a lesson', () {
    testWidgets('before the lessons are loaded, it waits and then plays it',
        (tester) async {
      final loading = Completer<List<LessonWithProgress>>();
      final player = FakePlayer();
      await open(tester, player: player, lessons: loading.future);
      expect(find.text('الدرس غير موجود'), findsNothing);
      expect(player.played, isEmpty);

      loading.complete(testLessons);
      await tester.pump();
      await tester.pump();
      expect(player.played, [7]);
      expect(find.text('درس 7'), findsOneWidget);
    });

    testWidgets('a lesson that does not exist says so once they are loaded',
        (tester) async {
      final player = FakePlayer();
      await open(
        tester,
        player: player,
        lessonId: 99,
      );
      await tester.pump();
      expect(find.text('الدرس غير موجود'), findsOneWidget);
      expect(player.played, isEmpty);
    });

    testWidgets('from a reminder, a paused lesson goes on from where it is',
        (tester) async {
      final player = FakePlayer(paused(7));
      await open(
        tester,
        player: player,
        startPlaying: true,
      );
      await tester.pump();
      expect(player.now.status, PlayerStatus.playing);
      expect(player.now.position, const Duration(minutes: 24, seconds: 10));
      expect(player.played, isEmpty);
    });

    testWidgets('from a reminder, a lesson already playing keeps playing',
        (tester) async {
      final player = FakePlayer(
        paused(7).copyWith(status: PlayerStatus.playing),
      );
      await open(
        tester,
        player: player,
        startPlaying: true,
      );
      await tester.pump();
      expect(player.now.status, PlayerStatus.playing);
    });

    testWidgets('otherwise a paused lesson stays paused', (tester) async {
      final player = FakePlayer(paused(7));
      await open(tester, player: player);
      await tester.pump();
      expect(player.now.status, PlayerStatus.paused);
    });
  });
}
