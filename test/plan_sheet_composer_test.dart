import 'package:bayan/data/daily_plan_shaped_pdf.dart';
import 'package:bayan/data/plan_sheet_composer.dart';
import 'package:bayan/domain/models/annual_plan_table.dart';
import 'package:bayan/domain/models/question_print_settings.dart';
import 'package:bayan/domain/models/sheet_insert.dart';
import 'package:bayan/domain/models/study_plan.dart';
import 'package:bayan/presentation/widgets/plan_page_viewer.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final content = loadTestContentSync();
  final annualRows = buildDefaultAnnualPlan(content.library);
  late PlanTypeface typeface;

  setUpAll(() async {
    typeface = await DailyPlanShapedPdf.ensureFonts(QuestionPrintFont.plex, DiskAssetBundle());
  });

  List<PlanSheetPage> topic(StudyPlanSettings settings, [DailyPlanEntry entry = _entry]) {
    final pages = PlanSheetComposer.dailyTopic(entry: entry, settings: settings, typeface: typeface);
    addTearDown(() => disposePlanPages(pages));
    return pages;
  }

  List<PlanSheetPage> annual(StudyPlanSettings settings) {
    final pages = PlanSheetComposer.annual(
      plans: StudyPlans(annualRows: annualRows, dailyEntries: const <DailyPlanEntry>[], settings: settings),
      typeface: typeface,
    );
    addTearDown(() => disposePlanPages(pages));
    return pages;
  }

  PlanSheetRegion region(List<PlanSheetPage> pages, String target) =>
      pages.expand((page) => page.regions).firstWhere((region) => region.target == target);

  group('StudyPlanSettings', () {
    test('row spacing round-trips, clamps and validates', () {
      const settings = StudyPlanSettings(rowSpacing: 9.5, lineSpacing: 2, headingFontSize: 18);
      final restored = StudyPlanSettings.fromJson(settings.toJson());
      expect(restored, settings);
      expect(restored.rowSpacing, 9.5);
      expect(StudyPlanSettings.fromJson(const <String, dynamic>{'rowSpacing': 99}).rowSpacing,
          StudyPlanSettings.maxRowSpacing);
      expect(StudyPlanSettings.fromJson(const <String, dynamic>{}).rowSpacing,
          StudyPlanSettings.defaultRowSpacing);
      expect(const StudyPlanSettings(rowSpacing: 17).isValid, isFalse);
      expect(const StudyPlanSettings(rowSpacing: -1).isValid, isFalse);
      expect(const StudyPlanSettings(rowSpacing: 16).isValid, isTrue);
    });

    test('resetTypography keeps the font and columns', () {
      const settings = StudyPlanSettings(
        font: QuestionPrintFont.amiri,
        bodyFontSize: 16,
        headingFontSize: 19,
        lineSpacing: 6,
        rowSpacing: 12,
        visibleAnnualColumns: <String>{'unit'},
      );
      final reset = settings.resetTypography();
      expect(reset.font, QuestionPrintFont.amiri);
      expect(reset.visibleAnnualColumns, <String>{'unit'});
      expect(reset.bodyFontSize, const StudyPlanSettings().bodyFontSize);
      expect(reset.rowSpacing, StudyPlanSettings.defaultRowSpacing);
    });
  });

  group('AnnualPlanTable', () {
    test('groups sections, numbers rows sequentially and totals the plan', () {
      final table = AnnualPlanTable.fromPlans(
        StudyPlans(annualRows: annualRows, dailyEntries: const <DailyPlanEntry>[]),
      );
      expect(table.rowCount, annualRows.length);
      expect(table.sections.map((s) => s.label), <String>[
        'الجزء الأول (الفصل الدراسي الأول)',
        'الجزء الثاني (الفصل الدراسي الثاني)',
      ]);
      expect(table.sections.map((s) => s.lessonCount), <int>[62, 56]);
      expect(table.sections.expand((s) => s.rows).map((r) => r.index),
          List<int>.generate(annualRows.length, (i) => i + 1));
      // The guide's semester-table columns, in its order.
      expect(table.columns.map((c) => c.label),
          <String>['الوحدة', 'الدرس', 'الموضوع', 'عدد الدروس', 'الأسبوع']);
      expect(table.totalLessons, 118);
      expect(table.summary, 'المجموع: ١١٨ درساً  •  الوحدات: ١٩');
    });

    test('gives every lesson its own line under a spanning unit cell', () {
      final table = AnnualPlanTable.fromPlans(
        StudyPlans(annualRows: annualRows, dailyEntries: const <DailyPlanEntry>[]),
      );
      final first = table.sections.first.rows.first;
      expect(first.lines, hasLength(4));
      expect(first.lines.map((line) => line[0].text).toSet(), <String>{annualRows.first.unitLabel});
      expect(first.lines.every((line) => line[0].spansLines), isTrue);
      expect(first.lines.map((line) => line[1].text), annualRows.first.lessons.map((l) => l.lesson));
      expect(first.lines.map((line) => line[3].displayText),
          <String>['درسان', 'درسان', 'درسان', 'درسان']);
      // The week is blank for the teacher, not a dash.
      expect(first.lines.map((line) => line[4].displayText).toSet(), <String>{''});
      expect(table.sections.expand((s) => s.rows).expand((r) => r.lines), hasLength(
          annualRows.fold<int>(0, (sum, r) => sum + r.lessons.length)));
    });

    test('obeys the visible columns', () {
      final table = AnnualPlanTable.fromPlans(StudyPlans(
        annualRows: annualRows,
        dailyEntries: const <DailyPlanEntry>[],
        settings: const StudyPlanSettings(visibleAnnualColumns: <String>{'unit', 'count'}),
      ));
      expect(table.columns.map((c) => c.id), <String>['unit', 'count']);
      expect(table.sections.first.rows.first.lines.first, hasLength(2));

      // Without a lesson column each unit is a single line.
      final unitsOnly = AnnualPlanTable.fromPlans(StudyPlans(
        annualRows: annualRows,
        dailyEntries: const <DailyPlanEntry>[],
        settings: const StudyPlanSettings(visibleAnnualColumns: <String>{'index', 'unit', 'pages'}),
      ));
      expect(unitsOnly.sections.expand((s) => s.rows).every((r) => r.lines.length == 1), isTrue);
    });
  });

  group('daily topic pages', () {
    test('are A4 with editable regions for every visible field', () {
      final pages = topic(const StudyPlanSettings());
      expect(pages, hasLength(1));
      expect(PlanSheetPage.width, closeTo(595.28, 0.01));
      expect(PlanSheetPage.height, closeTo(841.89, 0.01));
      final targets = pages.single.regions.map((r) => r.target).toSet();
      expect(targets, containsAll(<String>[
        'sheetTitle', 'dayLabel', 'subject', 'topicTitle', 'grade',
        'generalGoals', 'specificGoal', 'warmup', 'displayHeading', 'content', 'aids', 'homework',
      ]));
      for (final r in pages.single.regions) {
        expect(Offset.zero & const Size(595.28, 841.89), _contains(r.rect));
      }
    });

    test('follow body size, line spacing and row spacing exactly', () {
      // The warm-up block is a bordered box: its region carries the text
      // plus the container's inner padding on both sides.
      final base = region(topic(const StudyPlanSettings(bodyFontSize: 11, lineSpacing: 0)), 'warmup');
      final larger = region(topic(const StudyPlanSettings(bodyFontSize: 16, lineSpacing: 0)), 'warmup');
      expect(base.rect.height,
          closeTo(11 * 1.2 + 2 * PlanSheetComposer.boxPadding, 0.5));
      expect(larger.rect.height,
          closeTo(16 * 1.2 + 2 * PlanSheetComposer.boxPadding, 0.5));
      final spaced = region(topic(const StudyPlanSettings(bodyFontSize: 11, lineSpacing: 6)), 'warmup');
      expect(spaced.rect.height,
          closeTo(11 * 1.2 + 6 + 2 * PlanSheetComposer.boxPadding, 0.5));

      final tight = topic(const StudyPlanSettings(rowSpacing: 0));
      final loose = topic(const StudyPlanSettings(rowSpacing: 12));
      final gapTight = region(tight, 'warmup').rect.top - region(tight, 'specificGoal').rect.bottom;
      final gapLoose = region(loose, 'warmup').rect.top - region(loose, 'specificGoal').rect.bottom;
      expect(gapTight, closeTo(0, 0.01));
      expect(gapLoose, closeTo(12, 0.01));
    });

    test('specific goal and warmup respect rendered line limits without mutating source', () {
      final longText = List<String>.filled(80, 'نص طويل لاختبار التفاف السطور.').join(' ');
      final entry = _entry.copyWith(specificGoal: longText, warmup: longText);
      final pages = topic(const StudyPlanSettings(), entry);
      expect(pages, hasLength(1));
      final goalRegion = region(pages, 'specificGoal');
      final warmupRegion = region(pages, 'warmup');
      const settings = StudyPlanSettings();
      final lineHeight = settings.bodyFontSize * 1.2 + settings.lineSpacing;
      expect(goalRegion.rect.height,
          lessThanOrEqualTo(2 * lineHeight + 2 * PlanSheetComposer.boxPadding + 0.1));
      expect(warmupRegion.rect.height,
          lessThanOrEqualTo(3 * lineHeight + 2 * PlanSheetComposer.boxPadding + 0.1));
      expect(entry.specificGoal, longText);
      expect(entry.warmup, longText);
    });

    test('page-two content leaves room for closing fields without a sparse third page', () {
      final long = List<String>.filled(100, 'سطر طويل من نص الدرس الكامل.').join('\n');
      final entry = _entry.copyWith(
        content: long,
        aids: 'الكتاب والسبورة.',
        homework: 'مراجعة الدرس.',
        notes: 'ملاحظة ختامية.',
      );
      final pages = topic(const StudyPlanSettings(), entry);
      expect(pages, hasLength(2));
      for (final target in ['content', 'aids', 'homework', 'notes']) {
        expect(pages.any((page) => page.regions.any((item) => item.target == target)), isTrue,
            reason: '$target must remain visible');
      }
      expect(pages.skip(2).isEmpty, isTrue);
    });

    test('long content continues on further A4 pages with continuing numbers', () {
      final long = List<String>.filled(140, 'سطر طويل من نص الدرس الكامل.').join('\n');
      final pages = PlanSheetComposer.dailyTopic(
        entry: _entry.copyWith(content: long),
        settings: const StudyPlanSettings(),
        typeface: typeface,
        firstPageNumber: 3,
      );
      addTearDown(() => disposePlanPages(pages));
      expect(pages.length, greaterThan(1));
      expect(pages.map((p) => p.number), List<int>.generate(pages.length, (i) => i + 3));
      expect(pages.where((p) => p.regions.any((r) => r.target == 'content')).length, greaterThan(1));
    });

    test('a page whose content continues is filled to the bottom, without balancing', () {
      const settings = StudyPlanSettings();
      final long = List<String>.filled(60, 'سطر من نص الدرس الكامل.').join('\n');
      final pages = topic(settings, _entry.copyWith(content: long));
      expect(pages.length, greaterThan(1));
      final firstContent = pages.first.regions.lastWhere((r) => r.target == 'content');
      const bottom = 841.89 - 28 - 24;
      final line = settings.bodyFontSize * 1.2 + settings.lineSpacing;
      // At most one carried widow line may be missing from a full page.
      expect(firstContent.rect.bottom, greaterThan(bottom - 2 * line - 0.5));
      expect(pages.last.regions.where((r) => r.target == 'content'), isNotEmpty);
    });

    test('the closing fields never sit alone on a nearly empty last page', () {
      for (final count in <int>[24, 28, 32, 36, 40, 44]) {
        final long = List<String>.filled(count, 'سطر من نص الدرس الكامل.').join('\n');
        final pages = topic(const StudyPlanSettings(), _entry.copyWith(content: long));
        if (pages.length < 2) continue;
        final regions = pages.last.regions;
        final top = regions.map((r) => r.rect.top).reduce((a, b) => a < b ? a : b);
        final bottom = regions.map((r) => r.rect.bottom).reduce((a, b) => a > b ? a : b);
        const capacity = 841.89 - 28 - 24 - 28;
        expect(bottom - top, greaterThan(capacity * 0.2 - 20), reason: '$count lines');
      }
    });
  });

  group('annual pages', () {
    test('every row is editable and the header repeats on each page', () {
      final pages = annual(const StudyPlanSettings());
      final rows = pages.expand((p) => p.regions).map((r) => r.annualRowId).whereType<String>().toSet();
      expect(rows, annualRows.map((r) => r.id).toSet());
      for (final page in pages) {
        expect(page.textLines.any((line) => line.text.contains(AnnualPlanTable.title)), isTrue);
      }
    });

    test('row spacing and font sizes change the table geometry', () {
      double rowHeight(StudyPlanSettings settings) {
        final pages = annual(settings);
        return region(pages, PlanSheetRegion.annualTarget(annualRows[1].id)).rect.height;
      }

      // Every lesson line of the unit is padded by the row spacing.
      final lines = annualRows[1].lessons.length;
      final base = rowHeight(const StudyPlanSettings(rowSpacing: 2));
      expect(rowHeight(const StudyPlanSettings(rowSpacing: 10)), closeTo(base + 16 * lines, 0.5));
      expect(rowHeight(const StudyPlanSettings(rowSpacing: 2, bodyFontSize: 16)), greaterThan(base));
      expect(annual(const StudyPlanSettings(rowSpacing: 16, bodyFontSize: 16)).length,
          greaterThan(annual(const StudyPlanSettings(rowSpacing: 0, bodyFontSize: 9)).length));
    });

    test('compact columns are as narrow as their text and notes are gone', () {
      final page = annual(const StudyPlanSettings()).first;
      double centre(String label) {
        final line = page.textLines.firstWhere((l) => l.text.trim() == label);
        return line.x + line.width / 2;
      }

      // Adjacent centres are half the sum of the two column widths.
      final compactPair = (centre('عدد الدروس') - centre('الأسبوع')).abs();
      final textPair = (centre('الدرس') - centre('الموضوع')).abs();
      expect(compactPair, lessThan(textPair));
      expect(compactPair, lessThan(75));
      expect(page.textLines.any((l) => l.text.contains('ملاحظات')), isFalse);
    });

    test('rejects invalid settings', () {
      expect(() => annual(const StudyPlanSettings(rowSpacing: 40)), throwsArgumentError);
    });
  });

  group('PlanPageViewer', () {
    Future<List<PlanSheetPage>> pump(WidgetTester tester, PlanViewerController controller,
        {ValueChanged<PlanSheetRegion>? onTap,
        StudyPlanSettings settings = const StudyPlanSettings(),
        void Function(String id, int pageIndex, Rect rect)? onInsertChanged,
        VoidCallback? onInsertDragEnd,
        ValueChanged<String>? onInsertDelete,
        void Function(String id, SheetShape shape)? onInsertShapeChanged}) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final pages = topic(settings);
      await tester.pumpWidget(MaterialApp(
        // The app runs right-to-left; the selection toolbar's row order
        // (change-shape first = rightmost) is part of what we assert.
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child!,
        ),
        home: Scaffold(
          body: PlanPageViewer(
            pages: pages,
            controller: controller,
            onRegionTap: onTap,
            onInsertChanged: onInsertChanged,
            onInsertDragEnd: onInsertDragEnd,
            inserts: settings.inserts,
            onInsertDelete: onInsertDelete,
            onInsertShapeChanged: onInsertShapeChanged,
          ),
        ),
      ));
      await tester.pump();
      return pages;
    }

    /// Taps the middle of a drawn insert the way a teacher would.
    Future<void> tapInsert(WidgetTester tester, PlanViewerController controller,
        Rect rect) async {
      final scale = controller.zoom * PlanViewerController.actualSizeScale;
      final scene =
          rect.center + const Offset(PlanPageViewer.padding, PlanPageViewer.padding);
      // A single page shorter than the viewport is centred vertically.
      final contentHeight = (PlanSheetPage.height + 2 * PlanPageViewer.padding) * scale;
      await tester.tapAt(scene * scale + Offset(0, (800 - contentHeight) / 2));
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('opens at fit width and zooms with buttons, pinch and Ctrl+wheel',
        (WidgetTester tester) async {
      final controller = PlanViewerController();
      addTearDown(controller.dispose);
      await pump(tester, controller);
      final fit = controller.zoom;
      expect(fit * PlanViewerController.actualSizeScale, closeTo(400 / (595.28 + 32), 0.01));

      controller.zoomIn();
      await tester.pumpAndSettle();
      expect(controller.zoom, closeTo(fit * 1.25, 0.001));
      controller.zoomOut();
      await tester.pumpAndSettle();
      expect(controller.zoom, closeTo(fit, 0.001));

      // Pinch out with two fingers.
      final center = tester.getCenter(find.byType(PlanPageViewer));
      final a = await tester.startGesture(center - const Offset(40, 0));
      final b = await tester.startGesture(center + const Offset(40, 0));
      await tester.pump();
      for (var i = 0; i < 12; i++) {
        await a.moveBy(const Offset(-5, 0));
        await b.moveBy(const Offset(5, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await tester.pumpAndSettle();
      expect(controller.zoom, greaterThan(fit * 1.5));

      // A plain wheel scrolls; Ctrl + wheel zooms around the pointer.
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      final zoomed = controller.zoom;
      await tester.sendEventToBinding(pointer.hover(center));
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
      await tester.pump();
      expect(controller.zoom, zoomed);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pump();
      expect(controller.zoom, greaterThan(zoomed));

      controller.fitWidth();
      await tester.pumpAndSettle();
      expect(controller.zoom, closeTo(fit, 0.001));
    });

    testWidgets('tapping a field on the page reports its region', (WidgetTester tester) async {
      final controller = PlanViewerController();
      addTearDown(controller.dispose);
      PlanSheetRegion? tapped;
      final pages = await pump(tester, controller, onTap: (region) => tapped = region);
      final scale = controller.zoom * PlanViewerController.actualSizeScale;
      final target = region(pages, 'warmup');
      final scene = target.rect.center + const Offset(PlanPageViewer.padding, PlanPageViewer.padding);
      // A single page shorter than the viewport is centred vertically.
      final contentHeight = (PlanSheetPage.height + 2 * PlanPageViewer.padding) * scale;
      await tester.tapAt(scene * scale + Offset(0, (800 - contentHeight) / 2));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tapped?.target, 'warmup');
    });

    testWidgets('drags a positioned insert and commits on release',
        (WidgetTester tester) async {
      final controller = PlanViewerController();
      addTearDown(controller.dispose);
      String? changedId;
      Rect? reported;
      var ended = false;
      const insert = SheetInsert(
        id: 'shape_drag',
        kind: SheetInsertKind.shape,
        shape: SheetShape.rectangle,
        widthPt: 120,
        heightPt: 50,
        x: 64,
        y: 700,
        page: 0,
      );
      final pages = await pump(
        tester,
        controller,
        settings: const StudyPlanSettings(inserts: <SheetInsert>[insert]),
        onInsertChanged: (String id, int pageIndex, Rect rect) {
          changedId = id;
          reported = rect;
        },
        onInsertDragEnd: () => ended = true,
      );
      final rect = pages.single.inserts.single.$2;
      final scale = controller.zoom * PlanViewerController.actualSizeScale;
      final scene =
          rect.center + const Offset(PlanPageViewer.padding, PlanPageViewer.padding);
      // A single page shorter than the viewport is centred vertically
      // (same math as the region tap above; fit-width leaves dx at zero).
      final contentHeight = (PlanSheetPage.height + 2 * PlanPageViewer.padding) * scale;
      final local = scene * scale + Offset(0, (800 - contentHeight) / 2);

      final gesture = await tester.startGesture(local);
      await tester.pump();
      // Several small moves: robust against the recognizer's initial slop.
      for (var i = 0; i < 6; i++) {
        await gesture.moveBy(const Offset(8, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up();
      await tester.pump();

      expect(changedId, 'shape_drag');
      expect(reported, isNotNull);
      expect(reported!.left, greaterThan(rect.left),
          reason: 'the element followed the drag to the right');
      expect(reported!.top, closeTo(rect.top, 0.01),
          reason: 'a horizontal drag keeps the vertical position');
      expect(ended, isTrue, reason: 'the release commits the new geometry');
    });

    testWidgets(
        'tapping an insert opens its toolbar: change-shape on the right, '
        'delete next to it, and the field stays closed',
        (WidgetTester tester) async {
      final controller = PlanViewerController();
      addTearDown(controller.dispose);
      PlanSheetRegion? tapped;
      String? deleted;
      String? changedId;
      SheetShape? changedShape;
      const insert = SheetInsert(
        id: 'shape_menu',
        kind: SheetInsertKind.shape,
        shape: SheetShape.rectangle,
        widthPt: 120,
        heightPt: 50,
        x: 64,
        y: 700,
        page: 0,
      );
      final pages = await pump(
        tester,
        controller,
        onTap: (region) => tapped = region,
        settings: const StudyPlanSettings(inserts: <SheetInsert>[insert]),
        onInsertChanged: (String id, int i, Rect rect) => changedId = id,
        onInsertDelete: (id) => deleted = id,
        onInsertShapeChanged: (id, shape) {
          changedId = id;
          changedShape = shape;
        },
      );
      await tapInsert(tester, controller, pages.single.inserts.single.$2);

      expect(tapped, isNull, reason: 'the insert is the target, not the field');
      final shapeButton =
          find.byKey(const ValueKey<String>('sheet-insert-shape-shape_menu'));
      final deleteButton =
          find.byKey(const ValueKey<String>('sheet-insert-delete-shape_menu'));
      expect(shapeButton, findsOneWidget);
      expect(deleteButton, findsOneWidget);
      // RTL row: the first child sits rightmost — «تغيير الشكل» on the right.
      expect(tester.getRect(shapeButton).center.dx,
          greaterThan(tester.getRect(deleteButton).center.dx));

      // The menu swaps the drawing through the same insert id.
      await tester.tap(shapeButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('دائرة'));
      await tester.pumpAndSettle();
      expect(changedId, 'shape_menu');
      expect(changedShape, SheetShape.ellipse);
      expect(deleteButton, findsOneWidget, reason: 'the selection stays open');

      // Removing from the sheet reports the id and closes the toolbar.
      await tester.tap(deleteButton);
      await tester.pump();
      expect(deleted, 'shape_menu');
      expect(deleteButton, findsNothing);
    });

    testWidgets('an image insert offers delete without the shape menu',
        (WidgetTester tester) async {
      final controller = PlanViewerController();
      addTearDown(controller.dispose);
      String? deleted;
      const insert = SheetInsert(
        id: 'img_select',
        kind: SheetInsertKind.image,
        imagePath: '/tmp/does_not_exist.png',
        widthPt: 100,
        heightPt: 80,
        x: 60,
        y: 640,
        page: 0,
      );
      final pages = await pump(
        tester,
        controller,
        settings: const StudyPlanSettings(inserts: <SheetInsert>[insert]),
        onInsertChanged: (String id, int i, Rect rect) {},
        onInsertDelete: (id) => deleted = id,
        // Provided on purpose: the menu must still be gated by the kind.
        onInsertShapeChanged: (id, shape) {},
      );
      await tapInsert(tester, controller, pages.single.inserts.single.$2);

      expect(
        find.byKey(const ValueKey<String>('sheet-insert-shape-img_select')),
        findsNothing,
        reason: 'a picture has no drawing to swap to',
      );
      final deleteButton =
          find.byKey(const ValueKey<String>('sheet-insert-delete-img_select'));
      expect(deleteButton, findsOneWidget);
      await tester.tap(deleteButton);
      await tester.pump();
      expect(deleted, 'img_select');
    });

    testWidgets('the toolbar slider resizes smoothly and commits on release',
        (WidgetTester tester) async {
      final controller = PlanViewerController();
      addTearDown(controller.dispose);
      Rect? reported;
      var ended = false;
      const insert = SheetInsert(
        id: 'shape_slider',
        kind: SheetInsertKind.shape,
        shape: SheetShape.rectangle,
        widthPt: 120,
        heightPt: 50,
        x: 64,
        y: 700,
        page: 0,
      );
      final pages = await pump(
        tester,
        controller,
        settings: const StudyPlanSettings(inserts: <SheetInsert>[insert]),
        onInsertChanged: (String id, int i, Rect rect) => reported = rect,
        onInsertDragEnd: () => ended = true,
        onInsertDelete: (id) {},
      );
      final rect = pages.single.inserts.single.$2;
      await tapInsert(tester, controller, rect);

      final slider = find.byKey(
          const ValueKey<String>('sheet-insert-toolbar-scale-shape_slider'));
      expect(slider, findsOneWidget);
      // The app is RTL: the slider grows toward the left.
      await tester.drag(slider, const Offset(-80, 0));
      await tester.pump();

      expect(reported, isNotNull);
      expect(reported!.width, greaterThan(rect.width),
          reason: 'the slider widens the element');
      expect(reported!.height / reported!.width,
          closeTo(rect.height / rect.width, 0.01),
          reason: 'the aspect ratio is preserved while resizing');
      expect(reported!.left, closeTo(rect.left, 0.01));
      expect(ended, isTrue, reason: 'releasing the slider commits once');
    });
  });
}

Matcher _contains(Rect inner) => predicate<Rect>(
      (outer) => outer.inflate(0.01).contains(inner.topLeft) && outer.inflate(0.01).contains(inner.bottomRight),
      'contains $inner',
    );
