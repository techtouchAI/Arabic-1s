import 'package:bayan/domain/models/daily_plan_document.dart';
import 'package:bayan/domain/models/study_plan.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('shared sheet resolves defaults and preserves logical Unicode', () {
    const content = 'أَقْسَامُ الكَلام 123 English\n\u2067نَصّ\u2069';
    const entry = DailyPlanEntry(
      id: 'one',
      dayLabel: '',
      dateText: '2026-11-29',
      focus: 'القواعد',
      content: content,
      grade: '',
      generalGoals: '',
      aids: '',
      homework: 'واجب',
      notes: 'ملاحظة',
      done: true,
    );
    final document = DailyPlanDocument.fromEntry(
      entry: entry,
      visibleColumns: {'focus', 'homework', 'notes', 'done'},
    );

    expect(document.title, DailyPlanSheetDefaults.title);
    expect(document.metadataRows[0].right.value, '— — 2026-11-29');
    expect(document.metadataRows[0].left.value, subjectForFocus(entry.focus));
    expect(document.metadataRows[1].right.value, entry.focus);
    expect(document.metadataRows[1].left.value, DailyPlanSheetDefaults.grade);
    expect(document.focus!.value, entry.focus);
    expect(document.blocks.map((block) => block.kind), [
      DailyPlanBlockKind.goals,
      DailyPlanBlockKind.field,
      DailyPlanBlockKind.field,
      DailyPlanBlockKind.displayHeading,
      DailyPlanBlockKind.content,
      DailyPlanBlockKind.field,
      DailyPlanBlockKind.field,
      DailyPlanBlockKind.field,
    ]);
    expect(document.blocks.first.text, DailyPlanSheetDefaults.generalGoals);
    expect(document.blocks[4].text, content);
    expect(document.blocks[5].text, DailyPlanSheetDefaults.aids);
    expect(document.blocks[6].text, 'واجب');
    expect(document.blocks[7].text, 'ملاحظة');
    expect(document.completed, isTrue);
    expect(() => document.blocks.clear(), throwsUnsupportedError);
    expect(() => document.metadataRows.clear(), throwsUnsupportedError);
  });

  test('visibility and explicit field values are shared by both renderers', () {
    const entry = DailyPlanEntry(
      id: 'two',
      dayLabel: 'الأحد',
      focus: 'محور',
      subject: 'مادة مخصصة',
      topicTitle: 'موضوع مخصص',
      grade: 'صف مخصص',
      generalGoals: 'أهداف مخصصة',
      aids: 'وسائل مخصصة',
      content: 'نص كامل',
      homework: 'مخفي',
      notes: 'مخفي',
      done: true,
    );
    final document = DailyPlanDocument.fromEntry(
      entry: entry,
      visibleColumns: const {},
    );
    expect(document.metadataRows[0].right.value, 'الأحد');
    expect(document.metadataRows[0].left.value, 'مادة مخصصة');
    expect(document.metadataRows[1].right.value, 'موضوع مخصص');
    expect(document.metadataRows[1].left.value, 'صف مخصص');
    expect(document.focus, isNull);
    expect(document.completed, isFalse);
    expect(document.blocks.first.text, 'أهداف مخصصة');
    expect(document.blocks.last.text, 'وسائل مخصصة');
    expect(document.blocks.any((block) => block.text == 'مخفي'), isFalse);
  });

  test('custom field labels survive JSON and feed the shared document', () {
    const source = DailyPlanEntry(id: 'label', dayLabel: 'الأحد', focus: 'نحو', content: 'نص',
      sheetTitle: 'عنوان جديد', sheetLabels: {'dayDate': 'الحصة', 'warmup': 'مقدمة',
        'displayHeading': 'شرح الدرس', 'homework': 'تطبيق'});
    final entry = DailyPlanEntry.fromJson(source.toJson());
    final document = DailyPlanDocument.fromEntry(entry: entry, visibleColumns: const {'homework'});
    expect(document.title, 'عنوان جديد');
    expect(document.metadataRows.first.right.label, 'الحصة');
    expect(document.blocks.any((b) => b.label == 'مقدمة'), isTrue);
    expect(document.blocks.any((b) => b.text == 'شرح الدرس'), isTrue);
    expect(document.blocks.last.label, 'تطبيق');
  });

  test('sheet metadata follows editor order, preserves date and custom labels', () {
    const entry = DailyPlanEntry(id: 'ordered', dayLabel: 'DAY', dateText: 'DATE',
      focus: 'FOCUS', subject: 'SUBJECT', topicTitle: 'TOPIC', grade: 'GRADE', content: 'CONTENT',
      sheetLabels: {'dayDate': 'CUSTOM'});
    final sheet = DailyPlanDocument.fromEntry(entry: entry, visibleColumns: const {});
    expect(sheet.sheetMetadata.map((f) => f.id),
        ['dayLabel', 'dateText', 'subject', 'topicTitle', 'grade']);
    expect(sheet.sheetMetadata.map((f) => f.value), ['DAY', 'DATE', 'SUBJECT', 'TOPIC', 'GRADE']);
    expect(sheet.sheetMetadata.first.label, 'CUSTOM');
    expect(sheet.sheetMetadata[1].labelId, isNull);
    expect(() => sheet.sheetMetadata.clear(), throwsUnsupportedError);
  });

  test('empty optional notes do not add a block', () {
    const entry = DailyPlanEntry(id: '', dayLabel: '', focus: '', content: '');
    final document = DailyPlanDocument.fromEntry(
      entry: entry,
      visibleColumns: const {'notes', 'homework'},
    );
    expect(document.metadataRows[0].right.value, '—');
    expect(document.blocks.any((block) => block.label == 'ملاحظات'), isFalse);
    expect(document.blocks.any((block) => block.label == 'الواجب'), isTrue);
  });
}
