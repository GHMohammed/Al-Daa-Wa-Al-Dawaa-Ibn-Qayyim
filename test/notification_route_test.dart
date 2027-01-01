import 'package:al_daa_wal_dawaa/core/router/app_router.dart';
import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  setUpAll(useTempDatabase);

  testWidgets('a tapped reminder goes on with a lesson paused in the player',
      (tester) async {
    final player = FakePlayer(
      PlayerState(
        currentLesson: testLesson(7),
        status: PlayerStatus.paused,
        position: const Duration(minutes: 24, seconds: 10),
        duration: const Duration(seconds: 3259),
      ),
    );
    await pumpApp(tester, router: AppRouter.router, player: player);

    AppRouter.openNotification('/player/7');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('الدرس 7 من 83'), findsOneWidget);
    expect(player.now.status, PlayerStatus.playing);
    expect(player.now.position, const Duration(minutes: 24, seconds: 10));
  });
}
