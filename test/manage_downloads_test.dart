import 'package:al_daa_wal_dawaa/domain/providers/download_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/home_screen.dart';
import 'package:al_daa_wal_dawaa/ui/screens/settings_screen.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/lesson_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

/// دروس محمّلة بلا ملفات: يسجّل ما حُذف من الهاتف فعلاً
class _Downloads extends DownloadNotifier {
  _Downloads(super.ref, List<int> ids) {
    for (final id in ids) {
      setStatus(id, DownloadStatus.downloaded);
    }
  }

  final deleted = <int>[];

  @override
  Future<void> deleteLessons(Iterable<int> lessonIds) async {
    for (final id in lessonIds) {
      deleted.add(id);
      setStatus(id, DownloadStatus.notDownloaded);
    }
  }
}

void main() {
  setUpAll(useTempDatabase);

  late _Downloads downloads;

  Future<void> openSheet(WidgetTester tester) async {
    await usePhone(tester);
    await pumpApp(
      tester,
      home: const SettingsScreen(),
      overrides: [
        downloadStatusProvider
            .overrideWith((ref) => downloads = _Downloads(ref, [1, 3, 5])),
      ],
    );
    await tester.scrollUntilVisible(
      find.text('إدارة الدروس'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('إدارة الدروس'));
    await tester.pumpAndSettle();
  }

  Future<void> closeSheet(WidgetTester tester) async {
    await tester.tapAt(const Offset(200, 40));
    await tester.pumpAndSettle();
    expect(find.text('الدروس المحمّلة'), findsNothing);
  }

  testWidgets('يُحذف الدرس من الهاتف عند إغلاق القائمة', (tester) async {
    await openSheet(tester);
    await tester.tap(find.byTooltip('حذف الدرس 3'));
    await tester.pump();
    expect(downloads.deleted, isEmpty);

    await closeSheet(tester);
    expect(downloads.deleted, [3]);
  });

  // قد يُغلق التطبيق من «التطبيقات الأخيرة» والقائمة مفتوحة، فلا يبقى على
  // الهاتف درس كُتب عليه «حُذف»
  testWidgets('يُحذف الدرس إن غادر المستخدم التطبيق والقائمة مفتوحة',
      (tester) async {
    await openSheet(tester);
    await tester.tap(find.byTooltip('حذف الدرس 3'));
    await tester.pump();

    void become(AppLifecycleState state) =>
        tester.binding.handleAppLifecycleStateChanged(state);
    become(AppLifecycleState.inactive);
    expect(downloads.deleted, isEmpty);
    become(AppLifecycleState.hidden);
    expect(downloads.deleted, [3]);

    become(AppLifecycleState.inactive);
    become(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('حذف الدرس 5'));
    await tester.pump();
    await closeSheet(tester);
    expect(downloads.deleted, [3, 5]);
  });

  testWidgets('لا يتغير عدد الدروس والقائمة تُغلق', (tester) async {
    await openSheet(tester);
    await tester.tap(find.byTooltip('حذف الدرس 3'));
    await tester.pump();
    expect(find.text('درسان'), findsOneWidget);

    await tester.tapAt(const Offset(200, 40));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(downloads.deleted, [3]);
    expect(find.text('درسان'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('«تراجع» يُبقي الدرس محمّلاً', (tester) async {
    await openSheet(tester);
    await tester.tap(find.byTooltip('حذف الدرس 3'));
    await tester.pump();
    await tester.tap(find.text('تراجع'));
    await tester.pump();
    expect(find.byTooltip('حذف الدرس 3'), findsOneWidget);

    await closeSheet(tester);
    expect(downloads.deleted, isEmpty);
  });

  testWidgets('حذف درس لا يحرّك ما تحته، فلا تصيب الضغطة التالية غيره',
      (tester) async {
    await openSheet(tester);
    final below = tester.getCenter(find.byTooltip('حذف الدرس 5'));
    await tester.tap(find.byTooltip('حذف الدرس 3'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byTooltip('حذف الدرس 5')), below);
  });

  // اكتمال التحميل لا يقصّر الصف فتتحرك الدروس التي بعده
  testWidgets('صف الدرس المحمّل بارتفاع غيره، وعلامته تحت أيقونات التحميل',
      (tester) async {
    await usePhone(tester);
    await pumpApp(
      tester,
      home: const HomeScreen(),
      overrides: [
        downloadStatusProvider
            .overrideWith((ref) => downloads = _Downloads(ref, [2])),
      ],
    );
    await tester.pump(const Duration(seconds: 1));

    final rows = find.byType(LessonCard);
    final downloaded = find.byIcon(Icons.check_circle);
    expect(downloaded, findsOneWidget);
    expect(
      tester.getSize(rows.at(1)).height,
      tester.getSize(rows.at(0)).height,
    );
    expect(
      tester.getCenter(downloaded).dx,
      tester.getCenter(find.byIcon(Icons.download).first).dx,
    );
  });
}
