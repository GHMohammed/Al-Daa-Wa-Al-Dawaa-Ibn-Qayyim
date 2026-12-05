import 'dart:io';

import 'package:al_daa_wal_dawaa/core/theme/app_theme.dart';
import 'package:al_daa_wal_dawaa/data/services/notebook_pdf.dart';
import 'package:al_daa_wal_dawaa/domain/notebook.dart';
import 'package:al_daa_wal_dawaa/domain/providers/annotations_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/book_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/lessons_provider.dart';
import 'package:al_daa_wal_dawaa/domain/providers/reading_marks_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// «دفتر فوائدي» من العلامات والملاحظات الحالية
Notebook currentNotebook(WidgetRef ref) => buildNotebook(
      marks: ref.read(readingMarksProvider),
      lessonItems: ref.read(annotationsProvider).all,
      lessonTitles: {
        for (final l in ref.read(lessonsProvider).valueOrNull ?? const [])
          l.lesson.id: l.lesson.title,
      },
      index: ref.read(readerIndexProvider).valueOrNull,
    );

String _items(int n) => switch (n) {
      1 => 'عنصر واحد',
      2 => 'عنصران',
      <= 10 => '$n عناصر',
      _ => '$n عنصراً',
    };

/// يعرض خيارات تصدير «دفتر فوائدي»: ملف PDF أو نص
Future<void> showNotebookSheet(BuildContext context, WidgetRef ref) {
  final notebook = currentNotebook(ref);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => _NotebookSheet(notebook: notebook),
  );
}

class _NotebookSheet extends StatefulWidget {
  const _NotebookSheet({required this.notebook});

  final Notebook notebook;

  @override
  State<_NotebookSheet> createState() => _NotebookSheetState();
}

class _NotebookSheetState extends State<_NotebookSheet> {
  var _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذّر إنشاء الدفتر')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sharePdf() => _run(() async {
        final nb = widget.notebook;
        final font = await rootBundle.load(notebookFontAsset);
        final bytes = await notebookPdf(nb, font);
        final day = nb.createdAt.toIso8601String().substring(0, 10);
        final file = File(
          p.join((await getTemporaryDirectory()).path, 'دفتر-فوائدي-$day.pdf'),
        );
        await file.writeAsBytes(bytes, flush: true);
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: 'application/pdf')],
            subject: 'دفتر فوائدي',
          ),
        );
      });

  Future<void> _shareText() => _run(
        () => SharePlus.instance.share(
          ShareParams(
            text: notebookText(widget.notebook),
            subject: 'دفتر فوائدي',
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final text = Theme.of(context).textTheme;
    final nb = widget.notebook;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          0,
          AppSpacing.lg,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('دفتر فوائدي', style: text.titleMedium),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              'كل علاماتك وملاحظاتك مرتّبة: الكتاب بفصوله ومعها النص الذي '
              'علّمته، ثم الدروس بمواضعها — ${_items(nb.count)}. '
              'الملاحظات الصوتية يُذكر عددها فقط.',
              style: text.bodySmall?.copyWith(color: colors.textMuted),
            ),
            const SizedBox(height: AppSpacing.md),
            FilledButton.icon(
              onPressed: _busy ? null : _sharePdf,
              icon: _busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('ملف PDF — للقراءة والطباعة'),
            ),
            const SizedBox(height: AppSpacing.xs),
            OutlinedButton.icon(
              onPressed: _busy ? null : _shareText,
              icon: const Icon(Icons.notes_rounded),
              label: const Text('نص — للصق في تيليجرام أو الملاحظات'),
            ),
          ],
        ),
      ),
    );
  }
}
