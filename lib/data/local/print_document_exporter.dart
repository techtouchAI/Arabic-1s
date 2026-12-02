import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../../core/utils/arabic_text.dart';
import '../../domain/models/annual_plan_table.dart';
import '../../domain/models/daily_plan_document.dart';
import '../../domain/models/library.dart';
import '../../domain/models/question_print_settings.dart';
import '../../domain/models/study_plan.dart';
import '../../domain/services/question_print_plan.dart';
import '../../domain/services/table_column_fit.dart';
import 'docx/embedded_docx_fonts.dart';
import 'docx/print_document_docx.dart';
import 'exam_document_exporter.dart';

/// One Word document pipeline for the question bank, student summary and plans.
abstract final class PrintDocumentExporter {
  static Future<PrintDocumentDocx> _document(QuestionPrintFont font, int body,
      int heading, bool compact, double spacing, AssetBundle? bundle,
      {double? rowSpacing}) async {
    final assets = bundle ?? rootBundle;
    final regular = await assets.load(font.regularAsset);
    final bold = await assets.load(font.boldAsset);
    return PrintDocumentDocx(font: font, bodySize: body, headingSize: heading,
        compact: compact, extraLineSpacing: spacing, rowSpacing: rowSpacing,
        faces: EmbeddedDocxFonts(
          regular: regular.buffer.asUint8List(regular.offsetInBytes, regular.lengthInBytes),
          bold: bold.buffer.asUint8List(bold.offsetInBytes, bold.lengthInBytes),
        ));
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
    final doc = await _document(s.font, s.bodyFontSize, s.headingFontSize, s.compactLines, 0, bundle);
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
    return doc.save();
  }

  static Future<Uint8List> plan(StudyPlans plans, StudyPlanMode mode,
      {DailyPlanEntry? topic, String? teacherName, AssetBundle? bundle}) async {
    final s = plans.settings;
    if (!s.isValid) throw ArgumentError('Invalid plan settings');
    if (topic != null && mode != StudyPlanMode.daily) throw ArgumentError('Topic requires daily mode');
    final doc = await _document(s.font, s.bodyFontSize, s.headingFontSize,
        s.compactLines, s.lineSpacing, bundle, rowSpacing: s.rowSpacing);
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
      if (entries.isEmpty) doc.paragraph('لا توجد أيام مجدولة بعد — أضف يوماً من التطبيق.');
      for (final (index, entry) in entries.indexed) {
        if (index > 0) doc.pageBreak();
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
      // rows, sequential numbering, zebra rows and the totals band.
      final table = AnnualPlanTable.fromPlans(plans);
      final teacher = teacherName?.trim() ?? '';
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
              DocxTableCell(column.label, heading: true, centered: true, color: 'FFFFFF'),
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
          for (final row in section.rows) {
            rows.add(DocxTableRow(<DocxTableCell>[
              for (final cell in row.cells)
                DocxTableCell(cell.displayText, secondary: cell.secondary,
                    bold: cell.columnId == 'unit', centered: cell.compact),
            ], fill: striped ? 'F6F9FA' : null));
            striped = !striped;
          }
        }
        doc.table(rows, _annualColumnWidths(table, s.bodyFontSize, s.headingFontSize),
            cellPadding: s.rowSpacing);
        doc.band(table.summary, fill: 'CCFBF1', color: teal);
      }
    }
    return doc.save();
  }

  /// Average advance of an Arabic letter in em, regular and bold.
  static const double _regularAdvance = 0.55;
  static const double _boldAdvance = 0.6;

  /// Combining marks (harakat, Quranic signs) occupy no horizontal space.
  static final RegExp _marks = RegExp('[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED]');

  /// Word column widths fitted to the text with the same rules as the A4
  /// sheet ([fitTableColumns]). Word lays out the grid with the embedded font
  /// itself, so the extents are estimated from the spacing letters.
  static List<double> _annualColumnWidths(AnnualPlanTable table, int bodySize, int headingSize) {
    final body = bodySize.toDouble();
    final heading = headingSize.toDouble();
    double advance(String text, double size, {bool bold = false}) =>
        text.replaceAll(_marks, '').runes.length * size * (bold ? _boldAdvance : _regularAdvance);
    double longestWord(String text, double size, {bool bold = false}) => text
        .split(RegExp(r'\s+'))
        .fold<double>(0, (widest, word) => math.max(widest, advance(word, size, bold: bold)));
    const padding = 2 * PrintDocumentDocx.cellSidePadding + 1;
    final rows = <AnnualPlanTableRow>[for (final section in table.sections) ...section.rows];
    final extents = <TableColumnExtent>[];
    for (var i = 0; i < table.columns.length; i++) {
      final label = table.columns[i].label;
      final compact = AnnualPlanTable.compactColumns.contains(table.columns[i].id);
      var minimum = longestWord(label, heading, bold: true);
      var preferred = compact ? minimum : advance(label, heading, bold: true);
      for (final row in rows) {
        final cell = row.cells[i];
        final bold = cell.columnId == 'unit';
        final text = cell.displayText;
        // Short values are measured generously so Word never has to break a
        // page range at its dash.
        minimum = math.max(minimum, longestWord(text, body, bold: bold || compact));
        preferred = math.max(preferred, advance(text, body, bold: bold));
        final secondary = cell.secondary;
        if (secondary != null) {
          minimum = math.max(minimum, longestWord(secondary, body * 0.9));
          preferred = math.max(preferred, advance(secondary, body * 0.9));
        }
      }
      extents.add(TableColumnExtent(
          minimum: minimum + padding, preferred: preferred + padding, fixed: compact));
    }
    return fitTableColumns(extents, PrintDocumentDocx.tableWidthDxa / 20);
  }

  static Future<ExportOutcome> share(Uint8List bytes, String filename, String subject) =>
      const ExamDocumentExporter().exportDocxBytes(bytes, suggestedName: filename, subject: subject);
}
