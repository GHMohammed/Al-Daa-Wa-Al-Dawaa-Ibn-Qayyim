import 'dart:async';

import 'package:al_daa_wal_dawaa/core/utils/arabic_count.dart';
import 'package:al_daa_wal_dawaa/data/models/lesson_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/home_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/lessons_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/listening_stats.dart';
import 'package:al_daa_wal_dawaa/domain/providers/settings_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  /// ما يحمله الإشعار: صفحته، وموعده الذي يميّزه من غيره
  String get payload => '$route#${at.millisecondsSinceEpoch}';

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

const _openedKey = 'opened_reminders';

/// صفحة الإشعار الذي ضغطه المستخدم، أو null إن فُتح من قبل: قد تصل الضغطة
/// مرتين عند بدء التطبيق، ويعيدها أندرويد إن أغلقه ثم فُتح من «التطبيقات
/// الأخيرة»، فيشتغل درس لم يطلبه أحد
String? routeToOpen(SharedPreferences prefs, String? payload) {
  if (payload == null || payload.isEmpty) return null;
  final opened = prefs.getStringList(_openedKey) ?? const [];
  if (opened.contains(payload)) return null;
  unawaited(prefs.setStringList(_openedKey, [payload, ...opened.take(29)]));
  return payload.split('#').first;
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
  final keep = streak >= 2
      ? '\nاستمعت ${counted(streak, Noun.day, oblique: true)} بلا انقطاع، '
          'فلا تتوقف'
      : '';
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
  final next = ref.watch(reminderLessonProvider);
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
