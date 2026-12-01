import 'dart:io';

import 'package:bayan/data/local/question_pdf.dart';
import 'package:bayan/domain/models/library.dart';
import 'package:bayan/domain/models/question_print_settings.dart';
import 'package:bayan/domain/services/question_print_plan.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_harness.dart';

String longText(String marker) => List.generate(80, (index) =>
    '$marker${index.toString().padLeft(3, '0')} نَصّ عربي مع _تسطير_ مثال.').join('\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('long question, answer and summary render without dropping the document', () async {
    final question = Question(id: 'long', kind: QuestionKind.open,
        prompt: longText('Q'), textAnswer: longText('A'));
    final plan = QuestionPrintPlan(
      units: const [], trueFalseQuestions: const [], choiceQuestions: const [],
      openQuestions: [question],
      sections: [QuestionPrintSection(id: 'long', heading: 'أسئلة طويلة', questions: [question])],
      settings: const QuestionPrintSettings(includeAnswers: true),
    );
    final unit = loadTestContentSync().library.units.first;
    final summary = StudentSummaryPlan(
      units: [StudentSummaryUnit(unit: unit, lessonTitle: 'ملخص', summary: longText('S'),
        topics: [SummaryTopic(heading: 'عنوان', lines: [SummaryLine(text: longText('T'))])])],
      settings: const QuestionPrintSettings(),
    );
    final bundle = DiskAssetBundle();
    final questionBytes = await QuestionPrinter.buildPdfBytes(plan, 'الجزء الأول', bundle: bundle);
    final summaryBytes = await QuestionPrinter.buildSummaryPdfBytes(summary, 'الجزء الأول', bundle: bundle);
    for (final bytes in <Uint8List>[questionBytes, summaryBytes]) {
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      expect(bytes.length, greaterThan(1000));
    }
    final output = Platform.environment['LONG_QUESTION_PDF_FIXTURES'];
    if (output != null) {
      final dir = Directory(output)..createSync(recursive: true);
      await File('${dir.path}/questions-long.pdf').writeAsBytes(questionBytes);
      await File('${dir.path}/summary-long.pdf').writeAsBytes(summaryBytes);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
