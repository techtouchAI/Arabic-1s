import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/utils/arabic_text.dart';
import '../../domain/models/daily_plan_document.dart';
import '../../domain/models/question_print_settings.dart';
import '../../domain/models/study_plan.dart';
import 'pdf_print_style.dart';

/// Experimental daily-plan candidate using the student summary and question
/// printer's A4 PDF widgets and fonts. Not selected for production: mixed
/// direction and vocalized Arabic visual fidelity are not yet accepted.
abstract final class DailyPlanPdf {
  static Future<Uint8List> build({
    required StudyPlans plans,
    required List<DailyPlanEntry> entries,
    required AssetBundle bundle,
    required bool includeCover,
    String? teacherName,
  }) async {
    final settings = plans.settings;
    if (!settings.isValid) throw ArgumentError.value(settings, 'settings');
    final printSettings = QuestionPrintSettings(
      font: settings.font,
      bodyFontSize: settings.bodyFontSize,
      headingFontSize: settings.headingFontSize,
      compactLines: settings.compactLines,
    );
    final style = await PdfPrintStyle.load(printSettings, bundle,
        extraLineSpacing: settings.lineSpacing);
    final doc = pw.Document(title: 'الخطة اليومية', author: 'بَيَان — الأول المتوسط');
    if (includeCover) {
      doc.addPage(pw.Page(
        pageFormat: PdfPrintStyle.pageFormat,
        margin: PdfPrintStyle.margin,
        textDirection: pw.TextDirection.rtl,
        theme: style.theme,
        build: (_) => pw.Center(child: pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          children: <pw.Widget>[
            pw.Text('خطة يومية', style: style.heading),
            pw.SizedBox(height: printSettings.pdfHeadingGap),
            pw.Text('اللغة العربية', style: style.heading),
            pw.Text('للصف الأول المتوسط', style: style.body),
            if (teacherName != null && teacherName.trim().isNotEmpty)
              pw.Text('الأستاذ: ${teacherName.trim()}', style: style.body),
          ],
        )),
      ));
    }

    // Each topic starts on a new sheet; a long text widget spans pages without
    // clipping, keeping the same settings and fonts as the summary printer.
    final sheets = entries.isEmpty ? <DailyPlanEntry?>[null] : entries;
    for (final entry in sheets) {
      final sheet = entry == null ? null : DailyPlanDocument.fromEntry(
        entry: entry, visibleColumns: settings.visibleDailyColumns,
      );
      pw.Widget line(String text, {bool heading = false}) => pw.Text(
        text,
        style: heading ? style.heading : style.body,
        textDirection: pw.TextDirection.rtl,
        overflow: pw.TextOverflow.span,
      );
      String field(DailyPlanField value) =>
          '${value.label} : ${value.value.isEmpty ? '—' : value.value}';
      doc.addPage(pw.MultiPage(
        pageFormat: PdfPrintStyle.pageFormat,
        margin: PdfPrintStyle.margin,
        textDirection: pw.TextDirection.rtl,
        theme: style.theme,
        maxPages: 1000,
        header: (_) => pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 12),
          padding: const pw.EdgeInsets.only(bottom: 8),
          decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 1))),
          child: pw.Text('الخطة اليومية — اللغة العربية للصف الأول المتوسط', style: style.body),
        ),
        footer: (context) => pw.Align(
          alignment: pw.Alignment.center,
          child: pw.Text('صفحة ${toArabicDigits(context.pageNumber)} من ${toArabicDigits(context.pagesCount)}',
              style: style.body.copyWith(fontSize: settings.bodyFontSize - 1.5)),
        ),
        build: (_) => <pw.Widget>[
          if (sheet == null) line('لا توجد أيام مجدولة بعد — أضف يوماً من التطبيق.')
          else ...<pw.Widget>[
            line(sheet.title, heading: true),
            pw.SizedBox(height: printSettings.pdfHeadingGap),
            for (final row in sheet.metadataRows) ...<pw.Widget>[
              line(field(row.right)),
              line(field(row.left)),
              pw.SizedBox(height: printSettings.pdfItemGap),
            ],
            if (sheet.focus != null) line(field(sheet.focus!)),
            for (final block in sheet.blocks) ...<pw.Widget>[
              pw.SizedBox(height: block.kind == DailyPlanBlockKind.goals ||
                      block.kind == DailyPlanBlockKind.displayHeading
                  ? printSettings.pdfHeadingGap : printSettings.pdfItemGap),
              line(block.kind == DailyPlanBlockKind.field
                  ? field(DailyPlanField(block.label!, block.text)) : block.text,
                  heading: block.kind == DailyPlanBlockKind.goals ||
                      block.kind == DailyPlanBlockKind.displayHeading),
            ],
          ],
        ],
      ));
    }
    return doc.save();
  }
}
