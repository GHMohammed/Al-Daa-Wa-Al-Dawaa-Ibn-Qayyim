import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';
import 'package:al_daa_wal_dawaa/core/database/database_init.dart';
import 'package:al_daa_wal_dawaa/core/router/app_router.dart';
import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/data/local/database_helper.dart';
import 'package:al_daa_wal_dawaa/data/remote/update_service.dart';
import 'package:al_daa_wal_dawaa/data/services/app_audio_handler.dart';
import 'package:al_daa_wal_dawaa/data/services/reminder_service.dart';
import 'package:al_daa_wal_dawaa/domain/providers/bulk_download_provider.dart';
import 'package:al_daa_wal_dawaa/domain/wird.dart';
import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reminder_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/settings_provider.dart';
import 'package:audio_service/audio_service.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light, // Android
      statusBarBrightness: Brightness.dark, // iOS
    ),
  );

  await initDatabaseFactory();
  await DatabaseHelper.instance.database;
  final prefs = await SharedPreferences.getInstance();

  final audioHandler = await AudioService.init<AppAudioHandler>(
    builder: AppAudioHandler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: AppConstants.androidNotificationChannelId,
      androidNotificationChannelName:
          AppConstants.androidNotificationChannelName,
      androidNotificationOngoing: true,
    ),
  );

  runApp(
    ProviderScope(
      overrides: [
        audioHandlerProvider.overrideWithValue(audioHandler),
        sharedPrefsProvider.overrideWithValue(prefs),
      ],
      child: const AlDaaWalDawaaApp(),
    ),
  );
}

class AlDaaWalDawaaApp extends ConsumerStatefulWidget {
  const AlDaaWalDawaaApp({super.key});

  @override
  ConsumerState<AlDaaWalDawaaApp> createState() => _AlDaaWalDawaaAppState();
}

class _AlDaaWalDawaaAppState extends ConsumerState<AlDaaWalDawaaApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // «تحميل الكل» لم يكتمل قبل أن يُغلق التطبيق: يكمل من حيث توقف
    WidgetsBinding.instance.addPostFrameCallback(
      (_) =>
          unawaited(ref.read(bulkDownloadProvider.notifier).resumeIfActive()),
    );
    // بعد ثانيتين من بدء التطبيق نتحقق من وجود تحديث
    Future.delayed(const Duration(seconds: 2), _checkForUpdate);
    unawaited(
      ReminderService.instance.init(
        _openFromNotification,
        onSkew: (skew) => ref.read(wallClockSkewProvider.notifier).state = skew,
      ),
    );
    // كل تغيّر في الإعدادات أو الاستماع يعيد جدولة التذكير
    ref.listenManual<ReminderPlan?>(
      reminderPlanProvider,
      (_, plan) {
        if (plan != null) unawaited(ReminderService.instance.apply(plan));
      },
      fireImmediately: true,
    );
    // «فائدة يومية»: تُجدول أسبوعين مقدماً، وتتجدد عند كل فتح
    ref.listenManual<ReminderPlan?>(
      wirdPlanProvider,
      (_, plan) {
        if (plan != null) unawaited(ReminderService.instance.applyWird(plan));
      },
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // يوم جديد منذ آخر جدولة: تُحسب المواعيد من الآن
    if (state == AppLifecycleState.resumed) {
      // ربما عاد الواي فاي أو فُرّغت مساحة: لا ننتظر الفحص الدوري
      ref.read(bulkDownloadProvider.notifier).retryNow();
      ref.invalidate(reminderPlanProvider);
      // وقد يكون المستخدم سمح بالمنبّهات الدقيقة: تُعاد الجدولة بها
      final plan = ref.read(reminderPlanProvider);
      if (plan != null) unawaited(ReminderService.instance.apply(plan));
      ref.invalidate(wirdPlanProvider);
    }
  }

  /// الضغط على التذكير يفتح الدرس (أو علاماتي بعد إتمام الشرح)
  void _openFromNotification(String route) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (route.startsWith('/player/') || route.startsWith('/book/read')) {
        AppRouter.router.push(route);
      } else {
        AppRouter.router.go(route);
      }
    });
  }

  Future<void> _checkForUpdate() async {
    final info = await UpdateService.checkForUpdate();
    if (info == null) return;

    // نحصل على السياق من المتصفح العام
    final ctx = AppRouter.navigatorKey.currentContext;
    if (ctx == null || !mounted || !ctx.mounted) return;

    _showUpdateDialog(ctx, info);
  }

  void _showUpdateDialog(BuildContext ctx, UpdateInfo info) {
    showDialog<void>(
      context: ctx,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: const Text('يوجد تحديث جديد'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('الإصدار الجديد: ${info.version}'),
            if (info.notes.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(info.notes),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('لاحقاً'),
          ),
          FilledButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              if (info.apkUrl.isNotEmpty) {
                final uri = Uri.parse(info.apkUrl);
                if (await canLaunchUrl(uri)) {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                }
              }
            },
            child: const Text('تحديث الآن'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: AppConstants.appTitle,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ref.watch(appSettingsProvider.select((s) => s.themeMode)),
      routerConfig: AppRouter.router,
      // واجهة Flutter الجاهزة بالعربية: نافذة الوقت، قائمة النسخ والتحديد،
      // تلميحات الأزرار
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      ),
    );
  }
}
