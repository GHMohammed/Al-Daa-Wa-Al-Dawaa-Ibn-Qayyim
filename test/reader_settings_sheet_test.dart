import 'dart:convert';
import 'dart:io';

import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reading_marks_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/reader_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late ReaderIndex index;

  setUpAll(() {
    final raw = File('assets/data/book.json').readAsStringSync();
    index = ReaderIndex(
      BookModel.fromJson(jsonDecode(raw) as Map<String, dynamic>),
    );
  });

  testWidgets('reading settings fit a small phone: every option reachable',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    // هاتف صغير: 360×640
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    // البحث بتسميات قارئ الشاشة يتطلب تفعيلها
    final semantics = tester.ensureSemantics();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          readerIndexProvider.overrideWith((ref) async => index),
          readingMarksProvider
              .overrideWith((ref) => ReadingMarksNotifier.inMemory()),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Directionality(
            textDirection: TextDirection.rtl,
            child: ReaderScreen(initial: BookPosition(0, 0)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('إعدادات القراءة'));
    await tester.pumpAndSettle();

    // لا تجاوز في الرسم (يظهر استثناءً في الاختبار لو حدث)
    expect(tester.takeException(), isNull);
    expect(find.text('إعدادات القراءة'), findsOneWidget);

    // آخر خيار في اللوحة: لون الصفحة «داكن» — يمكن الوصول إليه بالتمرير
    final lastOption = find.bySemanticsLabel(RegExp('^لون الصفحة داكن'));
    await tester.scrollUntilVisible(
      lastOption,
      200,
      // الأول هو تمرير اللوحة نفسها (شبكة الخطوط داخلها لا تتمرّر)
      scrollable: find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.tap(lastOption);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // الخطوط الأربعة كلها في اللوحة
    for (final f in ReaderFont.values) {
      expect(find.bySemanticsLabel(RegExp('^خط ${f.label}')), findsOneWidget);
    }
    semantics.dispose();
  });
}
