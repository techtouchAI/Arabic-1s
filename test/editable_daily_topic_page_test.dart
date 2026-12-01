import 'package:bayan/domain/models/study_plan.dart';
import 'package:bayan/presentation/widgets/editable_daily_topic_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('paper fields edit in place and long text grows instead of clipping', (tester) async {
    const entry = DailyPlanEntry(id: 'one', dayLabel: 'الأحد', focus: 'قراءة', content: 'نص');
    String? changedField;
    String? changedValue;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
      child: SizedBox(width: 360, child: EditableDailyTopicPage(
        entry: entry, settings: const StudyPlanSettings(),
        onFieldChanged: (field, value) { changedField = field; changedValue = value; },
        onLabelChanged: (field, value) { changedField = field; changedValue = value; },
      )),
    ))));
    final holder = find.byKey(const ValueKey<String>('editable-content'));
    await tester.ensureVisible(holder);
    final field = find.descendant(of: holder, matching: find.byType(TextField));
    final before = tester.getSize(field).height;
    final longText = List.filled(90, 'كلمات عربية طويلة').join(' ');
    await tester.enterText(field, longText);
    await tester.pump();
    expect(changedField, 'content');
    expect(changedValue, longText);
    expect(tester.getSize(field).height, greaterThan(before));
    expect(tester.widget<TextField>(field).maxLines, isNull);
  });
}
