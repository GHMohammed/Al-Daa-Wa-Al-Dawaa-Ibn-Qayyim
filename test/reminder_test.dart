import 'package:al_daa_wal_dawaa/data/models/lesson_model.dart';
import 'package:al_daa_wal_dawaa/data/models/progress_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/home_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/lessons_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/progress_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reminder_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/settings_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/settings_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  setUpAll(useTempDatabase);

  group('reminderTimes', () {
    const eight = 20 * 60;

    test('starts today when the time is still ahead', () {
      final t = reminderTimes(
        DateTime(2026, 12, 4, 9),
        eight,
        listenedToday: false,
      );
      expect(t, hasLength(7));
      expect(t.first, DateTime(2026, 12, 4, 20));
      expect(t.last, DateTime(2026, 12, 10, 20));
    });

    test('skips today after listening or once the time has passed', () {
      expect(
        reminderTimes(DateTime(2026, 12, 4, 9), eight, listenedToday: true)
            .first,
        DateTime(2026, 12, 5, 20),
      );
      expect(
        reminderTimes(DateTime(2026, 12, 4, 21), eight, listenedToday: false)
            .first,
        DateTime(2026, 12, 5, 20),
      );
    });

    test('crosses the end of the month', () {
      final t = reminderTimes(
        DateTime(2026, 12, 30, 21),
        7 * 60 + 30,
        listenedToday: false,
        days: 3,
      );
      expect(t, [
        DateTime(2026, 12, 31, 7, 30),
        DateTime(2027, 1, 1, 7, 30),
        DateTime(2027, 1, 2, 7, 30),
      ]);
    });
  });

  group('reminderText', () {
    const lesson = LessonModel(
      id: 7,
      title: 'الدعاء من أنفع الأدوية',
      duration: 1800,
      sizeMB: 10,
      fileUrl: '',
    );

    test('names the lesson to start or continue and opens it', () {
      final start = reminderText(lesson, fresh: true);
      expect(start.title, 'ابدأ الدرس 7');
      expect(start.body, lesson.title);
      expect(start.route, '/player/7');
      expect(reminderText(lesson, fresh: false).title, 'أكمل الدرس 7');
    });

    test('mentions a streak of two days or more', () {
      expect(reminderText(lesson, fresh: false, streak: 1).body, lesson.title);
      expect(
        reminderText(lesson, fresh: false, streak: 2).body,
        contains('يومين'),
      );
      expect(
        reminderText(lesson, fresh: false, streak: 5).body,
        contains('5 أيام'),
      );
    });

    test('after the whole explanation it points to the saved notes', () {
      expect(reminderText(null, fresh: true).route, '/bookmarks');
    });
  });

  group('with lessons 1 to 3 finished and the fourth in the player', () {
    const length = 3259;

    /// ما يُعرض والدرس الرابع متوقف عند [seconds]
    Future<({String title, String route, int? card})> leftAt(
      int seconds,
    ) async {
      SharedPreferences.setMockInitialValues({'daily_reminder': true});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          lessonsProvider.overrideWith((_) => testLessons),
          playerProvider.overrideWith(
            (_) => FakePlayer(
              PlayerState(
                currentLesson: testLesson(4),
                status: PlayerStatus.paused,
                position: Duration(seconds: seconds),
                duration: const Duration(seconds: length),
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(lessonsProvider.future);
      final progress = container.read(progressMapProvider.notifier);
      for (final (id, position) in [
        (1, length),
        (2, length),
        (3, length),
        (4, seconds),
      ]) {
        progress.update(
          ProgressModel(
            lessonId: id,
            position: position,
            totalDuration: length,
            completed: position / length >= 0.9,
            lastPlayed: DateTime(2027, 1, id),
          ),
        );
      }
      final first = container.read(reminderPlanProvider)!.reminders.first;
      return (
        title: first.title,
        route: first.route,
        card: container.read(continueLessonProvider)?.lesson.id,
      );
    }

    test('it is the one to go on with, if left midway', () async {
      final left = await leftAt(1450);
      expect(left.title, 'أكمل الدرس 4');
      expect(left.route, '/player/4');
      expect(left.card, 4);
    });

    test('the next one comes up once it has ended', () async {
      // مؤقت «نهاية الدرس» يُبقيه في المشغّل
      final left = await leftAt(length);
      expect(left.title, 'ابدأ الدرس 5');
      expect(left.route, '/player/5');
      expect(left.card, 5);
    });

    test('the reminder passes over it if all but heard', () async {
      // يُعدّ مكتملاً، فلو فُتح من التذكير لأُعيد من أوله
      final left = await leftAt(3100);
      expect(left.title, 'ابدأ الدرس 5');
      expect(left.card, 4);
    });
  });

  group('a tapped reminder', () {
    late SharedPreferences prefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
    });

    Reminder on(int day) => Reminder(
          at: DateTime(2027, 1, day, 20),
          title: '',
          body: '',
          route: '/player/7',
        );

    test('opens its page, and so does the one of the next day', () {
      expect(routeToOpen(prefs, on(1).payload), '/player/7');
      expect(routeToOpen(prefs, on(2).payload), '/player/7');
    });

    test('does not open it again when android hands the same tap back', () {
      // أُغلق التطبيق وهو في الخلفية ثم فُتح من «التطبيقات الأخيرة»، فيعود إليه
      // الإشعار الذي فتحه أول مرة، ولو ضُغط بعده غيره
      routeToOpen(prefs, on(1).payload);
      routeToOpen(prefs, on(2).payload);
      expect(routeToOpen(prefs, on(2).payload), isNull);
      expect(routeToOpen(prefs, on(1).payload), isNull);
    });

    test('opens its page if scheduled before the update', () {
      expect(routeToOpen(prefs, '/player/7'), '/player/7');
      expect(routeToOpen(prefs, on(1).payload), '/player/7');
    });

    test('opens nothing without a page', () {
      expect(routeToOpen(prefs, null), isNull);
      expect(routeToOpen(prefs, ''), isNull);
    });
  });

  test('reminder time label', () {
    expect(reminderTimeLabel(20 * 60), '8:00 م');
    expect(reminderTimeLabel(0), '12:00 ص');
    expect(reminderTimeLabel(12 * 60 + 5), '12:05 م');
    expect(reminderTimeLabel(7 * 60 + 30), '7:30 ص');
  });

  test('the reminder is off by default and its settings persist', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final first = AppSettingsNotifier(prefs);
    expect(first.state.reminder, isFalse);
    expect(first.state.reminderMinutes, 20 * 60);
    await first.setReminder(true);
    await first.setReminderMinutes(6 * 60 + 15);

    final again = AppSettingsNotifier(prefs);
    expect(again.state.reminder, isTrue);
    expect(again.state.reminderMinutes, 6 * 60 + 15);
  });
}
