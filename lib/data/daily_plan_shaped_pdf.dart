/// A4 daily-plan rendering using Flutter's native text shaping engine.
///
/// The PDF library's built-in bidi path does not apply OpenType mark
/// positioning. Flutter's paragraph engine does, so each page is composed
/// with shaped text before being embedded losslessly into the PDF. Pages are
/// rasterized sequentially, but the PDF library retains page data until save;
/// whole-plan peak memory therefore still needs measurement on target devices.
library;

import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/theme/app_colors.dart';
import '../core/theme/dimens.dart';
import '../core/theme/daily_plan_sheet_style.dart';
import '../domain/models/daily_plan_document.dart';
import '../domain/models/study_plan.dart';
import '../domain/services/pdf_page_balance.dart';

/// Builds daily-plan PDFs with properly shaped Arabic and continuous text.
/// Each rasterized page also receives an invisible Unicode text layer.
abstract final class DailyPlanShapedPdf {
  static final Map<String, Future<void>> _fontLoads = <String, Future<void>>{};

  static Future<void> _loadFont(
    String family,
    String asset,
    AssetBundle bundle,
  ) {
    return _fontLoads.putIfAbsent(family, () async {
      try {
        final loader = FontLoader(family)..addFont(bundle.load(asset));
        await loader.load();
      } catch (_) {
        _fontLoads.remove(family);
        rethrow;
      }
    });
  }

  /// Paint a single cover, topic, or empty-plan sheet on demand using the
  /// very same page writer as PDF export, without constructing a PDF or
  /// retaining every page in a whole plan. Returning false cancels at a page
  /// boundary (for example when the list item leaves the viewport).
  static Future<void> previewPages({
    required StudyPlans plans,
    required AssetBundle bundle,
    required bool cover,
    DailyPlanEntry? entry,
    String? teacherName,
    required bool Function(Uint8List png) onPage,
  }) async {
    if (!plans.settings.isValid) throw ArgumentError.value(plans.settings, 'settings');
    if (cover && entry != null) throw ArgumentError('A cover cannot contain a topic');
    final font = plans.settings.font;
    final regular = 'BayanPlan_${font.name}_regular';
    final bold = 'BayanPlan_${font.name}_bold';
    await Future.wait(<Future<void>>[
      _loadFont(regular, font.regularAsset, bundle),
      _loadFont(bold, font.boldAsset, bundle),
    ]);
    final writer = _PageWriter(
      settings: plans.settings, regular: regular, bold: bold, onPreviewPage: onPage,
    );
    try {
      if (cover) {
        await writer.cover(teacherName);
      } else if (entry != null) {
        await writer.topic(entry);
      } else {
        writer.startPage();
        await writer.text('لا توجد أيام مجدولة بعد — أضف يوماً من التطبيق.');
        await writer.finishPage();
      }
    } on _PreviewCancelled {
      // The list item was disposed or superseded while a page was rendering.
    }
  }

  static Future<Uint8List> build({
    required StudyPlans plans,
    required AssetBundle bundle,
    required List<DailyPlanEntry> entries,
    required bool includeCover,
    String? teacherName,
  }) async {
    final font = plans.settings.font;
    final regular = 'BayanPlan_${font.name}_regular';
    final bold = 'BayanPlan_${font.name}_bold';
    await Future.wait(<Future<void>>[
      _loadFont(regular, font.regularAsset, bundle),
      _loadFont(bold, font.boldAsset, bundle),
    ]);
    final document = pw.Document(
      title: includeCover ? 'الخطة اليومية' : 'خطة يومية',
      author: 'منصة بيان للتعليم',
    );
    final writer = _PageWriter(
      document: document,
      settings: plans.settings,
      regular: regular,
      bold: bold,
      semanticFont: pw.Font.ttf(await bundle.load(font.regularAsset)),
    );
    if (includeCover) {
      await writer.cover(teacherName);
    }
    if (entries.isEmpty) {
      writer.startPage();
      await writer.text('لا توجد أيام مجدولة بعد — أضف يوماً من التطبيق.');
      await writer.finishPage();
    } else {
      for (final entry in entries) {
        await writer.topic(entry);
      }
    }
    return document.save();
  }
}

class _Span {
  const _Span(this.text, {this.bold = false, this.color = _PageWriter.ink});
  final String text;
  final bool bold;
  final ui.Color color;
}

class _ShapedParagraph {
  const _ShapedParagraph(this.paragraph, this.text, this.size);
  final ui.Paragraph paragraph;
  final String text;
  final double size;
}

class _SemanticLine {
  const _SemanticLine(this.text, this.x, this.baseline, this.size, this.width);
  final String text;
  final double x;
  final double baseline;
  final double size;
  final double width;
}

class _PreviewCancelled implements Exception {}

class _PageWriter {
  _PageWriter({
    this.document,
    required this.settings,
    required this.regular,
    required this.bold,
    this.semanticFont,
    this.onPreviewPage,
  }) : assert((document != null && semanticFont != null) != (onPreviewPage != null));

  final pw.Document? document;
  final StudyPlanSettings settings;
  final String regular;
  final String bold;
  final pw.Font? semanticFont;
  final bool Function(Uint8List png)? onPreviewPage;

  static final double pageWidth = PdfPageFormat.a4.width;
  static final double pageHeight = PdfPageFormat.a4.height;
  static const double margin = 28;
  static const double footerSpace = 24;
  static const double rasterScale = 2;
  static const ui.Color ink = ui.Color(0xff232229);
  static const ui.Color red = ui.Color(0xff9e3b26);
  static const ui.Color muted = ui.Color(0xff5c5866);
  static const ui.Color paper = ui.Color(0xffffffff);

  ui.PictureRecorder? _recorder;
  ui.Canvas? _canvas;
  double _cursor = margin;
  int _pageNumber = 0;
  final List<_SemanticLine> _semanticLines = <_SemanticLine>[];

  double get _width => pageWidth - 2 * margin;
  double get _bottom => pageHeight - margin - footerSpace;
  double get _bodySize => settings.bodyFontSize.toDouble();

  _ShapedParagraph _paragraph(
    List<_Span> spans, {
    required double width,
    required double fontSize,
    ui.TextAlign align = ui.TextAlign.right,
  }) {
    final builder = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        textDirection: ui.TextDirection.rtl,
        textAlign: align,
        fontFamily: regular,
        fontSize: fontSize,
        height: 1.2 + settings.lineSpacing / fontSize,
      ),
    );
    for (final span in spans) {
      builder.pushStyle(ui.TextStyle(
        fontFamily: span.bold ? bold : regular,
        color: span.color,
        fontSize: fontSize,
      ));
      builder.addText(span.text);
      builder.pop();
    }
    final paragraph = builder.build();
    paragraph.layout(ui.ParagraphConstraints(width: width));
    return _ShapedParagraph(paragraph, spans.map((span) => span.text).join(), fontSize);
  }

  void startPage() {
    _pageNumber++;
    _cursor = margin;
    _semanticLines.clear();
    _recorder = ui.PictureRecorder();
    _canvas = ui.Canvas(_recorder!)..scale(rasterScale);
    _canvas!.drawRect(
      ui.Rect.fromLTWH(0, 0, pageWidth, pageHeight),
      ui.Paint()..color = paper,
    );
  }

  Future<void> finishPage({bool footer = true}) async {
    final recorder = _recorder;
    final canvas = _canvas;
    if (recorder == null || canvas == null) return;
    if (footer) {
      canvas.drawLine(
        ui.Offset(margin, pageHeight - margin - 15),
        ui.Offset(pageWidth - margin, pageHeight - margin - 15),
        ui.Paint()..color = const ui.Color(0xff94a3b8)..strokeWidth = 0.5,
      );
      final paragraph = _paragraph(
        <_Span>[_Span('منصة بيان للتعليم  •  $_pageNumber', color: muted)],
        width: _width,
        fontSize: _bodySize * 0.8,
      );
      canvas.drawParagraph(paragraph.paragraph, ui.Offset(margin, pageHeight - margin - 12));
    }
    _recorder = null;
    _canvas = null;
    final picture = recorder.endRecording();
    ui.Image? image;
    try {
      image = await picture.toImage(
        (pageWidth * rasterScale).ceil(),
        (pageHeight * rasterScale).ceil(),
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('تعذر ترميز صفحة الخطة.');
      final png = bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
      final preview = onPreviewPage;
      if (preview != null) {
        if (!preview(png)) throw _PreviewCancelled();
        return;
      }
      final pdfImage = pw.MemoryImage(png);
      final semanticLines = List<_SemanticLine>.of(_semanticLines);
      document!.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.zero,
        build: (pw.Context context) => pw.CustomPaint(
          size: PdfPoint(pageWidth, pageHeight),
          child: pw.Image(
            pdfImage,
            width: pageWidth,
            height: pageHeight,
            fit: pw.BoxFit.fill,
          ),
          foregroundPainter: (PdfGraphics canvas, PdfPoint size) {
            final font = semanticFont!.getFont(context);
            for (final line in semanticLines) {
              final width = font.stringMetrics(line.text).advanceWidth * line.size;
              canvas.drawString(
                font,
                line.size,
                line.text,
                line.x,
                pageHeight - line.baseline,
                scale: width > 0 ? line.width / width : 1,
                mode: PdfTextRenderingMode.invisible,
              );
            }
          },
        ),
      ));
    } finally {
      image?.dispose();
      picture.dispose();
    }
  }

  /// Layout at page scale, then paint at raster resolution via the recorder.
  /// The canvas is scaled so text and geometric measurements stay in points.
  void _beginScaledPage() {
    startPage();
  }

  Future<void> _newPage() async {
    await finishPage();
    _beginScaledPage();
  }

  void _recordLine(
    _ShapedParagraph shaped,
    ui.LineMetrics metric,
    double x,
    double baseline,
  ) {
    final position = shaped.paragraph.getPositionForOffset(
      ui.Offset(metric.left + metric.width / 2, metric.baseline - metric.ascent / 2),
    );
    final range = shaped.paragraph.getLineBoundary(position);
    final start = range.start.clamp(0, shaped.text.length).toInt();
    final end = range.end.clamp(start, shaped.text.length).toInt();
    if (end > start) {
      _semanticLines.add(_SemanticLine(
        shaped.text.substring(start, end),
        x + metric.left,
        baseline,
        shaped.size,
        metric.width,
      ));
    }
  }

  void _sheetBox(double x, double y, double width, double height) {
    if (height <= 0) return;
    final rect = ui.RRect.fromRectAndRadius(
      ui.Rect.fromLTWH(x, y, width, height), const ui.Radius.circular(AppRadii.md));
    _canvas!.drawRRect(rect, ui.Paint()..color = AppColors.paperElevated);
    _canvas!.drawRRect(rect, ui.Paint()..color = AppColors.border
      ..style = ui.PaintingStyle.stroke..strokeWidth = 1);
  }

  Future<void> paragraph(_ShapedParagraph shaped, {double gap = 3,
      double followingHeight = 0, bool boxed = false}) async {
    final paragraph = shaped.paragraph;
    final metrics = paragraph.computeLineMetrics();
    if (metrics.isEmpty) return;
    var line = 0;
    var sourceTop = 0.0;
    while (line < metrics.length) {
      final available = _bottom - _cursor;
      if (available <= 0) {
        await _newPage();
        continue;
      }
      var end = line;
      var sourceBottom = sourceTop;
      while (end < metrics.length) {
        final candidate = end == metrics.length - 1
            ? paragraph.height
            : metrics[end].baseline + metrics[end].descent;
        if (candidate - sourceTop > available + 0.001) break;
        sourceBottom = candidate;
        end++;
      }
      if (end == line) {
        if (_cursor > margin + 0.01) {
          await _newPage();
          continue;
        }
        throw StateError('A text line is taller than the available A4 page.');
      }
      if (end == metrics.length && followingHeight > 0) {
        final bottoms = <double>[
          for (var i = 0; i < metrics.length; i++)
            i == metrics.length - 1 ? paragraph.height : metrics[i].baseline + metrics[i].descent,
        ];
        end = balanceFinalParagraphBreak(
          lineBottoms: bottoms,
          firstLine: line,
          sourceTop: sourceTop,
          usedOnPage: _cursor - margin,
          available: available,
          pageCapacity: _bottom - margin,
          followingHeight: gap + followingHeight,
        );
        sourceBottom = bottoms[end - 1];
      }
      if (end < metrics.length) {
        final bottoms = <double>[
          for (var i = 0; i < metrics.length; i++)
            i == metrics.length - 1 ? paragraph.height : metrics[i].baseline + metrics[i].descent,
        ];
        end = balancePenultimateParagraphBreak(
          lineBottoms: bottoms, firstLine: line, fittingEnd: end,
          sourceTop: sourceTop, usedOnPage: _cursor - margin,
          available: available, pageCapacity: _bottom - margin,
          followingHeight: gap + followingHeight,
        );
        sourceBottom = bottoms[end - 1];
      }
      final height = sourceBottom - sourceTop;
      final canvas = _canvas!;
      if (boxed) _sheetBox(margin, _cursor, _width, height);
      canvas.save();
      canvas.clipRect(ui.Rect.fromLTWH(margin, _cursor, _width, height));
      canvas.drawParagraph(paragraph, ui.Offset(margin, _cursor - sourceTop));
      canvas.restore();
      for (var i = line; i < end; i++) {
        _recordLine(shaped, metrics[i], margin,
            _cursor + metrics[i].baseline - sourceTop);
      }
      _cursor += height;
      line = end;
      sourceTop = sourceBottom;
      if (line < metrics.length) await _newPage();
    }
    _cursor += gap;
  }

  Future<void> text(
    String value, {
    bool isBold = false,
    ui.Color color = ink,
    double? size,
    ui.TextAlign align = ui.TextAlign.right,
    double gap = 3,
    double followingHeight = 0,
    bool boxed = false,
  }) => paragraph(
        _paragraph(<_Span>[_Span(value, bold: isBold, color: color)],
            width: _width, fontSize: size ?? _bodySize, align: align),
        gap: gap,
        followingHeight: followingHeight,
        boxed: boxed,
      );

  // Match the editor's 2:3 label/value columns. Each column advances on
  // whole line boundaries; long labels and values may both span A4 pages.
  double get _fieldSeparatorWidth => _paragraph(
    [const _Span(' :- ', bold: true, color: DailyPlanSheetStyle.label)],
    width: _width, fontSize: _bodySize,
  ).paragraph.maxIntrinsicWidth;
  double get _labelWidth => (_width - _fieldSeparatorWidth) *
      DailyPlanSheetStyle.labelFlex / DailyPlanSheetStyle.totalFlex;
  double get _valueWidth => (_width - _fieldSeparatorWidth) *
      DailyPlanSheetStyle.valueFlex / DailyPlanSheetStyle.totalFlex;

  (_ShapedParagraph, _ShapedParagraph) _fieldParagraphs(String label, String value) => (
    _paragraph([_Span(label, bold: true, color: DailyPlanSheetStyle.label)], width: _labelWidth, fontSize: _bodySize),
    _paragraph([_Span(value.isEmpty ? '—' : value)], width: _valueWidth, fontSize: _bodySize),
  );

  double _fieldHeight(String label, String value) {
    final (heading, body) = _fieldParagraphs(label, value);
    return heading.paragraph.height > body.paragraph.height
        ? heading.paragraph.height : body.paragraph.height;
  }

  Future<void> field(String label, String value) async {
    final (heading, body) = _fieldParagraphs(label, value);
    final columns = [heading, body];
    final metrics = [for (final column in columns) column.paragraph.computeLineMetrics()];
    final line = [0, 0];
    final top = [0.0, 0.0];
    final xs = [margin + _valueWidth + _fieldSeparatorWidth, margin];
    final widths = [_labelWidth, _valueWidth];
    var first = true;
    while (line[0] < metrics[0].length || line[1] < metrics[1].length) {
      final available = _bottom - _cursor;
      final end = [line[0], line[1]];
      final bottoms = [top[0], top[1]];
      for (var column = 0; column < 2; column++) {
        while (end[column] < metrics[column].length) {
          final i = end[column];
          final bottom = i == metrics[column].length - 1
              ? columns[column].paragraph.height
              : metrics[column][i].baseline + metrics[column][i].descent;
          if (bottom - top[column] > available + 0.001) break;
          bottoms[column] = bottom;
          end[column]++;
        }
      }
      if (end[0] == line[0] && end[1] == line[1]) {
        if (_cursor > margin + 0.01) { await _newPage(); continue; }
        throw StateError('A field line is taller than the available A4 page.');
      }
      var height = 0.0;
      for (var column = 0; column < 2; column++) {
        final h = bottoms[column] - top[column];
        if (h > height) height = h;
        if (end[column] == line[column]) continue;
        final canvas = _canvas!;
        _sheetBox(xs[column], _cursor, widths[column], h);
        canvas.save();
        canvas.clipRect(ui.Rect.fromLTWH(xs[column], _cursor, widths[column], h));
        canvas.drawParagraph(columns[column].paragraph, ui.Offset(xs[column], _cursor - top[column]));
        canvas.restore();
        for (var i = line[column]; i < end[column]; i++) {
          _recordLine(columns[column], metrics[column][i], xs[column],
              _cursor + metrics[column][i].baseline - top[column]);
        }
        line[column] = end[column];
        top[column] = bottoms[column];
      }
      if (first && label.isNotEmpty) {
        final separator = _paragraph([const _Span(' :- ', bold: true, color: DailyPlanSheetStyle.label)],
            width: _fieldSeparatorWidth, fontSize: _bodySize);
        _canvas!.drawParagraph(separator.paragraph, ui.Offset(margin + _valueWidth, _cursor));
      }
      first = false;
      _cursor += height;
      if (line[0] < metrics[0].length || line[1] < metrics[1].length) await _newPage();
    }
    _cursor += 4;
  }

  Future<void> cover(String? teacherName) async {
    _beginScaledPage();
    final canvas = _canvas!;
    final frame = ui.Paint()..color = red..style = ui.PaintingStyle.stroke..strokeWidth = 2;
    canvas.drawRect(ui.Rect.fromLTWH(32, 32, pageWidth - 64, pageHeight - 64), frame);
    frame.strokeWidth = 0.8;
    canvas.drawRect(ui.Rect.fromLTWH(40, 40, pageWidth - 80, pageHeight - 80), frame);
    _cursor = pageHeight * 0.36;
    await text('خطة يومية', isBold: true, color: red,
        size: settings.headingFontSize * 2.0, align: ui.TextAlign.center, gap: 16);
    await text(DailyPlanSheetDefaults.title, isBold: true,
        size: settings.headingFontSize * 1.6, align: ui.TextAlign.center, gap: 10);
    await text('للصف الأول المتوسط', size: _bodySize * 1.3,
        align: ui.TextAlign.center, gap: 20);
    if (teacherName != null && teacherName.trim().isNotEmpty) {
      await text('الأستاذ: ${teacherName.trim()}',
          size: _bodySize * 1.2, align: ui.TextAlign.center);
    }
    await finishPage(footer: false);
  }

  Future<void> topic(DailyPlanEntry entry) async {
    _beginScaledPage();
    final sheet = DailyPlanDocument.fromEntry(
      entry: entry,
      visibleColumns: settings.visibleDailyColumns,
    );
    await text(sheet.title,
        isBold: true,
        size: settings.headingFontSize * 1.5,
        align: ui.TextAlign.center,
        gap: 10, boxed: true);
    for (final item in sheet.sheetMetadata) {
      if (item.labelId == null) {
        if (item.value.isNotEmpty) await text(item.value, gap: 4, boxed: true);
      } else {
        await field(item.label, item.value);
      }
    }
    final focus = sheet.focus;
    if (focus != null) await field(focus.label, focus.value);
    await text(sheet.separator, color: muted, align: ui.TextAlign.center, gap: 8);
    for (var index = 0; index < sheet.blocks.length; index++) {
      final block = sheet.blocks[index];
      switch (block.kind) {
        case DailyPlanBlockKind.goals:
          await text(block.text, isBold: true, color: DailyPlanSheetStyle.label, gap: 5, boxed: true);
        case DailyPlanBlockKind.field:
          await field(block.label!, block.text);
        case DailyPlanBlockKind.displayHeading:
          await text(block.text, isBold: true, color: DailyPlanSheetStyle.label, gap: 3, boxed: true);
        case DailyPlanBlockKind.content:
          // Measure the actual subsequent fields at the same width and size.
          // Rebalance only a paragraph that already spans pages and whose
          // short tail would otherwise spill onto a separate page.
          final following = sheet.blocks.skip(index + 1);
          var followingHeight = 0.0;
          if (following.every((item) => item.kind == DailyPlanBlockKind.field)) {
            for (final item in following) {
              followingHeight += _fieldHeight(item.label!, item.text) + 4;
            }
          }
          await text(block.text, gap: 6, followingHeight: followingHeight, boxed: true);
      }
    }
    await finishPage();
  }
}
