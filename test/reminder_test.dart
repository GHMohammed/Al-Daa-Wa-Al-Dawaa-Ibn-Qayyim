import 'package:al_daa_wal_dawaa/data/models/lesson_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reminder_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/settings_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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
