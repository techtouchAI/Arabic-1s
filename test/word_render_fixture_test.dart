import 'dart:io';

import 'package:bayan/data/local/print_document_exporter.dart';
import 'package:bayan/domain/models/question_print_settings.dart';
import 'package:bayan/domain/models/study_plan.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final output = Platform.environment['WORD_RENDER_FIXTURES'];
  test('generate real Word fixtures for an external renderer', () async {
    final dir = Directory(output!)..createSync(recursive: true);
    const base = DailyPlanEntry(id: 'fixture', dayLabel: 'الأحد', focus: 'قواعد',
      sheetTitle: 'عنوان الورقة', subject: 'اللغة العربية', topicTitle: 'النحو ABC 123',
      specificGoal: 'يُمَيِّزُ الطالبُ بين الاسم والفعل.', warmup: 'تمهيد مع نص عربي.',
      content: 'بداية المحتوى. ABC 123 ثم العربية (٤٥).\nالنهاية.', homework: 'مراجعة الدرس.');
    final samples = <String, DailyPlanEntry>{
      'short': base,
      'long': base.copyWith(content: List.generate(80, (i) =>
        'Line${i.toString().padLeft(3, '0')} نص عربي مع ABC 123 وتشكيلٌ.').join('\n')),
      'bidi': base.copyWith(content: 'العربية (ABC 123) ثم ٤٥.\nXYZ 987، مثال عربي (2026).'),
    };
    for (final sample in samples.entries) {
      final plan = StudyPlans(annualRows: const [], dailyEntries: [sample.value],
        settings: const StudyPlanSettings(font: QuestionPrintFont.plex));
      final bytes = await PrintDocumentExporter.plan(plan, StudyPlanMode.daily,
        topic: sample.value, bundle: DiskAssetBundle());
      await File('${dir.path}/${sample.key}.docx').writeAsBytes(bytes);
    }
  }, skip: output == null ? 'WORD_RENDER_FIXTURES is not set' : false);
}
