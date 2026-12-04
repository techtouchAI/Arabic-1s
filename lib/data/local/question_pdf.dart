import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../core/utils/arabic_text.dart';
import '../../domain/models/library.dart';
import '../../domain/models/question_print_settings.dart';
import '../../domain/models/sheet_insert.dart';
import '../../domain/services/question_print_plan.dart';
import '../../domain/services/textbook_review_plan.dart';
import '../sheet_insert_painter.dart';
import 'pdf_print_style.dart';

/// Strokes a dashed rectangle inset from the content box edges of the
/// summary page background.
void _strokeDashedRect(PdfGraphics canvas, PdfPoint size, double inset) {
  const on = SheetFrameStyle.dashOn;
  const off = SheetFrameStyle.dashOff;
  final left = -inset;
  final top = -inset;
  final right = size.x + inset;
  final bottom = size.y + inset;
  final corners = <(double, double, double, double)>[
    (left, top, right, top),
    (right, top, right, bottom),
    (right, bottom, left, bottom),
    (left, bottom, left, top),
  ];
  // PdfGraphics starts a path implicitly with the first moveTo.
  for (final (x1, y1, x2, y2) in corners) {
    final dx = x2 - x1;
    final dy = y2 - y1;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length <= 0) continue;
    var position = 0.0;
    var drawing = true;
    while (position < length) {
      final end = math.min(position + (drawing ? on : off), length);
      if (drawing) {
        canvas
          ..moveTo(x1 + dx * position / length, y1 + dy * position / length)
          ..lineTo(x1 + dx * end / length, y1 + dy * end / length);
      }
      position = end;
      drawing = !drawing;
    }
  }
  canvas.strokePath();
}

abstract final class QuestionPrinter {
  static Future<(pw.Font, pw.Font)> _loadFonts(
    QuestionPrintSettings settings,
    AssetBundle? bundle,
  ) async {
    final style = await PdfPrintStyle.load(settings, bundle ?? rootBundle);
    return (style.regular, style.bold);
  }

  static pw.Widget _underlinedPdfText(String text, pw.TextStyle style) {
    final segments = parseUnderlinedSegments(text);
    return pw.RichText(
      textDirection: pw.TextDirection.rtl,
      overflow: pw.TextOverflow.span,
      text: pw.TextSpan(
        style: style,
        children: <pw.InlineSpan>[
          for (final seg in segments)
            pw.TextSpan(
              text: seg.text,
              style: seg.underlined
                  ? style.copyWith(
                      decoration: pw.TextDecoration.underline,
                    )
                  : null,
            ),
        ],
      ),
    );
  }

  static Future<Uint8List> buildPdfBytes(
    QuestionPrintPlan plan,
    String partTitle, {
    AssetBundle? bundle,
  }) async {
    final (regularFont, boldFont) = await _loadFonts(plan.settings, bundle);

    final bodySize = plan.settings.bodyFontSize.toDouble();
    final headingSize = plan.settings.headingFontSize.toDouble();
    final lineSpacing = plan.settings.pdfLineSpacing;
    final itemGap = plan.settings.pdfItemGap;
    final headingGap = plan.settings.pdfHeadingGap;

    final baseStyle = pw.TextStyle(
      font: regularFont,
      fontBold: boldFont,
      fontSize: bodySize,
      lineSpacing: lineSpacing,
    );
    final boldStyle = pw.TextStyle(
      font: boldFont,
      fontSize: bodySize,
      fontWeight: pw.FontWeight.bold,
      lineSpacing: lineSpacing,
    );
    final sectionStyle = pw.TextStyle(
      font: boldFont,
      fontSize: headingSize,
      fontWeight: pw.FontWeight.bold,
      lineSpacing: lineSpacing,
    );

    final doc = pw.Document(
      title: 'بنك أسئلة اللغة العربية — $partTitle',
      author: 'بَيَان — الأول المتوسط',
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: regularFont, bold: boldFont),
        header: (pw.Context ctx) => pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 12),
          padding: const pw.EdgeInsets.only(bottom: 8),
          decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(width: 1)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: <pw.Widget>[
              pw.Text(
                'اللغة العربية للصف الأول المتوسط — $partTitle',
                style: boldStyle,
              ),
              pw.Text(
                plan.settings.includeAnswers
                    ? 'أسئلة المراجعة مع الأجوبة النموذجية'
                    : 'ورقة أسئلة بدون أجوبة',
                style: baseStyle.copyWith(fontSize: bodySize - 1),
              ),
            ],
          ),
        ),
        footer: (pw.Context ctx) => pw.Align(
          alignment: pw.Alignment.center,
          child: pw.Text(
            'صفحة ${toArabicDigits(ctx.pageNumber)} من ${toArabicDigits(ctx.pagesCount)}',
            style: baseStyle.copyWith(fontSize: bodySize - 1.5),
          ),
        ),
        build: (pw.Context ctx) {
          final widgets = <pw.Widget>[];

          for (final section in plan.sections) {
            if (section.questions.isEmpty) {
              continue;
            }
            widgets.add(
              pw.Padding(
                padding: pw.EdgeInsets.only(top: headingGap, bottom: 6),
                child: pw.Text(section.heading, style: sectionStyle),
              ),
            );
            for (var i = 0; i < section.questions.length; i++) {
              final q = section.questions[i];
              final numberPrefix = '${toArabicDigits(i + 1)}- ';
              final promptText = q.kind == QuestionKind.choice &&
                      q.options.isNotEmpty
                  ? '$numberPrefix${q.prompt.trim()} ( ${q.options.join(' – ')} )'
                  : '$numberPrefix${q.prompt.trim()}';
              // MultiPage can only split spanning widgets at the top level.
              // Padding and nested columns hide that capability for long text.
              widgets.add(_underlinedPdfText(promptText, boldStyle));
              if (plan.settings.includeAnswers &&
                  q.displayAnswer.trim().isNotEmpty) {
                widgets.add(pw.SizedBox(height: 2));
                widgets.add(_underlinedPdfText(
                  'الجواب: ${q.displayAnswer}',
                  baseStyle,
                ));
              }
              widgets.add(pw.SizedBox(height: itemGap));
            }
          }

          return widgets;
        },
      ),
    );

    return doc.save();
  }

  static Future<void> print(QuestionPrintPlan plan, String partTitle) async {
    await Printing.layoutPdf(
      name: 'أسئلة_اللغة_العربية_$partTitle.pdf',
      format: PdfPageFormat.a4,
      onLayout: (_) => buildPdfBytes(plan, partTitle),
    );
  }

  /// Builds the «ملخص فقط» PDF: grammar summaries with every topic heading
  /// in bold, sharing font, sizes and compact spacing with the questions PDF.
  static Future<Uint8List> buildSummaryPdfBytes(
    StudentSummaryPlan plan,
    String partTitle, {
    AssetBundle? bundle,
  }) async {
    final (regularFont, boldFont) = await _loadFonts(plan.settings, bundle);

    final bodySize = plan.settings.bodyFontSize.toDouble();
    final headingSize = plan.settings.headingFontSize.toDouble();
    final lineSpacing = plan.settings.pdfLineSpacing;
    final itemGap = plan.settings.pdfItemGap;
    final headingGap = plan.settings.pdfHeadingGap;

    final baseStyle = pw.TextStyle(
      font: regularFont,
      fontBold: boldFont,
      fontSize: bodySize,
      lineSpacing: lineSpacing,
    );
    final unitStyle = pw.TextStyle(
      font: boldFont,
      fontSize: headingSize,
      fontWeight: pw.FontWeight.bold,
      lineSpacing: lineSpacing,
    );
    // Every summary topic (موضوع) is rendered bold at heading size.
    final topicStyle = pw.TextStyle(
      font: boldFont,
      fontSize: headingSize,
      fontWeight: pw.FontWeight.bold,
      lineSpacing: lineSpacing,
    );

    final doc = pw.Document(
      title: 'ملخص الطالب — اللغة العربية — $partTitle',
      author: 'بَيَان — الأول المتوسط',
    );

    // Margin preset (`auto` keeps the classic 32 pt) and the optional
    // frame style drawn behind the content along the margins, four steps
    // (SheetFrameStyle.contentInset) clear of the content box. The inset
    // is clamped to marginPt − 4 so a tight preset keeps the frame fully
    // on the page instead of landing on its edge.
    final marginPt = plan.settings.marginPreset.resolve(current: 32);
    final frameInset =
        math.min(SheetFrameStyle.contentInset, marginPt - 4);
    final frameStyle = plan.settings.frameStyle;
    // Inserts are pictures: rasterize them before building the sync tree.
    final insertImages = <(SheetInsert, List<int>)>[];
    for (final insert in plan.settings.inserts) {
      if (!insert.isValid) continue;
      insertImages.add((insert, await renderSheetInsertPng(insert)));
    }

    doc.addPage(
      pw.MultiPage(
        pageTheme: pw.PageTheme(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.all(marginPt),
          textDirection: pw.TextDirection.rtl,
          theme: pw.ThemeData.withFont(base: regularFont, bold: boldFont),
          buildBackground: frameStyle != SheetFrameStyle.none
              ? (pw.Context ctx) => pw.CustomPaint(
                    size: PdfPoint(
                      PdfPageFormat.a4.width - 2 * marginPt,
                      PdfPageFormat.a4.height - 2 * marginPt,
                    ),
                    painter: (PdfGraphics canvas, PdfPoint size) {
                      // Clamped frame inset — see `frameInset` above.
                      final inset = frameInset;
                      canvas
                        ..setStrokeColor(
                            const PdfColor(0.580, 0.639, 0.722))
                        ..setLineWidth(0.75);
                      switch (frameStyle) {
                        case SheetFrameStyle.none:
                          break;
                        case SheetFrameStyle.solid:
                          canvas
                            ..drawRect(-inset, -inset, size.x + 2 * inset,
                                size.y + 2 * inset)
                            ..strokePath();
                        case SheetFrameStyle.doubleLine:
                          canvas
                            ..drawRect(-inset, -inset, size.x + 2 * inset,
                                size.y + 2 * inset)
                            ..drawRect(-inset + 2.5, -inset + 2.5,
                                size.x + 2 * inset - 5, size.y + 2 * inset - 5)
                            ..strokePath();
                        case SheetFrameStyle.dashed:
                          _strokeDashedRect(canvas, size, inset);
                      }
                    },
                  )
              : null,
        ),
        header: (pw.Context ctx) => pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 12),
          padding: const pw.EdgeInsets.only(bottom: 8),
          decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(width: 1)),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: <pw.Widget>[
              pw.Text(
                'اللغة العربية للصف الأول المتوسط — $partTitle',
                style: unitStyle.copyWith(fontSize: bodySize),
              ),
              pw.Text(
                'ملخص للطالب — قواعد فقط بدون أسئلة',
                style: baseStyle.copyWith(fontSize: bodySize - 1),
              ),
            ],
          ),
        ),
        footer: (pw.Context ctx) => pw.Align(
          alignment: pw.Alignment.center,
          child: pw.Text(
            'صفحة ${toArabicDigits(ctx.pageNumber)} من ${toArabicDigits(ctx.pagesCount)}',
            style: baseStyle.copyWith(fontSize: bodySize - 1.5),
          ),
        ),
        build: (pw.Context ctx) {
          final widgets = <pw.Widget>[];

          for (final summaryUnit in plan.units) {
            final unit = summaryUnit.unit;
            widgets.add(
              pw.Padding(
                padding: pw.EdgeInsets.only(top: headingGap, bottom: 6),
                child: pw.Text(
                  '${unit.displayTitle} — ${summaryUnit.lessonTitle}',
                  style: unitStyle,
                ),
              ),
            );
            if (summaryUnit.summary.trim().isNotEmpty) {
              widgets.add(_underlinedPdfText(
                summaryUnit.summary.trim(), baseStyle,
              ));
              widgets.add(pw.SizedBox(height: itemGap));
            }
            for (final topic in summaryUnit.topics) {
              widgets.add(pw.SizedBox(height: headingGap));
              widgets.add(_underlinedPdfText(topic.heading, topicStyle));
              widgets.add(pw.SizedBox(height: 4));
              for (final line in topic.lines) {
                final text = line.isBullet ? '• ${line.text}' : line.text;
                widgets.add(_underlinedPdfText(text, baseStyle));
                widgets.add(pw.SizedBox(height: itemGap));
              }
            }
          }

          for (final (insert, png) in insertImages) {
            widgets.add(pw.SizedBox(height: 8));
            widgets.add(pw.Center(
              child: pw.Image(
                pw.MemoryImage(Uint8List.fromList(png)),
                width: insert.widthPt,
                height: insert.heightPt,
                fit: pw.BoxFit.contain,
              ),
            ));
          }

          return widgets;
        },
      ),
    );

    return doc.save();
  }

  /// Review drafts use the same PDF library and bundled font settings as the
  /// question bank. They are not independently reviewed or complete answers.
  static Future<Uint8List> buildTextbookReviewPdfBytes(
    TextbookReviewPlan plan, QuestionPrintFont font, {AssetBundle? bundle}
  ) async {
    if (plan.items.isEmpty) throw ArgumentError('No reviewed fragments');
    final settings = QuestionPrintSettings(font: font);
    final style = await PdfPrintStyle.load(settings, bundle ?? rootBundle);
    pw.Widget line(String value, {bool heading = false}) => pw.Padding(
      padding: pw.EdgeInsets.only(bottom: settings.pdfItemGap),
      child: pw.Text(value, style: heading ? style.heading : style.body,
          textDirection: pw.TextDirection.rtl, overflow: pw.TextOverflow.span),
    );
    final content = <pw.Widget>[
      line('حلول تمارين الكتاب من دليل المدرس الرسمي — ${plan.unit.displayTitle}', heading: true),
      line('الحلول منقولة كما وردت في دليل المدرس الرسمي المعتمد للصف الأول المتوسط، مع ذكر الجزء والصفحة؛ و«ملاحظة تدقيق» إضافة توضيحية لا تغيّر نص الدليل. قد يرد حل التمرين كاملًا تحت عنوانه.'),
    ];
    String? previousTopic;
    for (final item in plan.items) {
      if (previousTopic != item.topic.id) {
        content.add(line('${item.topic.lessonBadge} — ${item.topic.title}', heading: true));
        previousTopic = item.topic.id;
      }
      content.add(line(item.prompt, heading: true));
      final solution = item.solution;
      content.add(line(solution.status == 'insufficient'
          ? 'لا يورد دليل المدرس حلًّا: ${solution.reason}'
          : (solution.isFromTeacherGuide ? 'الحل: ${solution.answer}' : 'إجابة مقترحة: ${solution.answer}')));
      if (solution.auditNote.isNotEmpty) content.add(line(solution.auditNote));
      final sources = solution.guideCitation.isNotEmpty ? solution.guideCitation
          : plan.unit.topics.where((topic) => solution.sourceTopicIds.contains(topic.id))
              .map((topic) => topic.title).join('، ');
      content.add(line('المصدر: $sources'));
    }
    final document = pw.Document(title: 'حلول تمارين الكتاب — دليل المدرس', author: 'بَيَان — الأول المتوسط');
    document.addPage(pw.MultiPage(
      pageFormat: PdfPrintStyle.pageFormat, margin: PdfPrintStyle.margin,
      textDirection: pw.TextDirection.rtl, theme: style.theme,
      footer: (context) => pw.Align(alignment: pw.Alignment.center,
        child: pw.Text('صفحة ${toArabicDigits(context.pageNumber)} من ${toArabicDigits(context.pagesCount)}',
            style: style.body)),
      build: (_) => content,
    ));
    return document.save();
  }

  static Future<void> printTextbookReview(TextbookReviewPlan plan, QuestionPrintFont font) async {
    await Printing.layoutPdf(name: 'مسودات_مراجعة_الكتاب.pdf', format: PdfPageFormat.a4,
      onLayout: (_) => buildTextbookReviewPdfBytes(plan, font));
  }

  static Future<void> printSummary(
    StudentSummaryPlan plan,
    String partTitle,
  ) async {
    await Printing.layoutPdf(
      name: 'ملخص_الطالب_اللغة_العربية_$partTitle.pdf',
      format: PdfPageFormat.a4,
      onLayout: (_) => buildSummaryPdfBytes(plan, partTitle),
    );
  }
}
