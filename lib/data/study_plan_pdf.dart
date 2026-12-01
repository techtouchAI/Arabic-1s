/// PDF rendering for the daily and annual study-plan sheets.
///
/// The plan sheets are printed through the same A4 pipeline as the exam
/// papers: fixed A4 page size, embedded Arabic fonts, no external assets.
/// Building the document with the `pdf` widgets (rather than an HTML
/// pipeline) keeps printing deterministic, offline and unit-testable, and
/// lets the teacher's column visibility and typography settings map directly
/// onto the printed sheet.
///
/// The daily plan follows the arrangement of the sample خطة يومية file:
/// a cover page (خطة يومية / اللغة العربية / للصف الأول المتوسط / الأستاذ)
/// followed by one A4 page per topic with the header rows, the colored
/// section headings (الأهداف العامة، الهدف الخاص، التمهيد، العرض، الوسائل
/// التعليمية) and the complete topic content under العرض.
library;

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/utils/arabic_text.dart';
import '../domain/models/study_plan.dart';
import 'daily_plan_shaped_pdf.dart';

class StudyPlanPdf {
  const StudyPlanPdf._();

  static const PdfColor _teal = PdfColor(0x0F / 255, 0x76 / 255, 0x6E / 255);
  static const PdfColor _ink = PdfColor(0x23 / 255, 0x22 / 255, 0x29 / 255);
  static const PdfColor _muted = PdfColor(0x5C / 255, 0x58 / 255, 0x66 / 255);
  static const PdfColor _line = PdfColor(0x94 / 255, 0xA3 / 255, 0xB8 / 255);
  static const PdfColor _total = PdfColor(0xCC / 255, 0xFB / 255, 0xF1 / 255);

  /// Pre-decompose Arabic hamza/madda letters to their canonically equivalent
  /// sequences. This works around a source-offset bug in bidi's normalizer
  /// when such a letter is followed by tashkeel; unlike stripping marks it
  /// preserves the complete text. Stored and on-screen content is unchanged.
  static String _pdfSafe(String text) {
    const decompositions = <int, String>{
      0x0622: '\u0627\u0653', // آ
      0x0623: '\u0627\u0654', // أ
      0x0624: '\u0648\u0654', // ؤ
      0x0625: '\u0627\u0655', // إ
      0x0626: '\u064a\u0654', // ئ
    };
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      final decomposition = decompositions[rune];
      if (decomposition == null) {
        buffer.writeCharCode(rune);
      } else {
        buffer.write(decomposition);
      }
    }
    return buffer.toString();
  }

  /// Renders [plans] for [mode] to A4 PDF bytes. [settings] controls
  /// typography and column visibility; an invalid setting is rejected before
  /// rendering so the printed sheet is never malformed. [teacherName] is
  /// printed on the daily-plan cover page.
  static Future<Uint8List> buildPlanPdfBytes({
    required StudyPlanMode mode,
    required StudyPlans plans,
    required AssetBundle bundle,
    String? teacherName,
  }) async {
    final settings = plans.settings;
    if (!settings.isValid) {
      throw ArgumentError.value(
        settings,
        'settings',
        'Font sizes must be within '
            '${StudyPlanSettings.minFontSize}..${StudyPlanSettings.maxFontSize}; '
            'line spacing must be within '
            '${StudyPlanSettings.minLineSpacing}..${StudyPlanSettings.maxLineSpacing}',
      );
    }

    if (mode == StudyPlanMode.daily) {
      return DailyPlanShapedPdf.build(
        plans: plans,
        bundle: bundle,
        entries: plans.dailyEntries,
        includeCover: true,
        teacherName: teacherName,
      );
    }

    final (regular, bold) = await _loadFonts(settings, bundle);
    final bodySize = settings.bodyFontSize.toDouble();
    final headingSize = settings.headingFontSize.toDouble();

    final bodyStyle = pw.TextStyle(
      font: regular,
      fontSize: bodySize,
      lineSpacing: plans.settings.lineSpacing,
      color: _ink,
    );
    final boldBody = pw.TextStyle(
      font: bold,
      fontSize: bodySize,
      lineSpacing: settings.lineSpacing,
      fontWeight: pw.FontWeight.bold,
      color: _ink,
    );
    final titleStyle = pw.TextStyle(
      font: bold,
      fontSize: headingSize * 1.6,
      fontWeight: pw.FontWeight.bold,
      color: _ink,
    );
    final subtitleStyle = pw.TextStyle(
      font: regular,
      fontSize: bodySize * 0.85,
      color: _muted,
    );

    const title = 'الخطة السنوية';
    const subtitle = 'المنهج التكاملي — اللغة العربية للصف الأول المتوسط';

    final doc = pw.Document(
      title: title,
      author: 'بَيَان — الأول المتوسط',
    );

    {
      doc.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(28),
          textDirection: pw.TextDirection.rtl,
          theme: pw.ThemeData.withFont(base: regular, bold: bold),
          header: (pw.Context ctx) => pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: const pw.BoxDecoration(
              color: _teal,
              borderRadius: pw.BorderRadius.only(
                topLeft: pw.Radius.circular(8),
                topRight: pw.Radius.circular(8),
              ),
            ),
            child: pw.Column(
              children: <pw.Widget>[
                pw.Text(title,
                    style:
                        titleStyle.copyWith(color: const PdfColor(1.0, 1.0, 1.0))),
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 4),
                  child: pw.Text(subtitle,
                      style: subtitleStyle.copyWith(
                          color: const PdfColor(
                              0xE6 / 255, 0xF4 / 255, 0xF5 / 255))),
                ),
              ],
            ),
          ),
          build: (pw.Context ctx) => <pw.Widget>[
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 10),
              child: _annualTable(plans, bodyStyle, boldBody),
            ),
            _annualTotals(plans, boldBody),
          ],
          footer: (pw.Context ctx) => pw.Container(
            margin: const pw.EdgeInsets.only(top: 12),
            padding: const pw.EdgeInsets.only(top: 6),
            decoration: const pw.BoxDecoration(
              border: pw.Border(
                top: pw.BorderSide(color: _line, width: 0.5),
              ),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: <pw.Widget>[
                pw.Text('منصة بيان للتعليم — $title', style: subtitleStyle),
                pw.Text('الطباعة: A4', style: subtitleStyle),
              ],
            ),
          ),
        ),
      );
    }

    return doc.save();
  }

  /// Renders a single daily-plan topic to its own A4 PDF — the same
  /// arranged sheet page the whole-plan export prints for this entry.
  static Future<Uint8List> buildTopicPdfBytes({
    required DailyPlanEntry entry,
    required StudyPlans plans,
    required AssetBundle bundle,
  }) async {
    final settings = plans.settings;
    if (!settings.isValid) {
      throw ArgumentError.value(
        settings,
        'settings',
        'Font sizes must be within '
            '${StudyPlanSettings.minFontSize}..${StudyPlanSettings.maxFontSize}; '
            'line spacing must be within '
            '${StudyPlanSettings.minLineSpacing}..${StudyPlanSettings.maxLineSpacing}',
      );
    }

    return DailyPlanShapedPdf.build(
      plans: plans,
      bundle: bundle,
      entries: <DailyPlanEntry>[entry],
      includeCover: false,
    );
  }

  static Future<(pw.Font, pw.Font)> _loadFonts(
    StudyPlanSettings settings,
    AssetBundle bundle,
  ) async {
    final regularData = await bundle.load(settings.font.regularAsset);
    final boldData = await bundle.load(settings.font.boldAsset);
    return (pw.Font.ttf(regularData), pw.Font.ttf(boldData));
  }

  static pw.Widget _annualTable(
    StudyPlans plans,
    pw.TextStyle bodyStyle,
    pw.TextStyle boldStyle,
  ) {
    final visible = StudyPlanColumns.annual
        .where((c) => plans.settings.visibleAnnualColumns.contains(c.id))
        .toList(growable: false);
    final totalWeight = visible.fold<double>(0.0, (sum, c) => sum + c.weight);

    final compact = plans.settings.compactLines;
    final pad = compact ? 3.0 : 6.0;

    pw.Widget cell(String text, {bool bold = false, bool center = false, PdfColor? background}) {
      return pw.Container(
        padding: pw.EdgeInsets.all(pad),
        decoration: pw.BoxDecoration(
          color: background,
          border: pw.Border.all(color: _line, width: 0.5),
        ),
        child: pw.Align(
          alignment: center ? pw.Alignment.center : pw.Alignment.topRight,
          child: pw.Text(_pdfSafe(text), style: bold ? boldStyle : bodyStyle),
        ),
      );
    }

    final header = pw.TableRow(
      repeat: true,
      decoration: const pw.BoxDecoration(color: _teal),
      children: visible
          .map((c) => cell(c.label, bold: true, center: true, background: _teal))
          .toList(growable: false),
    );

    String annualText(AnnualPlanRow row, String id) {
      switch (id) {
        case 'index':
          return toArabicDigits(row.id.split('-').last);
        case 'unit':
          return row.unitLabel;
        case 'pages':
          return row.pages;
        case 'reading':
          return row.readingTitle;
        case 'grammar':
          return row.grammarTitle;
        case 'orthography':
          return row.orthographyTitle.isNotEmpty
              ? row.orthographyTitle
              : '—';
        case 'days':
          return toArabicDigits(row.teachingDays);
        case 'week':
          return toArabicDigits(row.startWeek);
        case 'exam':
          return row.examFocus;
        default:
          return row.notes;
      }
    }

    final centered = <String>{'index', 'pages', 'days', 'week'};
    final dataRows = <pw.TableRow>[
      for (final row in plans.annualRows)
        pw.TableRow(
          children: visible
              .map((c) => cell(
                    annualText(row, c.id),
                    center: centered.contains(c.id),
                  ))
              .toList(growable: false),
        ),
    ];

    final columnWidths = <int, pw.TableColumnWidth>{
      for (var i = 0; i < visible.length; i++)
        i: pw.FractionColumnWidth(visible[i].weight / totalWeight),
    };

    return pw.Table(
      columnWidths: columnWidths,
      border: pw.TableBorder.all(color: _line, width: 0.5),
      children: <pw.TableRow>[header, ...dataRows],
    );
  }

  /// Totals are not table cells: the first visible column may be the narrow
  /// index column, and the summary must remain legible with any column set.
  static pw.Widget _annualTotals(StudyPlans plans, pw.TextStyle style) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(6),
      decoration: pw.BoxDecoration(
        color: _total,
        border: pw.Border.all(color: _line, width: 0.5),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: <pw.Widget>[
          pw.Text(_pdfSafe('المجموع: ${toArabicDigits(plans.totalTeachingDays)} يوماً دراسياً'), style: style),
          pw.Text(_pdfSafe('الفصول: ${toArabicDigits(plans.totalWeeks)} أسبوعاً'), style: style),
        ],
      ),
    );
  }
}
