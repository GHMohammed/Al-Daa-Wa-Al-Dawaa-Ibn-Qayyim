import 'dart:convert';
import 'dart:io';

import 'package:al_daa_wal_dawaa/data/local/download_manager.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:al_daa_wal_dawaa/data/models/lesson_model.dart';
import 'package:al_daa_wal_dawaa/data/models/notebook_page.dart';
import 'package:al_daa_wal_dawaa/data/services/device_service.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/download_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/lessons_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/notebook_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/progress_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reading_marks_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reminder_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/book_screen.dart';
import 'package:al_daa_wal_dawaa/ui/screens/bookmarks_screen.dart';
import 'package:al_daa_wal_dawaa/ui/screens/home_screen.dart';
import 'package:al_daa_wal_dawaa/ui/screens/notebook_page_screen.dart';
import 'package:al_daa_wal_dawaa/ui/screens/progress_screen.dart';
import 'package:al_daa_wal_dawaa/ui/screens/reader_screen.dart';
import 'package:al_daa_wal_dawaa/ui/screens/settings_screen.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/annotation_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart'
    show HttpExceptionWithStatus;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

Finder _rich(String text) => find.textContaining(text, findRichText: true);

/// كل ما يظهر من نص في الشاشة، لفحص خلوّه من كلام تقني
String _shown(WidgetTester tester) => [
      for (final t in tester.widgetList<RichText>(find.byType(RichText)))
        if (t.text.style?.fontFamily != 'MaterialIcons') t.text.toPlainText(),
    ].join('\n');

/// تحميل يفشل بالخطأ المعطى
class _BrokenDownloads extends DownloadNotifier {
  _BrokenDownloads(super.ref, this.error);

  final Object error;

  @override
  Future<void> downloadLesson(LessonModel lesson) async => throw error;
}

void main() {
  setUpAll(useTempDatabase);

  final book = ReaderIndex(
    BookModel.fromJson(
      jsonDecode(File('assets/data/book.json').readAsStringSync())
          as Map<String, dynamic>,
    ),
  );

  final page = NotebookPage(
    id: 1,
    title: 'صفحة',
    body: 'نص',
    createdAt: DateTime(2027),
    updatedAt: DateTime(2027),
  );

  Future<void> open(
    WidgetTester tester,
    Widget screen, [
    List<Override> overrides = const [],
  ]) async {
    await usePhone(tester);
    await pumpApp(
      tester,
      home: screen,
      overrides: [
        readingMarksProvider
            .overrideWith((_) => ReadingMarksNotifier.inMemory()),
        ...overrides,
      ],
    );
    await tester.pump(const Duration(seconds: 1));
  }

  group('العدد ومعدوده:', () {
    for (final (days, label) in [
      (1, 'يوم متتالٍ'),
      (2, 'يومان متتاليان'),
      (3, 'أيام متتالية'),
      (11, 'يوماً متتالياً'),
    ]) {
      testWidgets('سلسلة من $days: «$label»', (tester) async {
        await open(tester, const ProgressScreen(), [
          listeningStreakProvider.overrideWithValue(days),
        ]);
        expect(find.text(label), findsOneWidget);
      });
    }

    for (final (seconds, label) in [
      (20 * 60, 'بقي نحو 20 دقيقة لإتمام الشرح'),
      (2 * 3600, 'بقي نحو ساعتين لإتمام الشرح'),
      (3 * 3600, 'بقي نحو 3 ساعات لإتمام الشرح'),
      (61 * 3600, 'بقي نحو 61 ساعة لإتمام الشرح'),
    ]) {
      testWidgets('«$label»', (tester) async {
        await open(tester, const ProgressScreen(), [
          remainingSecondsProvider.overrideWithValue(seconds),
        ]);
        expect(_rich(label), findsOneWidget);
      });
    }

    testWidgets('مجموع الأسبوع، والمعدّل: «ساعة واحدة و3 دقائق»، «نحو يومين»',
        (tester) async {
      await open(tester, const ProgressScreen(), [
        weekListeningProvider.overrideWithValue([
          for (var day = 1; day <= 7; day++)
            (day: DateTime(2027, 1, day), seconds: day == 7 ? 63 * 60 : 0),
        ]),
        // 9 دقائق في اليوم، فيُتم 18 دقيقة في يومين
        remainingSecondsProvider.overrideWithValue(18 * 60),
      ]);
      expect(find.text('ساعة واحدة و3 دقائق'), findsOneWidget);
      expect(find.textContaining('نحو يومين'), findsOneWidget);
    });

    testWidgets('آخر دقائق الدرس في بطاقة الرئيسية', (tester) async {
      await usePhone(tester);
      await pumpApp(
        tester,
        home: const HomeScreen(),
        player: FakePlayer(
          PlayerState(
            currentLesson: testLesson(1),
            status: PlayerStatus.paused,
            position: const Duration(minutes: 51),
            duration: const Duration(minutes: 54),
          ),
        ),
      );
      expect(find.text('بقي 3 دقائق'), findsOneWidget);
    });

    testWidgets('نتائج البحث في الكتاب', (tester) async {
      await open(tester, const BookScreen(), [
        readerIndexProvider.overrideWith((_) async => book),
      ]);
      await tester.tap(find.byTooltip('بحث في الكتاب'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'الفاتحة');
      await tester.pumpAndSettle();
      expect(find.text('3 نتائج'), findsOneWidget);
    });

    test('سلسلة الاستماع في التذكير', () {
      String body(int days) =>
          reminderText(testLesson(7), fresh: false, streak: days).body;
      expect(body(2), contains('استمعت يومين بلا انقطاع'));
      expect(body(5), contains('استمعت 5 أيام بلا انقطاع'));
      expect(body(11), contains('استمعت 11 يوماً بلا انقطاع'));
    });
  });

  group('مصطلح واحد:', () {
    testWidgets('ما في الهاتف «محمّل» في التصفية كما في الإعدادات',
        (tester) async {
      await open(tester, const HomeScreen());
      await tester.tap(find.byTooltip('تصفية الدروس'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('المحمّلة'));
      await tester.pumpAndSettle();
      expect(
        find.text('لم تحمّل أي درس للاستماع بدون إنترنت'),
        findsOneWidget,
      );
    });

    testWidgets('الإعدادات: اسم المؤلف، ووحدة الحجم، وتيليجرام',
        (tester) async {
      await open(tester, const SettingsScreen(), [
        storageUsedProvider.overrideWith((_) async => 42.4),
      ]);
      expect(
        find.text('شرح كتاب الداء والدواء لابن قيم الجوزية'),
        findsOneWidget,
      );
      await tester.dragFrom(const Offset(200, 600), const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('42 م.ب'), findsOneWidget);
      expect(find.text('الدروس المحمّلة: 0 من 83 درساً'), findsOneWidget);
      expect(find.textContaining('تيليجرام'), findsOneWidget);
    });
  });

  group('الأخطاء بالعربية، وبلا كلام تقني:', () {
    const error = SocketException('Failed host lookup: archive.org');
    final latin = RegExp('[A-Za-z]{3}');

    testWidgets('قائمة الدروس، ومعها إعادة المحاولة', (tester) async {
      var tries = 0;
      await open(tester, const HomeScreen(), [
        lessonsProvider.overrideWith((_) async {
          if (tries++ == 0) throw error;
          return testLessons;
        }),
      ]);
      expect(find.text('تعذّر فتح الدروس'), findsOneWidget);
      expect(_shown(tester), isNot(contains(latin)));

      await tester.tap(find.text('أعد المحاولة'));
      await tester.pumpAndSettle();
      expect(find.text('درس 1'), findsWidgets);
    });

    for (final (name, screen) in [
      ('فهرس الكتاب', const BookScreen()),
      ('القارئ', const ReaderScreen(initial: BookPosition(0, 0))),
    ]) {
      testWidgets('$name، ومعه إعادة المحاولة', (tester) async {
        var tries = 0;
        await open(tester, screen, [
          readerIndexProvider.overrideWith((_) async {
            if (tries++ == 0) throw error;
            return book;
          }),
        ]);
        expect(find.text('تعذّر فتح الكتاب'), findsOneWidget);
        expect(_shown(tester), isNot(contains(latin)));

        await tester.tap(find.text('أعد المحاولة'));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('تعذّر فتح الكتاب'), findsNothing);
      });
    }

    const inBrowser =
        'تعذّر تحميل الدرس داخل التطبيق، ويمكنك تحميله عبر المتصفح';
    for (final (cause, message) in [
      (
        error,
        'تعذّر تحميل الدرس، تحقق من الاتصال بالإنترنت ثم أعد المحاولة',
      ),
      (
        const FileSystemException(
          'write failed',
          'lesson_1.mp3',
          OSError('No space left on device', 28),
        ),
        'لا تكفي مساحة هاتفك لهذا الدرس',
      ),
      (
        const HttpExceptionWithStatus(403, 'Invalid statusCode: 403'),
        inBrowser
      ),
      (const NotAudioException(), inBrowser),
    ]) {
      testWidgets('التحميل، ${cause.runtimeType}: «$message»', (tester) async {
        await open(tester, const HomeScreen(), [
          deviceServiceProvider.overrideWithValue(const FakeDevice()),
          downloadStatusProvider
              .overrideWith((ref) => _BrokenDownloads(ref, cause)),
        ]);
        await tester.tap(find.byTooltip('تحميل (19 م.ب)').first);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text(message), findsOneWidget);
        // لا فائدة من المتصفح بلا اتصال أو بلا مساحة
        expect(
          find.text('المتصفح'),
          message == inBrowser ? findsOneWidget : findsNothing,
        );
      });
    }
  });

  group('التلميحات:', () {
    for (final (name, screen, button, hint) in [
      (
        'الدروس',
        const HomeScreen(),
        'ابحث في الدروس',
        'اكتب كلمة من عنوان الدرس',
      ),
      (
        'الكتاب',
        const BookScreen(),
        'بحث في الكتاب',
        'اكتب كلمة تبحث عنها، مثل: الدعاء، التوبة، القلب',
      ),
      ('الدفتر', const BookmarksScreen(), 'ابحث في دفترك', 'اكتب كلمة من'),
    ]) {
      testWidgets('البحث في $name: الرسائل في الوسط', (tester) async {
        await open(tester, screen, [
          readerIndexProvider.overrideWith((_) async => book),
          // زر البحث في الدفتر لا يظهر قبل أن يُكتب فيه شيء
          notebookProvider.overrideWith((_) => FakeNotebook([page])),
        ]);
        await tester.tap(find.byTooltip(button));
        await tester.pumpAndSettle();
        final middle = tester.view.physicalSize.width / 2.625 / 2;
        expect(
          tester.getCenter(find.textContaining(hint)).dx,
          moreOrLessEquals(middle, epsilon: 1),
        );

        await tester.enterText(find.byType(TextField), 'ززز');
        await tester.pumpAndSettle();
        expect(
          tester.getCenter(find.textContaining('«ززز»')).dx,
          moreOrLessEquals(middle, epsilon: 1),
        );
      });
    }

    // الألف أول الكلمة خط قائم كالمؤشر، فيُقرأ التلميح ناقصاً: «كتب…»
    testWidgets('لا يبدأ تلميح الكتابة بألف يخفيها المؤشر', (tester) async {
      Iterable<String> hints() => [
            for (final f
                in tester.widgetList<TextField>(find.byType(TextField)))
              f.decoration?.hintText ?? '',
          ];

      await open(tester, const NotebookPageScreen());
      expect(hints(), everyElement(isNot(startsWith('ا'))));

      await open(
        tester,
        Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => showNoteEditor(
                context,
                ref,
                lessonId: 7,
                position: Duration.zero,
              ),
              child: const Text('ملاحظة'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('ملاحظة'));
      await tester.pumpAndSettle();
      expect(hints(), hasLength(1));
      expect(hints().single, isNot(startsWith('ا')));
    });
  });
}
