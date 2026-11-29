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

class StudyPlanPdf {
  const StudyPlanPdf._();

  static const PdfColor _teal = PdfColor(0x0F / 255, 0x76 / 255, 0x6E / 255);
  static const PdfColor _ink = PdfColor(0x23 / 255, 0x22 / 255, 0x29 / 255);
  static const PdfColor _muted = PdfColor(0x5C / 255, 0x58 / 255, 0x66 / 255);
  static const PdfColor _line = PdfColor(0x94 / 255, 0xA3 / 255, 0xB8 / 255);
  static const PdfColor _total = PdfColor(0xCC / 255, 0xFB / 255, 0xF1 / 255);

  /// Warm red used for the sample file's sheet headings, so headings stay
  /// visually distinct from the black body content (للتمييز).
  static const PdfColor _red = PdfColor(0x9E / 255, 0x3B / 255, 0x26 / 255);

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

    final title = mode == StudyPlanMode.annual
        ? 'الخطة السنوية'
        : 'الخطة اليومية';
    final subtitle = mode == StudyPlanMode.annual
        ? 'المنهج التكاملي — اللغة العربية للصف الأول المتوسط'
        : 'جدول التدريس اليومي — ${toArabicDigits(plans.dailyEntries.length)} يوماً';

    final doc = pw.Document(
      title: title,
      author: 'بَيَان — الأول المتوسط',
    );

    if (mode == StudyPlanMode.annual) {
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
    } else {
      // Daily plan = the sample file's arrangement: cover page, then one
      // arranged sheet per topic (the complete content flows across pages
      // through the spanning text widget), or an empty-plan page.
      doc.addPage(
        _coverPage(
          teacherName: teacherName,
          headingSize: headingSize,
          bodySize: bodySize,
          regular: regular,
          bold: bold,
        ),
      );
      if (plans.dailyEntries.isEmpty) {
        doc.addPage(
          _emptyDailyPage(
            subtitle: subtitle,
            bodySize: bodySize,
            regular: regular,
            bold: bold,
          ),
        );
      } else {
        for (final entry in plans.dailyEntries) {
          doc.addPage(
            _topicSheetPage(
              entry: entry,
              plans: plans,
              headingSize: headingSize,
              bodySize: bodySize,
              regular: regular,
              bold: bold,
            ),
          );
        }
      }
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

    final (regular, bold) = await _loadFonts(settings, bundle);
    final doc = pw.Document(
      title: 'خطة يومية — ${entry.dayLabel}',
      author: 'بَيَان — الأول المتوسط',
    );
    doc.addPage(
      _topicSheetPage(
        entry: entry,
        plans: plans,
        headingSize: settings.headingFontSize.toDouble(),
        bodySize: settings.bodyFontSize.toDouble(),
        regular: regular,
        bold: bold,
      ),
    );
    return doc.save();
  }

  static Future<(pw.Font, pw.Font)> _loadFonts(
    StudyPlanSettings settings,
    AssetBundle bundle,
  ) async {
    final regularData = await bundle.load(settings.font.regularAsset);
    final boldData = await bundle.load(settings.font.boldAsset);
    return (pw.Font.ttf(regularData), pw.Font.ttf(boldData));
  }

  /// Cover page of the sample file: double red border, «خطة يومية»,
  /// the subject, the grade and the teacher's name.
  static pw.Page _coverPage({
    required String? teacherName,
    required double headingSize,
    required double bodySize,
    required pw.Font regular,
    required pw.Font bold,
  }) {
    final bigTitle = pw.TextStyle(
      font: bold,
      fontSize: headingSize * 2.4,
      fontWeight: pw.FontWeight.bold,
      color: _red,
    );
    final subjectStyle = pw.TextStyle(
      font: bold,
      fontSize: headingSize * 1.6,
      fontWeight: pw.FontWeight.bold,
      color: _ink,
    );
    final gradeStyle = pw.TextStyle(
      font: regular,
      fontSize: bodySize * 1.3,
      color: _ink,
    );
    final teacherStyle = pw.TextStyle(
      font: regular,
      fontSize: bodySize * 1.2,
      color: _muted,
    );
    final name = (teacherName ?? '').trim();

    return pw.Page(
      pageFormat: PdfPageFormat.a4,
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      build: (pw.Context ctx) => pw.Center(
        child: pw.Container(
          width: double.infinity,
          height: double.infinity,
          margin: const pw.EdgeInsets.all(26),
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: _red, width: 2),
            borderRadius: pw.BorderRadius.circular(12),
          ),
          child: pw.Container(
            width: double.infinity,
            height: double.infinity,
            padding: const pw.EdgeInsets.all(28),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: _red, width: 0.8),
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Column(
              mainAxisAlignment: pw.MainAxisAlignment.center,
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: <pw.Widget>[
                pw.Text('خطة يومية', textAlign: pw.TextAlign.center, style: bigTitle),
                pw.SizedBox(height: 20),
                pw.Text(DailyPlanSheetDefaults.title,
                    textAlign: pw.TextAlign.center, style: subjectStyle),
                pw.SizedBox(height: 10),
                pw.Text('للصف الأول المتوسط',
                    textAlign: pw.TextAlign.center, style: gradeStyle),
                if (name.isNotEmpty) ...[
                  pw.SizedBox(height: 30),
                  pw.Text('الأستاذ: ${_pdfSafe(name)}',
                      textAlign: pw.TextAlign.center, style: teacherStyle),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// One arranged topic sheet — the sample file's page layout. The long
  /// العرض content spans extra pages automatically when it exceeds A4.
  static pw.MultiPage _topicSheetPage({
    required DailyPlanEntry entry,
    required StudyPlans plans,
    required double headingSize,
    required double bodySize,
    required pw.Font regular,
    required pw.Font bold,
  }) {
    final visible = plans.settings.visibleDailyColumns;
    final bodyStyle = pw.TextStyle(
      font: regular,
      fontSize: bodySize,
      lineSpacing: plans.settings.lineSpacing,
      color: _ink,
    );
    final headingStyle = pw.TextStyle(
      font: bold,
      fontSize: bodySize * 1.05,
      lineSpacing: plans.settings.lineSpacing,
      fontWeight: pw.FontWeight.bold,
      color: _red,
    );
    final labelStyle = pw.TextStyle(
      font: bold,
      fontSize: bodySize * 0.95,
      lineSpacing: plans.settings.lineSpacing,
      fontWeight: pw.FontWeight.bold,
      color: _red,
    );
    final mutedStyle = pw.TextStyle(
      font: regular,
      fontSize: bodySize * 0.8,
      color: _muted,
    );

    final subject = entry.subject.isNotEmpty
        ? entry.subject
        : subjectForFocus(entry.focus);
    final topicTitle =
        entry.topicTitle.isNotEmpty ? entry.topicTitle : entry.focus;
    final grade =
        entry.grade.isNotEmpty ? entry.grade : DailyPlanSheetDefaults.grade;
    final generalGoals = entry.generalGoals.isNotEmpty
        ? entry.generalGoals
        : DailyPlanSheetDefaults.generalGoals;
    final aids =
        entry.aids.isNotEmpty ? entry.aids : DailyPlanSheetDefaults.aids;
    final dayAndDate = entry.dateText.isEmpty
        ? (entry.dayLabel.isEmpty ? '—' : entry.dayLabel)
        : '${entry.dayLabel.isEmpty ? '—' : entry.dayLabel} — ${entry.dateText}';

    pw.Widget meta(String label, String value) {
      return pw.Expanded(
        child: pw.Padding(
          padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: pw.RichText(
            textDirection: pw.TextDirection.rtl,
            text: pw.TextSpan(
              children: <pw.InlineSpan>[
                pw.TextSpan(text: '$label :- ', style: labelStyle),
                pw.TextSpan(
                  text: value.isEmpty ? '—' : _pdfSafe(value),
                  style: bodyStyle,
                ),
              ],
            ),
          ),
        ),
      );
    }

    pw.Widget inline(String label, String value) {
      // A spanning widget must be a direct child of MultiPage, not wrapped
      // in Padding, so even a long edited field can continue on another page.
      return pw.RichText(
        textDirection: pw.TextDirection.rtl,
        overflow: pw.TextOverflow.span,
        text: pw.TextSpan(
          children: <pw.InlineSpan>[
            pw.TextSpan(text: '$label :- ', style: labelStyle),
            pw.TextSpan(
              text: value.isEmpty ? '—' : _pdfSafe(value),
              style: bodyStyle,
            ),
          ],
        ),
      );
    }

    return pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      textDirection: pw.TextDirection.rtl,
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      build: (pw.Context ctx) => <pw.Widget>[
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 6, bottom: 10),
          child: pw.Center(
            child: pw.Text(
              DailyPlanSheetDefaults.title,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                font: bold,
                fontSize: headingSize * 1.7,
                fontWeight: pw.FontWeight.bold,
                color: _ink,
              ),
            ),
          ),
        ),
        pw.Row(
          children: <pw.Widget>[
            meta('اليوم والتاريخ', dayAndDate),
            meta('المادة', subject),
          ],
        ),
        pw.Row(
          children: <pw.Widget>[
            meta('الموضوع', topicTitle),
            meta('الصف والشعبة', grade),
          ],
        ),
        if (visible.contains('focus')) inline('محور الدرس', entry.focus),
        pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 8),
          child: pw.Text(
            DailyPlanSheetDefaults.separator,
            textAlign: pw.TextAlign.center,
            style: mutedStyle,
          ),
        ),
        pw.Text(
          _pdfSafe(generalGoals),
          style: headingStyle,
          overflow: pw.TextOverflow.span,
        ),
        pw.SizedBox(height: 4),
        inline('الهدف الخاص', entry.specificGoal),
        inline('التمهيد', entry.warmup),
        pw.SizedBox(height: 4),
        pw.Text('العرض :-', style: headingStyle),
        pw.SizedBox(height: 3),
        // Complete topic content — never truncated; TextOverflow.span lets
        // MultiPage carry it onto extra pages when longer than one A4 sheet
        // (pdf only spans when overflow == TextOverflow.span).
        pw.Text(
          _pdfSafe(entry.content),
          style: bodyStyle,
          overflow: pw.TextOverflow.span,
        ),
        pw.SizedBox(height: 4),
        inline('الوسائل التعليمية', aids),
        if (visible.contains('homework')) inline('الواجب', entry.homework),
        if (visible.contains('notes') && entry.notes.isNotEmpty)
          inline('ملاحظات', entry.notes),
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
            pw.Text('منصة بيان للتعليم', style: mutedStyle),
            pw.Text('صفحة ${toArabicDigits(ctx.pageNumber)}', style: mutedStyle),
          ],
        ),
      ),
    );
  }

  /// Placeholder page shown when the daily plan has no entries.
  static pw.Page _emptyDailyPage({
    required String subtitle,
    required double bodySize,
    required pw.Font regular,
    required pw.Font bold,
  }) {
    return pw.Page(
      pageFormat: PdfPageFormat.a4,
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      build: (pw.Context ctx) => pw.Center(
        child: pw.Column(
          mainAxisAlignment: pw.MainAxisAlignment.center,
          children: <pw.Widget>[
            pw.Text(
              'الخطة اليومية',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(
                font: bold,
                fontSize: bodySize * 1.6,
                fontWeight: pw.FontWeight.bold,
                color: _ink,
              ),
            ),
            pw.SizedBox(height: 8),
            pw.Text(
              'لا توجد أيام مجدولة بعد — أضف يوماً من التطبيق.',
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: regular, fontSize: bodySize, color: _muted),
            ),
            pw.SizedBox(height: 4),
            pw.Text(
              subtitle,
              textAlign: pw.TextAlign.center,
              style: pw.TextStyle(font: regular, fontSize: bodySize * 0.85, color: _muted),
            ),
          ],
        ),
      ),
    );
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
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: _total),
        children: <pw.Widget>[
          for (var i = 0; i < visible.length; i++)
            cell(
              i == 0
                  ? 'المجموع: ${toArabicDigits(plans.totalTeachingDays)} يوماً دراسياً'
                  : (i == 1 ? '— الفصول: ${toArabicDigits(plans.totalWeeks)} أسبوعاً' : ''),
              bold: true,
              center: true,
              background: _total,
            ),
        ],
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
}
