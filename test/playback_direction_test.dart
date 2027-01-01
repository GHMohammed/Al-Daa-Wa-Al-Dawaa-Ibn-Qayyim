import 'package:al_daa_wal_dawaa/data/models/annotation_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/annotations_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/voice_note_player_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/home_screen.dart';
import 'package:al_daa_wal_dawaa/ui/screens/player_screen.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/annotation_widgets.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/mini_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// رموز التشغيل (التالي، تقديم 30) تشير إلى اليمين في كل اللغات، فترتيب
/// الأزرار وشريط الصوت يتبعانها. أما سهم الرجوع فيتبع اتجاه الصفحة
void main() {
  setUpAll(useTempDatabase);

  FakePlayer listening() => FakePlayer(
        PlayerState(
          currentLesson: testLesson(7),
          status: PlayerStatus.playing,
          position: const Duration(minutes: 24, seconds: 10),
          duration: const Duration(minutes: 54, seconds: 18),
        ),
      );

  double x(WidgetTester tester, Finder f) => tester.getCenter(f).dx;

  /// شريط موضع الدرس (44%)، لا شريط إنجاز الشرح كله
  void expectBarFromLeft(WidgetTester tester) {
    final bar = find.byWidgetPredicate(
      (w) =>
          w is LinearProgressIndicator && ((w.value ?? 0) - 0.445).abs() < 0.01,
    );
    expect(Directionality.of(tester.element(bar)), TextDirection.ltr);
  }

  testWidgets('the player buttons stand where their icons point',
      (tester) async {
    await pumpApp(
      tester,
      home: const PlayerScreen(lessonId: 7),
      player: listening(),
    );
    final places = [
      for (final button in [
        find.byTooltip('رجوع 30 ثانية'),
        find.byTooltip('الدرس السابق'),
        find.byIcon(Icons.pause_rounded),
        find.byTooltip('الدرس التالي'),
        find.byTooltip('تقديم 30 ثانية'),
      ])
        x(tester, button),
    ];
    expect(places, [...places]..sort());
    expect(
      x(tester, find.text('24:10')),
      lessThan(x(tester, find.text('54:18'))),
    );
  });

  testWidgets('the player bar starts from the left, its marks too',
      (tester) async {
    final player = listening();
    await pumpApp(
      tester,
      home: const PlayerScreen(lessonId: 7),
      player: player,
      overrides: [
        annotationsProvider.overrideWith(
          (_) => FakeAnnotations(
            AnnotationsState(
              bookmarks: [
                // عند 10% من الدرس
                BookmarkModel(
                  lessonId: 7,
                  position: 326,
                  createdAt: DateTime(2027),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    final slider = find.byType(Slider);
    final track = tester.getRect(slider).deflateX(24);

    final marks = find.descendant(
      of: find.ancestor(of: slider, matching: find.byType(Stack)).first,
      matching: find.byType(CustomPaint),
    );
    expect(
      tester.renderObject(marks.first),
      paints
        ..something((method, args) {
          if (method != #drawRRect) return false;
          final x = (args.first as RRect).center.dx;
          return (x - (24 + track.width * 0.1)).abs() < 1;
        }),
    );

    await tester.tapAt(track.centerLeft + Offset(track.width * 0.25, 0));
    await tester.pump();
    final reached = player.now.position.inSeconds / 3258;
    expect(reached, closeTo(0.25, 0.01));
  });

  testWidgets('so do the home card and the small player', (tester) async {
    await pumpApp(tester, home: const HomeScreen(), player: listening());
    expectBarFromLeft(tester);
    expect(
      x(tester, find.text('24:10')),
      lessThan(x(tester, find.text('بقي 31 دقيقة'))),
    );

    await pumpApp(
      tester,
      home: const Scaffold(body: MiniPlayer()),
      player: listening(),
    );
    expectBarFromLeft(tester);
  });

  testWidgets('and a voice note', (tester) async {
    await pumpApp(
      tester,
      home: const Scaffold(body: VoiceNotePlayback(path: 'note.m4a')),
      overrides: [
        voiceNotePlayerProvider.overrideWith(
          (_) => FakeVoicePlayer(
            const VoicePlayback(
              path: 'note.m4a',
              playing: true,
              position: Duration(seconds: 89),
              duration: Duration(seconds: 200),
            ),
          ),
        ),
      ],
    );
    expectBarFromLeft(tester);
  });

  testWidgets('the back arrow points right, where the last page is',
      (tester) async {
    await pumpApp(tester, home: const HomeScreen());
    await tester.tap(find.byTooltip('ابحث في الدروس'));
    await tester.pumpAndSettle();

    final arrow = find.descendant(
      of: find.byTooltip('رجوع'),
      matching: find.byType(Icon),
    );
    expect(tester.widget<Icon>(arrow).icon, Icons.arrow_back_rounded);
    // هذا الرمز يشير إلى اليسار، ويعكسه فلاتر في الصفحة العربية
    expect(Icons.arrow_back_rounded.matchTextDirection, isTrue);
    expect(Directionality.of(tester.element(arrow)), TextDirection.rtl);
  });
}

extension on Rect {
  Rect deflateX(double dx) => Rect.fromLTRB(left + dx, top, right - dx, bottom);
}
