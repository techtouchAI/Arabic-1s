import 'package:flutter/services.dart';

import '../../core/utils/arabic_text.dart';
import '../../domain/models/annual_plan_table.dart';
import '../../domain/models/daily_plan_document.dart';
import '../../domain/models/library.dart';
import '../../domain/models/question_print_settings.dart';
import '../../domain/models/study_plan.dart';
import '../../domain/models/sheet_insert.dart';
import '../../domain/services/question_print_plan.dart';
import '../daily_plan_shaped_pdf.dart';
import '../plan_sheet_composer.dart';
import '../sheet_insert_painter.dart';
import 'docx/embedded_docx_fonts.dart';
import 'docx/print_document_docx.dart';
import 'exam_document_exporter.dart';

/// One Word document pipeline for the question bank, student summary and plans.
abstract final class PrintDocumentExporter {
  static Future<PrintDocumentDocx> _document(QuestionPrintFont font, int body,
      int heading, bool compact, double spacing, AssetBundle? bundle,
      {double? rowSpacing, int marginDxa = PrintDocumentDocx.defaultMarginDxa,
      SheetFrameStyle frameStyle = SheetFrameStyle.none}) async {
    final assets = bundle ?? rootBundle;
    final regular = await assets.load(font.regularAsset);
    final bold = await assets.load(font.boldAsset);
    return PrintDocumentDocx(font: font, bodySize: body, headingSize: heading,
        compact: compact, extraLineSpacing: spacing, rowSpacing: rowSpacing,
        marginDxa: marginDxa, frameStyle: frameStyle,
        faces: EmbeddedDocxFonts(
          regular: regular.buffer.asUint8List(regular.offsetInBytes, regular.lengthInBytes),
          bold: bold.buffer.asUint8List(bold.offsetInBytes, bold.lengthInBytes),
        ));
  }

  /// Word section margin (twips) for a sheet margin preset: `auto` keeps the
  /// classic 36 pt Word margin.
  static int _marginDxa(SheetMarginPreset preset) =>
      (preset.resolve(current: 36) * 20).round();

  /// Renders every valid insert to a PNG and appends it to the document.
  static Future<void> _appendInserts(PrintDocumentDocx doc,
      List<SheetInsert> inserts) async {
    for (final insert in inserts) {
      if (!insert.isValid) continue;
      final png = await renderSheetInsertPng(insert);
      doc.image(png, widthPt: insert.widthPt, heightPt: insert.heightPt);
    }
  }

  static Future<Uint8List> questions(QuestionPrintPlan plan, String partTitle,
      {AssetBundle? bundle}) async {
    if (!plan.settings.isValid) throw ArgumentError('Invalid print settings');
    final s = plan.settings;
    final doc = await _document(s.font, s.bodyFontSize, s.headingFontSize, s.compactLines, 0, bundle);
    doc.paragraph('اللغة العربية للصف الأول المتوسط — $partTitle', heading: true);
    doc.paragraph(s.includeAnswers ? 'أسئلة المراجعة مع الأجوبة النموذجية' : 'ورقة أسئلة بدون أجوبة');
    for (final section in plan.sections) {
      if (section.questions.isEmpty) continue;
      doc.paragraph(section.heading, heading: true);
      for (final (index, question) in section.questions.indexed) {
        final options = question.kind == QuestionKind.choice && question.options.isNotEmpty
            ? ' ( ${question.options.join(' – ')} )' : '';
        doc.paragraph('${toArabicDigits(index + 1)}- ${question.prompt.trim()}$options',
            bold: true, underlines: true);
        if (s.includeAnswers && question.displayAnswer.trim().isNotEmpty) {
          doc.paragraph('الجواب: ${question.displayAnswer}', underlines: true);
        }
      }
    }
    return doc.save();
  }

  static Future<Uint8List> summary(StudentSummaryPlan plan, String partTitle,
      {AssetBundle? bundle}) async {
    if (!plan.settings.isValid) throw ArgumentError('Invalid print settings');
    final s = plan.settings;
    final doc = await _document(s.font, s.bodyFontSize, s.headingFontSize,
        s.compactLines, 0, bundle,
        marginDxa: _marginDxa(s.marginPreset), frameStyle: s.frameStyle);
    doc.paragraph('اللغة العربية للصف الأول المتوسط — $partTitle', heading: true);
    doc.paragraph('ملخص للطالب — قواعد فقط بدون أسئلة');
    for (final item in plan.units) {
      doc.paragraph('${item.unit.displayTitle} — ${item.lessonTitle}', heading: true);
      if (item.summary.trim().isNotEmpty) doc.paragraph(item.summary.trim(), underlines: true);
      for (final topic in item.topics) {
        doc.paragraph(topic.heading, heading: true, underlines: true);
        for (final line in topic.lines) {
          doc.paragraph('${line.isBullet ? '• ' : ''}${line.text}', underlines: true);
        }
      }
    }
    await _appendInserts(doc, s.inserts);
    return doc.save();
  }

  static Future<Uint8List> plan(StudyPlans plans, StudyPlanMode mode,
      {DailyPlanEntry? topic, String? teacherName, String? schoolName,
      AssetBundle? bundle}) async {
    final s = plans.settings;
    if (!s.isValid) throw ArgumentError('Invalid plan settings');
    if (topic != null && mode != StudyPlanMode.daily) throw ArgumentError('Topic requires daily mode');
    final doc = await _document(s.font, s.bodyFontSize, s.headingFontSize,
        s.compactLines, s.lineSpacing, bundle, rowSpacing: s.rowSpacing,
        marginDxa: _marginDxa(s.marginPreset), frameStyle: s.frameStyle);
    if (mode == StudyPlanMode.daily) {
      if (topic == null) {
        doc.paragraph('خطة يومية', heading: true, centered: true);
        doc.paragraph(DailyPlanSheetDefaults.title, heading: true, centered: true);
        doc.paragraph('للصف الأول المتوسط', centered: true);
        if (teacherName != null && teacherName.trim().isNotEmpty) {
          doc.paragraph('الأستاذ: ${teacherName.trim()}', centered: true);
        }
        doc.pageBreak();
      }
      final entries = topic == null ? plans.dailyEntries : [topic];
      if (entries.isEmpty) {
        doc.furnitureLine(teacherName ?? '', schoolName ?? '');
        doc.paragraph('لا توجد أيام مجدولة بعد — أضف يوماً من التطبيق.');
      }
      for (final (index, entry) in entries.indexed) {
        if (index > 0) doc.pageBreak();
        // Every topic page opens with the sheet's top furniture line.
        doc.furnitureLine(teacherName ?? '', schoolName ?? '');
        final sheet = DailyPlanDocument.fromEntry(entry: entry, visibleColumns: s.visibleDailyColumns);
        doc.sheetParagraph(sheet.title, heading: true, centered: true);
        void field(DailyPlanField f) => doc.sheetField(f.label, f.value);
        for (final item in sheet.sheetMetadata) {
          if (item.labelId == null) {
            if (item.value.isNotEmpty) doc.sheetParagraph(item.value);
          } else {
            doc.sheetField(item.label, item.value);
          }
        }
        if (sheet.focus != null) field(sheet.focus!);
        doc.paragraph(sheet.separator, centered: true);
        for (final block in sheet.blocks) {
          switch (block.kind) {
            case DailyPlanBlockKind.field:
              field(DailyPlanField(block.label!, block.text));
            case DailyPlanBlockKind.goals:
            case DailyPlanBlockKind.displayHeading:
              doc.sheetParagraph(block.text, heading: true, accent: true);
            case DailyPlanBlockKind.content:
              doc.sheetParagraph(block.text);
          }
        }
      }
    } else {
      // The same table model as the on-screen pages and the PDF: section
      // rows, sequential unit numbering, zebra units and the totals band.
      final table = AnnualPlanTable.fromPlans(plans);
      final teacher = teacherName?.trim() ?? '';
      doc.furnitureLine(teacherName ?? '', schoolName ?? '');
      doc.paragraph(AnnualPlanTable.title, heading: true, centered: true);
      doc.paragraph(teacher.isEmpty
          ? AnnualPlanTable.subtitle
          : '${AnnualPlanTable.subtitle}  •  الأستاذ: $teacher', centered: true);
      if (table.columns.isEmpty) {
        doc.paragraph('لم يُختر أي عمود للعرض.');
      } else if (table.isEmpty) {
        doc.paragraph(AnnualPlanTable.emptyMessage, centered: true);
      } else {
        const teal = '0F766E';
        final rows = <DocxTableRow>[
          DocxTableRow(<DocxTableCell>[
            for (final column in table.columns)
              DocxTableCell(column.label, heading: true, centered: true, color: 'FFFFFF',
                  size: AnnualPlanTable.headerSize(column.id,
                      heading: s.headingFontSize.toDouble(), body: s.bodyFontSize.toDouble())),
          ], fill: teal, header: true),
        ];
        var striped = false;
        for (final section in table.sections) {
          if (section.label.trim().isNotEmpty) {
            rows.add(DocxTableRow(<DocxTableCell>[
              DocxTableCell('${section.label}   —   ${section.summary}',
                  heading: true, color: teal, span: table.columns.length),
            ], fill: 'E7F1F0'));
          }
          // One Word row per lesson line; the unit cells are merged
          // vertically over the unit's lessons, as in the guide's table.
          for (final row in section.rows) {
            final merged = row.lines.length > 1;
            for (var k = 0; k < row.lines.length; k++) {
              rows.add(DocxTableRow(<DocxTableCell>[
                for (final cell in row.lines[k])
                  if (merged && cell.spansLines)
                    DocxTableCell(k == 0 ? cell.displayText : '',
                        secondary: k == 0 ? cell.secondary : null,
                        bold: cell.columnId == 'unit', centered: cell.compact,
                        verticalMerge: k == 0
                            ? DocxVerticalMerge.restart
                            : DocxVerticalMerge.continued)
                  else
                    DocxTableCell(cell.displayText, secondary: cell.secondary,
                        bold: cell.columnId == 'unit', centered: cell.compact),
              ], fill: striped ? 'F6F9FA' : null));
            }
            striped = !striped;
          }
        }
        // Column widths come from the A4 sheet's real shaped measurements.
        final typeface = await DailyPlanShapedPdf.ensureFonts(s.font, bundle ?? rootBundle);
        final widths = PlanSheetComposer.annualColumnWidths(plans: plans, typeface: typeface);
        doc.table(rows, widths, cellPadding: s.rowSpacing);
        doc.band(table.summary, fill: 'CCFBF1', color: teal);
      }
    }
    await _appendInserts(doc, s.inserts);
    return doc.save();
  }

  static Future<ExportOutcome> share(Uint8List bytes, String filename, String subject) =>
      const ExamDocumentExporter().exportDocxBytes(bytes, suggestedName: filename, subject: subject);
}
