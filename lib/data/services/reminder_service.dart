import 'dart:io';

import 'package:al_daa_wal_dawaa/domain/providers/reminder_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// يجدول إشعارات التذكير اليومي على أندرويد. على غيره لا يفعل شيئاً
class ReminderService {
  ReminderService._();

  static final instance = ReminderService._();

  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;

  /// منطقة الهاتف الزمنية، null إن تعذّرت معرفتها
  tz.Location? _zone;

  /// الجدولات تتوالى: لا تبدأ واحدة قبل انتهاء سابقتها
  Future<void> _queue = Future.value();

  /// أرقام إشعارات التذكير — بعيدة عن إشعار المشغّل
  static const _firstId = 7100;
  static const _maxCount = 8;

  /// أرقام إشعارات «فائدة يومية»: أسبوعان مقدماً
  static const _firstWirdId = 7200;
  static const _maxWird = 14;

  bool get _supported => !kIsWeb && Platform.isAndroid;

  /// يهيّئ الإشعارات. [onOpen] يُستدعى بصفحة الإشعار الذي ضغطه المستخدم،
  /// ومنه الإشعار الذي فتح التطبيق. [onSkew] يُعطى فرق ساعة الهاتف عن
  /// ساعة Dart المحلية
  Future<void> init(
    void Function(String route) onOpen, {
    required void Function(Duration skew) onSkew,
  }) {
    if (!_supported) return Future.value();
    return _ready ??= () async {
      try {
        tzdata.initializeTimeZones();
        final name = (await FlutterTimezone.getLocalTimezone()).identifier;
        final zone = _zone = tz.getLocation(name);
        final now = DateTime.now();
        onSkew(
          tz.TZDateTime.from(now, zone).timeZoneOffset - now.timeZoneOffset,
        );
      } catch (_) {
        _zone = null;
      }
      final prefs = await SharedPreferences.getInstance();
      void open(NotificationResponse? tapped) {
        final route = routeToOpen(prefs, tapped?.payload);
        if (route != null) onOpen(route);
      }

      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
        onDidReceiveNotificationResponse: open,
      );
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        open(launch?.notificationResponse);
      }
    }();
  }

  /// يطلب إذن الإشعارات (أندرويد 13 فأحدث). true إن كان مسموحاً
  Future<bool> requestPermission() async {
    if (!_supported) return true;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? true;
  }

  /// هل يُجدول التذكير في وقته بالضبط؟ يمنحه المستخدم من «المنبّهات
  /// والتذكيرات» (أندرويد 14 فأحدث يمنعه افتراضياً)
  Future<bool> canBeExact() async {
    if (!_supported) return true;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return await android?.canScheduleExactNotifications() ?? true;
  }

  /// يفتح صفحة «المنبّهات والتذكيرات» ليسمح المستخدم بالدقة
  Future<void> requestExact() async {
    if (!_supported) return;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestExactAlarmsPermission();
  }

  /// يستبدل التذكيرات المجدولة بما في [plan]
  Future<void> apply(ReminderPlan plan) => _enqueue(
        plan,
        firstId: _firstId,
        maxCount: _maxCount,
        channel: (
          'daily_reminder',
          'التذكير اليومي',
          'تذكير بموعد الاستماع إن لم تستمع في يومك',
        ),
      );

  /// يستبدل إشعارات «فائدة يومية» المجدولة بما في [plan]
  Future<void> applyWird(ReminderPlan plan) => _enqueue(
        plan,
        firstId: _firstWirdId,
        maxCount: _maxWird,
        channel: (
          'daily_wird',
          'فائدة يومية',
          'فائدة قصيرة من الكتاب كل يوم',
        ),
      );

  Future<void> _enqueue(
    ReminderPlan plan, {
    required int firstId,
    required int maxCount,
    required (String, String, String) channel,
  }) {
    if (!_supported) return Future.value();
    return _queue = _queue
        .then((_) => _apply(plan, firstId, maxCount, channel))
        .catchError((_) {});
  }

  Future<void> _apply(
    ReminderPlan plan,
    int firstId,
    int maxCount,
    (String, String, String) channel,
  ) async {
    await _ready;
    final android = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    // بلا إذن المنبّه الدقيق يُجدول تقريبياً: قد يتأخر حتى ساعة
    final exact = await android?.canScheduleExactNotifications() ?? false;
    for (var i = 0; i < maxCount; i++) {
      await _plugin.cancel(id: firstId + i);
    }
    final (channelId, channelName, channelDescription) = channel;
    for (final (i, r) in plan.reminders.take(maxCount).indexed) {
      await _plugin.zonedSchedule(
        id: firstId + i,
        scheduledDate: _when(r.at),
        title: r.title,
        body: r.body,
        payload: r.payload,
        androidScheduleMode: exact
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            channelName,
            channelDescription: channelDescription,
            styleInformation: BigTextStyleInformation(r.body),
          ),
        ),
      );
    }
  }

  /// [at] وقت على ساعة الهاتف، يُجدول في منطقته — لا بحساب Dart المحلي
  tz.TZDateTime _when(DateTime at) {
    final zone = _zone;
    if (zone == null) return tz.TZDateTime.from(at, tz.UTC);
    return tz.TZDateTime(
      zone,
      at.year,
      at.month,
      at.day,
      at.hour,
      at.minute,
    );
  }
}
