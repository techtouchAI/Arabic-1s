import 'package:bayan/app.dart';
import 'package:bayan/domain/models/progress.dart';
import 'package:bayan/domain/models/question_print_settings.dart';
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

  testWidgets('reviewed book answer appears only under its original fragment', (tester) async {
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
    expect(find.textContaining('لم تكتمل بعد'), findsOneWidget);
    final first = find.text('إجابة مقترحة من مادة الكتاب').first;
    await tester.ensureVisible(first);
    await tester.tap(first);
    await tester.pumpAndSettle();
    expect(find.text('يقبل تاء التأنيث الساكنة؛ نقول: جاءتْ.'), findsOneWidget);
  });
}
