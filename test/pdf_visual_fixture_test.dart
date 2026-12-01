import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:bayan/data/daily_plan_native_pdf.dart';
import 'package:bayan/data/daily_plan_shaped_pdf.dart';
import 'package:bayan/data/local/question_pdf.dart';
import 'package:bayan/data/local/daily_plan_pdf.dart';
import 'package:bayan/data/study_plan_pdf.dart';
import 'package:bayan/domain/services/question_print_plan.dart';
import 'package:bayan/domain/models/question_print_settings.dart';
import 'package:bayan/domain/models/study_plan.dart';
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

final bidiEntry = shortEntry.copyWith(
  id: 'visual-bidi', topicTitle: 'مراجعة RTL وBiDi',
  content: 'A1 العربية (12)، ABC!\n'
      'B2 العربية (34)، XYZ؟\n'
      'العَرَبِيَّةُ (ABC 123) و٤٥؛ نعم!\n'
      'English (١٢٣) ثم عربي: (2026)، نهاية.\n'
      'النص «ABC» [٤٥]، والرقم 123.\n'
      'السطر الأخير: عربي، English، ٢٠٢٦ و(42)!',
);

const settings = StudyPlanSettings(font: QuestionPrintFont.plex, lineSpacing: 0);
const plans = StudyPlans(annualRows: [], dailyEntries: [shortEntry], settings: settings);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final output = Platform.environment['PDF_VISUAL_FIXTURES'];
  final native = Platform.environment['NATIVE_DAILY_PDF_LIBRARY'];
  final skipped = output == null;

  test('generate comparable actual daily and annual PDFs', () async {
    final dir = Directory(output!)..createSync(recursive: true);
    final bundle = DiskAssetBundle();
    final times = <String, int>{};
    final memory = <String, Map<String, int>>{};
    final candidateErrors = <String, String>{};
    Future<void> save(String name, Future<Uint8List> Function() run) async {
      final before = ProcessInfo.currentRss;
      final clock = Stopwatch()..start();
      final bytes = await run();
      clock.stop();
      times[name] = clock.elapsedMilliseconds;
      memory[name] = <String, int>{
        'rss_before_bytes': before,
        'rss_after_bytes': ProcessInfo.currentRss,
        // This is the process lifetime high-water mark, not a per-fixture peak.
        'process_max_rss_bytes': ProcessInfo.maxRss,
      };
      File('${dir.path}/$name.pdf').writeAsBytesSync(bytes);
    }
    for (final entry in <DailyPlanEntry>[shortEntry, longEntry, bidiEntry]) {
      final suffix = entry.id.substring('visual-'.length);
      // The requested student-printer path is an isolated candidate until its
      // Arabic visual gate passes. The current production path stays raster.
      await save('daily-$suffix', () => DailyPlanPdf.build(
        entries: [entry], plans: plans, bundle: bundle, includeCover: false,
      ));
      await save('raster-$suffix', () => StudyPlanPdf.buildTopicPdfBytes(
        entry: entry, plans: plans, bundle: bundle,
      ));
      var previewPage = 0;
      await DailyPlanShapedPdf.previewPages(
        plans: plans, bundle: bundle, cover: false, entry: entry,
        onPage: (png) {
          previewPage++;
          File('${dir.path}/lazy-$suffix-page-$previewPage.png').writeAsBytesSync(png);
          return true;
        },
      );
    }
    await save('raster-cover', () => StudyPlanPdf.buildPlanPdfBytes(
      mode: StudyPlanMode.daily, plans: plans, bundle: bundle, teacherName: 'معلم التجربة',
    ));
    await DailyPlanShapedPdf.previewPages(
      plans: plans, bundle: bundle, cover: true, teacherName: 'معلم التجربة',
      onPage: (png) {
        File('${dir.path}/lazy-cover-page-1.png').writeAsBytesSync(png);
        return true;
      },
    );
    const basic = DailyPlanEntry(id: 'basic', dayLabel: 'الأحد', focus: 'محور مخفي',
      topicTitle: 'عنوان أول', content: 'أَقْسَامُ الكَلام إِيمانٌ مُؤَكَّدٌ بِيئَةٌ وآيَةٌ.',
      specificGoal: 'هدف للتجربة', warmup: 'تمهيد', homework: 'HIDDENHOMEWORK');
    const basicPlans = StudyPlans(annualRows: [], dailyEntries: [basic],
      settings: StudyPlanSettings(lineSpacing: 5, visibleDailyColumns: {}));
    await save('daily-basic', () => DailyPlanPdf.build(
      entries: [basic], plans: basicPlans, bundle: bundle, includeCover: false,
    ));
    await save('raster-basic', () => StudyPlanPdf.buildTopicPdfBytes(
      entry: basic, plans: basicPlans, bundle: bundle,
    ));
    if (native != null) {
      try {
        await save('vector-basic', () => DailyPlanNativePdf.build(
          plans: basicPlans, bundle: bundle, entries: [basic], includeCover: false, libraryPath: native,
        ));
      } catch (error) {
        candidateErrors['vector-basic'] = error.toString();
      }
      for (final entry in <DailyPlanEntry>[shortEntry, longEntry, bidiEntry]) {
        final name = switch (entry.id) {
          'visual-short' => 'vector-short',
          'visual-long' => 'vector-long',
          _ => 'vector-bidi',
        };
        try {
          await save(name, () => DailyPlanNativePdf.build(
            plans: plans, bundle: bundle, entries: [entry], includeCover: false, libraryPath: native,
          ));
        } catch (error) {
          // Record an actual candidate failure without hiding the other outputs.
          // This is never candidate acceptance.
          candidateErrors[name] = error.toString();
        }
      }
    }
    final content = loadTestContentSync();
    final annual = StudyPlans(annualRows: buildDefaultAnnualPlan(content.library), dailyEntries: const [], settings: settings);
    await save('annual-table', () => StudyPlanPdf.buildPlanPdfBytes(mode: StudyPlanMode.annual, plans: annual, bundle: bundle));
    // The existing question exporter is a distinct production path; the
    // experimental daily renderer does not implement question or table PDFs.
    final questionPlan = QuestionPrintPlan.fromSelection(
      content.library.units, const <String>{'p1-u1', 'p1-u2', 'p1-u3'},
      settings: const QuestionPrintSettings(includeAnswers: true),
    );
    await save('questions', () => QuestionPrinter.buildPdfBytes(questionPlan, 'الجزء الأول', bundle: bundle));
    File('${dir.path}/timings.json').writeAsStringSync(jsonEncode(times));
    File('${dir.path}/memory.json').writeAsStringSync(jsonEncode(memory));
    File('${dir.path}/candidate-errors.json').writeAsStringSync(jsonEncode(candidateErrors));
  }, skip: skipped, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets('capture the previous raster preview for research only', (tester) async {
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
        ))))),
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
