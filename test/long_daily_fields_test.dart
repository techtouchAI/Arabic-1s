import 'dart:io';

import 'package:bayan/data/daily_plan_shaped_pdf.dart';
import 'package:bayan/domain/models/study_plan.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('long daily labels and values continue over all A4 pages', () async {
    final label = List.generate(80, (i) => 'LABEL${i.toString().padLeft(3, '0')}').join('\n');
    final value = List.generate(80, (i) => 'VALUE${i.toString().padLeft(3, '0')}').join('\n');
    final entry = DailyPlanEntry(id: 'long-fields', dayLabel: 'الأحد', focus: 'نحو',
        content: 'محتوى', warmup: value, sheetLabels: {'warmup': label});
    final plans = StudyPlans(annualRows: const [], dailyEntries: [entry], settings: const StudyPlanSettings());
    final preview = <List<int>>[];
    await DailyPlanShapedPdf.previewPages(plans: plans, bundle: DiskAssetBundle(),
        cover: false, entry: entry, onPage: (page) { preview.add(page); return true; });
    expect(preview.length, greaterThan(1));
    final pdf = await DailyPlanShapedPdf.build(plans: plans, bundle: DiskAssetBundle(),
        entries: [entry], includeCover: false);
    expect(String.fromCharCodes(pdf.take(4)), '%PDF');
    final output = Platform.environment['LONG_DAILY_FIELDS_FIXTURES'];
    if (output != null) {
      final dir = Directory(output)..createSync(recursive: true);
      await File('${dir.path}/long-daily-fields.pdf').writeAsBytes(pdf);
      for (var i = 0; i < preview.length; i++) {
        await File('${dir.path}/long-daily-fields-preview-${i + 1}.png').writeAsBytes(preview[i]);
      }
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
