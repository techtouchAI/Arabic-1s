import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:bayan/data/local/print_document_exporter.dart';
import 'package:bayan/data/local/question_pdf.dart';
import 'package:bayan/domain/services/textbook_review_plan.dart';
import 'package:bayan/domain/models/question_print_settings.dart';
import 'package:bayan/domain/models/study_plan.dart';
import 'package:bayan/domain/services/question_print_plan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

import 'test_harness.dart';

XmlDocument document(List<int> bytes) {
  final zip = ZipDecoder().decodeBytes(bytes);
  for (final file in zip.files) {
    if (file.name.endsWith('.xml') || file.name.endsWith('.rels')) {
      expect(() => XmlDocument.parse(utf8.decode(file.content as List<int>)), returnsNormally);
    }
  }
  expect(zip.findFile('word/fonts/regular.odttf'), isNotNull);
  expect(zip.findFile('word/fonts/bold.odttf'), isNotNull);
  return XmlDocument.parse(utf8.decode(zip.findFile('word/document.xml')!.content as List<int>));
}

String text(XmlDocument doc) => doc.findAllElements('w:t').map((e) => e.innerText).join(' ');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('daily Word retains long text, optional fields, font and topic boundaries', () async {
    final content = List.generate(100, (i) => 'L${i.toString().padLeft(3, '0')} نَصّ & عربي').join('\n');
    final entry = DailyPlanEntry(id: 'one', dayLabel: 'الأحد', focus: 'قواعد', content: content,
        homework: 'HIDDENHOMEWORK', notes: 'VISIBLE NOTE', topicTitle: 'عنوان الدرس',
        sheetTitle: 'عنوان الورقة المعدل', sheetLabels: {'warmup': 'عنوان التمهيد المعدل'});
    final next = entry.copyWith(id: 'two', content: 'LAST TOPIC');
    final plans = StudyPlans(annualRows: const [], dailyEntries: [entry, next],
        settings: const StudyPlanSettings(font: QuestionPrintFont.amiri,
            visibleDailyColumns: {'focus', 'notes'}, lineSpacing: 3));
    final doc = document(await PrintDocumentExporter.plan(plans, StudyPlanMode.daily,
        teacherName: 'أستاذ', bundle: DiskAssetBundle()));
    final body = text(doc);
    for (var i = 0; i < 100; i++) {
      expect(body, contains('L${i.toString().padLeft(3, '0')} نَصّ & عربي'));
    }
    expect(body, contains('عنوان الدرس'));
    expect(body, contains('عنوان الورقة المعدل'));
    expect(body, contains('عنوان التمهيد المعدل'));
    expect(body, contains('LAST TOPIC'));
    expect(body, contains('VISIBLE NOTE'));
    expect(body, isNot(contains('HIDDENHOMEWORK')));
    expect(doc.findAllElements('w:br').where((e) => e.getAttribute('w:type') == 'page').length, 2);
    expect(doc.findAllElements('w:pgSz').single.getAttribute('w:w'), '11906');
    expect(doc.findAllElements('w:bidi'), isNotEmpty);
    expect(doc.findAllElements('w:jc').any((e) => e.getAttribute('w:val') == 'right'), isTrue);
    expect(doc.findAllElements('w:lang').any((e) => e.getAttribute('w:bidi') == 'ar-IQ'), isTrue);
    // Nine sheet fields per topic plus the teacher/school furniture line
    // that opens each topic page.
    expect(doc.findAllElements('w:tbl').length, 20);
    expect(doc.findAllElements('w:bidiVisual').length, 20);
    expect(doc.findAllElements('w:color').any((e) => e.getAttribute('w:val') == 'A13E2C'), isTrue);
    final one = document(await PrintDocumentExporter.plan(plans, StudyPlanMode.daily,
        topic: entry, bundle: DiskAssetBundle()));
    expect(text(one), isNot(contains('LAST TOPIC')));
    expect(one.findAllElements('w:br').where((e) => e.getAttribute('w:type') == 'page'), isEmpty);
  });

  test('daily Word follows the editable sheet order in separate cells', () async {
    const entry = DailyPlanEntry(id: 'ordered', dayLabel: 'DAY', dateText: 'DATE',
        focus: 'FOCUS', subject: 'SUBJECT', topicTitle: 'TOPIC', grade: 'GRADE', content: 'CONTENT',
        sheetLabels: {'dayDate': 'CUSTOM LABEL'});
    const plans = StudyPlans(annualRows: [], dailyEntries: [entry],
        settings: StudyPlanSettings(visibleDailyColumns: {}));
    final doc = document(await PrintDocumentExporter.plan(plans, StudyPlanMode.daily,
        topic: entry, bundle: DiskAssetBundle()));
    final body = text(doc);
    final ordered = ['CUSTOM LABEL', 'DAY', 'DATE', 'المادة', 'SUBJECT',
        'الموضوع', 'TOPIC', 'الصف والشعبة', 'GRADE'];
    var previous = -1;
    for (final item in ordered) {
      final position = body.indexOf(item, previous + 1);
      expect(position, greaterThan(previous), reason: item);
      previous = position;
    }
    final firstRow = doc.findAllElements('w:tbl').first;
    final cells = firstRow.findAllElements('w:tc').toList();
    expect(cells, hasLength(2));
    expect(cells[0].innerText, contains('CUSTOM LABEL'));
    expect(cells[1].innerText, contains('DAY'));
    expect(firstRow.findAllElements('w:bidiVisual'), isNotEmpty);
    expect(firstRow.findAllElements('w:tcBorders'), hasLength(2));
    expect(firstRow.findAllElements('w:shd'), hasLength(2));
    expect(doc.findAllElements('w:pBdr'), isNotEmpty);
  });

  test('annual Word has repeated header and obeys visible columns', () async {
    const row = AnnualPlanRow(id: 'unit-1', sectionLabel: 'قسم', unitId: 'x', unitLabel: 'عنوان',
        unitTitle: '', pages: 'SECRET PAGES', lessons: <AnnualPlanLesson>[
          AnnualPlanLesson(lesson: 'الأول', topic: 'SECRET TOPIC', count: 2),
        ]);
    const plans = StudyPlans(annualRows: [row], dailyEntries: [],
        settings: StudyPlanSettings(visibleAnnualColumns: {'unit', 'count'}));
    final doc = document(await PrintDocumentExporter.plan(plans, StudyPlanMode.annual, bundle: DiskAssetBundle()));
    expect(doc.findAllElements('w:tblHeader'), hasLength(1));
    expect(text(doc), contains('عنوان'));
    expect(text(doc), contains('درسان'));
    expect(text(doc), isNot(contains('SECRET')));
    // Two header cells, one section row spanning both columns, two cells.
    expect(doc.findAllElements('w:tc'), hasLength(5));
    expect(text(doc), contains('قسم'));
    expect(doc.findAllElements('w:gridSpan').single.getAttribute('w:val'), '2');
    expect(doc.findAllElements('w:vMerge'), isEmpty);
  });

  test('annual Word merges the unit cell over its lesson rows, as the guide does', () async {
    const row = AnnualPlanRow(id: 'unit-1', sectionLabel: '', unitId: 'x', unitLabel: 'الأولى',
        unitTitle: '', lessons: <AnnualPlanLesson>[
          AnnualPlanLesson(lesson: 'الأول: المطالعة والنصوص', topic: 'سورة النمل', count: 2),
          AnnualPlanLesson(lesson: 'الثاني: قواعد اللغة العربية', topic: 'أقسام الكلام', count: 2),
          AnnualPlanLesson(lesson: 'النص التقويمي', topic: 'قصيدة', count: 1),
        ]);
    const plans = StudyPlans(annualRows: [row], dailyEntries: []);
    final doc = document(await PrintDocumentExporter.plan(plans, StudyPlanMode.annual, bundle: DiskAssetBundle()));
    final rows = doc.findAllElements('w:tr').toList();
    // Header + one row per lesson.
    expect(rows, hasLength(4));
    final merges = doc.findAllElements('w:vMerge').toList();
    expect(merges, hasLength(3));
    expect(merges.first.getAttribute('w:val'), 'restart');
    expect(merges.skip(1).every((m) => m.getAttribute('w:val') == null), isTrue);
    expect(rows[1].findAllElements('w:tc').first.innerText, contains('الأولى'));
    expect(rows[3].innerText, contains('درس واحد'));
    expect(text(doc), contains('المجموع: ٥ دروس'));
  });

  test('annual Word applies row spacing, heading size and the totals band', () async {
    const row = AnnualPlanRow(id: 'unit-1', sectionLabel: '', unitId: 'x', unitLabel: 'عنوان',
        unitTitle: 'فرعي', pages: '10', lessons: <AnnualPlanLesson>[
          AnnualPlanLesson(lesson: 'الأول', topic: 'قراءة', count: 2),
        ]);
    const plans = StudyPlans(annualRows: [row], dailyEntries: [],
        settings: StudyPlanSettings(headingFontSize: 16, rowSpacing: 7.5));
    final doc = document(await PrintDocumentExporter.plan(plans, StudyPlanMode.annual, bundle: DiskAssetBundle()));
    final margins = doc.findAllElements('w:tblCellMar').single;
    expect(margins.findElements('w:top').single.getAttribute('w:w'), '150');
    expect(margins.findElements('w:bottom').single.getAttribute('w:w'), '150');
    final header = doc.findAllElements('w:tr').first;
    expect(header.findAllElements('w:tblHeader'), hasLength(1));
    String headerSize(String label) => header.findAllElements('w:tc')
        .firstWhere((cell) => cell.innerText.contains(label))
        .findAllElements('w:sz').first.getAttribute('w:val')!;
    expect(headerSize('الوحدة'), '32');
    // Short columns set their header word at the body size (11 pt).
    expect(headerSize('عدد الدروس'), '22');
    expect(text(doc), contains('فرعي'));
    expect(text(doc), contains('المجموع'));
  });

  test('annual Word fits column widths to their text', () async {
    final library = loadTestContentSync().library;
    final plans = StudyPlans(annualRows: buildDefaultAnnualPlan(library), dailyEntries: const [],
        settings: const StudyPlanSettings(visibleAnnualColumns: StudyPlanColumns.allAnnualIds));
    final doc = document(await PrintDocumentExporter.plan(plans, StudyPlanMode.annual, bundle: DiskAssetBundle()));
    final widths = <String, int>{};
    final ids = StudyPlanColumns.annual.map((c) => c.id).toList();
    final grid = doc.findAllElements('w:gridCol').toList();
    expect(grid, hasLength(ids.length));
    for (var i = 0; i < ids.length; i++) {
      widths[ids[i]] = int.parse(grid[i].getAttribute('w:w')!);
    }
    expect(widths.values.fold<int>(0, (a, b) => a + b), closeTo(10466, ids.length));
    // Short columns are only as wide as their header word or value
    // (under 75 pt); the text columns share the remaining width.
    for (final compact in <String>['index', 'pages', 'count', 'week']) {
      expect(widths[compact]!, lessThan(1500), reason: compact);
      for (final text in <String>['lesson', 'topic']) {
        expect(widths[compact]!, lessThan(widths[text]!), reason: '$compact < $text');
      }
    }
    expect(text(doc), isNot(contains('ملاحظات')));
  });

  test('guide-solutions PDF uses the question PDF pipeline', () async {
    final library = loadTestContentSync().library;
    final plan = TextbookReviewPlan.forUnit(library, library.unitById('p1-u1')!);
    final bytes = await QuestionPrinter.buildTextbookReviewPdfBytes(plan, QuestionPrintFont.plex,
        bundle: DiskAssetBundle());
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  test('questions and summary use selected data and answer option', () async {
    final content = await loadTestContent();
    final units = content.library.units.where((u) => u.questions.isNotEmpty).toList();
    final ids = <String>{units.first.id};
    final plan = QuestionPrintPlan.fromSelection(units, ids,
        settings: const QuestionPrintSettings(includeAnswers: false));
    final doc = document(await PrintDocumentExporter.questions(plan, 'الأول', bundle: DiskAssetBundle()));
    final body = text(doc);
    expect(body, contains(plan.sections.first.heading));
    expect(body, isNot(contains('الجواب:')));
    final summary = StudentSummaryPlan.fromSelection(units, ids,
        lessons: content.library.lessons, settings: const QuestionPrintSettings());
    final summaryDoc = document(await PrintDocumentExporter.summary(summary, 'الأول', bundle: DiskAssetBundle()));
    expect(text(summaryDoc), contains(summary.units.first.lessonTitle));
  });
}
