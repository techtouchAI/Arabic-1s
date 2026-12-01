import 'dart:convert';
import 'dart:io';

import 'package:bayan/data/daily_plan_native_pdf.dart';
import 'package:bayan/data/daily_plan_shaped_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_visual_fixture_test.dart' as reference;
import 'test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final engine = Platform.environment['PDF_BENCH_ENGINE'];
  final output = Platform.environment['PDF_BENCH_OUTPUT'];
  final iteration = Platform.environment['PDF_BENCH_ITERATION'];
  final library = Platform.environment['NATIVE_DAILY_PDF_LIBRARY'];

  test('measure a reference case in a fresh process', () async {
    final before = ProcessInfo.currentRss;
    final clock = Stopwatch()..start();
    final bytes = switch (engine) {
      'raster' => await DailyPlanShapedPdf.build(
          entries: [reference.longEntry], plans: reference.plans, bundle: DiskAssetBundle(), includeCover: false),
      'vector' => await DailyPlanNativePdf.build(
          entries: [reference.longEntry], plans: reference.plans, bundle: DiskAssetBundle(),
          includeCover: false, libraryPath: library),
      _ => throw ArgumentError('Unknown benchmark engine: $engine'),
    };
    clock.stop();
    final metrics = <String, Object>{
      'engine': engine!, 'iteration': iteration!, 'bytes': bytes.length,
      'elapsed_ms': clock.elapsedMilliseconds, 'rss_before_bytes': before,
      'rss_after_bytes': ProcessInfo.currentRss,
      'process_max_rss_bytes': ProcessInfo.maxRss,
    };
    Directory(output!).createSync(recursive: true);
    File('$output/$engine-$iteration.json').writeAsStringSync(jsonEncode(metrics));
  }, skip: output == null || iteration == null || engine == null ||
          (engine == 'vector' && library == null)
      ? 'Set the PDF_BENCH variables and native library'
      : false, timeout: const Timeout(Duration(minutes: 5)));
}
