import 'dart:convert';
import 'dart:io';

import 'package:bayan/data/daily_plan_shaped_pdf.dart';
import 'package:bayan/domain/models/library.dart';
import 'package:bayan/domain/models/study_plan.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_harness.dart';

/// CI research measurement only, not an Android/Windows acceptance test.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('measure first visible pages of the full default daily plan', () async {
    final library = loadTestContentSync().library;
    final entries = buildDefaultDailyPlan(library, CurriculumPart.part1);
    expect(entries.length, greaterThan(1));
    final plans = StudyPlans(annualRows: const [], dailyEntries: entries,
        settings: const StudyPlanSettings());
    final bundle = DiskAssetBundle();
    final before = ProcessInfo.currentRss;
    var pageCount = 0;
    var bytes = 0;
    final elapsed = Stopwatch()..start();
    await DailyPlanShapedPdf.previewPages(plans: plans, bundle: bundle, cover: true,
        teacherName: 'معلم', onPage: (page) { pageCount++; bytes += page.length; return true; });
    await DailyPlanShapedPdf.previewPages(plans: plans, bundle: bundle, cover: false,
        entry: entries.first, onPage: (page) { pageCount++; bytes += page.length; return true; });
    elapsed.stop();
    expect(pageCount, greaterThanOrEqualTo(2));
    final result = jsonEncode({
      'total_topics': entries.length,
      'topics_rendered': 1,
      'pages_rendered': pageCount,
      'png_bytes': bytes,
      'elapsed_ms': elapsed.elapsedMilliseconds,
      'rss_before_bytes': before,
      'rss_after_bytes': ProcessInfo.currentRss,
      'process_max_rss_bytes': ProcessInfo.maxRss,
    });
    File(Platform.environment['DAILY_PREVIEW_BENCHMARK']!).writeAsStringSync(result);
  }, skip: Platform.environment['DAILY_PREVIEW_BENCHMARK'] == null,
      timeout: const Timeout(Duration(minutes: 3)));
}
