import 'dart:io';

import 'package:bayan/data/study_plan_pdf.dart';
import 'package:bayan/domain/models/study_plan.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final output = Platform.environment['DAILY_PDF_FIXTURES'];

  test('write daily PDF fixtures for independent inspection', () async {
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
    final second = first.copyWith(id: 'second', topicTitle: 'عنوان ثان', content: 'LASTTOPIC اختبار نهاية الخطة');
    final plans = StudyPlans(
      annualRows: const [],
      dailyEntries: [first, second],
      settings: const StudyPlanSettings(
        lineSpacing: 5,
        visibleDailyColumns: {},
      ),
    );
    final single = await StudyPlanPdf.buildTopicPdfBytes(
      entry: first, plans: plans, bundle: DiskAssetBundle(),
    );
    final full = await StudyPlanPdf.buildPlanPdfBytes(
      mode: StudyPlanMode.daily, plans: plans, bundle: DiskAssetBundle(), teacherName: 'معلم التجربة',
    );
    File('${directory.path}/single.pdf').writeAsBytesSync(single);
    File('${directory.path}/full.pdf').writeAsBytesSync(full);
  }, skip: output == null ? 'Set DAILY_PDF_FIXTURES to generate review files' : false,
      timeout: const Timeout(Duration(minutes: 5)));
}
