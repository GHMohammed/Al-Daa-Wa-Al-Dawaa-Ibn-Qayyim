import 'package:al_daa_wal_dawaa/data/models/lesson_model.dart';
import 'package:al_daa_wal_dawaa/data/models/progress_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/download_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/lessons_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/progress_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum LessonFilter {
  all('الكل'),
  inProgress('قيد الاستماع'),
  completed('المكتملة'),
  downloaded('المحمّلة');

  const LessonFilter(this.label);
  final String label;
}

final lessonFilterProvider =
    StateProvider<LessonFilter>((ref) => LessonFilter.all);

/// الدروس بعد تطبيق التصفية المختارة في الرئيسية
final filteredLessonsProvider = Provider<AsyncValue<List<LessonModel>>>((ref) {
  final filter = ref.watch(lessonFilterProvider);
  final progress = ref.watch(progressMapProvider);
  final downloads = ref.watch(downloadStatusProvider);

  return ref.watch(lessonsProvider).whenData((items) {
    final lessons = items.map((i) => i.lesson);
    bool done(LessonModel l) {
      final p = progress[l.id];
      return p != null && isProgressCompleted(p);
    }

    return switch (filter) {
      LessonFilter.all => lessons.toList(),
      LessonFilter.completed => lessons.where(done).toList(),
      LessonFilter.inProgress => lessons
          .where((l) => !done(l) && (progress[l.id]?.position ?? 0) > 0)
          .toList(),
      LessonFilter.downloaded => lessons
          .where((l) => downloads[l.id] == DownloadStatus.downloaded)
          .toList(),
    };
  });
});

class ContinueItem {
  const ContinueItem({required this.lesson, this.progress});

  final LessonModel lesson;
  final ProgressModel? progress;

  bool get isFresh => (progress?.position ?? 0) == 0;
}

/// آخر درس غير مكتمل استُمع إليه، وإلا أول درس لم يكتمل.
/// null إذا اكتمل الكتاب كله
final _unfinishedLessonProvider = Provider<ContinueItem?>((ref) {
  final lessons = ref.watch(lessonsProvider).valueOrNull ?? const [];
  final progress = ref.watch(progressMapProvider);
  final unfinished = [
    for (final LessonWithProgress(:lesson) in lessons)
      ContinueItem(lesson: lesson, progress: progress[lesson.id]),
  ].where((i) => i.progress == null || !isProgressCompleted(i.progress!));
  final started = unfinished.where((i) => !i.isFresh).toList()
    ..sort((a, b) => b.progress!.lastPlayed.compareTo(a.progress!.lastPlayed));
  return started.firstOrNull ?? unfinished.firstOrNull;
});

/// الدرس المعروض في بطاقة «أكمل الاستماع»: الدرس الذي في المشغّل ما لم ينتهِ،
/// وإلا ما لم يكتمل من غيره
final continueLessonProvider = Provider<ContinueItem?>((ref) {
  if (ref.watch(lessonsProvider).valueOrNull == null) return null;
  final current = ref.watch(
    playerProvider.select((s) => s.hasEnded ? null : s.currentLesson),
  );
  if (current == null) return ref.watch(_unfinishedLessonProvider);
  return ContinueItem(
    lesson: current,
    progress: ref.watch(progressMapProvider)[current.id],
  );
});

/// الدرس الذي يسمّيه التذكير. قد يُضغط والتطبيق مغلق، والدرس المكتمل يُفتح
/// حينها من أوله، فلا يُسمّى ولو بقي منه شيء في المشغّل
final reminderLessonProvider = Provider<ContinueItem?>((ref) {
  final item = ref.watch(continueLessonProvider);
  final progress = item?.progress;
  return progress != null && isProgressCompleted(progress)
      ? ref.watch(_unfinishedLessonProvider)
      : item;
});
