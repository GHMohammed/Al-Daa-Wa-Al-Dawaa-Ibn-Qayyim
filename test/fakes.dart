import 'dart:async';
import 'dart:io';

import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/data/local/database_helper.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:al_daa_wal_dawaa/data/models/lesson_model.dart';
import 'package:al_daa_wal_dawaa/data/models/notebook_page.dart';
import 'package:al_daa_wal_dawaa/data/services/device_service.dart';
import 'package:al_daa_wal_dawaa/domain/providers/annotations_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/lessons_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/notebook_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/settings_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/update_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/voice_note_player_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// مشغّل بلا صوت ولا قاعدة بيانات: تتغيّر حالته كما تتغيّر في الحقيقي،
/// ويسجّل الدروس التي طُلب تشغيلها من جديد
class FakePlayer extends StateNotifier<PlayerState> implements PlayerNotifier {
  FakePlayer([super.state = const PlayerState()]);

  final played = <int>[];

  PlayerState get now => state;

  @override
  Future<void> play(
    LessonModel lesson, {
    Duration? startPosition,
    bool keepTrying = false,
  }) async {
    played.add(lesson.id);
    state = state.copyWith(currentLesson: lesson, status: PlayerStatus.playing);
  }

  @override
  Future<void> togglePlayPause() async {
    state = state.copyWith(
      status: state.status == PlayerStatus.playing
          ? PlayerStatus.paused
          : PlayerStatus.playing,
    );
  }

  @override
  Future<void> pause() async =>
      state = state.copyWith(status: PlayerStatus.paused);

  @override
  Future<void> resume() async =>
      state = state.copyWith(status: PlayerStatus.playing);

  @override
  Future<void> seek(Duration position) async =>
      state = state.copyWith(position: position);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// علامات وملاحظات جاهزة بلا قاعدة بيانات
class FakeAnnotations extends AnnotationsNotifier {
  FakeAnnotations(AnnotationsState items) : super.empty() {
    state = items;
  }
}

/// دفتر فيه صفحات جاهزة
class FakeNotebook extends NotebookNotifier {
  FakeNotebook(List<NotebookPage> pages) : super.inMemory() {
    show(pages);
  }

  void show(List<NotebookPage> pages) => state = pages;
}

/// مشغّل ملاحظات صوتية متوقف عند الحالة المعطاة
class FakeVoicePlayer extends StateNotifier<VoicePlayback>
    implements VoiceNotePlayer {
  FakeVoicePlayer([super.state = const VoicePlayback()]);

  @override
  Future<void> stop() async => state = const VoicePlayback();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// الهاتف كما يراه التطبيق: شبكته ومساحته الحرة
class FakeDevice extends DeviceService {
  const FakeDevice({this.kind = NetworkKind.unmetered, this.free});

  final NetworkKind kind;
  final int? free;

  @override
  Future<NetworkKind> network() async => kind;

  @override
  Future<int?> freeBytes() async => free;

  @override
  Future<void> setWifiLock(bool held) async {}
}

LessonModel testLesson(
  int id, {
  String? title,
  int duration = 3259,
  double sizeMB = 18.6,
}) =>
    LessonModel(
      id: id,
      title: title ?? 'درس $id',
      duration: duration,
      sizeMB: sizeMB,
      fileUrl: 'https://drive.google.com/uc?export=download&id=lesson$id',
    );

/// الدروس من 1 إلى 9
final testLessons = [
  for (var id = 1; id <= 9; id++) LessonWithProgress(lesson: testLesson(id)),
];

/// قاعدة بيانات التطبيق في مجلد مؤقت. تُفتح هنا وتعمل في المعزل نفسه، فتجيب
/// أيضاً داخل testWidgets حيث الوقت وهمي
Future<void> useTempDatabase() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfiNoIsolate;
  final dir = await Directory.systemTemp.createTemp('daa_test');
  await databaseFactory.setDatabasesPath(dir.path);
  await DatabaseHelper.instance.database;
}

/// يعرض الواجهة بثيم التطبيق واتجاهه، ومعها ما تحتاجه كل الشاشات: مشغّل وهمي،
/// ودروس جاهزة، وإعدادات فارغة
Future<void> pumpApp(
  WidgetTester tester, {
  Widget? home,
  RouterConfig<Object>? router,
  FakePlayer? player,
  Future<List<LessonWithProgress>>? lessons,
  Map<String, Object> prefs = const {},
  bool dark = true,
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final stored = await SharedPreferences.getInstance();
  final theme = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
  Widget rtl(BuildContext context, Widget? child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      );
  const locale = Locale('ar');
  const delegates = GlobalMaterialLocalizations.delegates;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(stored),
        playerProvider.overrideWith((_) => player ?? FakePlayer()),
        lessonsProvider
            .overrideWith((_) => lessons ?? Future.value(testLessons)),
        annotationsProvider.overrideWith((_) => AnnotationsNotifier.empty()),
        bookProvider.overrideWith((_) => Completer<BookModel>().future),
        updateFetchProvider.overrideWithValue(() async => null),
        ...overrides,
      ],
      child: router == null
          ? MaterialApp(
              theme: theme,
              locale: locale,
              supportedLocales: const [locale],
              localizationsDelegates: delegates,
              builder: rtl,
              home: home,
            )
          : MaterialApp.router(
              theme: theme,
              locale: locale,
              supportedLocales: const [locale],
              localizationsDelegates: delegates,
              builder: rtl,
              routerConfig: router,
            ),
    ),
  );
  await tester.pump();
}

/// مقاس هاتف حقيقي (Galaxy A34) بدل 800×600، وبخط عربي مقاسه قريب من خط
/// التطبيق: خط الاختبارات عريض فتفيض به الأسطر
Future<void> usePhone(WidgetTester tester) async {
  tester.view
    ..physicalSize = const Size(1080, 2340)
    ..devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
  final font = File('assets/reader_fonts/NotoNaskhArabic.ttf')
      .readAsBytesSync()
      .buffer
      .asByteData();
  await (FontLoader(AppTypography.fontFamily)..addFont(Future.value(font)))
      .load();
}
