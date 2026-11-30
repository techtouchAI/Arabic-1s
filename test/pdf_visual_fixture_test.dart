import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bayan/data/daily_plan_native_pdf.dart';
import 'package:bayan/data/study_plan_pdf.dart';
import 'package:bayan/domain/models/question_print_settings.dart';
import 'package:bayan/domain/models/study_plan.dart';
import 'package:bayan/domain/services/study_plan_service.dart';
import 'package:bayan/presentation/widgets/daily_topic_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_harness.dart';

// Controlled synthetic data; no teacher/student content is exported to CI.
const shortEntry = DailyPlanEntry(
  id: 'visual-short', dayLabel: 'الأحد', dateText: '٢٠٢٦ / ١١ / ٢٩',
  focus: 'القواعد', subject: 'اللغة العربية', topicTitle: 'أقسام الكلام — ABC 123',
  specificGoal: 'يُمَيِّز الطالب بين الاسم والفعل والحرف.',
  warmup: 'في بَيْتٍ جَمِيلٍ قَرَأَ أحمدُ ١٢ كتابًا.',
  content: 'أَقْسَامُ الكَلام إِيمانٌ مُؤَكَّدٌ بِيئَةٌ وآيَةٌ.\n'
      'هذا مثالٌ: اللغة العربية ABC 123، ثم نكتب ٤٥ و(2026).\n'
      'لا تَقْطَعِ الحُرُوفَ؛ قُلْ: السَّلامُ عَلَيْكُمْ!',
  homework: 'اقرأ السؤال رقم ٢.', notes: 'النهاية: XYZ 789.',
);

final longEntry = shortEntry.copyWith(
  id: 'visual-long', topicTitle: 'فقرة طويلة مختلطة — ABC 123',
  content: List<String>.generate(100, (i) =>
      'L${i.toString().padLeft(3, '0')} أَقْسَامُ الكَلام إِيمانٌ مُؤَكَّدٌ بِيئَةٌ وآيَةٌ. ABC 123، الرقم ٤٥.').join('\n'),
);

const settings = StudyPlanSettings(font: QuestionPrintFont.plex, lineSpacing: 0);
final plans = StudyPlans(annualRows: const [], dailyEntries: [shortEntry], settings: settings);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final output = Platform.environment['PDF_VISUAL_FIXTURES'];
  final native = Platform.environment['NATIVE_DAILY_PDF_LIBRARY'];
  final skipped = output == null ? 'Set PDF_VISUAL_FIXTURES for visual fixtures' : false;

  test('generate comparable actual daily and annual PDFs', () async {
    final dir = Directory(output!)..createSync(recursive: true);
    final bundle = DiskAssetBundle();
    final times = <String, int>{};
    Future<void> save(String name, Future<Uint8List> Function() run) async {
      final clock = Stopwatch()..start();
      final bytes = await run();
      clock.stop();
      times[name] = clock.elapsedMilliseconds;
      File('${dir.path}/$name.pdf').writeAsBytesSync(bytes);
    }
    await save('raster-short', () => StudyPlanPdf.buildTopicPdfBytes(entry: shortEntry, plans: plans, bundle: bundle));
    await save('raster-long', () => StudyPlanPdf.buildTopicPdfBytes(entry: longEntry, plans: plans, bundle: bundle));
    if (native != null) {
      await save('vector-short', () => DailyPlanNativePdf.build(plans: plans, bundle: bundle, entries: [shortEntry], includeCover: false, libraryPath: native));
      await save('vector-long', () => DailyPlanNativePdf.build(plans: plans, bundle: bundle, entries: [longEntry], includeCover: false, libraryPath: native));
    }
    final content = loadTestContentSync();
    final annual = StudyPlans(annualRows: buildDefaultAnnualPlan(content.library), dailyEntries: const [], settings: settings);
    await save('annual-table', () => StudyPlanPdf.buildPlanPdfBytes(mode: StudyPlanMode.annual, plans: annual, bundle: bundle));
    File('${dir.path}/timings.json').writeAsStringSync(jsonEncode(times));
  }, skip: skipped, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets('capture the actual daily topic preview with bundled fonts', (tester) async {
    final bundle = DiskAssetBundle();
    final loader = FontLoader(settings.font.family)
      ..addFont(bundle.load(settings.font.regularAsset))
      ..addFont(bundle.load(settings.font.boldAsset));
    await loader.load();
    tester.view.physicalSize = const Size(595, 842);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: settings.font.family),
      home: Scaffold(body: Directionality(textDirection: TextDirection.rtl,
        child: SingleChildScrollView(child: RepaintBoundary(key: boundaryKey, child: DailyTopicPage(
          entry: shortEntry, visible: settings.visibleDailyColumns,
          headingSize: settings.headingFontSize.toDouble(), bodySize: settings.bodyFontSize.toDouble(),
          paper: Colors.white, border: Colors.black12,
        )))),
    ));
    await tester.pumpAndSettle();
    final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final data = await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      try {
        return await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
    });
    if (data == null) throw StateError('Could not capture preview');
    File('$output/preview.png').writeAsBytesSync(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  }, skip: skipped, timeout: const Timeout(Duration(minutes: 2)));
}
