import 'dart:io';

import 'package:bayan/data/daily_plan_native_pdf.dart';
import 'package:bayan/domain/models/study_plan.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final output = Platform.environment['NATIVE_DAILY_PDF_FIXTURES'];
  final library = Platform.environment['NATIVE_DAILY_PDF_LIBRARY'];

  test('generate the real daily-plan fixtures through the native pipeline', () async {
    final directory = Directory(output!)..createSync(recursive: true);
    final content = List<String>.generate(
      100,
      (i) => 'L${i.toString().padLeft(3, '0')} أَقْسَامُ الكَلام إِيمانٌ مُؤَكَّدٌ بِيئَةٌ وآيَةٌ.',
    ).join('\n');
    final first = DailyPlanEntry(
      id: 'first',
      dayLabel: 'الأحد',
      focus: 'محور مخفي',
      topicTitle: 'عنوان أول',
      content: content,
      specificGoal: 'هدف للتجربة',
      warmup: 'تمهيد',
      homework: 'HIDDENHOMEWORK',
    );
    final second = first.copyWith(
      id: 'second', topicTitle: 'عنوان ثان', content: 'LASTTOPIC اختبار نهاية الخطة',
    );
    final plans = StudyPlans(
      annualRows: const [],
      dailyEntries: [first, second],
      settings: const StudyPlanSettings(lineSpacing: 5, visibleDailyColumns: {}),
    );
    final single = await DailyPlanNativePdf.build(
      entries: [first], plans: plans, bundle: DiskAssetBundle(),
      includeCover: false, libraryPath: library,
    );
    final full = await DailyPlanNativePdf.build(
      entries: plans.dailyEntries, plans: plans, bundle: DiskAssetBundle(),
      includeCover: true, teacherName: 'معلم التجربة', libraryPath: library,
    );
    File('${directory.path}/single.pdf').writeAsBytesSync(single);
    File('${directory.path}/full.pdf').writeAsBytesSync(full);
  }, skip: output == null || library == null
      ? 'Set NATIVE_DAILY_PDF_FIXTURES and NATIVE_DAILY_PDF_LIBRARY'
      : false, timeout: const Timeout(Duration(minutes: 5)));
}
