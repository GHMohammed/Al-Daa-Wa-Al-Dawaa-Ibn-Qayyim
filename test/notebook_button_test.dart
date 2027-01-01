import 'package:al_daa_wal_dawaa/data/models/notebook_page.dart';
import 'package:al_daa_wal_dawaa/domain/providers/notebook_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/bookmarks_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  setUpAll(useTempDatabase);

  final day = DateTime(2027, 1, 1, 9);
  List<NotebookPage> pages(int count) => [
        for (var id = 1; id <= count; id++)
          NotebookPage(
            id: id,
            title: 'صفحة رقم $id',
            body: 'نص',
            createdAt: day.add(Duration(minutes: id)),
            updatedAt: day,
          ),
      ];

  final button = find.widgetWithText(FloatingActionButton, 'صفحة');

  Future<void> scroll(WidgetTester tester, double dy) async {
    await tester.dragFrom(const Offset(200, 500), Offset(0, dy));
    await tester.pumpAndSettle();
  }

  testWidgets('زر «صفحة» يختفي أثناء النزول ويعود مع الصعود', (tester) async {
    await usePhone(tester);
    await pumpApp(
      tester,
      home: const BookmarksScreen(),
      overrides: [
        notebookProvider.overrideWith((_) => FakeNotebook(pages(20)))
      ],
    );
    await tester.pumpAndSettle();
    expect(button, findsOneWidget);

    await scroll(tester, -200);
    expect(button, findsNothing);

    await scroll(tester, 60);
    expect(button, findsOneWidget);
  });

  testWidgets('إن قصرت القائمة حتى لم تعد تُمرَّر عاد الزر', (tester) async {
    await usePhone(tester);
    final notebook = FakeNotebook(pages(20));
    await pumpApp(
      tester,
      home: const BookmarksScreen(),
      overrides: [notebookProvider.overrideWith((_) => notebook)],
    );
    await tester.pumpAndSettle();
    await scroll(tester, -200);
    expect(button, findsNothing);

    notebook.show(pages(1));
    await tester.pumpAndSettle();
    expect(button, findsOneWidget);
  });
}
