import 'package:al_daa_wal_dawaa/data/models/lesson_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/home_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/lessons_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/listening_stats.dart';
import 'package:al_daa_wal_dawaa/domain/providers/settings_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// تذكير واحد مجدول
@immutable
class Reminder {
  const Reminder({
    required this.at,
    required this.title,
    required this.body,
    required this.route,
  });

  final DateTime at;
  final String title;
  final String body;

  /// الصفحة التي يفتحها الضغط على الإشعار
  final String route;

  @override
  bool operator ==(Object other) =>
      other is Reminder &&
      other.at == at &&
      other.title == title &&
      other.body == body &&
      other.route == route;

  @override
  int get hashCode => Object.hash(at, title, body, route);
}

/// ما يُجدول الآن من تذكيرات. قائمة فارغة: لا تذكير
@immutable
class ReminderPlan {
  const ReminderPlan(this.reminders);

  final List<Reminder> reminders;

  @override
  bool operator ==(Object other) =>
      other is ReminderPlan && listEquals(other.reminders, reminders);

  @override
  int get hashCode => Object.hashAll(reminders);
}

/// مواعيد التذكير في الأيام القادمة، عند [minutes] من منتصف الليل.
/// يُتخطّى اليوم إن فات الموعد أو استُمع فيه
List<DateTime> reminderTimes(
  DateTime now,
  int minutes, {
  required bool listenedToday,
  int days = 7,
}) {
  final times = <DateTime>[];
  for (var i = 0; times.length < days; i++) {
    final t = DateTime(
      now.year,
      now.month,
      now.day + i,
      minutes ~/ 60,
      minutes % 60,
    );
    if (i == 0 && (listenedToday || !t.isAfter(now))) continue;
    times.add(t);
  }
  return times;
}

String _days(int n) => n == 2
    ? 'يومين'
    : n <= 10
        ? '$n أيام'
        : '$n يوماً';

/// نص التذكير: الدرس الذي يكمله، ومع [streak] (يومان فأكثر) تنبيه ألا يقطع
/// سلسلته. [lesson] null حين اكتمل الشرح كله
({String title, String body, String route}) reminderText(
  LessonModel? lesson, {
  required bool fresh,
  int streak = 0,
}) {
  if (lesson == null) {
    return (
      title: 'أتممت الشرح، بارك الله فيك',
      body: 'راجع علاماتك وملاحظاتك',
      route: '/bookmarks',
    );
  }
  final keep =
      streak >= 2 ? '\nاستمعت ${_days(streak)} متتالية، فلا تقطعها' : '';
  return (
    title: '${fresh ? 'ابدأ' : 'أكمل'} الدرس ${lesson.id}',
    body: '${lesson.title}$keep',
    route: '/player/${lesson.id}',
  );
}

/// فرق ساعة الهاتف عن ساعة Dart المحلية. قد تختلفان حين تكون بيانات
/// المناطق الزمنية في Dart قديمة (دمشق مثلاً: +3 دائماً منذ 2022، وDart يحسبها
/// +2 شتاءً). يضبطه [ReminderService] بعد معرفة منطقة الهاتف
final wallClockSkewProvider = StateProvider<Duration>((_) => Duration.zero);

/// التذكيرات بحسب الإعدادات والاستماع. null قبل تحميل الدروس.
/// تتغير حين يستمع المستخدم اليوم، فيُنقل التذكير إلى الغد
final reminderPlanProvider = Provider<ReminderPlan?>((ref) {
  final settings = ref.watch(appSettingsProvider);
  if (!settings.reminder) return const ReminderPlan([]);
  if (ref.watch(lessonsProvider).valueOrNull == null) return null;

  // الوقت كما تعرضه ساعة الهاتف: المواعيد تُحسب بها
  final now = DateTime.now().add(ref.watch(wallClockSkewProvider));
  final log = ref.watch(listeningLogProvider);
  final listenedToday = (log[dayKey(now)] ?? 0) >= 60;
  final next = ref.watch(continueLessonProvider);
  final times = reminderTimes(
    now,
    settings.reminderMinutes,
    listenedToday: listenedToday,
  );
  return ReminderPlan([
    for (final (i, at) in times.indexed)
      () {
        // السلسلة الحالية على المحك في أول تذكير فقط
        final text = reminderText(
          next?.lesson,
          fresh: next?.isFresh ?? true,
          streak: i == 0 ? listeningStreak(log, now) : 0,
        );
        return Reminder(
          at: at,
          title: text.title,
          body: text.body,
          route: text.route,
        );
      }(),
  ]);
});
