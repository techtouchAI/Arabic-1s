import 'package:bayan/app.dart';
import 'package:bayan/data/local/exam_document_exporter.dart';
import 'package:bayan/domain/models/exam_paper.dart';
import 'package:bayan/domain/models/progress.dart';
import 'package:bayan/domain/models/question_print_settings.dart';
import 'package:bayan/domain/models/study_plan.dart';
import 'package:bayan/domain/services/question_print_plan.dart';
import 'package:bayan/presentation/screens/exam_composer_screen.dart';
import 'package:bayan/presentation/screens/question_print_screen.dart';
import 'package:bayan/domain/services/textbook_review_plan.dart';
import 'package:bayan/presentation/widgets/units/unit_sections.dart';
import 'package:bayan/presentation/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_harness.dart';

void main() {
  test('font preference roundtrips, migrates and survives reset', () async {
    expect(StudyProgress.decode('{}').appFont, QuestionPrintFont.plex);
    expect(StudyProgress.decode('{"appFont":"unknown"}').appFont, QuestionPrintFont.plex);
    final state = createTestAppState();
    state.setAppFont(QuestionPrintFont.amiri);
    expect(StudyProgress.decode(state.progress.encode()).appFont, QuestionPrintFont.amiri);
    await state.resetStudyProgress();
    expect(state.appFont, QuestionPrintFont.amiri);
  });

  testWidgets('application theme changes family centrally', (tester) async {
    final state = createTestAppState();
    await tester.pumpWidget(BayanApp(state: state));
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).theme!.textTheme.bodyLarge!.fontFamily, 'IBMPlexSansArabic');
    state.setAppFont(QuestionPrintFont.amiri);
    await tester.pump();
    final theme = tester.widget<MaterialApp>(find.byType(MaterialApp)).theme!;
    expect(theme.textTheme.bodyLarge!.fontFamily, 'Amiri');
    expect(theme.textTheme.displaySmall!.fontFamily, 'Amiri');
  });

  test('effective plan font follows central preference without overwriting saved plan font', () async {
    final state = createTestAppState();
    await state.initStudyPlans();
    state.studyPlans.updateSettings(const StudyPlanSettings(font: QuestionPrintFont.cairo));
    state.setAppFont(QuestionPrintFont.amiri);
    expect(state.effectiveStudyPlans.settings.font, QuestionPrintFont.amiri);
    expect(state.studyPlans.plans.settings.font, QuestionPrintFont.cairo);
    state.updatePlanSettings(state.effectiveStudyPlans.settings.copyWith(bodyFontSize: 12));
    expect(state.studyPlans.plans.settings.font, QuestionPrintFont.cairo);
    expect(state.effectiveStudyPlans.settings.bodyFontSize, 12);
    state.setAppFont(QuestionPrintFont.tajawal);
    expect(state.effectiveStudyPlans.settings.font, QuestionPrintFont.tajawal);
  });

  testWidgets('open question screen uses the changed shared font in its print plan', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = createTestAppState();
    QuestionPrintPlan? printed;
    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(
      home: QuestionPrintScreen(printQuestions: (plan, _) async { printed = plan; }),
    )));
    await tester.pumpAndSettle();
    state.setAppFont(QuestionPrintFont.amiri);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('question-font-amiri')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('print-questions-button')));
    await tester.pumpAndSettle();
    expect(printed?.settings.font, QuestionPrintFont.amiri);
  });

  testWidgets('open exam composer uses a changed shared font for Word export', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = createTestAppState();
    ArabicExamPaper? exported;
    await tester.pumpWidget(BayanApp(state: state));
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(MaterialPageRoute<void>(builder: (_) => ExamComposerScreen(onExport: (paper) async {
      exported = paper;
      return const ExportOutcome(kind: ExportOutcomeKind.savedToFile, filePath: '/tmp/test.docx');
    })));
    await tester.pumpAndSettle();
    state.setAppFont(QuestionPrintFont.amiri);
    await tester.pumpAndSettle();
    final fontControl = find.byKey(const ValueKey<String>('exam-font-amiri'));
    await tester.ensureVisible(fontControl);
    expect(fontControl, findsOneWidget);
    await tester.tap(find.text('معاينة ورقة A4'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('export-docx-button')));
    await tester.pumpAndSettle();
    expect(exported?.typography.font, ExamFontChoice.amiri);
  });

  test('guide solution plan follows all topic fields and original order', () {
    final library = loadTestContentSync().library;
    final unit = library.unitById('p1-u1')!;
    final plan = TextbookReviewPlan.forUnit(library, unit);
    expect(plan.items.length, 28);
    // «ما قبل النص» (t1 listItems) comes first, then t3 bullets before t3 listItems.
    expect(plan.items.first.topic.id, 't1');
    expect(plan.items.first.prompt, unit.topics.firstWhere((t) => t.id == 't1').listItems[4]);
    expect(plan.items[1].prompt, unit.topics.firstWhere((t) => t.id == 't3').bullets[6]);
    expect(plan.items.every((item) => item.solution.isFromTeacherGuide), isTrue);
    expect(plan.items.where((item) => item.solution.status == 'insufficient'), isEmpty);
    expect(TextbookReviewPlan.forUnit(library, library.unitById('p1-u2')!).items.length, 23);
  });

  test('guide answers carry part and page provenance', () {
    final library = loadTestContentSync().library;
    final unit = library.unitById('p1-u1')!;
    final exercises = unit.topics.firstWhere((t) => t.id == 't4');
    final reading = library.textbookSolution(unit.id, exercises.id, 0, exercises.bullets[0]);
    expect(reading?.status, 'answered');
    expect(reading?.guidePart, 1);
    expect(reading?.guideCitation, 'دليل المدرس الرسمي (ج١ ص ٣٧)');
    expect(reading?.answer, contains('النحل في القرآن الكريم'));
    final activities = unit.topics.firstWhere((t) => t.id == 't3');
    expect(library.textbookSolution(unit.id, activities.id, 2, activities.listItems[2], field: 'listItems'),
        isNotNull);
    expect(library.textbookSolution(unit.id, activities.id, 2, activities.listItems[2]), isNull);
    final noted = library.unitById('p1-u5')!.topics.firstWhere((t) => t.id == 't7');
    final note = library.textbookSolution('p1-u5', noted.id, 22, noted.bullets[22]);
    expect(note?.auditNote, contains('ملاحظة تدقيق'));
  });

  testWidgets('guide answer appears only under its original fragment', (tester) async {
    final state = createTestAppState();
    final unit = state.library.unitById('p1-u1')!;
    final topic = unit.topics.firstWhere((t) => t.id == 't7');
    expect(state.library.textbookSolution(unit.id, topic.id, 1, topic.bullets[1]), isNotNull);
    expect(state.library.textbookSolution(unit.id, topic.id, 1, 'modified'), isNull);
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(home: Scaffold(body: SingleChildScrollView(
        child: TopicCard(unit: unit, topic: topic, accent: Colors.blue),
      ))),
    ));
    expect(find.textContaining('دليل المدرس الرسمي المعتمد'), findsOneWidget);
    expect(find.textContaining('دليل المدرس الرسمي (ج١ ص ٤٢)'), findsWidgets);
    final first = find.text('الحل من دليل المدرس الرسمي').first;
    await tester.ensureVisible(first);
    await tester.tap(first);
    await tester.pumpAndSettle();
    expect(find.text('بإدخال تاء الفاعل أو تاء التأنيث الساكنة: جئتُ أو جاءتْ.'), findsOneWidget);
  });
}
