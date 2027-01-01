import 'package:al_daa_wal_dawaa/data/models/progress_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/progress_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/progress_screen.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/lesson_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'fakes.dart';

/// الضغط على درس في قائمة يفتحه في المشغّل ويعمل. أما الدرس الحالي فيكمل من حيث
/// هو: إعادة تحميله تقطع صوته، وتطلب الشبكة لما حُمّل منه
void main() {
  setUpAll(useTempDatabase);

  PlayerState lesson7(PlayerStatus status) =>
      PlayerState(currentLesson: testLesson(7), status: status);

  for (final (name, screen) in [
    (
      'the lesson list',
      Scaffold(
        body: ListView(
          children: [
            LessonCard(lesson: testLesson(7)),
            LessonCard(lesson: testLesson(8)),
          ],
        ),
      ),
    ),
    ('the recent lessons', const ProgressScreen()),
  ]) {
    group('from $name:', () {
      Future<FakePlayer> tap(
        WidgetTester tester,
        int lessonId,
        PlayerState state,
      ) async {
        final player = FakePlayer(state);
        await usePhone(tester);
        await pumpApp(
          tester,
          player: player,
          router: GoRouter(
            routes: [
              GoRoute(path: '/', builder: (_, __) => screen),
              GoRoute(
                path: '/player/:id',
                builder: (_, route) =>
                    Text('المشغّل ${route.pathParameters['id']}'),
              ),
            ],
          ),
          overrides: [
            recentProgressProvider.overrideWithValue([
              for (final id in [7, 8])
                ProgressModel(
                  lessonId: id,
                  position: 600,
                  totalDuration: 3259,
                  completed: false,
                  lastPlayed: DateTime(2027),
                ),
            ]),
          ],
        );
        await tester.pump(const Duration(seconds: 1));
        final row = find.text('درس $lessonId');
        await tester.scrollUntilVisible(
          row,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(find.text('المشغّل $lessonId'), findsOneWidget);
        return player;
      }

      testWidgets('a playing lesson is not interrupted', (tester) async {
        final player = await tap(tester, 7, lesson7(PlayerStatus.playing));
        expect(player.played, isEmpty);
        expect(player.now.status, PlayerStatus.playing);
      });

      testWidgets('a paused one goes on from where it is', (tester) async {
        final player = await tap(tester, 7, lesson7(PlayerStatus.paused));
        expect(player.played, isEmpty);
        expect(player.now.status, PlayerStatus.playing);
      });

      testWidgets('another one starts', (tester) async {
        final player = await tap(tester, 8, lesson7(PlayerStatus.playing));
        expect(player.played, [8]);
      });
    });
  }
}
