/// Coverage for the sheet-layout features: header/watermark furniture,
/// flowing block fields, page frame and margin presets, inserted pictures
/// and shapes, the hairline underline, the exam round/term quick chips and
/// the one-time developer-info dialog (plus its settings card).
library;

import 'dart:convert';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:bayan/app.dart';
import 'package:bayan/data/daily_plan_shaped_pdf.dart';
import 'package:bayan/data/local/print_document_exporter.dart';
import 'package:bayan/data/plan_sheet_composer.dart';
import 'package:bayan/data/sheet_insert_painter.dart';
import 'package:bayan/domain/models/question_print_settings.dart';
import 'package:bayan/domain/models/study_plan.dart';
import 'package:bayan/domain/models/sheet_insert.dart';
import 'package:bayan/domain/services/question_print_plan.dart';
import 'package:bayan/presentation/screens/exam_composer_screen.dart';
import 'package:bayan/presentation/screens/settings_screen.dart';
import 'package:bayan/presentation/widgets/underline_rich_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

import 'test_harness.dart';

const DailyPlanEntry _entry = DailyPlanEntry(
  id: 'topic-1',
  dayLabel: 'اليوم الأول',
  dateText: '٢ شعبان ١٤٤٧',
  focus: 'تمهيد وقراءة',
  subject: 'اللغة العربية',
  topicTitle: 'درس المدخل',
  grade: 'الأول',
  specificGoal: 'تمكين الطالب من درس المدخل.',
  warmup: 'التحية والربط بالدرس السابق.',
  content: 'نص الدرس الكامل بدون اختصار.',
  aids: 'الكتاب ، قلم السبورة ، السبورة .',
  homework: 'قراءة الدرس وحفظه.',
);

XmlDocument wordDocument(List<int> bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  return XmlDocument.parse(
      utf8.decode(zip.findFile('word/document.xml')!.content as List<int>));
}

String wordText(XmlDocument doc) =>
    doc.findAllElements('w:t').map((e) => e.innerText).join(' ');

/// Reads one RGBA pixel of a PNG produced by [DailyPlanShapedPdf.rasterizePng]
/// or [renderSheetInsertPng].
Future<(int, int, int)> _pixel(List<int> png, int x, int y) async {
  final codec = await ui.instantiateImageCodec(Uint8List.fromList(png));
  final frame = await codec.getNextFrame();
  final data =
      await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final bytes = data!.buffer.asUint8List();
  final offset = (y * frame.image.width + x) * 4;
  return (bytes[offset], bytes[offset + 1], bytes[offset + 2]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final content = loadTestContentSync();
  late PlanTypeface typeface;

  setUpAll(() async {
    typeface = await DailyPlanShapedPdf.ensureFonts(
        QuestionPrintFont.plex, DiskAssetBundle());
  });

  List<PlanSheetPage> topic(StudyPlanSettings settings,
      {String? teacherName, String? schoolName, DailyPlanEntry entry = _entry}) {
    final pages = PlanSheetComposer.dailyTopic(
      entry: entry,
      settings: settings,
      typeface: typeface,
      teacherName: teacherName,
      schoolName: schoolName,
    );
    addTearDown(() => disposePlanPages(pages));
    return pages;
  }

  PlanSheetRegion region(List<PlanSheetPage> pages, String target) =>
      pages
          .expand((page) => page.regions)
          .firstWhere((r) => r.target == target);

  group('header and watermark furniture (1a)', () {
    test('teacher and school share the top line; watermark spans half the page',
        () {
      final pages = topic(const StudyPlanSettings(),
          teacherName: 'كنان الصائغ', schoolName: 'متوسطة الفراهيدي');
      final lines = pages.single.textLines;
      final teacherLine = lines
          .firstWhere((line) => line.text == 'الأستاذ: كنان الصائغ');
      final schoolLine =
          lines.firstWhere((line) => line.text == 'متوسطة الفراهيدي');
      // Teacher hugs the right edge, school the left edge.
      expect(teacherLine.x + teacherLine.width,
          closeTo(PlanSheetPage.width - 28, 1.5));
      expect(schoolLine.x, closeTo(28, 1.5));
      // Teacher and school share one baseline (same line, both edges).
      expect(teacherLine.baseline, closeTo(schoolLine.baseline, 0.5));
      // Content still fits on a single page and stays below the furniture.
      expect(pages, hasLength(1));
      expect(region(pages, 'sheetTitle').rect.top, greaterThan(28));
      // The warm-up block flows as one «label :- value» paragraph directly
      // under its title instead of a split two-column row.
      expect(
        pages.single.textLines
            .any((line) => line.text.startsWith('التمهيد :-')),
        isTrue,
        reason: 'التمهيد content sits with its label',
      );
    });

    test('a long topic repeats furniture, watermark and footer on every page',
        () async {
      final long = _entry.copyWith(
        content: List<String>.generate(
          120,
          (i) => 'سطر ${i + 1} من نص الدرس الطويل لدفع الورقة إلى صفحة ثانية '
              'مع كلمات كافية لعرض الصفحة الأولى والثانية كاملاً.',
        ).join('\n'),
      );
      final pages = topic(const StudyPlanSettings(),
          teacherName: 'كنان الصائغ', schoolName: 'متوسطة الفراهيدي', entry: long);
      expect(pages.length, greaterThan(1), reason: 'the topic spills pages');
      for (final page in pages) {
        final texts = page.textLines.map((line) => line.text).toList();
        expect(texts, contains('الأستاذ: كنان الصائغ'),
            reason: 'header on page ${page.number}');
        expect(texts, contains('متوسطة الفراهيدي'),
            reason: 'school on page ${page.number}');
        // The footer (rule + «منصة بيان للتعليم» line) is painted into the
        // picture but not recorded in the text layer: probe its rule.
        final png =
            await DailyPlanShapedPdf.rasterizePng(page, scale: 2);
        final (r, _, _) = await _pixel(png, 600, 1597);
        expect(r, lessThan(230),
            reason: 'footer rule on page ${page.number}');
      }
    });

    test('watermark is a diagonal tint covering most of the page',
        () async {
      Future<(Uint8List, int, int)> rgbaOf(List<PlanSheetPage> pages) async {
        final png =
            await DailyPlanShapedPdf.rasterizePng(pages.single, scale: 1);
        final codec = await ui.instantiateImageCodec(png);
        final frame = await codec.getNextFrame();
        final data =
            await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
        return (
          data!.buffer.asUint8List(),
          frame.image.width,
          frame.image.height,
        );
      }

      // Same sheet, same school; only the teacher name (furniture line at
      // the top + watermark in the body) differs.
      final withTeacher = topic(const StudyPlanSettings(),
          teacherName: 'كنان الصائغ', schoolName: 'متوسطة الفراهيدي');
      final withoutTeacher =
          topic(const StudyPlanSettings(), schoolName: 'متوسطة الفراهيدي');
      final (a, width, height) = await rgbaOf(withTeacher);
      final (b, widthB, heightB) = await rgbaOf(withoutTeacher);
      expect((widthB, heightB), (width, height),
          reason: 'identical layout both sides');
      // Central band only: excludes the top furniture and the footer.
      final fromY = (height * 0.2).round();
      final toY = (height * 0.8).round();
      var hits = 0;
      var minX = width, maxX = 0, minY = height, maxY = 0;
      for (var y = fromY; y < toY; y++) {
        for (var x = 0; x < width; x++) {
          final i = (y * width + x) * 4;
          if ((a[i] - b[i]).abs() > 8 ||
              (a[i + 1] - b[i + 1]).abs() > 8 ||
              (a[i + 2] - b[i + 2]).abs() > 8) {
            hits++;
            if (x < minX) minX = x;
            if (x > maxX) maxX = x;
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
          }
        }
      }
      expect(hits, greaterThan(300), reason: 'watermark ink is present');
      // A rotated 50%-wide line still spans a large box on both axes (its
      // baseline projection alone is ~0.29 of each page dimension); a flat
      // horizontal watermark would stay within ~10% of the page height.
      expect(maxY - minY, greaterThan(height * 0.25),
          reason: 'diagonal vertical span');
      expect(maxX - minX, greaterThan(width * 0.30),
          reason: 'diagonal horizontal span');
    });

    test('switching the watermark off removes only its layer', () async {
      Future<(Uint8List, int, int)> rgbaOf(List<PlanSheetPage> pages) async {
        final png =
            await DailyPlanShapedPdf.rasterizePng(pages.single, scale: 1);
        final codec = await ui.instantiateImageCodec(png);
        final frame = await codec.getNextFrame();
        final data =
            await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
        return (
          data!.buffer.asUint8List(),
          frame.image.width,
          frame.image.height,
        );
      }

      // Identical sheet on both sides — same teacher, same school, same
      // layout — so every central-band difference is the watermark layer
      // itself (a no-op toggle would show zero hits and fail here).
      final on = topic(const StudyPlanSettings(showWatermark: true),
          teacherName: 'كنان الصائغ', schoolName: 'متوسطة الفراهيدي');
      final off = topic(const StudyPlanSettings(showWatermark: false),
          teacherName: 'كنان الصائغ', schoolName: 'متوسطة الفراهيدي');
      final (a, width, height) = await rgbaOf(on);
      final (b, widthB, heightB) = await rgbaOf(off);
      expect((widthB, heightB), (width, height),
          reason: 'identical layout both sides');
      // Central band only: excludes the top furniture and the footer.
      final fromY = (height * 0.2).round();
      final toY = (height * 0.8).round();
      var hits = 0;
      for (var y = fromY; y < toY; y++) {
        for (var x = 0; x < width; x++) {
          final i = (y * width + x) * 4;
          if ((a[i] - b[i]).abs() > 8 ||
              (a[i + 1] - b[i + 1]).abs() > 8 ||
              (a[i + 2] - b[i + 2]).abs() > 8) {
            hits++;
          }
        }
      }
      expect(hits, greaterThan(300),
          reason: 'the toggle really paints the watermark');
    });

    test('blank names keep the classic layout byte-for-byte', () {
      final pages = topic(const StudyPlanSettings());
      expect(
        pages.single.textLines.map((line) => line.text),
        isNot(contains('الأستاذ: ')),
      );
      expect(region(pages, 'sheetTitle').rect.top, closeTo(28, 0.01));
      expect(pages.single.regions.first.rect.top, closeTo(28, 0.01));
    });
  });

  group('margin presets and page frame (2a/2b)', () {
    test('auto keeps 28pt; the fixed presets move the content edge', () {
      const cases = <SheetMarginPreset, double>{
        SheetMarginPreset.auto: 28,
        SheetMarginPreset.tight: 16,
        SheetMarginPreset.moderate: 36,
        SheetMarginPreset.normal: 44,
      };
      cases.forEach((preset, expected) {
        final pages = topic(StudyPlanSettings(marginPreset: preset));
        expect(region(pages, 'sheetTitle').rect.top, closeTo(expected, 0.01),
            reason: preset.name);
        expect(
          pages.single.regions.every(
              (r) => r.rect.left >= expected - 0.01 &&
                  r.rect.right <= PlanSheetPage.width - expected + 0.01),
          isTrue,
          reason: '${preset.name} keeps content inside the margin',
        );
      });
    });

    test('the hairline frame is drawn along the margins', () async {
      Future<bool> frameHasInk(StudyPlanSettings settings) async {
        final pages = topic(settings);
        final png = await DailyPlanShapedPdf.rasterizePng(pages.single,
            scale: 2);
        // Left frame line sits at margin−16 = 12pt → device x=24; the stroke
        // covers most of device column 24 at 0.75pt/2×.
        final (r, _, _) = await _pixel(png, 24, 800);
        return r < 230;
      }

      expect(
          await frameHasInk(
              const StudyPlanSettings(frameStyle: SheetFrameStyle.solid)),
          isTrue);
      expect(await frameHasInk(const StudyPlanSettings()), isFalse);
    });
  });

  group('inserted shapes and pictures (2c)', () {
    test('settings JSON round-trips frame, margin, watermark and inserts',
        () {
      const settings = StudyPlanSettings(
        frameStyle: SheetFrameStyle.solid,
        marginPreset: SheetMarginPreset.tight,
        showWatermark: false,
        inserts: <SheetInsert>[
          SheetInsert(
            id: 'shape_1',
            kind: SheetInsertKind.shape,
            shape: SheetShape.flowDecision,
            widthPt: 120,
            heightPt: 70,
            x: 40,
            y: 620,
          ),
          SheetInsert(
            id: 'img_1',
            kind: SheetInsertKind.image,
            imagePath: '/tmp/pic.png',
          ),
        ],
      );
      final restored = StudyPlanSettings.fromJson(settings.toJson());
      expect(restored.frameStyle, SheetFrameStyle.solid);
      expect(restored.marginPreset, SheetMarginPreset.tight);
      expect(restored.showWatermark, isFalse);
      expect(restored.inserts, hasLength(2));
      expect(restored.inserts.first.shape, SheetShape.flowDecision);
      expect(restored.inserts.first.x, 40);
      expect(restored.inserts.first.y, 620);
      expect(restored.inserts.last.imagePath, '/tmp/pic.png');
      expect(restored, settings);
    });

    test('every palette shape rasterizes to a non-empty PNG', () async {
      for (final shape in SheetShape.values) {
        final insert = SheetInsert(
          id: 'shape_${shape.name}',
          kind: SheetInsertKind.shape,
          shape: shape,
          widthPt: 160,
          heightPt: 64,
        );
        final png = await renderSheetInsertPng(insert);
        expect(String.fromCharCodes(png.take(8)),
            startsWith('\x89PNG'),
            reason: shape.name);
        expect(png.length, greaterThan(80), reason: shape.name);
      }
    });

    test('a rectangle outline and a line land ink on their strokes', () async {
      final rectPng = await renderSheetInsertPng(const SheetInsert(
        id: 'r',
        kind: SheetInsertKind.shape,
        shape: SheetShape.rectangle,
        widthPt: 160,
        heightPt: 64,
      ));
      // 2× scale: the outline passes through the origin corner.
      final (r1, _, _) = await _pixel(rectPng, 0, 0);
      expect(r1, lessThan(160), reason: 'corner stroke');

      final linePng = await renderSheetInsertPng(const SheetInsert(
        id: 'l',
        kind: SheetInsertKind.shape,
        shape: SheetShape.line,
        widthPt: 160,
        heightPt: 40,
      ));
      // 2× scale: the centre line sits at device y≈40.
      final (r2, _, _) = await _pixel(linePng, 160, 40);
      expect(r2, lessThan(160), reason: 'centre stroke');
    });

    test('a topic with inserts still composes on a single page', () {
      final pages = topic(const StudyPlanSettings(
        inserts: <SheetInsert>[
          SheetInsert(
            id: 'img_missing',
            kind: SheetInsertKind.image,
            imagePath: '/nonexistent/missing.png',
            widthPt: 140,
            heightPt: 80,
          ),
          SheetInsert(
            id: 'shape_line',
            kind: SheetInsertKind.shape,
            shape: SheetShape.arrowDown,
            widthPt: 120,
            heightPt: 50,
          ),
        ],
      ));
      expect(pages, hasLength(1));
      // Flow inserts report their drawn boxes for the viewer's hit-testing.
      expect(pages.single.inserts.map((entry) => entry.$1),
          containsAll(<String>['img_missing', 'shape_line']));
    });
  });

  group('exam display fixes (3a/3c)', () {
    testWidgets('underline renders at hairline thickness', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(body: UnderlineRichText('نَصّ _متسطر_ هنا')),
      ));
      final text = tester.widget<Text>(find.byType(Text));
      final root = text.textSpan! as TextSpan;
      final underlined = root.children!.whereType<TextSpan>().firstWhere(
          (span) => span.style?.decoration == TextDecoration.underline);
      expect(underlined.style!.decorationThickness, 1.0);
      expect(underlined.style!.fontWeight, FontWeight.w700);
    });

    testWidgets('round/term quick chips rewrite the free-text field',
        (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final state = createTestAppState();
      await tester.pumpWidget(DefaultAssetBundle(
        bundle: DiskAssetBundle(),
        child: BayanApp(state: state),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.push(MaterialPageRoute<void>(
          builder: (_) => const ExamComposerScreen()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      TextField roundField() => tester
          .widgetList<TextField>(find.byType(TextField))
          .firstWhere((field) => field.decoration?.labelText == 'الدور / الفصل');

      // The editor list is long: scroll every scrollable until the quick
      // choice chips enter the tree.
      final second = find.widgetWithText(ChoiceChip, 'الدور الثاني');
      for (var i = 0; i < 40 && !tester.any(second); i++) {
        final scrollables = find.byType(Scrollable);
        final count = scrollables.evaluate().length;
        for (var index = 0; index < count && !tester.any(second); index++) {
          await tester.drag(scrollables.at(index), const Offset(0, -450));
          await tester.pump(const Duration(milliseconds: 20));
        }
      }
      expect(tester.any(second), isTrue, reason: 'round chips are reachable');

      // Tap «الدور الثاني»: the field takes the value and the chip selects.
      await tester.ensureVisible(second);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(second);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(roundField().controller!.text, 'الدور الثاني');
      expect(
        tester
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .where((chip) => chip.selected)
            .map((chip) => (chip.label as Text).data),
        contains('الدور الثاني'),
      );

      // The field stays editable for any custom value.
      final field = roundField();
      field.controller!.text = 'الفصل الأول';
      field.onChanged?.call('الفصل الأول');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .where((chip) => chip.selected)
            .map((chip) => (chip.label as Text).data),
        contains('الفصل الأول'),
      );
    });
  });

  group('developer info (4)', () {
    testWidgets('dialog appears once and the settings card repeats it',
        (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final state = createTestAppState(developerInfoSeen: false);
      await tester.pumpWidget(DefaultAssetBundle(
        bundle: DiskAssetBundle(),
        child: BayanApp(state: state),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('البيانات الشخصية للمطور'), findsOneWidget);
      expect(find.text('من يقف خلف التطبيق، وكيف تصل إليه.'), findsOneWidget);
      expect(find.text('كنان الصائغ'), findsOneWidget);
      expect(find.text('Kinan Al-Sayegh'), findsOneWidget);
      expect(find.text('التطبيق مدفوع . نسخة مستقرة'), findsOneWidget);
      expect(find.text('للتواصل لتقديم اي ملاحظة'), findsOneWidget);
      expect(find.text('مراسلة المطور'), findsOneWidget);
      expect(find.text('محادثة مباشرة'), findsOneWidget);
      expect(find.text('Telegram'), findsOneWidget);
      expect(find.text('قناة تيليجرام'), findsOneWidget);
      // The URLs stay hidden inside the icons.
      expect(find.text('https://t.me/kinanmjeed'), findsNothing);
      expect(find.text('https://t.me/techtouch7'), findsNothing);
      // The two link tiles sit side by side on the very same line (the
      // Row centre-aligns them, so their tops can differ with the
      // Arabic/Latin title metrics — the centres must not).
      final linkA = tester.getRect(find.byKey(
          const ValueKey<String>('developer-info-telegram-kinanmjeed')));
      final linkB = tester.getRect(find.byKey(
          const ValueKey<String>('developer-info-telegram-techtouch7')));
      expect(linkA.center.dy, closeTo(linkB.center.dy, 1.0),
          reason: 'both links share one line');
      expect((linkA.center.dx - linkB.center.dx).abs(), greaterThan(40),
          reason: 'the links sit side by side');

      await tester.tap(find.byKey(
          const ValueKey<String>('developer-info-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(state.progress.developerInfoSeen, isTrue);

      // The same state never shows the dialog again.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(DefaultAssetBundle(
        bundle: DiskAssetBundle(),
        child: BayanApp(state: state),
      ));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey<String>('developer-info-dialog')),
          findsNothing);

      // The settings screen ends with the duplicated credits card.
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      nav.push(MaterialPageRoute<void>(
          builder: (_) => const SettingsScreen()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      final card = find.byKey(const ValueKey<String>('developer-info-panel'));
      for (var i = 0; i < 40 && !tester.any(card); i++) {
        final scrollables = find.byType(Scrollable);
        final count = scrollables.evaluate().length;
        for (var index = 0; index < count && !tester.any(card); index++) {
          await tester.drag(scrollables.at(index), const Offset(0, -500));
          await tester.pump(const Duration(milliseconds: 20));
        }
      }
      expect(tester.any(card), isTrue, reason: 'settings card is reachable');
      expect(find.text('البيانات الشخصية للمطور'), findsOneWidget);
      expect(find.text('كنان الصائغ'), findsOneWidget);
      expect(find.text('مراسلة المطور'), findsOneWidget);
      expect(find.text('قناة تيليجرام'), findsOneWidget);
      expect(find.text('https://t.me/kinanmjeed'), findsNothing);
    });
  });

  group('Word exports (2a/2b/2c)', () {
    test('plan Word carries frame, tight margin and the furniture line',
        () async {
      const framed = StudyPlans(
        annualRows: <AnnualPlanRow>[],
        dailyEntries: <DailyPlanEntry>[_entry],
        settings: StudyPlanSettings(
          frameStyle: SheetFrameStyle.solid,
          marginPreset: SheetMarginPreset.tight,
        ),
      );
      final doc = wordDocument(await PrintDocumentExporter.plan(
        framed,
        StudyPlanMode.daily,
        teacherName: 'كنان الصائغ',
        schoolName: 'متوسطة الفراهيدي',
        bundle: DiskAssetBundle(),
      ));
      final sectPr = doc.findAllElements('w:sectPr').single;
      final borders = sectPr.findAllElements('w:pgBorders').single;
      expect(borders.findElements('w:top').single.getAttribute('w:val'),
          'single');
      final pgMar = sectPr.findAllElements('w:pgMar').single;
      expect(pgMar.getAttribute('w:top'), '320'); // 16pt × 20
      expect(pgMar.getAttribute('w:left'), '320');
      final body = wordText(doc);
      expect(body, contains('كنان الصائغ'));
      expect(body, contains('متوسطة الفراهيدي'));

      // Defaults: no frame, classic 720twips margin, no furniture.
      final plain = wordDocument(await PrintDocumentExporter.plan(
        const StudyPlans(
          annualRows: <AnnualPlanRow>[],
          dailyEntries: <DailyPlanEntry>[_entry],
          settings: StudyPlanSettings(),
        ),
        StudyPlanMode.daily,
        bundle: DiskAssetBundle(),
      ));
      final plainSect = plain.findAllElements('w:sectPr').single;
      expect(plainSect.findAllElements('w:pgBorders'), isEmpty);
      expect(
          plainSect
              .findAllElements('w:pgMar')
              .single
              .getAttribute('w:top'),
          '720');
      expect(wordText(plain), isNot(contains('كنان الصائغ')));
    });

    test('summary Word embeds inserted shapes as pictures', () async {
      final units =
          content.library.units.where((u) => u.questions.isNotEmpty).toList();
      final ids = <String>{units.first.id};
      final summary = StudentSummaryPlan.fromSelection(
        units,
        ids,
        lessons: content.library.lessons,
        settings: const QuestionPrintSettings(
          frameStyle: SheetFrameStyle.solid,
          marginPreset: SheetMarginPreset.moderate,
          inserts: <SheetInsert>[
            SheetInsert(
              id: 'shape_rect',
              kind: SheetInsertKind.shape,
              shape: SheetShape.rectangle,
              widthPt: 140,
              heightPt: 60,
            ),
          ],
        ),
      );
      final bytes =
          await PrintDocumentExporter.summary(summary, 'الأول', bundle: DiskAssetBundle());
      final zip = ZipDecoder().decodeBytes(bytes);
      expect(zip.findFile('word/media/image1.png'), isNotNull);
      final doc = wordDocument(bytes);
      expect(wordText(doc), contains('ملخص للطالب'));
      expect(doc.findAllElements('w:drawing'), isNotEmpty);
      expect(
          doc.findAllElements('w:sectPr').single.findAllElements('w:pgBorders'),
          hasLength(1));
      expect(
          doc.findAllElements('w:sectPr')
              .single
              .findAllElements('w:pgMar')
              .single
              .getAttribute('w:top'),
          '720'); // معتدل = 36pt = the classic Word margin
    });
  });
}
