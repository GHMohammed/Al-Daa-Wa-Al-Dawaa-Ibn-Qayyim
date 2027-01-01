import 'dart:convert';
import 'dart:io';

import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/data/models/annotation_model.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:al_daa_wal_dawaa/data/models/notebook_page.dart';
import 'package:al_daa_wal_dawaa/data/models/progress_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/annotations_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/download_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/notebook_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/progress_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reading_marks_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/voice_note_player_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/bookmarks_screen.dart';
import 'package:al_daa_wal_dawaa/ui/screens/home_screen.dart';
import 'package:al_daa_wal_dawaa/ui/screens/notebook_page_screen.dart';
import 'package:al_daa_wal_dawaa/ui/screens/player_screen.dart';
import 'package:al_daa_wal_dawaa/ui/screens/progress_screen.dart';
import 'package:al_daa_wal_dawaa/ui/screens/reader_screen.dart';
import 'package:al_daa_wal_dawaa/ui/screens/settings_screen.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/lesson_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';
import 'readable.dart';

final _t = DateTime(2027, 1, 1, 9);

ProgressModel _progress(int lesson, int at, {bool completed = false}) =>
    ProgressModel(
      lessonId: lesson,
      position: at,
      totalDuration: 3259,
      completed: completed,
      lastPlayed: _t,
    );

/// مستخدم له في كل شاشة شيء: درس مكتمل، ودرس في منتصفه، وتحميل جارٍ،
/// وعلامة، وملاحظة مكتوبة، وملاحظة صوتية، وصفحة في الدفتر
Future<void> _open(
  WidgetTester tester,
  Widget screen, {
  bool dark = true,
  Map<String, Object> prefs = const {},
  ReaderIndex? book,
}) async {
  await usePhone(tester);
  await pumpApp(
    tester,
    dark: dark,
    prefs: prefs,
    home: screen,
    player: FakePlayer(
      PlayerState(
        currentLesson: testLesson(7),
        status: PlayerStatus.playing,
        position: const Duration(minutes: 24, seconds: 10),
        duration: const Duration(minutes: 54, seconds: 19),
      ),
    ),
    overrides: [
      downloadStatusProvider.overrideWith(
        (ref) => DownloadNotifier(ref)
          ..setStatus(1, DownloadStatus.downloaded)
          ..setStatus(2, DownloadStatus.downloading),
      ),
      progressMapProvider.overrideWith(
        (_) => ProgressNotifier()
          ..update(_progress(1, 3259, completed: true))
          ..update(_progress(7, 1450)),
      ),
      voiceNotePlayerProvider.overrideWith((_) => FakeVoicePlayer()),
      readingMarksProvider.overrideWith((_) => ReadingMarksNotifier.inMemory()),
      if (book != null) readerIndexProvider.overrideWith((_) async => book),
      annotationsProvider.overrideWith(
        (_) => FakeAnnotations(
          AnnotationsState(
            bookmarks: [
              BookmarkModel(
                id: 1,
                lessonId: 7,
                position: 326,
                label: 'الفرق بين الرجاء والغرور',
                createdAt: _t,
              ),
            ],
            notes: [
              NoteModel(
                id: 1,
                lessonId: 7,
                position: 900,
                text: 'الدعاء سلاح المؤمن',
                createdAt: _t,
                updatedAt: _t,
              ),
              NoteModel(
                id: 2,
                lessonId: 7,
                position: 1000,
                audioPath: 'a.m4a',
                createdAt: _t,
                updatedAt: _t,
              ),
            ],
          ),
        ),
      ),
      notebookProvider.overrideWith(
        (_) => FakeNotebook([
          NotebookPage(
            id: 1,
            title: 'حضور القلب',
            body: 'ما الذي يمنعني؟',
            kind: PageKind.question,
            lessonId: 3,
            lessonPosition: 1520,
            createdAt: _t,
            updatedAt: _t,
          ),
        ]),
      ),
    ],
  );
  // الأولى تبدأ حركة تبدّل الألوان، والثانية تُتمّها
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(useTempDatabase);

  final screens = <String, Widget>{
    'الرئيسية': const HomeScreen(),
    'المشغّل': const PlayerScreen(lessonId: 7),
    'صفحة الدفتر': const NotebookPageScreen(lessonId: 7, lessonPosition: 600),
    'دفتري': const BookmarksScreen(),
    'تقدمي': const ProgressScreen(),
    'الإعدادات': const SettingsScreen(),
  };

  group('كل ما يُلمس 48×48 على الأقل، وله اسم يقرؤه قارئ الشاشة:', () {
    for (final MapEntry(key: name, value: screen) in screens.entries) {
      testWidgets(name, (tester) async {
        final semantics = tester.ensureSemantics();
        await _open(tester, screen);
        // الشاشة كلها لا أعلاها فقط
        for (var part = 0; part < 3; part++) {
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await tester.dragFrom(const Offset(200, 600), const Offset(0, -500));
          await tester.pump(const Duration(seconds: 1));
        }
        semantics.dispose();
      });
    }
  });

  group('كل نص يُقرأ على خلفيته:', () {
    for (final dark in [true, false]) {
      for (final MapEntry(key: name, value: screen) in screens.entries) {
        testWidgets('$name، ${dark ? 'داكن' : 'فاتح'}', (tester) async {
          await _open(tester, screen, dark: dark);
          expect(unreadable(tester), isEmpty);
        });
      }
    }

    final raw = File('assets/data/book.json').readAsStringSync();
    final book = ReaderIndex(
      BookModel.fromJson(jsonDecode(raw) as Map<String, dynamic>),
    );
    for (final theme in ReaderTheme.values) {
      testWidgets('القارئ، ${theme.label}', (tester) async {
        await _open(
          tester,
          const ReaderScreen(initial: BookPosition(1, 0)),
          prefs: {'reader_theme': theme.name},
          book: book,
        );
        // عنوان الفصل فوق أول فقرة فيه
        await tester.drag(find.byType(Scaffold), const Offset(0, 200));
        await tester.pump();
        expect(unreadable(tester), isEmpty);
      });
    }
  });

  testWidgets('ما فوق الأخضر والذهبي والأحمر يُقرأ في الوضعين', (tester) async {
    for (final dark in [true, false]) {
      await _open(tester, const HomeScreen(), dark: dark);
      final context = tester.element(find.byType(HomeScreen));
      final colors = context.colors;

      // الدرس 1 مكتمل: رقمه داخل الدائرة الخضراء
      final number = tester.widget<Text>(
        find.descendant(
          of: find.byType(LessonNumberRing).first,
          matching: find.text('1'),
        ),
      );
      expect(contrast(number.style!.color!, colors.brand), greaterThan(4.5));
      expect(contrast(colors.onBrand, colors.danger), greaterThan(4.5));
    }

    await _open(tester, const NotebookPageScreen(lessonId: 7));
    await tester.tap(find.text('سؤال'));
    await tester.pump(const Duration(seconds: 1));
    expect(unreadable(tester), isEmpty);
  });

  testWidgets('شريط الدرس يُقرأ بالدقائق لا بالنسبة', (tester) async {
    final semantics = tester.ensureSemantics();
    await _open(tester, const PlayerScreen(lessonId: 7));
    expect(
      tester.getSemantics(find.byType(Slider)),
      isSemantics(
        label: 'موضع الاستماع',
        value: 'الدقيقة 24 من 54',
        isSlider: true,
        hasIncreaseAction: true,
        hasDecreaseAction: true,
      ),
    );
    semantics.dispose();
  });

  testWidgets('علامة الدرس المحمَّل لها اسم', (tester) async {
    final semantics = tester.ensureSemantics();
    await _open(tester, const HomeScreen());
    // ضمن وصف بطاقة الدرس الأول وحدها
    expect(find.bySemanticsLabel(RegExp('محمّل')), findsOneWidget);
    semantics.dispose();
  });
}
