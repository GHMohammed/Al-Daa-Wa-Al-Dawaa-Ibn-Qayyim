import 'dart:typed_data';

import 'package:al_daa_wal_dawaa/domain/notebook.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// خط الدفتر: Noto Naskh Arabic (رخصة SIL OFL)
const notebookFontAsset = 'assets/reader_fonts/NotoNaskhArabic.ttf';

const _ink = PdfColor.fromInt(0xFF1C1B19);
const _muted = PdfColor.fromInt(0xFF6E6A62);
const _green = PdfColor.fromInt(0xFF2F5E46);
const _gold = PdfColor.fromInt(0xFF7A4D16);
const _line = PdfColor.fromInt(0xFFE6DFD2);
const _paper = PdfColor.fromInt(0xFFFBF8F2);

/// «دفتر فوائدي» ملفَّ PDF بحجم A4، من اليمين إلى اليسار
Future<Uint8List> notebookPdf(Notebook nb, ByteData font) {
  final f = pw.Font.ttf(font);
  final doc = pw.Document(
    title: 'دفتر فوائدي',
    author: 'شرح كتاب الداء والدواء',
  );

  pw.Widget sectionTitle(String text) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 18, bottom: 6),
        padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 10),
        decoration: const pw.BoxDecoration(
          color: _green,
          borderRadius: pw.BorderRadius.all(pw.Radius.circular(4)),
        ),
        child: pw.Text(
          text,
          style: const pw.TextStyle(color: PdfColors.white, fontSize: 14),
        ),
      );

  pw.Widget groupTitle(String text) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 12, bottom: 4),
        child: pw.Text(
          text,
          style: const pw.TextStyle(color: _green, fontSize: 13),
        ),
      );

  pw.Widget entry(NotebookEntry e) => pw.Container(
        width: double.infinity,
        margin: const pw.EdgeInsets.only(bottom: 8),
        padding: const pw.EdgeInsets.fromLTRB(10, 6, 10, 6),
        decoration: const pw.BoxDecoration(
          color: _paper,
          border: pw.Border(right: pw.BorderSide(color: _line, width: 3)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.RichText(
              text: pw.TextSpan(
                children: [
                  pw.TextSpan(
                    text: e.place,
                    style: const pw.TextStyle(color: _gold, fontSize: 10),
                  ),
                  if (e.title case final t?)
                    pw.TextSpan(
                      text: '   $t',
                      style: const pw.TextStyle(color: _ink, fontSize: 12),
                    ),
                ],
              ),
            ),
            if (e.quote case final q?)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 2),
                child: pw.Text(
                  '«$q»',
                  style: const pw.TextStyle(
                    color: _muted,
                    fontSize: 11,
                    lineSpacing: 2,
                  ),
                ),
              ),
            if (e.note case final n?)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 3),
                child: pw.Text(
                  n,
                  style: const pw.TextStyle(
                    color: _ink,
                    fontSize: 12,
                    lineSpacing: 2,
                  ),
                ),
              ),
            if (voiceLine(e) case final v?)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 2),
                child: pw.Text(
                  '($v)',
                  style: const pw.TextStyle(color: _muted, fontSize: 9),
                ),
              ),
          ],
        ),
      );

  List<pw.Widget> part(String title, List<NotebookGroup> groups) => [
        if (groups.isNotEmpty) sectionTitle(title),
        for (final g in groups) ...[
          groupTitle(g.heading),
          for (final e in g.entries) entry(e),
        ],
      ];

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      textDirection: pw.TextDirection.rtl,
      theme: pw.ThemeData.withFont(base: f, bold: f),
      margin: const pw.EdgeInsets.fromLTRB(42, 40, 42, 36),
      footer: (ctx) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            'دفتر فوائدي — شرح كتاب الداء والدواء',
            style: const pw.TextStyle(color: _muted, fontSize: 8),
          ),
          pw.Text(
            '${ctx.pageNumber} / ${ctx.pagesCount}',
            style: const pw.TextStyle(color: _muted, fontSize: 8),
          ),
        ],
      ),
      build: (_) => [
        pw.Text(
          'دفتر فوائدي',
          style: const pw.TextStyle(color: _ink, fontSize: 24),
        ),
        pw.Text(
          'شرح كتاب الداء والدواء لابن قيم الجوزية — '
          '${notebookDate(nb.createdAt)}',
          style: const pw.TextStyle(color: _muted, fontSize: 11),
        ),
        pw.Divider(color: _line, height: 16),
        ...part('من الكتاب', nb.book),
        ...part('من الدروس', nb.lessons),
      ],
    ),
  );
  return doc.save();
}
