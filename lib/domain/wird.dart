import 'dart:convert';

import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reminder_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/settings_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const wirdAssetPath = 'assets/data/wird.json';

/// «فائدة اليوم»: نص مختصر من الكتاب وموضعه فيه
@immutable
class WirdPassage {
  const WirdPassage({
    required this.text,
    required this.section,
    required this.paragraph,
    this.source,
    this.lead,
  });

  factory WirdPassage.fromJson(Map<String, dynamic> json) => WirdPassage(
        text: json['text'] as String,
        section: json['section'] as int,
        paragraph: json['paragraph'] as int,
        source: json['source'] as String?,
        lead: json['lead'] as String?,
      );

  final String text;
  final int section;
  final int paragraph;

  /// مصدر الحديث مختصراً («متفق عليه»…)، لغير الأحاديث null
  final String? source;

  /// عنوان يُفهم به المقطع وحده («من عقوبات المعاصي»…)
  final String? lead;

  /// يفتح الكتاب عند موضع المقطع ويميّزه (w=1)، دون تغيير موضع القراءة
  String get route => '/book/read?s=$section&p=$paragraph&w=1';

  /// النص مع المصدر، كما يظهر في الإشعار
  String get body => source == null ? text : '$text\n($source)';
}

/// مقطع يوم [day]: يدور على المقاطع بالترتيب، فلا يتكرر مقطع قبل أن تمر كلها
int wirdIndexFor(DateTime day, int count) {
  if (count == 0) return 0;
  final days = DateTime.utc(day.year, day.month, day.day)
      .difference(DateTime.utc(2026))
      .inDays;
  return days % count;
}

final wirdProvider = FutureProvider<List<WirdPassage>>((ref) async {
  final raw = await rootBundle.loadString(wirdAssetPath);
  final json = jsonDecode(raw) as Map<String, dynamic>;
  return [
    for (final p in json['passages'] as List)
      WirdPassage.fromJson(p as Map<String, dynamic>),
  ];
});

/// مواعيد «فائدة يومية» في الأيام القادمة، لكل يوم مقطعه
List<Reminder> wirdReminders(
  DateTime now,
  int minutes,
  List<WirdPassage> passages, {
  int days = 14,
}) {
  if (passages.isEmpty) return const [];
  final reminders = <Reminder>[];
  for (var i = 0; reminders.length < days; i++) {
    final at = DateTime(
      now.year,
      now.month,
      now.day + i,
      minutes ~/ 60,
      minutes % 60,
    );
    if (!at.isAfter(now)) continue;
    final passage = passages[wirdIndexFor(at, passages.length)];
    reminders.add(
      Reminder(
        at: at,
        title: passage.lead ?? 'فائدة اليوم',
        body: passage.body,
        route: passage.route,
      ),
    );
  }
  return reminders;
}

/// إشعارات «فائدة يومية» بحسب الإعدادات. null قبل تحميل المقاطع
final wirdPlanProvider = Provider<ReminderPlan?>((ref) {
  final settings = ref.watch(appSettingsProvider);
  // موقوفة أو معطّلة: خطة فارغة تلغي ما جُدول من قبل
  if (!AppConstants.dailyBenefitEnabled || !settings.wird) {
    return const ReminderPlan([]);
  }
  final passages = ref.watch(wirdProvider).valueOrNull;
  if (passages == null) return null;
  final now = DateTime.now().add(ref.watch(wallClockSkewProvider));
  return ReminderPlan(wirdReminders(now, settings.wirdMinutes, passages));
});
