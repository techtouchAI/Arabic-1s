import 'package:bayan/app.dart';
import 'package:bayan/core/theme/app_colors.dart';
import 'package:bayan/domain/models/library.dart';
import 'package:bayan/domain/models/question_print_settings.dart';
import 'package:bayan/domain/models/study_plan.dart';
import 'package:bayan/presentation/screens/daily_topic_sheet_screen.dart';
import 'package:bayan/presentation/widgets/daily_topic_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import 'test_harness.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const entry = DailyPlanEntry(
    id: 'topic-1',
    dayLabel: 'اليوم الأول',
    dateText: '٢ شعبان ١٤٤٧',
    focus: 'تمهيد وقراءة',
    subject: 'اللغة العربية',
    topicTitle: 'درس المدخل',
    grade: 'الأول',
    generalGoals: 'الأهداف العامة ثابتة.',
    specificGoal: 'تمهيز الطالب لدرس المدخل.',
    warmup: 'التحية والربط بالدرس السابق.',
    content: 'نص الدرس الكامل بدون اختصار.',
    aids: 'الكتاب ، قلم السبورة ، السبورة .',
    homework: 'قراءة الدرس وحفظه.',
    notes: 'ملاحظة المعلم.',
  );

  testWidgets(
    'topic page follows the sample arrangement with distinct headings',
    (WidgetTester tester) async {
      var edited = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DailyTopicPage(
                entry: entry,
                visible: StudyPlanColumns.allDailyIds,
                headingSize: 14,
                bodySize: 11,
                paper: Colors.white,
                border: Colors.black12,
                onEdit: () => edited = true,
              ),
            ),
          ),
        ),
      );
      await _settle(tester);

      // Centered subject title and the header rows of the sample file.
      expect(find.text(DailyPlanSheetDefaults.title), findsOneWidget);
      expect(
        find.text('اليوم والتاريخ :- اليوم الأول — ٢ شعبان ١٤٤٧'),
        findsOneWidget,
      );
      expect(find.text('المادة :- اللغة العربية'), findsOneWidget);
      expect(find.text('الموضوع :- درس المدخل'), findsOneWidget);
      expect(find.text('الصف والشعبة :- الأول'), findsOneWidget);
      expect(find.text('محور الدرس :- تمهيد وقراءة'), findsOneWidget);
      expect(find.text(DailyPlanSheetDefaults.separator), findsOneWidget);

      // Section headings are present as the sample file arranges them.
      expect(find.text('الأهداف العامة ثابتة.'), findsOneWidget);
      expect(
        find.text('الهدف الخاص :- تمهيز الطالب لدرس المدخل.'),
        findsOneWidget,
      );
      expect(
        find.text('التمهيد :- التحية والربط بالدرس السابق.'),
        findsOneWidget,
      );
      expect(find.text('العرض :-'), findsOneWidget);
      expect(
        find.text('الوسائل التعليمية :- الكتاب ، قلم السبورة ، السبورة .'),
        findsOneWidget,
      );
      expect(find.text('الواجب :- قراءة الدرس وحفظه.'), findsOneWidget);
      expect(find.text('ملاحظات :- ملاحظة المعلم.'), findsOneWidget);

      // The العرض body is a standalone Text with the complete content.
      expect(find.text('نص الدرس الكامل بدون اختصار.'), findsOneWidget);

      // Headings are visually distinct from the body content (للتمييز).
      final heading =
          tester.widget<Text>(find.text('الأهداف العامة ثابتة.'));
      final body =
          tester.widget<Text>(find.text('نص الدرس الكامل بدون اختصار.'));
      expect(heading.style?.color, AppColors.terracotta);
      expect(body.style?.color, AppColors.ink);
      expect(heading.style?.color, isNot(body.style?.color));

      // The page's edit button opens the day editor.
      await tester.tap(find.byTooltip('تعديل'));
      await _settle(tester);
      expect(edited, isTrue);
    },
  );

  testWidgets('topic preview reflects configured line spacing',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DailyTopicPage(
              entry: entry,
              visible: StudyPlanColumns.allDailyIds,
              headingSize: 14,
              bodySize: 10,
              lineSpacing: 4,
              paper: Colors.white,
              border: Colors.black12,
            ),
          ),
        ),
      ),
    );
    final body = tester.widget<Text>(find.text(entry.content));
    expect(body.style?.height, closeTo(1.6, 0.001));
  });

  testWidgets(
    'empty sheet fields fall back to focus-derived lines',
    (WidgetTester tester) async {
      const legacy = DailyPlanEntry(
        id: 'legacy',
        dayLabel: 'اليوم الأول',
        focus: 'القواعد (١)',
        content: 'محتوى محفوظ.',
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: DailyTopicPage(
                entry: legacy,
                visible: StudyPlanColumns.allDailyIds,
                headingSize: 14,
                bodySize: 11,
                paper: Colors.white,
                border: Colors.black12,
              ),
            ),
          ),
        ),
      );
      await _settle(tester);

      expect(
        find.text('المادة :- ${subjectForFocus('القواعد (١)')}'),
        findsOneWidget,
      );
      expect(find.text('الموضوع :- القواعد (١)'), findsOneWidget);
      expect(find.text('الصف والشعبة :- ${DailyPlanSheetDefaults.grade}'),
          findsOneWidget);
      expect(
        find.text(DailyPlanSheetDefaults.generalGoals),
        findsOneWidget,
      );
      expect(find.text('محتوى محفوظ.'), findsOneWidget);
    },
  );

  testWidgets(
    'plan topic tap opens the full-screen arranged sheet and back returns',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final state = createTestAppState(
        selectedPart: CurriculumPart.part1,
        onboardingCompleted: true,
        textScale: 1.15,
      );

      await tester.pumpWidget(BayanApp(state: state));
      await _settle(tester);
      state.setNavIndex(5); // StudyPlanScreen
      await _settle(tester);

      // Wait for the async plan load to finish before interacting.
      for (var i = 0;
          i < 20 && state.studyPlans.plans.dailyEntries.isEmpty;
          i++) {
        await tester.pump();
      }

      final tabBar = find.byType(TabBar);
      await tester.tap(
        find.descendant(of: tabBar, matching: find.text('الخطة اليومية')),
        warnIfMissed: false,
      );
      await _settle(tester);

      // Switch from the A4 PDF pages to the editable topic index.
      expect(find.byKey(const ValueKey<String>('plan-a4-pages')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('toggle-plan-editor')));
      await _settle(tester);

      final first = state.studyPlans.plans.dailyEntries.first;
      final topic = find.byKey(ValueKey<String>('daily-topic-${first.id}'));
      await tester.ensureVisible(topic);
      await _settle(tester);
      // Tap the topic title to open its complete sheet.
      final title = find.descendant(
        of: topic,
        matching: find.text(first.topicTitle),
      );
      await tester.ensureVisible(title);
      await _settle(tester);
      await tester.tap(title, warnIfMissed: false);
      await _settle(tester);

      final sheet = find.byType(DailyTopicSheetScreen);
      expect(sheet, findsOneWidget);
      final paper = find.descendant(
        of: sheet,
        matching: find.byKey(const ValueKey<String>('a4-topic-sheet')),
      );
      expect(paper, findsOneWidget);
      // The screen previews the same PDF generator used for printing rather
      // than a separately laid out Flutter page.
      final previewFinder = find.descendant(of: paper, matching: find.byType(PdfPreview));
      final preview = tester.widget<PdfPreview>(previewFinder);
      expect(preview.initialPageFormat, PdfPageFormat.a4);
      expect(preview.canChangePageFormat, isFalse);
      final bytes = await tester.runAsync(() async => preview.build(PdfPageFormat.a4));
      expect(bytes, isNotNull);
      expect(String.fromCharCodes(bytes!.take(4)), '%PDF');
      expect(find.descendant(of: sheet, matching: find.byTooltip('تصدير الموضوع إلى Word')), findsOneWidget);
      // Rebuilding for unrelated screen settings must not rerasterize a long
      // document; changing the shared font must invalidate the PDF snapshot.
      state.setTextScale(1.3);
      await _settle(tester);
      expect(tester.widget<PdfPreview>(previewFinder).build, same(preview.build));
      state.setAppFont(state.appFont == QuestionPrintFont.amiri
          ? QuestionPrintFont.plex : QuestionPrintFont.amiri);
      await _settle(tester);
      final updatedPreview = tester.widget<PdfPreview>(previewFinder);
      expect(updatedPreview.build, isNot(same(preview.build)));
      expect(updatedPreview.key, isNot(preview.key));
      expect(
        find.descendant(of: sheet, matching: find.byTooltip('طباعة الموضوع')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.byTooltip('تعديل')),
        findsOneWidget,
      );

      // Back returns to the plan sheet.
      await tester.tap(
        find.descendant(of: sheet, matching: find.byType(BackButton)),
        warnIfMissed: false,
      );
      // Let the route's 300ms pop transition finish before asserting.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.byType(DailyTopicSheetScreen), findsNothing);
      expect(find.byKey(const ValueKey<String>('a4-sheet')), findsOneWidget);
    },
  );
}
