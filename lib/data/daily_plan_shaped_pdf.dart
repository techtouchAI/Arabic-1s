/// A4 plan export using Flutter's native text shaping engine.
///
/// The PDF library's built-in bidi path does not apply OpenType mark
/// positioning. Flutter's paragraph engine does, so every page is composed by
/// [PlanSheetComposer] — the same composition the app shows on screen — then
/// rasterized and embedded losslessly into the PDF together with an
/// invisible Unicode text layer. Pages are rasterized sequentially and their
/// pictures released immediately; the PDF library retains page data until
/// save, so whole-plan peak memory still needs measurement on target devices.
library;

import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../domain/models/question_print_settings.dart';
import '../domain/models/study_plan.dart';
import 'plan_sheet_composer.dart';
import 'sheet_insert_image_cache.dart';

/// Builds daily- and annual-plan PDFs and page images with properly shaped
/// Arabic and continuous text.
abstract final class DailyPlanShapedPdf {
  static final Map<String, Future<void>> _fontLoads = <String, Future<void>>{};

  /// Raster resolution relative to PDF points (2 × 72 = 144 dpi).
  static const double rasterScale = 2;

  static Future<void> _loadFont(String family, String asset, AssetBundle bundle) {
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

  /// Registers the export families of [font] once and returns them.
  static Future<PlanTypeface> ensureFonts(QuestionPrintFont font, AssetBundle bundle) async {
    await Future.wait(<Future<void>>[
      _loadFont(PlanTypeface.exportRegularFamily(font), font.regularAsset, bundle),
      _loadFont(PlanTypeface.exportBoldFamily(font), font.boldAsset, bundle),
    ]);
    return PlanTypeface.export(font);
  }

  /// Rasterizes one composed page to PNG bytes at [scale] × 72 dpi.
  static Future<Uint8List> rasterizePng(PlanSheetPage page, {double scale = rasterScale}) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..scale(scale)
      ..drawPicture(page.picture);
    final picture = recorder.endRecording();
    ui.Image? image;
    try {
      image = await picture.toImage(
        (PlanSheetPage.width * scale).ceil(),
        (PlanSheetPage.height * scale).ceil(),
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) throw StateError('تعذر ترميز صفحة الخطة.');
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } finally {
      image?.dispose();
      picture.dispose();
    }
  }

  /// Paint a single cover, topic, or empty-plan sheet on demand using the
  /// very same composition as PDF export, without constructing a PDF or
  /// retaining every page in a whole plan. Returning false cancels at a page
  /// boundary (for example when the list item leaves the viewport).
  static Future<void> previewPages({
    required StudyPlans plans,
    required AssetBundle bundle,
    required bool cover,
    DailyPlanEntry? entry,
    String? teacherName,
    String? schoolName,
    required bool Function(Uint8List png) onPage,
  }) async {
    if (!plans.settings.isValid) throw ArgumentError.value(plans.settings, 'settings');
    if (cover && entry != null) throw ArgumentError('A cover cannot contain a topic');
    await SheetInsertImageCache.warm(plans.settings.inserts);
    final typeface = await ensureFonts(plans.settings.font, bundle);
    final pages = cover
        ? PlanSheetComposer.dailyCover(
            settings: plans.settings, typeface: typeface, teacherName: teacherName)
        : entry != null
            ? PlanSheetComposer.dailyTopic(
                entry: entry,
                settings: plans.settings,
                typeface: typeface,
                teacherName: teacherName,
                schoolName: schoolName)
            : PlanSheetComposer.dailyEmpty(
                settings: plans.settings,
                typeface: typeface,
                teacherName: teacherName,
                schoolName: schoolName);
    await _emitPng(pages, onPage);
  }

  static Future<void> _emitPng(List<PlanSheetPage> pages, bool Function(Uint8List) onPage) async {
    try {
      for (final page in pages) {
        if (!onPage(await rasterizePng(page))) return;
      }
    } finally {
      disposePlanPages(pages);
    }
  }

  /// The daily plan (optionally with its cover) as one PDF. Page numbers
  /// continue across topics.
  static Future<Uint8List> build({
    required StudyPlans plans,
    required AssetBundle bundle,
    required List<DailyPlanEntry> entries,
    required bool includeCover,
    String? teacherName,
    String? schoolName,
  }) async {
    final settings = plans.settings;
    await SheetInsertImageCache.warm(settings.inserts);
    final typeface = await ensureFonts(settings.font, bundle);
    final document = pw.Document(
      title: includeCover ? 'الخطة اليومية' : 'خطة يومية',
      author: 'منصة بيان للتعليم',
    );
    final semanticFont = pw.Font.ttf(await bundle.load(settings.font.regularAsset));
    var next = 1;
    Future<void> add(List<PlanSheetPage> pages) async {
      try {
        for (final page in pages) {
          await _addPage(document, page, semanticFont);
        }
        if (pages.isNotEmpty) next = pages.last.number + 1;
      } finally {
        disposePlanPages(pages);
      }
    }

    if (includeCover) {
      await add(PlanSheetComposer.dailyCover(
          settings: settings, typeface: typeface, teacherName: teacherName, firstPageNumber: next));
    }
    if (entries.isEmpty) {
      await add(PlanSheetComposer.dailyEmpty(
        settings: settings,
        typeface: typeface,
        teacherName: teacherName,
        schoolName: schoolName,
        firstPageNumber: next,
      ));
    } else {
      for (final entry in entries) {
        await add(PlanSheetComposer.dailyTopic(
          entry: entry,
          settings: settings,
          typeface: typeface,
          teacherName: teacherName,
          schoolName: schoolName,
          firstPageNumber: next,
        ));
      }
    }
    return document.save();
  }

  /// The annual plan as one PDF, identical to the on-screen A4 pages.
  static Future<Uint8List> buildAnnual({
    required StudyPlans plans,
    required AssetBundle bundle,
    String? teacherName,
    String? schoolName,
  }) async {
    final settings = plans.settings;
    await SheetInsertImageCache.warm(settings.inserts);
    final typeface = await ensureFonts(settings.font, bundle);
    final document = pw.Document(title: 'الخطة السنوية', author: 'منصة بيان للتعليم');
    final semanticFont = pw.Font.ttf(await bundle.load(settings.font.regularAsset));
    final pages = PlanSheetComposer.annual(
      plans: plans,
      typeface: typeface,
      teacherName: teacherName,
      schoolName: schoolName,
    );
    try {
      for (final page in pages) {
        await _addPage(document, page, semanticFont);
      }
    } finally {
      disposePlanPages(pages);
    }
    return document.save();
  }

  static Future<void> _addPage(pw.Document document, PlanSheetPage page, pw.Font semanticFont) async {
    final png = await rasterizePng(page);
    final pdfImage = pw.MemoryImage(png);
    final semanticLines = page.textLines;
    final width = PlanSheetPage.width;
    final height = PlanSheetPage.height;
    document.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: pw.EdgeInsets.zero,
      build: (pw.Context context) => pw.CustomPaint(
        size: PdfPoint(width, height),
        child: pw.Image(pdfImage, width: width, height: height, fit: pw.BoxFit.fill),
        foregroundPainter: (PdfGraphics canvas, PdfPoint size) {
          final font = semanticFont.getFont(context);
          for (final line in semanticLines) {
            final advance = font.stringMetrics(line.text).advanceWidth * line.size;
            canvas.drawString(
              font,
              line.size,
              line.text,
              line.x,
              height - line.baseline,
              scale: advance > 0 ? line.width / advance : 1,
              mode: PdfTextRenderingMode.invisible,
            );
          }
        },
      ),
    ));
  }
}
