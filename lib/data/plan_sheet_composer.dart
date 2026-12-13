/// Synchronous A4 composition of the daily and annual plan sheets.
///
/// One composer lays out every plan page with Flutter's paragraph engine
/// (complete Arabic shaping, including mark positioning) and records each
/// page as a resolution-independent [ui.Picture] in PDF points. The very
/// same pages are
/// - painted live on screen as real A4 sheets (crisp at any zoom level),
/// - rasterized for PNG export, and
/// - embedded in the PDF export with an invisible Unicode text layer.
///
/// Because all three consume one composition, the on-screen sheet shows the
/// exact pagination, font sizes, line spacing and row spacing of the print.
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:pdf/pdf.dart' show PdfPageFormat;

import '../core/theme/app_colors.dart';
import '../core/theme/daily_plan_sheet_style.dart';
import '../core/theme/dimens.dart';
import '../domain/models/annual_plan_table.dart';
import '../domain/models/daily_plan_document.dart';
import '../domain/models/question_print_settings.dart';
import '../domain/models/study_plan.dart';
import '../domain/models/sheet_insert.dart';
import '../domain/services/pdf_page_balance.dart';
import '../domain/services/table_column_fit.dart';
import 'sheet_insert_image_cache.dart';
import 'sheet_insert_painter.dart';

/// Font families used to compose a sheet.
///
/// Both factories resolve to the same TrueType files, so glyph metrics and
/// therefore line breaks and pagination are identical on screen and in
/// exported files.
class PlanTypeface {
  const PlanTypeface({
    required this.regular,
    required this.bold,
    this.regularWeight,
    this.boldWeight,
  });

  /// The families declared in `pubspec.yaml`; bold is weight 700 of the
  /// same family. Available synchronously, used for the live screen pages.
  factory PlanTypeface.bundled(QuestionPrintFont font) => PlanTypeface(
        regular: font.family,
        bold: font.family,
        regularWeight: ui.FontWeight.w400,
        boldWeight: ui.FontWeight.w700,
      );

  /// Families registered at runtime by the exporter from the same assets,
  /// so export also works where bundled fonts are not registered (tests).
  factory PlanTypeface.export(QuestionPrintFont font) => PlanTypeface(
        regular: exportRegularFamily(font),
        bold: exportBoldFamily(font),
      );

  static String exportRegularFamily(QuestionPrintFont font) =>
      'BayanPlan_${font.name}_regular';
  static String exportBoldFamily(QuestionPrintFont font) =>
      'BayanPlan_${font.name}_bold';

  final String regular;
  final String bold;
  final ui.FontWeight? regularWeight;
  final ui.FontWeight? boldWeight;

  @override
  bool operator ==(Object other) =>
      other is PlanTypeface &&
      other.regular == regular &&
      other.bold == bold &&
      other.regularWeight == regularWeight &&
      other.boldWeight == boldWeight;

  @override
  int get hashCode => Object.hash(regular, bold, regularWeight, boldWeight);
}

/// A tappable area of a composed page, in page points.
///
/// Daily targets are entry field ids (`warmup`, `content`, …); annual
/// targets are `annual:<row id>` (see [annualTarget]).
class PlanSheetRegion {
  const PlanSheetRegion(this.target, this.rect);

  final String target;
  final ui.Rect rect;

  static const String annualPrefix = 'annual:';
  static String annualTarget(String rowId) => '$annualPrefix$rowId';

  /// The annual row id of an annual target, otherwise null.
  String? get annualRowId => target.startsWith(annualPrefix)
      ? target.substring(annualPrefix.length)
      : null;
}

/// One visual line of logical text, used for the PDF's invisible text layer.
class PlanSheetTextLine {
  const PlanSheetTextLine(this.text, this.x, this.baseline, this.size, this.width);

  final String text;
  final double x;
  final double baseline;
  final double size;
  final double width;
}

/// A composed A4 page. The picture is drawn in PDF points at the page's
/// origin; callers own the page and must [dispose] it.
class PlanSheetPage {
  PlanSheetPage._(
      this.number, this._picture, this.textLines, this.regions, this.inserts);

  /// A4 in PDF points (595.28 × 841.89).
  static final double width = PdfPageFormat.a4.width;
  static final double height = PdfPageFormat.a4.height;
  static double get aspectRatio => width / height;

  /// Page number printed in the footer.
  final int number;
  final List<PlanSheetTextLine> textLines;
  final List<PlanSheetRegion> regions;

  /// The inserted elements drawn on this page as `(id, rect)` in page
  /// points, in draw order (later entries paint on top). The viewer
  /// hit-tests these to drag and resize inserts; the list only grows
  /// while the page is being composed.
  final List<(String, ui.Rect)> inserts;
  ui.Picture? _picture;

  bool get isDisposed => _picture == null;

  ui.Picture get picture {
    final picture = _picture;
    if (picture == null) throw StateError('The plan page was disposed.');
    return picture;
  }

  void _replacePicture(ui.Picture next) {
    _picture?.dispose();
    _picture = next;
  }

  void dispose() {
    _picture?.dispose();
    _picture = null;
  }
}

/// Disposes every page of a composed document.
void disposePlanPages(Iterable<PlanSheetPage> pages) {
  for (final page in pages) {
    page.dispose();
  }
}

abstract final class PlanSheetComposer {
  /// Inner padding, in PDF points, kept between the boxed writing of a
  /// sheet container (title, metadata cells, goals, content blocks, …) and
  /// the border drawn around it — the visible gap of about two spaces on
  /// every side, on screen, in the PDF and in the PNG alike.
  static const double boxPadding = 6;

  /// Every page of one daily topic sheet. Long fields continue on following
  /// pages at line boundaries exactly as in the PDF.
  ///
  /// [teacherName] is also printed on every content page as the top
  /// furniture line together with [schoolName] (teacher at the right edge,
  /// school at the left). Blank values print no corresponding line.
  static List<PlanSheetPage> dailyTopic({
    required DailyPlanEntry entry,
    required StudyPlanSettings settings,
    required PlanTypeface typeface,
    String? teacherName,
    String? schoolName,
    int firstPageNumber = 1,
  }) =>
      _compose(
        settings,
        typeface,
        firstPageNumber,
        (c) => c.topic(entry),
        teacherName: teacherName,
        schoolName: schoolName,
      );

  /// The daily-plan cover page (it has no footer but consumes a number).
  static List<PlanSheetPage> dailyCover({
    required StudyPlanSettings settings,
    required PlanTypeface typeface,
    String? teacherName,
    int firstPageNumber = 1,
  }) =>
      _compose(settings, typeface, firstPageNumber, (c) => c.cover(teacherName));

  /// The page printed when the daily plan has no entries.
  static List<PlanSheetPage> dailyEmpty({
    required StudyPlanSettings settings,
    required PlanTypeface typeface,
    String? teacherName,
    String? schoolName,
    int firstPageNumber = 1,
  }) =>
      _compose(
        settings,
        typeface,
        firstPageNumber,
        (c) => c.emptyDaily(),
        teacherName: teacherName,
        schoolName: schoolName,
      );

  /// The complete annual plan: title band and column header repeated on
  /// every page, section rows, zebra-striped unit rows and a totals band.
  /// [teacherName] prints on the title band and on the top furniture line
  /// together with [schoolName].
  static List<PlanSheetPage> annual({
    required StudyPlans plans,
    required PlanTypeface typeface,
    String? teacherName,
    String? schoolName,
  }) =>
      _compose(
        plans.settings,
        typeface,
        1,
        (c) => c.annual(plans, teacherName),
        teacherName: teacherName,
        schoolName: schoolName,
      );

  /// Widths, in PDF points, of the visible annual columns on the A4 sheet,
  /// fitted to the text measured with the real shaped fonts. The Word export
  /// scales these same widths to its table, so both size columns alike.
  static List<double> annualColumnWidths({
    required StudyPlans plans,
    required PlanTypeface typeface,
  }) {
    final settings = plans.settings;
    if (!settings.isValid) {
      throw ArgumentError.value(settings, 'settings', 'Invalid plan settings');
    }
    final composer = _Composer(settings, typeface, 1);
    return composer._annualColumnWidths(
        AnnualPlanTable.fromPlans(plans), composer._headingSize, composer._bodySize);
  }

  static List<PlanSheetPage> _compose(
    StudyPlanSettings settings,
    PlanTypeface typeface,
    int firstPageNumber,
    void Function(_Composer composer) body, {
    String? teacherName,
    String? schoolName,
  }) {
    if (!settings.isValid) {
      throw ArgumentError.value(settings, 'settings', 'Invalid plan settings');
    }
    final composer = _Composer(
      settings,
      typeface,
      firstPageNumber,
      teacherName: teacherName,
      schoolName: schoolName,
    );
    try {
      body(composer);
      return List<PlanSheetPage>.unmodifiable(composer._pages);
    } catch (_) {
      composer._abandon();
      rethrow;
    }
  }
}

class _Span {
  const _Span(this.text, {this.bold = false, this.color = _Composer.ink, this.size});
  final String text;
  final bool bold;
  final ui.Color color;

  /// Optional size of this span; defaults to the paragraph size.
  final double? size;
}

class _Shaped {
  const _Shaped(this.paragraph, this.text, this.size);
  final ui.Paragraph paragraph;
  final String text;
  final double size;
}

class _Composer {
  _Composer(
    this.settings,
    this.typeface,
    int firstPageNumber, {
    this.teacherName,
    this.schoolName,
  }) : _pageNumber = firstPageNumber - 1;

  final StudyPlanSettings settings;
  final PlanTypeface typeface;

  /// Teacher and school of the sheet's furniture line and watermark.
  final String? teacherName;
  final String? schoolName;

  static final double pageWidth = PlanSheetPage.width;
  static final double pageHeight = PlanSheetPage.height;

  /// Classic A4 content margin kept by [SheetMarginPreset.auto].
  static const double defaultMargin = 28;
  static const double footerSpace = 24;
  static const ui.Color ink = ui.Color(0xff232229);
  static const ui.Color red = ui.Color(0xff9e3b26);
  static const ui.Color muted = ui.Color(0xff5c5866);
  static const ui.Color paper = ui.Color(0xffffffff);
  static const ui.Color rule = ui.Color(0xff94a3b8);
  static const ui.Color teal = ui.Color(0xff0f766e);
  static const ui.Color tealSubtitle = ui.Color(0xffe6f4f5);
  static const ui.Color sectionTint = ui.Color(0xffe7f1f0);
  static const ui.Color stripe = ui.Color(0xfff6f9fa);
  static const ui.Color totals = ui.Color(0xffccfbf1);
  static const ui.Color white = ui.Color(0xffffffff);

  final List<PlanSheetPage> _pages = <PlanSheetPage>[];
  final List<PlanSheetTextLine> _lines = <PlanSheetTextLine>[];
  final List<PlanSheetRegion> _regions = <PlanSheetRegion>[];
  /// Insert boxes drawn on the open page, captured by [_finishPage].
  final List<(String, ui.Rect)> _insertRects = <(String, ui.Rect)>[];
  /// Text draws queued for the current page (see [_drawText]). Everything
  /// else — fills, frames, pictures, the footer rule — paints first, then
  /// the teacher-name watermark, and only then this queue, so the mark
  /// sits above opaque content and always under the writing.
  final List<_DeferredText> _deferredText = <_DeferredText>[];
  /// Whether the open page carries the watermark/furniture layer.
  bool _pageFurniture = false;
  ui.PictureRecorder? _recorder;
  ui.Canvas? _canvas;
  double _cursor = defaultMargin;
  int _pageNumber;

  /// Region target of the content currently being drawn.
  String? _target;

  /// Draws repeated page furniture (the annual header) on each new page.
  void Function()? _pageDecorator;

  /// First content offset below the repeated page furniture.
  double _contentTop = defaultMargin;

  /// Whether automatic page breaks draw the daily footer. Annual pages get
  /// their «page N of M» footers after the whole table is laid out.
  bool _breakFooter = true;

  /// Page margin in PDF points; the auto preset keeps [defaultMargin].
  double get margin => settings.marginPreset.resolve(current: defaultMargin);

  double get _width => pageWidth - 2 * margin;
  double get _bottom => pageHeight - margin - footerSpace;
  double get _bodySize => settings.bodyFontSize.toDouble();
  double get _headingSize => settings.headingFontSize.toDouble();
  ui.Rect get _pageRect => ui.Rect.fromLTWH(0, 0, pageWidth, pageHeight);

  // ---- Paragraphs ---------------------------------------------------------

  _Shaped _paragraph(
    List<_Span> spans, {
    required double width,
    required double fontSize,
    ui.TextAlign align = ui.TextAlign.right,
  }) {
    final builder = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        textDirection: ui.TextDirection.rtl,
        textAlign: align,
        fontFamily: typeface.regular,
        fontSize: fontSize,
        height: 1.2 + settings.lineSpacing / fontSize,
      ),
    );
    for (final span in spans) {
      final size = span.size ?? fontSize;
      // Every run states its line height explicitly, so a line measures
      // exactly size × 1.2 + line spacing whatever the font's own metrics.
      builder.pushStyle(ui.TextStyle(
        fontFamily: span.bold ? typeface.bold : typeface.regular,
        fontWeight: span.bold ? typeface.boldWeight : typeface.regularWeight,
        color: span.color,
        fontSize: size,
        height: 1.2 + settings.lineSpacing / size,
      ));
      builder.addText(span.text);
      builder.pop();
    }
    final paragraph = builder.build();
    paragraph.layout(ui.ParagraphConstraints(width: math.max(1.0, width)));
    return _Shaped(paragraph, spans.map((span) => span.text).join(), fontSize);
  }

  // ---- Pages ----------------------------------------------------------------

  void _startPage({bool furniture = true}) {
    _pageNumber++;
    _cursor = margin;
    _lines.clear();
    _regions.clear();
    _deferredText.clear();
    _insertRects.clear();
    _pageFurniture = furniture;
    final recorder = ui.PictureRecorder();
    _recorder = recorder;
    final canvas = ui.Canvas(recorder, _pageRect)
      ..drawRect(_pageRect, ui.Paint()..color = paper);
    _canvas = canvas;
    if (furniture) {
      _drawPageFrame(canvas);
      _drawFurnitureLine();
    }
    _pageDecorator?.call();
    _contentTop = _cursor;
  }

  /// Frame along the margins of the chosen [SheetFrameStyle], drawn
  /// [SheetFrameStyle.contentInset] points outside the content box so it
  /// never touches the text.
  void _drawPageFrame(ui.Canvas canvas) {
    final style = settings.frameStyle;
    if (style == SheetFrameStyle.none) return;
    const inset = SheetFrameStyle.contentInset;
    // Four steps outside the content box, clamped ≥4 pt from the page edge
    // (mirrors the Word export) so a tight margin preset cannot land the
    // frame on the edge itself.
    final edge = math.max(4.0, margin - inset);
    final rect = ui.Rect.fromLTWH(
      edge,
      edge,
      pageWidth - 2 * edge,
      pageHeight - 2 * edge,
    );
    final paint = ui.Paint()
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 0.75
      ..color = rule;
    switch (style) {
      case SheetFrameStyle.none:
        break;
      case SheetFrameStyle.solid:
        canvas.drawRect(rect, paint);
      case SheetFrameStyle.doubleLine:
        canvas.drawRect(rect, paint);
        canvas.drawRect(rect.deflate(2.5), paint);
      case SheetFrameStyle.dashed:
        _drawDashedRect(
          canvas,
          rect,
          paint,
          on: SheetFrameStyle.dashOn,
          off: SheetFrameStyle.dashOff,
        );
    }
  }

  /// Strokes [rect] as dashes of [on] points separated by [off] points.
  void _drawDashedRect(
    ui.Canvas canvas,
    ui.Rect rect,
    ui.Paint paint, {
    required double on,
    required double off,
  }) {
    final corners = <(ui.Offset, ui.Offset)>[
      (rect.topLeft, rect.topRight),
      (rect.topRight, rect.bottomRight),
      (rect.bottomRight, rect.bottomLeft),
      (rect.bottomLeft, rect.topLeft),
    ];
    for (final (from, to) in corners) {
      final dx = to.dx - from.dx;
      final dy = to.dy - from.dy;
      final length = math.sqrt(dx * dx + dy * dy);
      if (length <= 0) continue;
      var position = 0.0;
      var drawing = true;
      while (position < length) {
        final end = math.min(position + (drawing ? on : off), length);
        if (drawing) {
          canvas.drawLine(
            ui.Offset(from.dx + dx * position / length,
                from.dy + dy * position / length),
            ui.Offset(
                from.dx + dx * end / length, from.dy + dy * end / length),
            paint,
          );
        }
        position = end;
        drawing = !drawing;
      }
    }
  }

  /// Very light teacher-name watermark: scaled to 75% of the page width
  /// and laid diagonally from the top-right corner towards the bottom-left
  /// corner, centered and drawn behind all content. Like the footer, it is
  /// a visual-only layer (rotated text is not part of the PDF text layer).
  void _drawWatermark() {
    final name = teacherName?.trim();
    final canvas = _canvas;
    if (name == null || name.isEmpty || canvas == null) return;
    const color = ui.Color(0x14000000);
    // Measure the natural width at a reference size, then scale the name
    // to 50% of the page width, centered on the page.
    final probe = _paragraph(
      <_Span>[_Span(name, color: color)],
      width: pageWidth,
      fontSize: 100,
    );
    final natural = probe.paragraph.maxIntrinsicWidth;
    if (!(natural > 0)) return;
    final size = 100 * (pageWidth * 0.50) / natural;
    final shaped = _paragraph(
      <_Span>[_Span(name, color: color)],
      width: pageWidth,
      fontSize: size,
      align: ui.TextAlign.center,
    );
    final paragraph = shaped.paragraph;
    canvas.save();
    canvas.translate(pageWidth / 2, pageHeight / 2);
    // Baseline runs from the top-right corner to the bottom-left corner;
    // the RTL paragraph therefore starts reading at the top-right.
    canvas.rotate(math.atan2(-pageHeight, pageWidth));
    canvas.drawParagraph(
      paragraph,
      ui.Offset(-paragraph.width / 2, -paragraph.height / 2),
    );
    canvas.restore();
  }

  /// Queues [paragraph] to paint at [offset] on the current page *after*
  /// the teacher-name watermark (see [_finishPage]), so every fill, frame
  /// and picture can sit between the mark and the writing without ever
  /// hiding it. [clip] is the page-region clip the text was laid out with
  /// (paragraphs that split across pages must not bleed past the break).
  void _drawText(ui.Paragraph paragraph, ui.Offset offset, {ui.Rect? clip}) {
    if (_canvas == null) return;
    _deferredText.add(_DeferredText(paragraph, offset, clip));
  }

  /// Paints every text queued for the current page above the watermark.
  void _flushText() {
    final canvas = _canvas;
    if (canvas == null) {
      _deferredText.clear();
      return;
    }
    for (final item in _deferredText) {
      final clip = item.clip;
      if (clip != null) {
        canvas.save();
        canvas.clipRect(clip);
      }
      canvas.drawParagraph(item.paragraph, item.offset);
      if (clip != null) canvas.restore();
    }
    _deferredText.clear();
  }

  /// Top furniture line: teacher at the right edge and school at the left
  /// edge on the very same baseline. Blank names print nothing and consume
  /// no space, so sheets without a saved profile keep their exact layout.
  void _drawFurnitureLine() {
    final teacher = teacherName?.trim() ?? '';
    final school = schoolName?.trim() ?? '';
    final canvas = _canvas;
    if (canvas == null || (teacher.isEmpty && school.isEmpty)) return;
    final size = _bodySize * 0.8;
    // Both paragraphs are laid out at the same top offset in full-width
    // boxes: the RTL teacher line hugs the right edge, the school line the
    // left edge, and equal font sizes keep their baselines identical.
    var height = 0.0;
    final top = _cursor;
    if (teacher.isNotEmpty) {
      final shaped = _paragraph(
        <_Span>[_Span('الأستاذ: $teacher', color: muted)],
        width: _width,
        fontSize: size,
        align: ui.TextAlign.right,
      );
      _drawText(shaped.paragraph, ui.Offset(margin, top));
      _recordAllLines(shaped, margin, top);
      height = shaped.paragraph.height;
    }
    if (school.isNotEmpty) {
      final shaped = _paragraph(
        <_Span>[_Span(school, color: muted)],
        width: _width,
        fontSize: size,
        align: ui.TextAlign.left,
      );
      _drawText(shaped.paragraph, ui.Offset(margin, top));
      _recordAllLines(shaped, margin, top);
      height = math.max(height, shaped.paragraph.height);
    }
    _cursor = top + height + 4;
  }

  void _finishPage({bool footer = true}) {
    final recorder = _recorder;
    final canvas = _canvas;
    if (recorder == null || canvas == null) return;
    // The watermark paints over every fill, frame and picture drawn so far
    // but still under the queued text: it never hides the writing and is
    // never hidden by content. The toggle in the quick actions switches
    // the whole layer off.
    if (_pageFurniture && settings.showWatermark) _drawWatermark();
    if (footer) {
      canvas.drawLine(
        ui.Offset(margin, pageHeight - margin - 15),
        ui.Offset(pageWidth - margin, pageHeight - margin - 15),
        ui.Paint()..color = rule..strokeWidth = 0.5,
      );
    }
    _flushText();
    if (footer) {
      final paragraph = _paragraph(
        <_Span>[_Span('منصة بيان للتعليم  •  $_pageNumber', color: muted)],
        width: _width,
        fontSize: _bodySize * 0.8,
      );
      canvas.drawParagraph(paragraph.paragraph, ui.Offset(margin, pageHeight - margin - 12));
    }
    _recorder = null;
    _canvas = null;
    _pages.add(PlanSheetPage._(
      _pageNumber,
      recorder.endRecording(),
      List<PlanSheetTextLine>.unmodifiable(_lines),
      List<PlanSheetRegion>.unmodifiable(_regions),
      List<(String, ui.Rect)>.of(_insertRects),
    ));
  }

  void _newPage() {
    _finishPage(footer: _breakFooter);
    _startPage();
  }

  /// Releases everything after a composition error.
  void _abandon() {
    _recorder?.endRecording().dispose();
    _recorder = null;
    _canvas = null;
    _deferredText.clear();
    disposePlanPages(_pages);
    _pages.clear();
  }

  void _recordLine(_Shaped shaped, ui.LineMetrics metric, double x, double baseline) {
    final position = shaped.paragraph.getPositionForOffset(
      ui.Offset(metric.left + metric.width / 2, metric.baseline - metric.ascent / 2),
    );
    final range = shaped.paragraph.getLineBoundary(position);
    final start = range.start.clamp(0, shaped.text.length).toInt();
    final end = range.end.clamp(start, shaped.text.length).toInt();
    if (end > start) {
      _lines.add(PlanSheetTextLine(
        shaped.text.substring(start, end),
        x + metric.left,
        baseline,
        shaped.size,
        metric.width,
      ));
    }
  }

  void _recordAllLines(_Shaped shaped, double x, double top) {
    for (final metric in shaped.paragraph.computeLineMetrics()) {
      _recordLine(shaped, metric, x, top + metric.baseline);
    }
  }

  void _addRegion(double x, double y, double width, double height) {
    final target = _target;
    if (target == null || height <= 0) return;
    _regions.add(PlanSheetRegion(target, ui.Rect.fromLTWH(x, y, width, height)));
  }

  T _within<T>(String? target, T Function() draw) {
    final previous = _target;
    _target = target;
    try {
      return draw();
    } finally {
      _target = previous;
    }
  }

  // ---- Daily sheet ------------------------------------------------------------

  void _sheetBox(double x, double y, double width, double height) {
    if (height <= 0) return;
    final rect = ui.RRect.fromRectAndRadius(
        ui.Rect.fromLTWH(x, y, width, height), const ui.Radius.circular(AppRadii.md));
    _canvas!.drawRRect(rect, ui.Paint()..color = AppColors.paperElevated);
    _canvas!.drawRRect(rect, ui.Paint()..color = AppColors.border
      ..style = ui.PaintingStyle.stroke..strokeWidth = 1);
  }

  /// Smallest final page a document-closing paragraph may leave: its carried
  /// remainder and the fields after it fill at least a fifth of a page.
  static const double _minimumTailFraction = 0.2;

  /// Flows [shaped] down the page and onto as many pages as it needs.
  ///
  /// Each page is filled with every line that fits ([paragraphPageBreak]).
  /// When [closesSheet] is set, the paragraph is followed only by
  /// [followingHeight] of closing fields, so the break also keeps the final
  /// page from holding just a sliver of content. [maxLines] limits the actual
  /// shaped lines, while [maxPages] caps this block within the sheet.
  void _flowParagraph(_Shaped shaped, {double gap = 3,
      double followingHeight = 0, bool closesSheet = false, bool boxed = false,
      int? maxPages, int? maxLines}) {
    final paragraph = shaped.paragraph;
    final metrics = paragraph.computeLineMetrics();
    if (metrics.isEmpty) return;
    // A boxed paragraph keeps [PlanSheetComposer.boxPadding] of breathing
    // room between its writing and the border on every side: the box grows
    // by the padding around the text and the cursor advances with it, so
    // the gap to the next element is unchanged.
    final pad = boxed ? PlanSheetComposer.boxPadding : 0.0;
    final bottoms = <double>[
      for (var i = 0; i < metrics.length; i++)
        i == metrics.length - 1 ? paragraph.height : metrics[i].baseline + metrics[i].descent,
    ];
    final capacity = _bottom - _contentTop;
    var line = 0;
    var sourceTop = 0.0;
    var renderedLines = 0;
    while (line < metrics.length) {
      final pageLimitReached = maxPages != null && _pages.length >= maxPages - 1;
      final reservedClosingHeight = pageLimitReached && closesSheet
          ? gap + followingHeight
          : 0.0;
      final available = _bottom - _cursor - 2 * pad - reservedClosingHeight;
      var end = available <= 0
          ? line
          : paragraphPageBreak(
              lineBottoms: bottoms,
              firstLine: line,
              sourceTop: sourceTop,
              available: available,
              pageCapacity: capacity,
              followingHeight: closesSheet ? gap + followingHeight : 0,
              minimumTail: closesSheet ? capacity * _minimumTailFraction : 0,
            );
      if (maxLines != null) {
        end = math.min(end, line + maxLines - renderedLines).toInt();
      }
      if (end == line) {
        if (_cursor > _contentTop + 0.01) {
          if (maxPages != null && _pages.length >= maxPages - 1) return;
          _newPage();
          continue;
        }
        throw StateError('A text line is taller than the available A4 page.');
      }
      final sourceBottom = bottoms[end - 1];
      final height = sourceBottom - sourceTop;
      if (boxed) _sheetBox(margin, _cursor, _width, height + 2 * pad);
      _drawText(
        paragraph,
        ui.Offset(margin + pad, _cursor + pad - sourceTop),
        clip: ui.Rect.fromLTWH(margin + pad, _cursor + pad, _width - 2 * pad, height),
      );
      for (var i = line; i < end; i++) {
        _recordLine(shaped, metrics[i], margin + pad,
            _cursor + pad + metrics[i].baseline - sourceTop);
      }
      _addRegion(margin, _cursor, _width, height + 2 * pad);
      _cursor += height + 2 * pad;
      renderedLines += end - line;
      line = end;
      sourceTop = sourceBottom;
      if (maxLines != null && renderedLines >= maxLines) return;
      if (line < metrics.length) {
        if (maxPages != null && _pages.length >= maxPages - 1) return;
        _newPage();
      }
    }
    _cursor += gap;
  }

  void _text(
    String value, {
    bool isBold = false,
    ui.Color color = ink,
    double? size,
    ui.TextAlign align = ui.TextAlign.right,
    double gap = 3,
    double followingHeight = 0,
    bool closesSheet = false,
    bool boxed = false,
    String? target,
    int? maxPages,
  }) =>
      _within(target, () => _flowParagraph(
            _paragraph(<_Span>[_Span(value, bold: isBold, color: color)],
                // Boxed writing is laid out inside the border's padding.
                width: boxed
                    ? _width - 2 * PlanSheetComposer.boxPadding
                    : _width,
                fontSize: size ?? _bodySize, align: align),
            gap: gap,
            followingHeight: followingHeight,
            closesSheet: closesSheet,
            boxed: boxed,
            maxPages: maxPages,
          ));

  // Match the sheet's 2:3 label/value columns. Each column advances on whole
  // line boundaries; long labels and values may both span A4 pages.
  late final double _fieldSeparatorWidth = _paragraph(
    [const _Span(' :- ', bold: true, color: DailyPlanSheetStyle.label)],
    width: _width, fontSize: _bodySize,
  ).paragraph.maxIntrinsicWidth;
  double get _labelWidth => (_width - _fieldSeparatorWidth) *
      DailyPlanSheetStyle.labelFlex / DailyPlanSheetStyle.totalFlex;
  double get _valueWidth => (_width - _fieldSeparatorWidth) *
      DailyPlanSheetStyle.valueFlex / DailyPlanSheetStyle.totalFlex;

  (_Shaped, _Shaped) _fieldParagraphs(String label, String value) => (
    _paragraph([_Span(label, bold: true, color: DailyPlanSheetStyle.label)],
        width: _labelWidth - 2 * PlanSheetComposer.boxPadding,
        fontSize: _bodySize),
    _paragraph([_Span(value.isEmpty ? '—' : value)],
        width: _valueWidth - 2 * PlanSheetComposer.boxPadding,
        fontSize: _bodySize),
  );

  /// Height of a block field as [topic] actually draws it: one full-width
  /// `label :- value` paragraph inside its bordered box, padding included
  /// (metadata and focus still use [_field]).
  double _fieldHeight(String label, String value) =>
      _flowingFieldParagraph(label, value).paragraph.height +
      2 * PlanSheetComposer.boxPadding;

  _Shaped _flowingFieldParagraph(String label, String value) => _paragraph(
        <_Span>[
          _Span('$label :- ', bold: true, color: DailyPlanSheetStyle.label),
          _Span(value.isEmpty ? '—' : value),
        ],
        width: _width - 2 * PlanSheetComposer.boxPadding,
        fontSize: _bodySize,
      );

  /// Draws a block field as a flowing boxed paragraph: the colored title
  /// and the value share one wrapping line flow at the sheet's full width,
  /// exactly as the on-screen page shows them.
  void _flowingField(String label, String value, {String? target, int? maxLines}) =>
      _within(target, () => _flowParagraph(
            _flowingFieldParagraph(label, value),
            gap: settings.rowSpacing,
            boxed: true,
            maxLines: maxLines,
          ));

  void _field(String label, String value, {String? target}) => _within(target, () {
    final (heading, body) = _fieldParagraphs(label, value);
    final columns = [heading, body];
    final metrics = [for (final column in columns) column.paragraph.computeLineMetrics()];
    final line = [0, 0];
    final top = [0.0, 0.0];
    final xs = [margin + _valueWidth + _fieldSeparatorWidth, margin];
    final widths = [_labelWidth, _valueWidth];
    // Every cell keeps the same inner padding as the boxed paragraphs, so
    // the writing never touches the cell border.
    const pad = PlanSheetComposer.boxPadding;
    var first = true;
    while (line[0] < metrics[0].length || line[1] < metrics[1].length) {
      final available = _bottom - _cursor - 2 * pad;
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
        if (_cursor > margin + 0.01) {
          _newPage();
          continue;
        }
        throw StateError('A field line is taller than the available A4 page.');
      }
      var height = 0.0;
      for (var column = 0; column < 2; column++) {
        final h = bottoms[column] - top[column];
        if (h > height) height = h;
        if (end[column] == line[column]) continue;
        _sheetBox(xs[column], _cursor, widths[column], h + 2 * pad);
        _drawText(
          columns[column].paragraph,
          ui.Offset(xs[column] + pad, _cursor + pad - top[column]),
          clip: ui.Rect.fromLTWH(
              xs[column] + pad, _cursor + pad, widths[column] - 2 * pad, h),
        );
        for (var i = line[column]; i < end[column]; i++) {
          _recordLine(columns[column], metrics[column][i], xs[column] + pad,
              _cursor + pad + metrics[column][i].baseline - top[column]);
        }
        line[column] = end[column];
        top[column] = bottoms[column];
      }
      if (first && label.isNotEmpty) {
        final separator = _paragraph([const _Span(' :- ', bold: true, color: DailyPlanSheetStyle.label)],
            width: _fieldSeparatorWidth, fontSize: _bodySize);
        _drawText(separator.paragraph, ui.Offset(margin + _valueWidth, _cursor + pad));
      }
      first = false;
      _addRegion(margin, _cursor, _width, height + 2 * pad);
      _cursor += height + 2 * pad;
      if (line[0] < metrics[0].length || line[1] < metrics[1].length) _newPage();
    }
    _cursor += settings.rowSpacing;
  });

  void cover(String? teacherName) {
    // The cover carries its own double frame and teacher line, so it opts
    // out of the shared page furniture.
    _startPage(furniture: false);
    final canvas = _canvas!;
    final frame = ui.Paint()..color = red..style = ui.PaintingStyle.stroke..strokeWidth = 2;
    canvas.drawRect(ui.Rect.fromLTWH(32, 32, pageWidth - 64, pageHeight - 64), frame);
    frame.strokeWidth = 0.8;
    canvas.drawRect(ui.Rect.fromLTWH(40, 40, pageWidth - 80, pageHeight - 80), frame);
    _cursor = pageHeight * 0.36;
    _text('خطة يومية', isBold: true, color: red,
        size: _headingSize * 2.0, align: ui.TextAlign.center, gap: 16);
    _text(DailyPlanSheetDefaults.title, isBold: true,
        size: _headingSize * 1.6, align: ui.TextAlign.center, gap: 10);
    _text('للصف الأول المتوسط', size: _bodySize * 1.3,
        align: ui.TextAlign.center, gap: 20);
    if (teacherName != null && teacherName.trim().isNotEmpty) {
      _text('الأستاذ: ${teacherName.trim()}',
          size: _bodySize * 1.2, align: ui.TextAlign.center);
    }
    _finishPage(footer: false);
  }

  void emptyDaily() {
    _startPage();
    _text('لا توجد أيام مجدولة بعد — أضف يوماً من التطبيق.');
    _finishPage();
  }

  void topic(DailyPlanEntry entry) {
    _startPage();
    final sheet = DailyPlanDocument.fromEntry(
      entry: entry,
      visibleColumns: settings.visibleDailyColumns,
    );
    _text(sheet.title,
        isBold: true,
        size: _headingSize * 1.5,
        align: ui.TextAlign.center,
        gap: 10, boxed: true, target: 'sheetTitle');
    for (final item in sheet.sheetMetadata) {
      if (item.labelId == null) {
        if (item.value.isNotEmpty) _text(item.value, gap: 4, boxed: true, target: item.id);
      } else {
        _field(item.label, item.value, target: item.id);
      }
    }
    final focus = sheet.focus;
    if (focus != null) _field(focus.label, focus.value, target: 'focus');
    _text(sheet.separator, color: muted, align: ui.TextAlign.center, gap: 8);
    for (var index = 0; index < sheet.blocks.length; index++) {
      final block = sheet.blocks[index];
      switch (block.kind) {
        case DailyPlanBlockKind.goals:
          _text(block.text, isBold: true, color: DailyPlanSheetStyle.label,
              gap: 5, boxed: true, target: block.id);
        case DailyPlanBlockKind.field:
          // Block fields (الهدف الخاص، التمهيد، الوسائل، …) flow as one
          // full-width paragraph under their title — the on-screen sheet's
          // layout — instead of the metadata two-column field, so the
          // content never sits far from its label.
          _flowingField(block.label!, block.text, target: block.id,
              maxLines: switch (block.id) {
                'specificGoal' => 2,
                'warmup' => 3,
                _ => null,
              });
        case DailyPlanBlockKind.displayHeading:
          // Keep the heading with the first two lines of the text it opens
          // (the heading's own box adds the container padding below it).
          final heading = _paragraph([_Span(block.text, bold: true)],
                  width: _width - 2 * PlanSheetComposer.boxPadding,
                  fontSize: _bodySize)
              .paragraph
              .height;
          final line = _bodySize * 1.2 + settings.lineSpacing;
          if (_cursor + heading + 2 * PlanSheetComposer.boxPadding + 3 + 2 * line >
                  _bottom + 0.001 &&
              _cursor > _contentTop + 0.01) {
            _newPage();
          }
          _text(block.text, isBold: true, color: DailyPlanSheetStyle.label,
              gap: 3, boxed: true, target: block.id);
        case DailyPlanBlockKind.content:
          // When only fields follow, the content closes the sheet: measure
          // those fields at their real width and size so the last page is
          // never left with a sliver of content.
          final following = sheet.blocks.skip(index + 1);
          final closesSheet =
              following.every((item) => item.kind == DailyPlanBlockKind.field);
          var followingHeight = 0.0;
          if (closesSheet) {
            for (final item in following) {
              followingHeight += _fieldHeight(item.label!, item.text) + settings.rowSpacing;
            }
          }
          if (_pages.length < 2) {
            _text(block.text, gap: 6, followingHeight: followingHeight,
                closesSheet: closesSheet,
                boxed: true, target: block.id, maxPages: 2);
          }
      }
    }
    _drawInserts();
    _finishPage();
    _drawPositionedInserts();
  }

  // ---- Annual table -----------------------------------------------------------

  static const double _cellPadX = 5;
  static final RegExp _spaces = RegExp(r'\s+');

  void annual(StudyPlans plans, String? teacherName) {
    final table = AnnualPlanTable.fromPlans(plans);
    final body = _bodySize;
    final heading = _headingSize;
    final rowPad = settings.rowSpacing;
    final headPad = math.max(4.0, rowPad);
    final widths = _annualColumnWidths(table, heading, body);
    // Unit columns span all of a unit's lesson lines, as in the guide's table.
    final spanning = <int>{
      for (var i = 0; i < table.columns.length; i++)
        if (AnnualPlanTable.unitColumns.contains(table.columns[i].id)) i,
    };
    final xs = <double>[];
    var right = margin + _width;
    for (final width in widths) {
      right -= width;
      xs.add(right);
    }

    final bandInner = _width - 24;
    final title = _paragraph(
      [const _Span(AnnualPlanTable.title, bold: true, color: white)],
      width: bandInner, fontSize: heading * 1.4, align: ui.TextAlign.center,
    );
    final teacher = teacherName?.trim() ?? '';
    final subtitle = _paragraph(
      [_Span(teacher.isEmpty
          ? AnnualPlanTable.subtitle
          : '${AnnualPlanTable.subtitle}  •  الأستاذ: $teacher', color: tealSubtitle)],
      width: bandInner, fontSize: body * 0.9, align: ui.TextAlign.center,
    );
    final headers = <_Shaped>[
      for (var i = 0; i < table.columns.length; i++)
        _paragraph([_Span(table.columns[i].label, bold: true, color: white)],
            width: widths[i] - 2 * _cellPadX,
            fontSize: AnnualPlanTable.headerSize(table.columns[i].id, heading: heading, body: body),
            align: ui.TextAlign.center),
    ];
    final headerContent = headers.fold<double>(0, (h, p) => math.max(h, p.paragraph.height));

    _pageDecorator = () {
      final canvas = _canvas!;
      // The band starts below whatever furniture the page already drew
      // (the teacher/school line), at the current cursor — the classic
      // margin when no names are present.
      final bandTop = _cursor;
      final bandHeight = 10 + title.paragraph.height + 4 + subtitle.paragraph.height + 10;
      canvas.drawRRect(
        ui.RRect.fromRectAndRadius(
            ui.Rect.fromLTWH(margin, bandTop, _width, bandHeight), const ui.Radius.circular(6)),
        ui.Paint()..color = teal,
      );
      final titleTop = bandTop + 10;
      _drawText(title.paragraph, ui.Offset(margin + 12, titleTop));
      _recordAllLines(title, margin + 12, titleTop);
      final subtitleTop = titleTop + title.paragraph.height + 4;
      _drawText(subtitle.paragraph, ui.Offset(margin + 12, subtitleTop));
      _recordAllLines(subtitle, margin + 12, subtitleTop);
      _cursor = bandTop + bandHeight + 8;
      if (headers.isEmpty) return;
      final height = headerContent + 2 * headPad;
      canvas.drawRect(ui.Rect.fromLTWH(margin, _cursor, _width, height), ui.Paint()..color = teal);
      final divider = ui.Paint()
        ..color = const ui.Color(0x59ffffff)
        ..strokeWidth = 0.5;
      for (var i = 0; i < headers.length; i++) {
        final shaped = headers[i];
        final top = _cursor + headPad + (headerContent - shaped.paragraph.height) / 2;
        _drawText(shaped.paragraph, ui.Offset(xs[i] + _cellPadX, top));
        _recordAllLines(shaped, xs[i] + _cellPadX, top);
        if (i < headers.length - 1) {
          canvas.drawLine(ui.Offset(xs[i], _cursor), ui.Offset(xs[i], _cursor + height), divider);
        }
      }
      _cursor += height;
    };

    _breakFooter = false;
    _startPage();
    if (table.columns.isEmpty || table.isEmpty) {
      _annualMessage(table.columns.isEmpty
          ? 'لم يُختر أي عمود للعرض — فعّل الأعمدة من إعدادات الورقة.'
          : AnnualPlanTable.emptyMessage, rowPad);
    } else {
      var striped = false;
      for (final section in table.sections) {
        final units = <List<List<_Shaped>>>[
          for (final row in section.rows) _annualCells(row, widths, body),
        ];
        if (section.label.trim().isNotEmpty) {
          final banner = _paragraph([
            _Span(section.label, bold: true, color: teal),
            _Span('    ${section.summary}', color: muted, size: body * 0.9),
          ], width: _width - 2 * _cellPadX - 6, fontSize: heading);
          final bannerHeight = banner.paragraph.height + 2 * headPad;
          final keepWith = math.min(
              _annualUnitHeights(units.first, spanning, rowPad).fold<double>(0, (a, b) => a + b),
              _bottom - _contentTop - bannerHeight);
          if (_cursor + bannerHeight + keepWith > _bottom + 0.001 && _cursor > _contentTop + 0.01) {
            _newPage();
          }
          final canvas = _canvas!;
          final rect = ui.Rect.fromLTWH(margin, _cursor, _width, bannerHeight);
          canvas.drawRect(rect, ui.Paint()..color = sectionTint);
          canvas.drawRect(rect.deflate(0.25), ui.Paint()
            ..color = rule..style = ui.PaintingStyle.stroke..strokeWidth = 0.5);
          canvas.drawRect(ui.Rect.fromLTWH(margin + _width - 3, _cursor, 3, bannerHeight),
              ui.Paint()..color = teal);
          final left = margin + _cellPadX;
          _drawText(banner.paragraph, ui.Offset(left, _cursor + headPad));
          _recordAllLines(banner, left, _cursor + headPad);
          _cursor += bannerHeight;
        }
        for (var i = 0; i < section.rows.length; i++) {
          _within(PlanSheetRegion.annualTarget(section.rows[i].rowId), () =>
              _annualUnit(units[i], spanning, widths, xs, rowPad, striped ? stripe : null));
          striped = !striped;
        }
      }
      final summary = _paragraph([_Span(table.summary, bold: true, color: teal)],
          width: _width - 20, fontSize: body, align: ui.TextAlign.center);
      final pad = math.max(5.0, rowPad);
      final height = summary.paragraph.height + 2 * pad;
      if (_cursor + 6 + height > _bottom + 0.001) _newPage();
      _cursor += 6;
      final canvas = _canvas!;
      final rect = ui.Rect.fromLTWH(margin, _cursor, _width, height);
      canvas.drawRect(rect, ui.Paint()..color = totals);
      canvas.drawRect(rect.deflate(0.25), ui.Paint()
        ..color = rule..style = ui.PaintingStyle.stroke..strokeWidth = 0.5);
      _drawText(summary.paragraph, ui.Offset(margin + 10, _cursor + pad));
      _recordAllLines(summary, margin + 10, _cursor + pad);
      _cursor += height;
    }
    _drawInserts();
    _finishPage(footer: false);
    _pageDecorator = null;
    _breakFooter = true;
    _annualFooters();
    _drawPositionedInserts();
  }

  /// Draws the teacher's inserted pictures and shapes in flow after the
  /// sheet content, breaking to a new page when one does not fit. Elements
  /// the teacher has already dragged into place (see [_drawPositionedInserts])
  /// are skipped here — they no longer occupy flow space.
  void _drawInserts() {
    for (final insert in settings.inserts) {
      if (!insert.isValid || insert.isPositioned) continue;
      final width = math.min(insert.widthPt, _width);
      final height = insert.heightPt;
      if (_cursor + height > _bottom + 0.001 && _cursor > _contentTop + 0.01) {
        _newPage();
      }
      final x = margin + (_width - width) / 2;
      final rect = ui.Rect.fromLTWH(x, _cursor, width, height);
      if (insert.kind == SheetInsertKind.image) {
        _drawInsertImage(_canvas!, insert, rect);
      } else {
        drawSheetInsert(_canvas!, rect, insert);
      }
      _insertRects.add((insert.id, rect));
      _cursor += height + settings.rowSpacing;
    }
  }

  /// Applies the absolutely-positioned inserts onto their target page after
  /// it was recorded, so a dragged element sits exactly where the teacher
  /// dropped it — above the finished page's writing and furniture. The
  /// target page index is clamped to the composed document, so an element
  /// never disappears when content reflow shortens the sheet.
  void _drawPositionedInserts() {
    if (_pages.isEmpty) return;
    for (final insert in settings.inserts) {
      if (!insert.isValid || !insert.isPositioned) continue;
      final index =
          math.min(math.max(insert.page, 0), _pages.length - 1);
      final page = _pages[index];
      final width = math.min(insert.widthPt, pageWidth);
      final height = math.min(insert.heightPt, pageHeight);
      final rect = ui.Rect.fromLTWH(
        math.min(math.max(insert.x!, 0.0), pageWidth - width),
        math.min(math.max(insert.y!, 0.0), pageHeight - height),
        width,
        height,
      );
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder, _pageRect)..drawPicture(page.picture);
      if (insert.kind == SheetInsertKind.image) {
        _drawInsertImage(canvas, insert, rect, deferLabel: false);
      } else {
        drawSheetInsert(canvas, rect, insert);
      }
      page._replacePicture(recorder.endRecording());
      page.inserts.add((insert.id, rect));
    }
  }

  /// A picked picture: contain-fit inside its box, or a labelled placeholder
  /// while the file has not been decoded yet (the preview recomposes as soon
  /// as [SheetInsertImageCache] finishes loading it). The label is queued
  /// through [_drawText] while the page is still open, or painted straight
  /// onto [canvas] when the element is applied after the page was finished.
  void _drawInsertImage(ui.Canvas canvas, SheetInsert insert, ui.Rect rect,
      {bool deferLabel = true}) {
    final image = SheetInsertImageCache.lookup(insert.id);
    if (image != null) {
      final scale = math.min(rect.width / image.width, rect.height / image.height);
      final width = image.width * scale;
      final height = image.height * scale;
      canvas.drawImageRect(
        image,
        ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        ui.Rect.fromLTWH(
          rect.center.dx - width / 2,
          rect.center.dy - height / 2,
          width,
          height,
        ),
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
      return;
    }
    canvas.drawRect(
      rect,
      ui.Paint()
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 0.75
        ..color = rule,
    );
    final missing = SheetInsertImageCache.isFailed(insert.id);
    final label = _paragraph(
      <_Span>[_Span(missing ? 'صورة غير متاحة' : 'صورة', color: muted)],
      width: rect.width,
      fontSize: _bodySize * 0.9,
      align: ui.TextAlign.center,
    );
    final offset = ui.Offset(
      rect.left,
      rect.top + (rect.height - label.paragraph.height) / 2,
    );
    if (deferLabel) {
      _drawText(label.paragraph, offset);
    } else {
      canvas.drawParagraph(label.paragraph, offset);
    }
  }

  /// Annual footers state the total page count, known only after layout.
  void _annualFooters() {
    final total = _pages.length;
    for (final page in _pages) {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder, _pageRect)..drawPicture(page.picture);
      canvas.drawLine(
        ui.Offset(margin, pageHeight - margin - 15),
        ui.Offset(pageWidth - margin, pageHeight - margin - 15),
        ui.Paint()..color = rule..strokeWidth = 0.5,
      );
      final size = _bodySize * 0.8;
      final start = _paragraph([const _Span('منصة بيان للتعليم — ${AnnualPlanTable.title}', color: muted)],
          width: _width, fontSize: size);
      final end = _paragraph([_Span('صفحة ${page.number} من $total  •  A4', color: muted)],
          width: _width, fontSize: size, align: ui.TextAlign.left);
      canvas.drawParagraph(start.paragraph, ui.Offset(margin, pageHeight - margin - 12));
      canvas.drawParagraph(end.paragraph, ui.Offset(margin, pageHeight - margin - 12));
      page._replacePicture(recorder.endRecording());
    }
  }

  void _annualMessage(String message, double rowPad) {
    final shaped = _paragraph([_Span(message, color: muted)],
        width: _width - 2 * _cellPadX, fontSize: _bodySize, align: ui.TextAlign.center);
    final height = shaped.paragraph.height + 2 * math.max(6.0, rowPad);
    final canvas = _canvas!;
    final rect = ui.Rect.fromLTWH(margin, _cursor, _width, height);
    canvas.drawRect(rect.deflate(0.25), ui.Paint()
      ..color = rule..style = ui.PaintingStyle.stroke..strokeWidth = 0.5);
    final top = _cursor + (height - shaped.paragraph.height) / 2;
    _drawText(shaped.paragraph, ui.Offset(margin + _cellPadX, top));
    _recordAllLines(shaped, margin + _cellPadX, top);
    _cursor += height;
  }

  /// Shaped cells of one unit: `[k][i]` is column i of lesson line k. A
  /// spanning unit cell is shaped on the first line and left empty on the
  /// others, so a unit split line by line prints it once.
  List<List<_Shaped>> _annualCells(AnnualPlanTableRow row, List<double> widths, double body) =>
      <List<_Shaped>>[
        for (var k = 0; k < row.lines.length; k++)
          <_Shaped>[
            for (var i = 0; i < row.lines[k].length; i++)
              _annualCell(k > 0 && row.lines[k][i].spansLines ? null : row.lines[k][i],
                  widths[i], body),
          ],
      ];

  _Shaped _annualCell(AnnualPlanCell? cell, double width, double body) => _paragraph(<_Span>[
        if (cell == null)
          const _Span('')
        else ...<_Span>[
          _Span(cell.displayText, bold: cell.columnId == 'unit'),
          if (cell.secondary != null) _Span('\n${cell.secondary}', color: muted, size: body * 0.9),
        ],
      ], width: width - 2 * _cellPadX, fontSize: body,
          align: cell != null && cell.compact ? ui.TextAlign.center : ui.TextAlign.right);

  /// Heights of a unit's lesson lines, padding included. The spanning unit
  /// cells must fit beside them, so a short unit stretches its last line.
  List<double> _annualUnitHeights(List<List<_Shaped>> lines, Set<int> spanning, double pad) {
    double content(List<_Shaped> cells, bool spans) {
      var height = 0.0;
      for (var i = 0; i < cells.length; i++) {
        if (spanning.contains(i) == spans) height = math.max(height, cells[i].paragraph.height);
      }
      return height;
    }

    final heights = <double>[for (final line in lines) content(line, false) + 2 * pad];
    final unit = content(lines.first, true) + 2 * pad;
    final total = heights.fold<double>(0, (a, b) => a + b);
    if (unit > total) heights[heights.length - 1] += unit - total;
    return heights;
  }

  /// Draws one unit as the guide's table does: the unit columns are merged
  /// over the unit's lesson lines and every lesson has its own line. The
  /// unit moves whole to the next page when it fits there; a unit taller
  /// than a page continues line by line.
  void _annualUnit(List<List<_Shaped>> lines, Set<int> spanning, List<double> widths,
      List<double> xs, double pad, ui.Color? background) {
    final heights = _annualUnitHeights(lines, spanning, pad);
    final total = heights.fold<double>(0, (a, b) => a + b);
    if (total > _bottom - _cursor + 0.001 &&
        _cursor > _contentTop + 0.01 &&
        total <= _bottom - _contentTop + 0.001) {
      _newPage();
    }
    if (total > _bottom - _cursor + 0.001) {
      for (final line in lines) {
        _annualRow(line, widths, xs, pad, background);
      }
      return;
    }
    final canvas = _canvas!;
    if (background != null) {
      canvas.drawRect(ui.Rect.fromLTWH(margin, _cursor, _width, total), ui.Paint()..color = background);
    }
    final border = ui.Paint()
      ..color = rule
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 0.5;
    void cell(_Shaped shaped, int i, double top, double height) {
      canvas.drawRect(ui.Rect.fromLTWH(xs[i], top, widths[i], height), border);
      final x = xs[i] + _cellPadX;
      final y = top + (height - shaped.paragraph.height) / 2;
      _drawText(shaped.paragraph, ui.Offset(x, y));
      _recordAllLines(shaped, x, y);
    }

    for (var i = 0; i < widths.length; i++) {
      if (spanning.contains(i)) {
        cell(lines.first[i], i, _cursor, total);
        continue;
      }
      var top = _cursor;
      for (var k = 0; k < lines.length; k++) {
        cell(lines[k][i], i, top, heights[k]);
        top += heights[k];
      }
    }
    _addRegion(margin, _cursor, _width, total);
    _cursor += total;
  }

  /// Column widths fitted to the measured text ([fitTableColumns]): compact
  /// columns (row number, pages, days, week) are exactly as wide as their
  /// header word or value, and the text columns share the rest in proportion
  /// to how much text they hold, so rows stay as short as possible.
  List<double> _annualColumnWidths(AnnualPlanTable table, double heading, double body) {
    final columns = table.columns;
    if (columns.isEmpty) return const <double>[];
    const unbounded = 100000.0;
    const padding = 2 * _cellPadX + 1;
    final cellsByColumn = <List<AnnualPlanCell>>[
      for (var i = 0; i < columns.length; i++)
        <AnnualPlanCell>[
          for (final section in table.sections)
            for (final row in section.rows)
              for (var k = 0; k < row.lines.length; k++)
                if (k == 0 || !row.lines[k][i].spansLines) row.lines[k][i],
        ],
    ];
    final extents = <TableColumnExtent>[];
    for (var i = 0; i < columns.length; i++) {
      final header = _paragraph([_Span(columns[i].label, bold: true)], width: unbounded,
          fontSize: AnnualPlanTable.headerSize(columns[i].id, heading: heading, body: body)).paragraph;
      final compact = AnnualPlanTable.compactColumns.contains(columns[i].id);
      var minimum = AnnualPlanTable.unbrokenColumns.contains(columns[i].id)
          ? header.maxIntrinsicWidth
          : header.minIntrinsicWidth;
      var preferred = compact ? minimum : header.maxIntrinsicWidth;
      for (final cell in cellsByColumn[i]) {
        final bold = cell.columnId == 'unit';
        final value = _paragraph([_Span(cell.displayText, bold: bold)],
            width: unbounded, fontSize: body).paragraph;
        if (AnnualPlanTable.unbrokenColumns.contains(cell.columnId)) {
          minimum = math.max(minimum, value.maxIntrinsicWidth);
        } else if (compact) {
          // Whole words only: a page range such as «١٧–٢٨» never breaks at
          // its dash, while a phrase like «مرجع متكامل» may wrap.
          for (final word in cell.displayText.split(_spaces)) {
            if (word.isEmpty) continue;
            minimum = math.max(minimum, _paragraph([_Span(word, bold: bold)],
                width: unbounded, fontSize: body).paragraph.maxIntrinsicWidth);
          }
        } else {
          minimum = math.max(minimum, value.minIntrinsicWidth);
        }
        preferred = math.max(preferred, value.maxIntrinsicWidth);
        final secondary = cell.secondary;
        if (secondary != null) {
          final note = _paragraph([_Span(secondary)], width: unbounded,
              fontSize: body * 0.9).paragraph;
          minimum = math.max(minimum, note.minIntrinsicWidth);
          preferred = math.max(preferred, note.maxIntrinsicWidth);
        }
      }
      extents.add(TableColumnExtent(
        minimum: minimum.ceilToDouble() + padding,
        preferred: preferred.ceilToDouble() + padding,
        fixed: compact,
      ));
    }
    return fitTableColumns(extents, _width);
  }

  /// Draws one table row, moving it whole to the next page when possible and
  /// otherwise continuing every cell at line boundaries.
  void _annualRow(List<_Shaped> cells, List<double> widths, List<double> xs,
      double pad, ui.Color? background) {
    final content = cells.fold<double>(0, (h, p) => math.max(h, p.paragraph.height));
    final height = content + 2 * pad;
    if (height > _bottom - _cursor + 0.001 &&
        _cursor > _contentTop + 0.01 &&
        height <= _bottom - _contentTop + 0.001) {
      _newPage();
    }
    if (height <= _bottom - _cursor + 0.001) {
      _rowFrame(widths, xs, height, background);
      for (var i = 0; i < cells.length; i++) {
        final shaped = cells[i];
        final x = xs[i] + _cellPadX;
        final top = _cursor + pad + (content - shaped.paragraph.height) / 2;
        _drawText(shaped.paragraph, ui.Offset(x, top));
        _recordAllLines(shaped, x, top);
      }
      _addRegion(margin, _cursor, _width, height);
      _cursor += height;
      return;
    }
    // A row taller than a whole page continues line by line, like a field.
    final metrics = [for (final cell in cells) cell.paragraph.computeLineMetrics()];
    final line = List<int>.filled(cells.length, 0);
    final top = List<double>.filled(cells.length, 0);
    bool remaining() {
      for (var i = 0; i < cells.length; i++) {
        if (line[i] < metrics[i].length) return true;
      }
      return false;
    }

    while (remaining()) {
      final available = _bottom - _cursor - 2 * pad;
      final end = List<int>.of(line);
      final bottoms = List<double>.of(top);
      var advanced = false;
      for (var i = 0; i < cells.length; i++) {
        while (end[i] < metrics[i].length) {
          final index = end[i];
          final bottom = index == metrics[i].length - 1
              ? cells[i].paragraph.height
              : metrics[i][index].baseline + metrics[i][index].descent;
          if (bottom - top[i] > available + 0.001) break;
          bottoms[i] = bottom;
          end[i]++;
          advanced = true;
        }
      }
      if (!advanced) {
        if (_cursor > _contentTop + 0.01) {
          _newPage();
          continue;
        }
        throw StateError('A table line is taller than the available A4 page.');
      }
      var fragment = 0.0;
      for (var i = 0; i < cells.length; i++) {
        fragment = math.max(fragment, bottoms[i] - top[i]);
      }
      final rowHeight = fragment + 2 * pad;
      _rowFrame(widths, xs, rowHeight, background);
      for (var i = 0; i < cells.length; i++) {
        if (end[i] == line[i]) continue;
        final x = xs[i] + _cellPadX;
        final h = bottoms[i] - top[i];
        _drawText(
          cells[i].paragraph,
          ui.Offset(x, _cursor + pad - top[i]),
          clip: ui.Rect.fromLTWH(xs[i], _cursor + pad, widths[i], h),
        );
        for (var j = line[i]; j < end[i]; j++) {
          _recordLine(cells[i], metrics[i][j], x, _cursor + pad + metrics[i][j].baseline - top[i]);
        }
        line[i] = end[i];
        top[i] = bottoms[i];
      }
      _addRegion(margin, _cursor, _width, rowHeight);
      _cursor += rowHeight;
      if (remaining()) _newPage();
    }
  }

  void _rowFrame(List<double> widths, List<double> xs, double height, ui.Color? background) {
    final canvas = _canvas!;
    if (background != null) {
      canvas.drawRect(ui.Rect.fromLTWH(margin, _cursor, _width, height), ui.Paint()..color = background);
    }
    final border = ui.Paint()
      ..color = rule
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 0.5;
    for (var i = 0; i < widths.length; i++) {
      canvas.drawRect(ui.Rect.fromLTWH(xs[i], _cursor, widths[i], height), border);
    }
  }
}

/// One queued text draw of the current page: the paragraph, its offset and
/// the optional page-region clip it was laid out with (kept so text that
/// splits across pages never bleeds past its break).
class _DeferredText {
  const _DeferredText(this.paragraph, this.offset, this.clip);

  final ui.Paragraph paragraph;
  final ui.Offset offset;
  final ui.Rect? clip;
}
