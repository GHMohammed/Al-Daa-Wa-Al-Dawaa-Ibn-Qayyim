import 'dart:convert';
import 'dart:io';

import 'package:al_daa_wal_dawaa/data/local/database_helper.dart';
import 'package:al_daa_wal_dawaa/data/models/lesson_model.dart';
import 'package:al_daa_wal_dawaa/data/models/progress_model.dart';
import 'package:al_daa_wal_dawaa/data/services/device_service.dart';
import 'package:al_daa_wal_dawaa/domain/providers/download_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/lessons_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/progress_provider.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/bulk_download_section.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/download_button.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/lesson_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  setUpAll(useTempDatabase);

  group('the lesson list', () {
    final lessons = (jsonDecode(
      File('assets/data/lessons.json').readAsStringSync(),
    ) as List)
        .map((e) => LessonModel.fromJson(e as Map<String, dynamic>))
        .toList();

    test('each length belongs to the size of its own file', () {
      // الملفات بمعدل 32 أو 48 كيلوبت في الثانية؛ خارجهما تقدير لا قياس
      for (final l in lessons) {
        expect(
          l.sizeBytes * 8 / 1000 / l.duration,
          inInclusiveRange(31.5, 48.5),
          reason: 'lesson ${l.id}',
        );
      }
    });

    test('adds up to 61 hours and 1.1 GB', () {
      final seconds = lessons.fold<int>(0, (sum, l) => sum + l.duration);
      final bytes = lessons.fold<int>(0, (sum, l) => sum + l.sizeBytes);
      expect(seconds / 3600, closeTo(61.3, 0.1));
      expect(formatBytes(bytes), '1.1 غ.ب');
    });
  });

  test('what is left to download adds up the sizes of those files', () async {
    final container = ProviderContainer(
      overrides: [
        deviceServiceProvider.overrideWithValue(const FakeDevice()),
        lessonsProvider.overrideWith(
          (_) async => [
            LessonWithProgress(lesson: testLesson(1, sizeMB: 20)),
            LessonWithProgress(lesson: testLesson(2, sizeMB: 14)),
            LessonWithProgress(lesson: testLesson(3, sizeMB: 10.5)),
          ],
        ),
        downloadStatusProvider.overrideWith(
          (ref) =>
              DownloadNotifier(ref)..setStatus(2, DownloadStatus.downloaded),
        ),
      ],
    );
    addTearDown(container.dispose);

    final estimate = await container.read(bulkEstimateProvider.future);
    expect(estimate.count, 2);
    expect(estimate.bytes, 30.5 * 1024 * 1024);
  });

  test('the time left goes by the length of each lesson', () async {
    // الإصدارات السابقة حفظت «60 دقيقة» لدرس لم يبدأ فعلاً
    await DatabaseHelper.instance.saveProgress(
      ProgressModel(
        lessonId: 1,
        position: 600,
        totalDuration: 3600,
        completed: false,
        lastPlayed: DateTime(2026, 12, 31),
      ),
    );
    final container = ProviderContainer(
      overrides: [
        lessonsProvider.overrideWith(
          (_) async => [
            LessonWithProgress(lesson: testLesson(1, duration: 3000)),
            LessonWithProgress(lesson: testLesson(2, duration: 2000)),
          ],
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(lessonsProvider.future);
    container.read(progressMapProvider);
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(container.read(remainingSecondsProvider), 2400 + 2000);
  });

  testWidgets('the download button gives the size of its file', (tester) async {
    await pumpApp(
      tester,
      home: Scaffold(
        body: DownloadButton(lesson: testLesson(7), compact: true),
      ),
    );
    expect(find.byTooltip('تحميل (19 م.ب)'), findsOneWidget);
  });

  testWidgets('on mobile data it asks with the size of its file',
      (tester) async {
    await pumpApp(
      tester,
      home: Scaffold(
        body: DownloadButton(lesson: testLesson(7), compact: true),
      ),
      overrides: [
        deviceServiceProvider
            .overrideWithValue(const FakeDevice(kind: NetworkKind.metered)),
      ],
    );
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(find.textContaining('(نحو 19 م.ب)'), findsOneWidget);
  });

  testWidgets('a lesson not started yet says how long it is', (tester) async {
    await pumpApp(
      tester,
      home: Scaffold(body: LessonCard(lesson: testLesson(7, duration: 3259))),
    );
    expect(find.text('54 دقيقة، لم تبدأ بعد'), findsOneWidget);
  });
}
