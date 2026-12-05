import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/core/utils/arabic_text.dart';
import 'package:al_daa_wal_dawaa/data/models/reading_mark_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/annotations_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/lessons_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reading_marks_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/book_screen.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/annotation_widgets.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/notebook_sheet.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/page_header.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/reading_mark_widgets.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/status_bar_scrim.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

enum _Kind {
  all('الكل'),
  bookmarks('العلامات'),
  notes('الملاحظات'),
  book('الكتاب');

  const _Kind(this.label);
  final String label;
}

final _kindProvider = StateProvider.autoDispose<_Kind>((ref) => _Kind.all);

/// الدرس المختار للتصفية (null = كل الدروس)
final _lessonFilterProvider = StateProvider.autoDispose<int?>((ref) => null);

/// هل تحوي [fields] كل كلمات [query]؟ بلا تشكيل، والهمزات والتاء المربوطة
/// والألف المقصورة موحّدة
bool matchesQuery(String query, Iterable<String?> fields) {
  final words = normalizeArabic(query.trim())
      .split(' ')
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return true;
  final haystack = normalizeArabic(fields.whereType<String>().join(' '));
  return words.every(haystack.contains);
}

/// هل يطابق عنصر من «علاماتي» البحث؟ في اسمه ونص ملاحظته وكلمته وفصله،
/// وللدروس رقم الدرس وعنوانه
bool markMatches(
  Object item,
  String query,
  ReaderIndex? index,
  Map<int, String> titles,
) =>
    matchesQuery(
        query,
        switch (item) {
          ReadingMark m => [
              m.label,
              m.word,
              m.note,
              readingMarkPlace(index, m),
              if (m.voiceNotes.isNotEmpty) 'ملاحظة صوتية',
            ],
          AnnotationItem a => [
              a.text,
              'الدرس ${a.lessonId}',
              titles[a.lessonId],
              if (a.isVoice) 'ملاحظة صوتية',
            ],
          _ => const <String>[],
        });

/// «علاماتي» — كل العلامات والملاحظات من جميع الدروس، وعلامات الكتاب،
/// الأحدث أولاً
class BookmarksScreen extends ConsumerWidget {
  const BookmarksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final kind = ref.watch(_kindProvider);
    final lessonFilter = ref.watch(_lessonFilterProvider);
    final all = ref.watch(annotationsProvider).all;
    final marks = ref.watch(readingMarksProvider);
    final byKind = switch (kind) {
      _Kind.all => all,
      _Kind.bookmarks => all.where((i) => !i.isNote).toList(),
      _Kind.notes => all.where((i) => i.isNote).toList(),
      _Kind.book => const <AnnotationItem>[],
    };
    // داخل درس واحد: الترتيب حسب الموضع في الصوت أنفع من تاريخ الإضافة
    final audio = lessonFilter == null
        ? byKind
        : (byKind.where((i) => i.lessonId == lessonFilter).toList()
          ..sort((a, b) => a.position.compareTo(b.position)));
    // علامات الكتاب لا تتبع درساً، فتغيب عند تصفية درس. ما عليه ملاحظة
    // منها يظهر أيضاً مع الملاحظات
    final bookMarks = lessonFilter != null
        ? const <ReadingMark>[]
        : switch (kind) {
            _Kind.all || _Kind.book => marks,
            _Kind.notes => marks.where((m) => m.hasNote).toList(),
            _Kind.bookmarks => const <ReadingMark>[],
          };
    final items = <Object>[...audio, ...bookMarks];
    if (lessonFilter == null) {
      items.sort((a, b) => _createdAt(b).compareTo(_createdAt(a)));
    }
    final hasAny = all.isNotEmpty || marks.isNotEmpty;
    final titles = {
      for (final l in ref.watch(lessonsProvider).valueOrNull ?? const [])
        l.lesson.id: l.lesson,
    };

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: StatusBarScrim(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    PageHeader(
                      title: 'علاماتي',
                      subtitle:
                          'العلامات والملاحظات التي حفظتها أثناء الاستماع والقراءة',
                      trailing: hasAny
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.auto_stories_outlined),
                                  color: colors.textMuted,
                                  tooltip: 'دفتر فوائدي',
                                  onPressed: () =>
                                      showNotebookSheet(context, ref),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.search_rounded),
                                  color: colors.textMuted,
                                  tooltip: 'ابحث في علاماتك وملاحظاتك',
                                  onPressed: () => showSearch<void>(
                                    context: context,
                                    delegate: MarksSearchDelegate(),
                                  ),
                                ),
                              ],
                            )
                          : null,
                    ),
                    if (hasAny)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          AppSpacing.md,
                          AppSpacing.md,
                          AppSpacing.xs,
                        ),
                        // تصفية الدرس أيقونة في سطر الأنواع نفسه
                        child: Row(
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: AppSpacing.xs,
                                runSpacing: AppSpacing.xs,
                                children: [
                                  for (final k in _Kind.values)
                                    ChoiceChip(
                                      label: Text(k.label),
                                      selected: k == kind,
                                      showCheckmark: false,
                                      onSelected: (_) => ref
                                          .read(_kindProvider.notifier)
                                          .state = k,
                                    ),
                                ],
                              ),
                            ),
                            _LessonFilterButton(
                              selected: lessonFilter,
                              all: all,
                              titles: {
                                for (final e in titles.entries)
                                  e.key: e.value.title,
                              },
                            ),
                          ],
                        ),
                      ),
                    if (lessonFilter != null && titles[lessonFilter] != null)
                      Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          AppSpacing.lg,
                          AppSpacing.xs,
                          AppSpacing.xs,
                          AppSpacing.xxs,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'الدرس $lessonFilter: '
                                '${titles[lessonFilter]!.title}',
                                style: text.titleSmall,
                              ),
                            ),
                            IconButton(
                              tooltip: 'إلغاء تصفية الدرس',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.close_rounded,
                                size: 20,
                                color: colors.textMuted,
                              ),
                              onPressed: () => ref
                                  .read(_lessonFilterProvider.notifier)
                                  .state = null,
                            ),
                          ],
                        ),
                      ),
                    if (hasAny && items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xl,
                          vertical: AppSpacing.xxl,
                        ),
                        child: Column(
                          children: [
                            Text(
                              lessonFilter == null
                                  ? 'لا يوجد شيء من هذا النوع بعد'
                                  : 'لا يوجد شيء من هذا النوع في هذا الدرس',
                              textAlign: TextAlign.center,
                              style: text.bodyMedium
                                  ?.copyWith(color: colors.textMuted),
                            ),
                            TextButton(
                              onPressed: () {
                                ref.read(_kindProvider.notifier).state =
                                    _Kind.all;
                                ref.read(_lessonFilterProvider.notifier).state =
                                    null;
                              },
                              child: const Text('عرض الكل'),
                            ),
                          ],
                        ),
                      )
                    else if (items.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xl,
                          vertical: AppSpacing.xxxl,
                        ),
                        child: Column(
                          children: [
                            Icon(
                              Icons.bookmarks_outlined,
                              size: 40,
                              color: colors.ringTrack,
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              'احفظ المواضع المهمة أثناء الاستماع والقراءة',
                              style: text.titleSmall,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: AppSpacing.xxs),
                            Text(
                              'اضغط «علامة» أو «ملاحظة» في المشغّل، أو اضغط مطوّلاً على كلمة في الكتاب واختر «ضع علامة»، وستجدها هنا لتعود إليها متى شئت.',
                              style: text.bodySmall
                                  ?.copyWith(color: colors.textMuted),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      )
                    else
                      for (final item in items)
                        _MarkItemTile(
                          item: item,
                          // اسم الدرس مكرر إذا كانت القائمة لدرس واحد
                          showLesson: lessonFilter == null,
                        ),
                    const SizedBox(height: AppSpacing.lg),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

DateTime _createdAt(Object item) => switch (item) {
      ReadingMark m => m.createdAt,
      AnnotationItem a => a.createdAt,
      _ => DateTime(0),
    };

/// أيقونة تصفية الدرس — تفتح قائمة بالدروس التي فيها علامات أو ملاحظات،
/// وعليها رقم الدرس المختار
class _LessonFilterButton extends ConsumerWidget {
  const _LessonFilterButton({
    required this.selected,
    required this.all,
    required this.titles,
  });

  final int? selected;
  final List<AnnotationItem> all;
  final Map<int, String> titles;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final id = selected;
    final icon = Icon(
      Icons.filter_list_rounded,
      color: id == null ? colors.textMuted : colors.brand,
    );
    return IconButton(
      tooltip: id == null ? 'تصفية حسب الدرس' : 'الدرس $id — تغيير التصفية',
      style: id == null
          ? null
          : IconButton.styleFrom(backgroundColor: colors.accentContainer),
      icon: id == null
          ? icon
          : Badge(
              label: Text('$id'),
              backgroundColor: colors.brand,
              textColor: Colors.white,
              child: icon,
            ),
      onPressed: () => _pick(context, ref),
    );
  }

  Future<void> _pick(BuildContext context, WidgetRef ref) async {
    // عدد العلامات والملاحظات لكل درس فيه شيء محفوظ
    final counts = <int, ({int marks, int notes})>{};
    for (final i in all) {
      final c = counts[i.lessonId] ?? (marks: 0, notes: 0);
      counts[i.lessonId] = i.isNote
          ? (marks: c.marks, notes: c.notes + 1)
          : (marks: c.marks + 1, notes: c.notes);
    }
    final lessons = counts.keys.toList()..sort();

    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final colors = ctx.colors;
        final text = Theme.of(ctx).textTheme;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.9,
          builder: (_, scroll) => ListView(
            controller: scroll,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.xs,
                ),
                child: Text('اختر درساً', style: text.titleMedium),
              ),
              ListTile(
                leading: const Icon(Icons.select_all_rounded),
                title: const Text('كل الدروس'),
                selected: selected == null,
                selectedColor: colors.brand,
                onTap: () => Navigator.pop(ctx, -1),
              ),
              for (final id in lessons)
                ListTile(
                  selected: selected == id,
                  selectedColor: colors.brand,
                  selectedTileColor: colors.accentContainer,
                  leading: CircleAvatar(
                    radius: 18,
                    backgroundColor: colors.accentContainer,
                    foregroundColor: colors.onAccentContainer,
                    child: Text('$id', style: const TextStyle(fontSize: 13)),
                  ),
                  title: Text(
                    titles[id] ?? 'الدرس $id',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      if (counts[id]!.marks > 0) 'علامات: ${counts[id]!.marks}',
                      if (counts[id]!.notes > 0)
                        'ملاحظات: ${counts[id]!.notes}',
                    ].join('، '),
                    style: text.labelMedium?.copyWith(color: colors.textMuted),
                  ),
                  onTap: () => Navigator.pop(ctx, id),
                ),
            ],
          ),
        );
      },
    );
    if (picked == null) return;
    ref.read(_lessonFilterProvider.notifier).state = picked < 0 ? null : picked;
  }
}

/// صف علامة أو ملاحظة من درس أو الكتاب، يفتح موضعها
class _MarkItemTile extends ConsumerWidget {
  const _MarkItemTile({required this.item, this.showLesson = true});

  final Object item;
  final bool showLesson;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final item = this.item;
    if (item is ReadingMark) {
      return ReadingMarkTile(
        mark: item,
        onTap: () => openReader(context, item.position, length: item.length),
      );
    }
    if (item is! AnnotationItem) return const SizedBox.shrink();
    final lesson = ref
        .watch(lessonsProvider)
        .valueOrNull
        ?.map((l) => l.lesson)
        .where((l) => l.id == item.lessonId)
        .firstOrNull;
    return AnnotationTile(
      item: item,
      lessonTitle: showLesson ? lesson?.title : null,
      onTap: () {
        if (lesson == null) return;
        final player = ref.read(playerProvider.notifier);
        final at = Duration(seconds: item.position);
        if (ref.read(playerProvider).currentLesson?.id == lesson.id) {
          player.seek(at);
        } else {
          player.play(lesson, startPosition: at);
        }
        context.push('/player/${lesson.id}');
      },
    );
  }
}

/// البحث في كل العلامات والملاحظات، من الدروس والكتاب
class MarksSearchDelegate extends SearchDelegate<void> {
  MarksSearchDelegate()
      : super(
          searchFieldLabel: 'ابحث في علاماتك وملاحظاتك',
          keyboardType: TextInputType.text,
        );

  @override
  ThemeData appBarTheme(BuildContext context) => Theme.of(context).copyWith(
        inputDecorationTheme: const InputDecorationTheme(
          border: InputBorder.none,
        ),
      );

  @override
  List<Widget> buildActions(BuildContext context) => [
        if (query.isNotEmpty)
          IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: 'مسح',
            onPressed: () => query = '',
          ),
      ];

  @override
  Widget buildLeading(BuildContext context) => IconButton(
        icon: const Icon(Icons.arrow_forward_rounded),
        tooltip: 'رجوع',
        onPressed: () => close(context, null),
      );

  @override
  Widget buildResults(BuildContext context) => _results();

  @override
  Widget buildSuggestions(BuildContext context) => _results();

  Widget _results() => Consumer(
        builder: (context, ref, _) {
          final muted = Theme.of(context)
              .textTheme
              .bodyMedium
              ?.copyWith(color: context.colors.textMuted);
          final q = query.trim();
          if (q.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Text(
                'اكتب كلمة من اسم العلامة أو نص الملاحظة، أو عنوان الدرس أو رقمه',
                textAlign: TextAlign.center,
                style: muted,
              ),
            );
          }
          final index = ref.watch(readerIndexProvider).valueOrNull;
          final titles = <int, String>{
            for (final l in ref.watch(lessonsProvider).valueOrNull ?? const [])
              l.lesson.id: l.lesson.title,
          };
          final hits = <Object>[
            ...ref.watch(annotationsProvider).all,
            ...ref.watch(readingMarksProvider),
          ]
            ..retainWhere((i) => markMatches(i, q, index, titles))
            ..sort((a, b) => _createdAt(b).compareTo(_createdAt(a)));
          if (hits.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Text(
                'لا نتائج لـ «$q»',
                textAlign: TextAlign.center,
                style: muted,
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
            itemCount: hits.length,
            itemBuilder: (_, i) => _MarkItemTile(item: hits[i]),
          );
        },
      );
}
