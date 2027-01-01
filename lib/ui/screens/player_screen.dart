import 'dart:math' as math;

import 'package:al_daa_wal_dawaa/core/constants/app_constants.dart';
import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/core/utils/arabic_count.dart';
import 'package:al_daa_wal_dawaa/data/models/lesson_model.dart';
import 'package:al_daa_wal_dawaa/data/models/book_model.dart';
import 'package:al_daa_wal_dawaa/domain/providers/annotations_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/lessons_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/player_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/progress_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/sleep_timer_provider.dart';
import 'package:al_daa_wal_dawaa/ui/screens/book_screen.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/annotation_widgets.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/islamic_pattern.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/lesson_card.dart';
import 'package:al_daa_wal_dawaa/ui/screens/notebook_page_screen.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/playback_direction.dart';
import 'package:al_daa_wal_dawaa/ui/widgets/voice_recorder_sheet.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// شاشة المشغّل الكامل
class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({
    super.key,
    required this.lessonId,
    this.startPlaying = false,
  });

  final int lessonId;

  /// من التذكير: يعمل الدرس فور الفتح ولو كان موقوفاً في المشغّل
  final bool startPlaying;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensurePlaying());
  }

  Future<void> _ensurePlaying() async {
    try {
      // من التذكير والتطبيق مغلق تُفتح الشاشة قبل أن تُحمَّل الدروس
      await ref.read(lessonsProvider.future);
    } catch (_) {
      return; // build يعرض رسالة الخطأ
    }
    if (!mounted) return;
    final item = ref.read(lessonByIdProvider(widget.lessonId));
    if (item == null) return;
    final player = ref.read(playerProvider);
    final notifier = ref.read(playerProvider.notifier);
    if (player.currentLesson?.id != widget.lessonId) {
      await notifier.play(item.lesson);
    } else if (widget.startPlaying &&
        (player.status == PlayerStatus.paused ||
            player.status == PlayerStatus.error)) {
      await notifier.togglePlayPause();
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(playerProvider);
    final item = ref.watch(lessonByIdProvider(widget.lessonId));
    // بعد «التالي/السابق» يتغيّر الدرس في المشغّل دون تغيير المسار
    final lesson = player.currentLesson ?? item?.lesson;
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (lesson == null) {
      final lessons = ref.watch(lessonsProvider);
      return Scaffold(
        appBar: AppBar(title: const Text('المشغّل')),
        body: Center(
          child: lessons.isLoading
              ? const CircularProgressIndicator()
              : Text(
                  lessons.hasError ? 'تعذّر فتح الدروس' : 'الدرس غير موجود',
                ),
        ),
      );
    }

    final duration = player.duration.inSeconds > 0
        ? player.duration
        : Duration(seconds: lesson.duration);
    final maxMs = duration.inMilliseconds.toDouble();
    final notifier = ref.read(playerProvider.notifier);

    // الجزء السفلي (العنوان والأدوات والشريط والأزرار) بحجمه الطبيعي قرب الإبهام،
    // والغلاف يأخذ ما تبقّى من المساحة فوقه
    final details = <Widget>[
      const SizedBox(height: AppSpacing.md),
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xl,
        ),
        child: Text(
          lesson.title,
          textAlign: TextAlign.center,
          style: text.titleLarge,
        ),
      ),
      const SizedBox(height: AppSpacing.xxs),
      Text(
        'الشيخ ${AppConstants.sheikhName}',
        style: text.bodySmall?.copyWith(color: colors.textMuted),
      ),
      const SizedBox(height: AppSpacing.md),
      _ToolsRow(
        lessonId: lesson.id,
        speed: player.speed,
        position: player.position,
      ),
      const SizedBox(height: AppSpacing.sm),
      PlaybackDirection(
        child: Column(
          children: [
            _SeekBar(
              lessonId: lesson.id,
              positionMs:
                  player.position.inMilliseconds.toDouble().clamp(0.0, maxMs),
              maxMs: maxMs > 0 ? maxMs : 1,
              onSeek: (v) => notifier.seek(Duration(milliseconds: v.toInt())),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xl,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    AppConstants.formatDuration(player.position),
                    style: text.labelSmall?.copyWith(color: colors.textMuted),
                  ),
                  Text(
                    AppConstants.formatDuration(duration),
                    style: text.labelSmall?.copyWith(color: colors.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            _Controls(
              playing: player.status == PlayerStatus.playing,
              loading: player.status == PlayerStatus.loading,
            ),
          ],
        ),
      ),
      if (player.reconnecting)
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.md,
            AppSpacing.xl,
            0,
          ),
          child: Text(
            'انقطع الاتصال، تُعاد المحاولة تلقائياً…',
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(color: colors.textMuted),
          ),
        ),
      if (player.status == PlayerStatus.error && player.errorMessage != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.md,
            AppSpacing.xl,
            0,
          ),
          child: Text(
            player.errorMessage!,
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(color: colors.danger),
          ),
        ),
      _LessonLinks(lessonId: lesson.id),
      _NextUp(currentId: lesson.id),
    ];

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              // شاشة قصيرة أو خط نظام كبير: تمرير مع غلاف أصغر بدل الضغط
              if (constraints.maxHeight < 600) {
                return SingleChildScrollView(
                  child: Column(
                    children: [
                      _TopBar(lessonId: lesson.id),
                      const SizedBox(height: AppSpacing.xs),
                      _Cover(number: lesson.id, size: 168),
                      ...details,
                    ],
                  ),
                );
              }
              return Column(
                children: [
                  _TopBar(lessonId: lesson.id),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, area) {
                        final size = math.max(
                          120.0,
                          math.min(
                            340.0,
                            math.min(
                              area.maxHeight - AppSpacing.md * 2,
                              area.maxWidth - AppSpacing.xxxl * 2,
                            ),
                          ),
                        );
                        return Center(
                          child: _Cover(number: lesson.id, size: size),
                        );
                      },
                    ),
                  ),
                  ...details,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _TopBar extends ConsumerWidget {
  const _TopBar({required this.lessonId});

  final int lessonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 28),
            color: colors.textMuted,
            tooltip: 'رجوع',
            onPressed: () => context.canPop() ? context.pop() : context.go('/'),
          ),
          Expanded(
            child: Text(
              'الدرس $lessonId من ${AppConstants.totalLessons}',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: colors.textMuted),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.edit_note_rounded),
            color: colors.textMuted,
            tooltip: 'اكتب في دفتري',
            // صفحة مربوطة بهذا الدرس وبالدقيقة التي وصلها الاستماع
            onPressed: () {
              final player = ref.read(playerProvider);
              openNotebookPage(
                context,
                lessonId: lessonId,
                lessonPosition: player.currentLesson?.id == lessonId
                    ? player.position.inSeconds
                    : null,
              );
            },
          ),
          const _SleepTimerButton(),
          IconButton(
            icon: const Icon(Icons.format_list_bulleted_rounded),
            color: colors.textMuted,
            tooltip: 'قائمة الدروس',
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              showDragHandle: true,
              builder: (_) => _LessonsSheet(currentId: lessonId),
            ),
          ),
        ],
      ),
    );
  }
}

/// زر مؤقت النوم: أيقونة القمر، ومعها الوقت الباقي بالذهبي حين يعمل
class _SleepTimerButton extends ConsumerWidget {
  const _SleepTimerButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.watch(sleepTimerProvider);
    final colors = context.colors;
    if (timer == null) {
      return IconButton(
        icon: const Icon(Icons.bedtime_outlined),
        color: colors.textMuted,
        tooltip: 'مؤقت النوم',
        onPressed: () => _showSleepTimerSheet(context, ref),
      );
    }
    final label = timer.endOfLesson
        ? 'نهاية الدرس'
        : AppConstants.formatDuration(timer.remaining!);
    return TextButton.icon(
      onPressed: () => _showSleepTimerSheet(context, ref),
      style: TextButton.styleFrom(
        foregroundColor: colors.goldInk,
        minimumSize: const Size(0, AppSizes.minTapTarget),
      ),
      icon: const Icon(Icons.bedtime_rounded, size: 20),
      label: Text(label),
    );
  }
}

void _showSleepTimerSheet(BuildContext context, WidgetRef ref) {
  final notifier = ref.read(sleepTimerProvider.notifier);
  final active = ref.read(sleepTimerProvider) != null;
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      void pick(VoidCallback action) {
        action();
        Navigator.pop(ctx);
      }

      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.xs,
              ),
              child: Text(
                'إيقاف الاستماع بعد',
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            for (final minutes in const [15, 30, 45, 60])
              ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: Text('$minutes دقيقة'),
                onTap: () =>
                    pick(() => notifier.start(Duration(minutes: minutes))),
              ),
            ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: const Text('نهاية الدرس الحالي'),
              onTap: () => pick(notifier.startEndOfLesson),
            ),
            if (active)
              ListTile(
                leading: Icon(Icons.close_rounded, color: ctx.colors.danger),
                title: Text(
                  'إلغاء المؤقت',
                  style: TextStyle(color: ctx.colors.danger),
                ),
                onTap: () => pick(notifier.cancel),
              ),
            const SizedBox(height: AppSpacing.xs),
          ],
        ),
      );
    },
  );
}

/// قائمة الدروس داخل المشغّل: الدرس الحالي مميّز والقائمة تفتح عنده،
/// واختيار درس آخر يشغّله مباشرة دون الخروج من المشغّل
class _LessonsSheet extends ConsumerStatefulWidget {
  const _LessonsSheet({required this.currentId});

  final int currentId;

  @override
  ConsumerState<_LessonsSheet> createState() => _LessonsSheetState();
}

class _LessonsSheetState extends ConsumerState<_LessonsSheet> {
  static const _rowHeight = 68.0;
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    final lessons = ref.read(lessonsProvider).valueOrNull ?? const [];
    final index = lessons.indexWhere((l) => l.lesson.id == widget.currentId);
    // الدرس الحالي ثالثاً من الأعلى، ليظهر ما قبله قليلاً
    _scroll = ScrollController(
      initialScrollOffset: math.max(0, index - 2) * _rowHeight,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lessons = ref.watch(lessonsProvider).valueOrNull ?? const [];
    final progress = ref.watch(progressMapProvider);
    final colors = context.colors;
    final text = Theme.of(context).textTheme;

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.72,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: Text('قائمة الدروس', style: text.titleMedium),
          ),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              itemExtent: _rowHeight,
              itemCount: lessons.length,
              itemBuilder: (context, i) {
                final lesson = lessons[i].lesson;
                final p = progress[lesson.id];
                final isCurrent = lesson.id == widget.currentId;
                final completed = p != null && isProgressCompleted(p);
                final started = (p?.position ?? 0) > 0;
                final percent = ((p?.percentage ?? 0) * 100).round();
                final status = isCurrent
                    ? 'يُستمع إليه الآن'
                    : completed
                        ? 'مكتمل'
                        : !started
                            ? counted(
                                (lesson.duration / 60).round(),
                                Noun.minute,
                              )
                            // ثوانٍ قليلة تُقرَّب إلى 0%، وهذا يبدو كأنه لم يبدأ
                            : percent == 0
                                ? 'بدأت الاستماع'
                                : 'استمعت $percent%';

                return Material(
                  color:
                      isCurrent ? colors.accentContainer : Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      if (!isCurrent) {
                        ref.read(playerProvider.notifier).play(lesson);
                      }
                      Navigator.pop(context);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg,
                      ),
                      child: Row(
                        children: [
                          LessonNumberRing(
                            number: lesson.id,
                            state: completed
                                ? LessonState.completed
                                : started
                                    ? LessonState.inProgress
                                    : LessonState.notStarted,
                            progress: p?.percentage ?? 0,
                            size: 38,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  lesson.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: text.bodyMedium?.copyWith(
                                    color: isCurrent
                                        ? colors.onAccentContainer
                                        : null,
                                  ),
                                ),
                                Text(
                                  status,
                                  style: text.labelSmall?.copyWith(
                                    color: isCurrent
                                        ? colors.brand
                                        : colors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (isCurrent)
                            Icon(
                              Icons.graphic_eq_rounded,
                              color: colors.brand,
                              size: 20,
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// غلاف الدرس: سطح أخضر عميق بزخرفة ذهبية، ورقم الدرس في دائرة بالوسط
class _Cover extends StatelessWidget {
  const _Cover({required this.number, required this.size});

  final int number;

  /// يتغيّر حسب طول الشاشة؛ الدائرة والزخرفة تتناسبان معه
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final ring = size * 0.4;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.header,
        borderRadius: BorderRadius.circular(AppRadius.xxl + 4),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: IslamicPattern(
              color: colors.gold.withValues(alpha: 0.24),
              cellSize: size / 4,
            ),
          ),
          Container(
            width: ring,
            height: ring,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.header,
              shape: BoxShape.circle,
              border: Border.all(color: colors.gold, width: 1.5),
            ),
            child: Text(
              '$number',
              style: TextStyle(
                color: colors.gold,
                fontSize: ring * (number > 9 ? 0.34 : 0.38),
                fontWeight: AppTypography.medium,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// أدوات الدرس تحت العنوان: السرعة، إضافة علامة، كتابة ملاحظة
class _ToolsRow extends ConsumerWidget {
  const _ToolsRow({
    required this.lessonId,
    required this.speed,
    required this.position,
  });

  final int lessonId;
  final double speed;
  final Duration position;

  static String speedLabel(double s) {
    final str = s.toStringAsFixed(2);
    return '${str.replaceFirst(RegExp(r'\.?0+$'), '')}×';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: AppSpacing.xs,
      runSpacing: 0,
      children: [
        PopupMenuButton<double>(
          initialValue: speed,
          tooltip: 'سرعة التشغيل',
          position: PopupMenuPosition.under,
          onSelected: (s) => ref.read(playerProvider.notifier).setSpeed(s),
          itemBuilder: (_) => [
            for (final s in AppConstants.playbackSpeeds)
              PopupMenuItem(value: s, child: Text(speedLabel(s))),
          ],
          child: _ToolChip(
            icon: Icons.speed_rounded,
            label: 'السرعة ${speedLabel(speed)}',
          ),
        ),
        _ToolChip(
          icon: Icons.bookmark_add_outlined,
          label: 'علامة',
          onTap: () => addBookmarkWithFeedback(
            context,
            ref,
            lessonId: lessonId,
            position: position,
          ),
        ),
        _ToolChip(
          icon: Icons.edit_note_rounded,
          label: 'ملاحظة',
          onTap: () => showNoteEditor(
            context,
            ref,
            lessonId: lessonId,
            position: position,
          ),
        ),
        _ToolChip(
          icon: Icons.mic_none_rounded,
          label: 'تسجيل',
          onTap: () => showVoiceRecorder(
            context,
            ref,
            lessonId: lessonId,
            position: position,
          ),
        ),
      ],
    );
  }
}

class _ToolChip extends StatelessWidget {
  const _ToolChip({required this.icon, required this.label, this.onTap});

  final IconData icon;
  final String label;

  /// null عندما يتولّى الضغطَ عنصرٌ أب (مثل قائمة السرعة)
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // الشكل الظاهر 40، ومساحة اللمس 48 (إرشادات إمكانية الوصول)
    final chip = Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm + 2),
      decoration: BoxDecoration(
        color: colors.accentContainer,
        borderRadius: BorderRadius.circular(AppRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: colors.onAccentContainer),
          const SizedBox(width: AppSpacing.xxs + 2),
          Text(
            label,
            style: Theme.of(context)
                .textTheme
                .labelMedium
                ?.copyWith(color: colors.onAccentContainer),
          ),
        ],
      ),
    );
    final target = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSizes.minTapTarget),
      child: Center(widthFactor: 1, child: chip),
    );
    if (onTap == null) return target;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: target,
      ),
    );
  }
}

/// شريط التقديم مع نقاط العلامات (ذهبية) والملاحظات (خضراء) فوق مواضعها
class _SeekBar extends ConsumerWidget {
  const _SeekBar({
    required this.lessonId,
    required this.positionMs,
    required this.maxMs,
    required this.onSeek,
  });

  final int lessonId;
  final double positionMs;
  final double maxMs;
  final ValueChanged<double> onSeek;

  /// المسافة الأفقية للمسار داخل الـ Slider — نفسها لحساب مواضع النقاط
  static const double _inset = AppSpacing.xl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final items = ref.watch(lessonAnnotationsProvider(lessonId));

    // الرسم بـ CustomPainter (لا LayoutBuilder) لأن الشاشة داخل IntrinsicHeight
    return Stack(
      children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _TicksPainter(
              fractions: [
                for (final i in items)
                  (i.position * 1000 / maxMs).clamp(0.0, 1.0),
              ],
              colors: [
                for (final i in items) i.isNote ? colors.brand : colors.gold,
              ],
              inset: _inset,
              rtl: Directionality.of(context) == TextDirection.rtl,
            ),
          ),
        ),
        MergeSemantics(
          child: Semantics(
            label: 'موضع الاستماع',
            child: Slider(
              padding: const EdgeInsets.symmetric(horizontal: _inset),
              value: positionMs,
              max: maxMs,
              semanticFormatterCallback: (ms) =>
                  'الدقيقة ${ms ~/ 60000} من ${maxMs ~/ 60000}',
              onChanged: onSeek,
            ),
          ),
        ),
      ],
    );
  }
}

class _TicksPainter extends CustomPainter {
  _TicksPainter({
    required this.fractions,
    required this.colors,
    required this.inset,
    required this.rtl,
  });

  final List<double> fractions;
  final List<Color> colors;
  final double inset;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final track = size.width - inset * 2;
    final cy = size.height / 2;
    for (var i = 0; i < fractions.length; i++) {
      final offset = inset + fractions[i] * track;
      final x = rtl ? size.width - offset : offset;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, cy), width: 3, height: 14),
          const Radius.circular(2),
        ),
        Paint()..color = colors[i],
      );
    }
  }

  @override
  bool shouldRepaint(_TicksPainter old) =>
      old.rtl != rtl ||
      old.inset != inset ||
      !listEquals(old.fractions, fractions) ||
      !listEquals(old.colors, colors);
}

/// سطر واحد تحت الأزرار: علامات وملاحظات الدرس، والموضع في الكتاب
class _LessonLinks extends ConsumerWidget {
  const _LessonLinks({required this.lessonId});

  final int lessonId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(lessonAnnotationsProvider(lessonId));
    final anchor =
        ref.watch(bookProvider).valueOrNull?.anchorForLesson(lessonId);
    if (items.isEmpty && anchor == null) {
      return const SizedBox(height: AppSpacing.sm);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xxs,
      ),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: AppSpacing.xs,
        children: [
          if (items.isNotEmpty)
            TextButton.icon(
              onPressed: () => _showLessonAnnotations(context, lessonId),
              icon: const Icon(Icons.bookmarks_outlined, size: 18),
              label: Text(_summary(items)),
            ),
          if (anchor != null)
            TextButton.icon(
              onPressed: () => openReader(
                context,
                BookPosition(anchor.section, anchor.paragraph),
                // فتحٌ للاطلاع: لا يغيّر «أكمل القراءة» إلا إن تصفّح القارئ
                keepPosition: true,
              ),
              icon: const Icon(Icons.menu_book_outlined, size: 18),
              label: const Text('اقرأ في الكتاب'),
            ),
        ],
      ),
    );
  }

  static String _summary(List<AnnotationItem> items) {
    final notes = items.where((i) => i.isNote).length;
    final marks = items.length - notes;
    final parts = [
      if (marks > 0) counted(marks, Noun.bookmark),
      if (notes > 0) counted(notes, Noun.note),
    ];

    return parts.join(' و');
  }
}

void _showLessonAnnotations(BuildContext context, int lessonId) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.55,
      maxChildSize: 0.9,
      builder: (ctx, scroll) => Consumer(
        builder: (ctx, ref, _) {
          final items = ref.watch(lessonAnnotationsProvider(lessonId));
          if (items.isEmpty) {
            return Center(
              child: Text(
                'لا توجد علامات أو ملاحظات في هذا الدرس',
                style: TextStyle(color: ctx.colors.textMuted),
              ),
            );
          }
          return ListView.builder(
            controller: scroll,
            itemCount: items.length,
            itemBuilder: (_, i) => AnnotationTile(
              item: items[i],
              onTap: () {
                ref
                    .read(playerProvider.notifier)
                    .seek(Duration(seconds: items[i].position));
                Navigator.pop(ctx);
              },
            ),
          );
        },
      ),
    ),
  );
}

class _Controls extends ConsumerWidget {
  const _Controls({required this.playing, required this.loading});

  final bool playing;
  final bool loading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final notifier = ref.read(playerProvider.notifier);

    Widget side(IconData icon, String tip, VoidCallback onTap) => IconButton(
          icon: Icon(icon),
          iconSize: 28,
          color: colors.textSecondary,
          tooltip: tip,
          onPressed: onTap,
        );

    // FittedBox يُقلّص الصف على الشاشات الضيقة دون تغيير المسافات
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          side(Icons.replay_30_rounded, 'رجوع 30 ثانية',
              notifier.skipBackward30),
          const SizedBox(width: AppSpacing.xs),
          side(Icons.skip_previous_rounded, 'الدرس السابق',
              notifier.playPrevious),
          const SizedBox(width: AppSpacing.md),
          Material(
            color: colors.brand,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: notifier.togglePlayPause,
              child: SizedBox.square(
                dimension: 68,
                child: loading
                    ? Padding(
                        padding: const EdgeInsets.all(22),
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: colors.onBrand,
                        ),
                      )
                    : Icon(
                        playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        size: 36,
                        color: colors.onBrand,
                        semanticLabel: playing ? 'إيقاف مؤقت' : 'تشغيل',
                      ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          side(Icons.skip_next_rounded, 'الدرس التالي', notifier.playNext),
          const SizedBox(width: AppSpacing.xs),
          side(Icons.forward_30_rounded, 'تقديم 30 ثانية',
              notifier.skipForward30),
        ],
      ),
    );
  }
}

/// سطر «التالي» أسفل الشاشة
class _NextUp extends ConsumerWidget {
  const _NextUp({required this.currentId});

  final int currentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    final lessons = ref.watch(lessonsProvider).valueOrNull;
    LessonModel? next;
    if (lessons != null) {
      final i = lessons.indexWhere((l) => l.lesson.id == currentId);
      if (i >= 0 && i < lessons.length - 1) next = lessons[i + 1].lesson;
    }
    if (next == null) return const SizedBox(height: AppSpacing.md);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xxs,
        AppSpacing.md,
        AppSpacing.xxs,
      ),
      child: Column(
        children: [
          const Divider(),
          InkWell(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            onTap: ref.read(playerProvider.notifier).playNext,
            child: Container(
              constraints:
                  const BoxConstraints(minHeight: AppSizes.minTapTarget),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xxs,
              ),
              child: Row(
                children: [
                  Text(
                    'التالي: ',
                    style: text.labelMedium?.copyWith(color: colors.textMuted),
                  ),
                  Expanded(
                    child: Text(
                      next.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.labelMedium
                          ?.copyWith(color: colors.textSecondary),
                    ),
                  ),
                  Icon(
                    Icons.skip_next_rounded,
                    size: 20,
                    color: colors.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
