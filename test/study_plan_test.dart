import 'dart:convert';

import 'package:bayan/data/local/content_loader.dart';
import 'package:bayan/domain/models/library.dart';
import 'package:bayan/domain/models/question_print_settings.dart';
import 'package:bayan/data/study_plan_pdf.dart';
import 'package:bayan/domain/models/sheet_insert.dart';
import 'package:bayan/domain/models/study_plan.dart';
import 'package:bayan/domain/services/study_plan_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final LoadedAppContent content = loadTestContentSync();

  /// Sheets of the default daily plan of [part]: one per guide session of its
  /// units (٦٢ / ٥٦), and none for the units outside the guide's table.
  int expectedDailySheets(CurriculumPart part) => part == CurriculumPart.part1 ? 62 : 56;

  group('default annual plan', () {
    test('reproduces the guide semester table: units, lessons, topics and counts', () {
      final plans = buildDefaultAnnualPlan(content.library);

      // الخطة الفصلية (ص ١٨–٢٢): ١٠ وحدات للجزء الأول و٩ للجزء الثاني، ولا
      // أسطر خارج جدول الدليل (لا مقدمة ولا مرجع إملاء).
      expect(plans, hasLength(19));
      expect(plans.take(10).map((r) => r.unitId),
          List<String>.generate(10, (i) => 'p1-u${i + 1}'));
      expect(plans.skip(10).map((r) => r.unitId),
          List<String>.generate(9, (i) => 'p2-u${i + 1}'));
      expect(plans.take(10).map((r) => r.sectionLabel).toSet(),
          <String>{'الجزء الأول (الفصل الدراسي الأول)'});
      expect(plans.skip(10).map((r) => r.sectionLabel).toSet(),
          <String>{'الجزء الثاني (الفصل الدراسي الثاني)'});

      const guideLessons = <String, int>{
        'p1-u1': 8, 'p1-u2': 6, 'p1-u3': 5, 'p1-u4': 7, 'p1-u5': 7,
        'p1-u6': 5, 'p1-u7': 8, 'p1-u8': 5, 'p1-u9': 4, 'p1-u10': 7,
        'p2-u1': 7, 'p2-u2': 7, 'p2-u3': 7, 'p2-u4': 5, 'p2-u5': 7,
        'p2-u6': 6, 'p2-u7': 5, 'p2-u8': 7, 'p2-u9': 5,
      };
      for (final row in plans) {
        expect(row.totalLessons, guideLessons[row.unitId], reason: row.unitId);
        // Each line is the guide's: lesson label, topic and count, and the
        // week column is blank for the teacher, as in the guide.
        final guide = content.library.guidePlan.unitPlan(row.unitId)!;
        expect(row.lessons.map((l) => (l.lesson, l.topic, l.count)),
            guide.lessons.map((l) => (l.lesson, l.topic, l.lessons)), reason: row.unitId);
        expect(row.lessons.every((l) => l.week.isEmpty), isTrue, reason: row.unitId);
      }
      expect(plans.take(10).fold(0, (sum, r) => sum + r.totalLessons), 62);
      expect(plans.skip(10).fold(0, (sum, r) => sum + r.totalLessons), 56);

      final u1 = plans.first.lessons;
      expect(u1.map((l) => l.lesson), <String>[
        'الأول: المطالعة والنصوص',
        'الثاني: قواعد اللغة العربية',
        'الثالث: الإملاء والخط',
        'النص التقويمي',
      ]);
      expect(u1.map((l) => l.topic),
          <String>['سورة النمل', 'أقسام الكلام', 'التنوين', 'قصيدة عدي بن زيد']);
      final u7Grammar = plans[6].lessons[1];
      expect((u7Grammar.topic, u7Grammar.count), ('الأسماء الموصولة', 3));

      // Nothing the guide's table does not contain: no exam, no dates.
      final text = jsonEncode(plans.map((r) => r.toJson()).toList());
      expect(text, isNot(contains('امتحان')));
      expect(text, isNot(contains('startWeek')));
      expect(text, isNot(contains('teachingDays')));
    });

    test('is deterministic across generations', () {
      final a = buildDefaultAnnualPlan(content.library);
      final b = buildDefaultAnnualPlan(content.library);
      expect(
        a.map((r) => r.toJson()),
        equals(b.map((r) => r.toJson())),
      );
    });

    test('rows round-trip through JSON', () {
      for (final row in buildDefaultAnnualPlan(content.library)) {
        final restored = AnnualPlanRow.fromJson(
            jsonDecode(jsonEncode(row.toJson())) as Map<String, dynamic>);
        expect(restored.toJson(), row.toJson());
        expect(restored.lessons, row.lessons);
      }
    });

    test('a row saved by the previous layout keeps its texts without counts', () {
      final row = AnnualPlanRow.fromJson(const <String, dynamic>{
        'id': 'annual-2',
        'sectionLabel': 'الجزء الأول — الفصل الدراسي الأول',
        'unitId': 'p1-u1',
        'unitLabel': 'الوحدة الأولى',
        'unitTitle': 'من نعم الله تعالى',
        'pages': 'ص ٩–٣٠',
        'readingTitle': 'سورة النمل',
        'grammarTitle': 'أقسام الكلام',
        'orthographyTitle': '',
        'teachingDays': 8,
        'startWeek': 3,
        'examFocus': 'امتحان نصف السنة',
      });
      expect(row.lessons.map((l) => (l.lesson, l.topic, l.count)), <(String, String, int)>[
        ('المطالعة والنصوص', 'سورة النمل', 0),
        ('قواعد اللغة العربية', 'أقسام الكلام', 0),
      ]);
      expect(row.lessons.first.week, '٣');
      expect(row.totalLessons, 0);
      expect(row.toJson().containsKey('examFocus'), isFalse);
    });

    test('lesson counts are written as in the guide table', () {
      expect(lessonCountLabel(0), '');
      expect(lessonCountLabel(1), 'درس واحد');
      expect(lessonCountLabel(2), 'درسان');
      expect(lessonCountLabel(3), '٣ دروس');
      expect(lessonCountLabel(11), '١١ درساً');
    });
  });

  group('default daily plan', () {
    test('gives every guide session its own sheet, in the guide lesson order', () {
      for (final part in CurriculumPart.values) {
        final entries = buildDefaultDailyPlan(content.library, part);
        expect(entries, hasLength(expectedDailySheets(part)), reason: part.name);
        // «التمهيد» has its own field, so «العرض» starts at step ٢ on every sheet.
        for (final entry in entries) {
          expect(entry.content, isNot(contains('\n\n١- ')), reason: entry.id);
        }
        expect(entries.map((entry) => entry.id).toSet().length, entries.length);
        // Exactly the guide's sessions, unit after unit, and nothing else.
        expect(entries.map((e) => e.id), <String>[
          for (final unit in content.library.unitsForPart(part))
            for (final lesson in content.library.guidePlan.unitPlan(unit.id)!.lessons)
              for (var i = 0; i < lesson.lessons; i++) guideSessionEntryId(unit.id, lesson.kind, i),
        ], reason: part.name);
        expect(entries.map((e) => e.dayLabel),
            List<String>.generate(entries.length, (i) => dayLabelFor(i + 1)));
      }
      final p1 = buildDefaultDailyPlan(content.library, CurriculumPart.part1);
      expect(p1.where((e) => e.id.startsWith('daily-p1-u7-grammar-')), hasLength(3));
      expect(p1.where((e) => e.id.startsWith('daily-p1-u1-evaluative-')), hasLength(2));
    });

    test('every textbook fragment of a core unit reaches one of its sheets', () {
      const guideCategories = <String>{
        'opener', 'reading', 'grammar', 'orthography', 'expression', 'evaluative',
      };
      for (final part in CurriculumPart.values) {
        for (final method in GrammarTeachingMethod.values) {
          final entries = buildDefaultDailyPlan(content.library, part, method: method);
          for (final unit in content.library.unitsForPart(part)) {
            final text = entries
                .where((e) => e.id.startsWith('daily-${unit.id}-'))
                .map((e) => '${e.warmup}\n${e.content}')
                .join('\n');
            for (final topic in unit.topics.where((t) => guideCategories.contains(t.category))) {
              for (final bullet in topic.bullets.where((s) => s.trim().isNotEmpty)) {
                expect(text, contains(bullet), reason: '${unit.id} ${topic.id} ${method.id}');
              }
              for (final item in topic.listItems.where((s) => s.trim().isNotEmpty)) {
                expect(text, contains(item), reason: '${unit.id} ${topic.id}');
              }
              for (final pair in topic.taqwim) {
                if (pair.say.trim().isNotEmpty) expect(text, contains(pair.say));
                if (pair.dontSay.trim().isNotEmpty) expect(text, contains(pair.dontSay));
              }
            }
          }
        }
      }
    });

    test('has no sheets for the introduction or the orthography reference', () {
      for (final part in CurriculumPart.values) {
        for (final method in GrammarTeachingMethod.values) {
          final entries = buildDefaultDailyPlan(content.library, part, method: method);
          expect(entries.where((e) => isOutsideGuideEntryId(e.id)), isEmpty);
          expect(entries.first.id, guideSessionEntryId(part == CurriculumPart.part1 ? 'p1-u1' : 'p2-u1', 'reading', 0));
        }
      }
      expect(isOutsideGuideEntryId('daily-intro-t1'), isTrue);
      expect(isOutsideGuideEntryId('daily-orthography-expression-t3-2'), isTrue);
      expect(isOutsideGuideEntryId('daily-p1-u1-reading-1'), isFalse);
      expect(isOutsideGuideEntryId('daily-custom-3'), isFalse);
    });

    test('sheets follow the guide teaching plan of their lesson type', () {
      final entries = buildDefaultDailyPlan(content.library, CurriculumPart.part1);
      DailyPlanEntry sheet(String id) => entries.firstWhere((e) => e.id == id);
      final plans = content.library.guidePlan.teachingPlans;

      // Reading: two sessions of the integrated reading plan (ص ٢٣).
      final reading1 = sheet('daily-p1-u1-reading-1');
      final reading2 = sheet('daily-p1-u1-reading-2');
      expect(reading1.subject, 'المطالعة والنصوص');
      expect(reading1.focus, 'المطالعة والنصوص — الحصة ١ من ٢');
      expect(reading1.topicTitle, 'سورة النمل');
      expect(reading1.generalGoals, plans['reading']!.generalGoals);
      expect(reading1.content, startsWith('خطة لتدريس المطالعة بالأسلوب التكاملي (دليل المدرس ص ٢٣)'));
      expect(reading1.content, contains('٢- قراءة المدرس الأنموذجية'));
      expect(reading1.content, isNot(contains('١- التمهيد')));
      expect(reading1.warmup, contains('من الكتاب المدرسي (افتتاح الوحدة):'));
      expect(reading1.content, contains('٤- شرح المفردات اللغوية'));
      expect(reading1.content, isNot(contains('٥- القراءة الجهرية للطلبة')));
      expect(reading2.content, contains('٥- القراءة الجهرية للطلبة'));
      expect(reading2.content, contains('٧- الواجب البيتي'));
      expect(reading1.content, contains('توجيهات الدليل ص ٣٤–٣٥:'));
      expect(reading1.warmup, startsWith('اعتمد على التمهيد الموجود في بداية الوحدة'));
      expect(reading1.warmup, contains('تمهيد الوحدة (دليل المدرس):'));
      expect(reading1.specificGoal, contains('الأهداف السلوكية (دليل المدرس'));
      expect(reading1.homework, isEmpty);
      expect(reading2.homework, 'يطلب المدرس إلى طلبته حل التمرينات الخاصة بالموضوع');

      // Grammar: the default inductive method (ص ٢٤).
      final grammar = sheet('daily-p1-u2-grammar-1');
      expect(grammar.subject, 'قواعد اللغة العربية');
      expect(grammar.content, startsWith('خطة تدريس القواعد — الطريقة الاستقرائية'));
      expect(grammar.content, contains('٤- التعميم'));
      expect(grammar.specificGoal, contains('يعرّف المعرب والمبني.'));
      expect(grammar.aids, 'السبورة والأقلام الملونة.');

      // الإملاء والخط: two sheets, handwriting with its own plan (ص ٢٦–٢٧).
      final spelling = sheet('daily-p1-u1-orthography-1');
      final handwriting = sheet('daily-p1-u1-orthography-2');
      expect(spelling.subject, 'الإملاء');
      expect(spelling.warmup, 'ذكّر الطالب أن التنوين من علامات الاسم.');
      expect(handwriting.subject, 'الخط');
      expect(handwriting.content, startsWith('خطة تدريس الخط (دليل المدرس ص ٢٧)'));
      final orthographyTopic =
          content.library.unitById('p1-u1')!.topics.firstWhere((topic) => topic.id == 't8');
      final handwritingHeading = orthographyTopic.bullets.firstWhere((b) => b.startsWith('ب /'));
      expect(handwriting.content, contains(handwritingHeading));
      expect(spelling.content, isNot(contains(handwritingHeading)));
      expect(handwriting.warmup, 'ذكّر الطلبة بالحروف الهجائية.');

      // Oral and written expression are separate sheets (ص ٢٦–٢٧).
      final oral = sheet('daily-p1-u2-expression-1');
      final written = sheet('daily-p1-u2-expression-2');
      expect(oral.subject, 'التعبير الشفهي');
      expect(written.subject, 'التعبير التحريري');
      expect(oral.generalGoals, plans['oral-expression']!.generalGoals);
      expect(written.content, contains('كتابة الموضوع تحريرياً في دفتر التعبير'));
      expect(written.content, contains('اطلب إلى الطلبة البدء بكتابة الموضوع.'));

      // The evaluative text (ص ٢٨) states its specific goal outright.
      final evaluative = sheet('daily-p1-u2-evaluative-1');
      expect(evaluative.specificGoal, startsWith(plans['evaluative']!.specificGoals));
      expect(evaluative.notes, contains('لأن الغرض من النص التقويمي'));
    });

    test('grammar sheets follow the chosen teaching method', () {
      for (final method in GrammarTeachingMethod.values) {
        final entries = buildDefaultDailyPlan(content.library, CurriculumPart.part1, method: method);
        final grammar = entries.where((e) => e.id.startsWith('daily-p1-u7-grammar-')).toList();
        expect(grammar, hasLength(3), reason: method.id);
        expect(grammar.first.content, startsWith('خطة تدريس القواعد — ${method.label}'));
        final steps = grammar.map((e) => e.content).join('\n');
        switch (method) {
          case GrammarTeachingMethod.inductive:
            expect(steps, contains('٣- الربط أو التداعي أو المقارنة أو الموازنة'));
          case GrammarTeachingMethod.deductive:
            expect(grammar.first.content, contains('٢- عرض القاعدة'));
            expect(grammar[1].content, contains('٣- تفصيل القاعدة'));
          case GrammarTeachingMethod.text:
            expect(grammar.first.content, contains('٢- كتابة النص على السبورة وقراءته'));
        }
      }
    });

    test('day labels use Arabic ordinals', () {
      expect(dayLabelFor(1), 'اليوم الأول');
      expect(dayLabelFor(2), 'اليوم الثاني');
      expect(dayLabelFor(10), 'اليوم العاشر');
      expect(dayLabelFor(11), 'اليوم ١١');
    });
  });

  group('StudyPlanSettings', () {
    test('round-trips through JSON and validates sizes', () {
      const settings = StudyPlanSettings(
        font: QuestionPrintFont.amiri,
        bodyFontSize: 11,
        headingFontSize: 15,
      );
      final json = settings.toJson();
      final restored = StudyPlanSettings.fromJson(json);

      expect(restored.font, settings.font);
      expect(restored.bodyFontSize, settings.bodyFontSize);
      expect(restored.headingFontSize, settings.headingFontSize);
      expect(restored.isValid, isTrue);
    });

    test('line spacing persists and invalid saved values are repaired', () {
      const settings = StudyPlanSettings(lineSpacing: 2.5);
      expect(StudyPlanSettings.fromJson(settings.toJson()).lineSpacing, 2.5);
      expect(settings.copyWith(lineSpacing: 7).lineSpacing, 7);
      expect(StudyPlanSettings.fromJson(<String, dynamic>{}).lineSpacing, 0);
      expect(
        StudyPlanSettings.fromJson(<String, dynamic>{'lineSpacing': 99})
            .lineSpacing,
        StudyPlanSettings.maxLineSpacing,
      );
      expect(
        StudyPlanSettings.fromJson(<String, dynamic>{'lineSpacing': 'bad'})
            .lineSpacing,
        0,
      );
      expect(const StudyPlanSettings(lineSpacing: -1).isValid, isFalse);
      expect(const StudyPlanSettings(lineSpacing: 13).isValid, isFalse);
    });

    test('rejects out-of-range font sizes', () {
      const settings = StudyPlanSettings(bodyFontSize: 4, headingFontSize: 15);
      expect(settings.isValid, isFalse);
      expect(StudyPlanSettings.isValidFontSize(20), isTrue);
      expect(StudyPlanSettings.isValidFontSize(21), isFalse);
    });
  });

  group('StudyPlans.sanitize', () {
    test('fills an empty plan with defaults', () {
      final sanitized =
          const StudyPlans(annualRows: <AnnualPlanRow>[], dailyEntries: <DailyPlanEntry>[])
              .sanitize(content.library);
      expect(sanitized.annualRows, hasLength(19));
      expect(sanitized.dailyEntries, hasLength(expectedDailySheets(CurriculumPart.part1)));
      expect(sanitized.dailyLayoutOutdated, isFalse);
      expect(sanitized.annualLayoutOutdated, isFalse);
    });

    test('repairs dangling units and duplicate/empty ids', () {
      const plans = StudyPlans(
        annualRows: <AnnualPlanRow>[
          AnnualPlanRow(
            id: '',
            sectionLabel: 'س',
            unitId: 'p1-u1',
            unitLabel: 'وحدة',
            unitTitle: '',
          ),
          AnnualPlanRow(
            id: '',
            sectionLabel: 'س',
            unitId: 'does-not-exist',
            unitLabel: 'سطر مخصص',
            unitTitle: '',
          ),
        ],
        dailyEntries: <DailyPlanEntry>[
          DailyPlanEntry(id: 'd', dayLabel: 'يوم', focus: 'x', content: ''),
          DailyPlanEntry(id: 'd', dayLabel: 'يوم', focus: 'x', content: ''),
        ],
      );

      final sanitized = plans.sanitize(content.library);
      // كلا السطرين يُحتفظ بهما، لكن رابط الوحدة المعطل يُمسح إلى سطر مخصص.
      expect(sanitized.annualRows, hasLength(2));
      expect(sanitized.annualRows[0].unitId, 'p1-u1');
      expect(sanitized.annualRows[1].unitId, '');
      expect(sanitized.annualRows[0].id, isNot(''));
      expect(sanitized.annualRows[0].id, isNot(sanitized.annualRows[1].id));
      expect(sanitized.dailyEntries, hasLength(2));
      expect(sanitized.dailyEntries[0].id, isNot(sanitized.dailyEntries[1].id));
    });
  });

  group('StudyPlanService', () {
    StudyPlanService makeService() => StudyPlanService(
          library: content.library,
          repository: MemoryStudyPlanRepository(),
        );

    test('loads defaults on first run and persists them', () async {
      final service = makeService();
      final plans = await service.load();
      expect(service.isLoaded, isTrue);
      expect(plans.annualRows, hasLength(19));
      expect(plans.dailyEntries, hasLength(expectedDailySheets(CurriculumPart.part1)));

      final stored = service.persist(plans);
      expect(await stored, isTrue);
    });

    test('new plans use the selected curriculum part', () async {
      final service = StudyPlanService(
        library: content.library,
        repository: MemoryStudyPlanRepository(),
        defaultPart: CurriculumPart.part2,
      );
      final plans = await service.load();
      expect(plans.dailyEntries, hasLength(expectedDailySheets(CurriculumPart.part2)));
      expect(plans.dailyEntries.where((e) => e.id.startsWith('daily-p2-')), hasLength(56));
      expect(plans.dailyEntries.where((e) => e.id.startsWith('daily-p1-')), isEmpty);
    });

    test('regenerates defaults when the stored document is corrupt', () async {
      final repository = MemoryStudyPlanRepository(
        initial: '{ this is not valid json',
      );
      final service = StudyPlanService(
        library: content.library,
        repository: repository,
      );
      final plans = await service.load();
      expect(plans.annualRows, hasLength(19));
    });

    test('editing rows and entries persists and keeps the sheet valid', () async {
      final service = makeService();
      await service.load();
      final plans = service.plans;

      final first = plans.annualRows.first;
      service.updateAnnualRow(first.copyWith(
        unitLabel: 'وحدة معدلة',
        lessons: <AnnualPlanLesson>[first.lessons.first.copyWith(week: 'الأول')],
      ));
      expect(service.plans.annualRows.first.unitLabel, 'وحدة معدلة');
      expect(service.plans.annualRows.first.lessons.single.week, 'الأول');

      final entry = plans.dailyEntries.first;
      service.updateDailyEntry(entry.copyWith(done: true, homework: 'واجب'));
      expect(service.plans.dailyEntries.first.done, isTrue);
      expect(service.plans.dailyEntries.first.homework, 'واجب');

      service.appendAnnualRow(
        const AnnualPlanRow(
          id: 'annual-x',
          sectionLabel: 'سطر',
          unitId: '',
          unitLabel: 'سطر جديد',
          unitTitle: '',
          lessons: <AnnualPlanLesson>[AnnualPlanLesson(lesson: 'مراجعة', topic: '', count: 3)],
        ),
      );
      expect(service.plans.annualRows, hasLength(20));

      service.removeAnnualRow('annual-x');
      expect(service.plans.annualRows, hasLength(19));
    });

    test('column visibility and settings are applied', () async {
      final service = makeService();
      await service.load();
      // The guide's columns are shown by default; the extras are optional.
      expect(service.plans.settings.visibleAnnualColumns, StudyPlanColumns.defaultAnnualIds);
      service.setAnnualColumnVisible('week', false);
      expect(
        service.plans.settings.visibleAnnualColumns.contains('week'),
        isFalse,
      );
      service.setAnnualColumnVisible('pages', true);
      expect(
        service.plans.settings.visibleAnnualColumns.contains('pages'),
        isTrue,
      );

      service.updateSettings(
        const StudyPlanSettings(bodyFontSize: 12, headingFontSize: 18),
      );
      expect(service.plans.settings.bodyFontSize, 12);
      expect(service.plans.settings.headingFontSize, 18);
    });

    test('backup export and restore round-trip', () async {
      final service = makeService();
      await service.load();
      service.updateAnnualRow(
        service.plans.annualRows.first.copyWith(unitLabel: 'موحفظ'),
      );

      final backup = service.exportBackupJson();

      final restoredService = StudyPlanService(
        library: content.library,
        repository: MemoryStudyPlanRepository(),
      );
      final restored = await restoredService.restoreFromBackup(backup);
      expect(restored.annualRows.first.unitLabel, 'موحفظ');
    });

    test('a plan saved with the per-topic layout is flagged and rebuilt on request', () async {
      final legacy = StudyPlans(
        annualRows: buildDefaultAnnualPlan(content.library),
        dailyEntries: const <DailyPlanEntry>[
          DailyPlanEntry(id: 'daily-p1-u1-t2', dayLabel: 'اليوم الأول', focus: 'تمهيد وقراءة', content: 'قديم'),
        ],
        settings: const StudyPlanSettings(bodyFontSize: 13),
      ).toJson()
        ..remove('dailyLayout');
      final service = StudyPlanService(
        library: content.library,
        repository: MemoryStudyPlanRepository(initial: jsonEncode(legacy)),
      );
      final loaded = await service.load();
      expect(loaded.dailyLayoutOutdated, isTrue);
      expect(loaded.dailyEntries.single.content, 'قديم');

      service.updateAnnualRow(loaded.annualRows.first.copyWith(unitLabel: 'وحدة معدلة'));
      final rebuilt = await service.regenerateDaily(part: CurriculumPart.part1);
      expect(rebuilt.dailyLayoutOutdated, isFalse);
      expect(rebuilt.dailyEntries, hasLength(expectedDailySheets(CurriculumPart.part1)));
      expect(rebuilt.annualRows.first.unitLabel, 'وحدة معدلة');
      expect(rebuilt.settings.bodyFontSize, 13);

      final reloaded = await StudyPlanService(
        library: content.library,
        repository: MemoryStudyPlanRepository(initial: jsonEncode(rebuilt.toJson())),
      ).load();
      expect(reloaded.dailyLayoutOutdated, isFalse);
    });

    test('an annual plan saved with the previous layout is flagged and rebuilt on request', () async {
      final legacy = <String, dynamic>{
        'annualRows': <Map<String, dynamic>>[
          <String, dynamic>{
            'id': 'annual-1', 'sectionLabel': 'مقدمة المنهج التكاملي', 'unitId': 'intro',
            'unitLabel': 'المقدمة', 'unitTitle': '', 'pages': '', 'readingTitle': 'تمهيد',
            'grammarTitle': '', 'teachingDays': 2, 'startWeek': 1, 'examFocus': 'تمهيد المنهج',
          },
        ],
        'dailyEntries': <Map<String, dynamic>>[
          const DailyPlanEntry(id: 'daily-x', dayLabel: 'اليوم الأول', focus: 'مراجعة', content: 'محفوظ')
              .toJson(),
        ],
        'settings': <String, dynamic>{
          ...const StudyPlanSettings(bodyFontSize: 13).toJson(),
          'visibleAnnualColumns': <String>['index', 'unit', 'reading', 'days', 'week', 'exam'],
        },
        'dailyLayout': StudyPlans.currentDailyLayout,
      };
      final service = StudyPlanService(
        library: content.library,
        repository: MemoryStudyPlanRepository(initial: jsonEncode(legacy)),
      );
      final loaded = await service.load();
      // The teacher's saved rows stay until the rebuild is accepted.
      expect(loaded.annualLayoutOutdated, isTrue);
      expect(loaded.annualRows.single.lessons.single.topic, 'تمهيد');
      // The old column choices map onto the guide's columns.
      expect(loaded.settings.visibleAnnualColumns,
          <String>{'index', 'unit', 'lesson', 'topic', 'count', 'week'});

      final rebuilt = await service.regenerateAnnual();
      expect(rebuilt.annualLayoutOutdated, isFalse);
      expect(rebuilt.annualRows, hasLength(19));
      expect(rebuilt.totalLessons, 62 + 56);
      expect(rebuilt.dailyEntries.single.content, 'محفوظ');
      expect(rebuilt.settings.bodyFontSize, 13);

      final reloaded = await StudyPlanService(
        library: content.library,
        repository: MemoryStudyPlanRepository(initial: jsonEncode(rebuilt.toJson())),
      ).load();
      expect(reloaded.annualLayoutOutdated, isFalse);
      expect(reloaded.annualRows.map((r) => r.toJson()), rebuilt.annualRows.map((r) => r.toJson()));
    });

    test('saved guide sheets outside the guide table are flagged and removed on request', () async {
      final guideSheets = buildDefaultDailyPlan(content.library, CurriculumPart.part1);
      // A plan saved when the introduction and the orthography reference had
      // sheets: two before the guide sheets and one after.
      final saved = <DailyPlanEntry>[
        DailyPlanEntry(id: 'daily-intro-t1', dayLabel: dayLabelFor(1), focus: 'تمهيد وقراءة', content: 'مقدمة'),
        DailyPlanEntry(id: 'daily-intro-t2', dayLabel: dayLabelFor(2), focus: 'تمهيد وقراءة', content: 'مقدمة'),
        for (var i = 0; i < guideSheets.length; i++) guideSheets[i].copyWith(dayLabel: dayLabelFor(i + 3)),
        DailyPlanEntry(id: 'daily-orthography-expression-t1', dayLabel: dayLabelFor(guideSheets.length + 3),
            focus: 'الإملاء والتعبير', content: 'مرجع'),
      ];
      saved[2] = saved[2].copyWith(dateText: '٢٠٢٦/١٢/٠٢', done: true);
      saved[3] = saved[3].copyWith(dayLabel: 'الأحد');
      final service = StudyPlanService(
        library: content.library,
        repository: MemoryStudyPlanRepository(initial: jsonEncode(StudyPlans(
          annualRows: buildDefaultAnnualPlan(content.library),
          dailyEntries: saved,
        ).toJson())),
      );
      final loaded = await service.load();
      // Nothing is removed until the teacher accepts.
      expect(loaded.hasSheetsOutsideGuide, isTrue);
      expect(loaded.dailyEntries, hasLength(guideSheets.length + 3));

      final cleaned = await service.removeSheetsOutsideGuide();
      expect(cleaned.hasSheetsOutsideGuide, isFalse);
      expect(cleaned.dailyEntries.map((e) => e.id), guideSheets.map((e) => e.id));
      // The teacher's edits stay; generated day labels follow the new order.
      expect(cleaned.dailyEntries[0].dayLabel, dayLabelFor(1));
      expect(cleaned.dailyEntries[0].dateText, '٢٠٢٦/١٢/٠٢');
      expect(cleaned.dailyEntries[0].done, isTrue);
      expect(cleaned.dailyEntries[1].dayLabel, 'الأحد');
      expect(cleaned.dailyEntries[2].dayLabel, dayLabelFor(3));
      expect(cleaned.dailyEntries.last.dayLabel, dayLabelFor(guideSheets.length));

      final fresh = await makeService().load();
      expect(fresh.hasSheetsOutsideGuide, isFalse);
    });

    test('switching the grammar method rewrites only the grammar sheets', () async {
      final service = makeService();
      await service.load();
      final before = service.plans.dailyEntries;
      final reading = before.firstWhere((e) => e.id == 'daily-p1-u1-reading-1');
      service.updateDailyEntry(reading.copyWith(warmup: 'تمهيد المدرس'));
      final grammar = before.firstWhere((e) => e.id == 'daily-p1-u1-grammar-1');
      service.updateDailyEntry(grammar.copyWith(dateText: '٢٠٢٦/١٢/٠٢', done: true));

      final after = await service.setGrammarMethod(GrammarTeachingMethod.text, part: CurriculumPart.part1);
      expect(after.settings.grammarMethod, GrammarTeachingMethod.text);
      expect(after.dailyEntries, hasLength(before.length));
      final rewritten = after.dailyEntries.firstWhere((e) => e.id == 'daily-p1-u1-grammar-1');
      expect(rewritten.content, startsWith('خطة تدريس القواعد — طريقة النص'));
      expect(rewritten.dateText, '٢٠٢٦/١٢/٠٢');
      expect(rewritten.done, isTrue);
      expect(after.dailyEntries.firstWhere((e) => e.id == 'daily-p1-u1-reading-1').warmup, 'تمهيد المدرس');

      // A reset keeps the chosen method and the sheet settings, but drops
      // content that lives on the sheets (inserted pictures/shapes).
      service.updateSettings(service.plans.settings.copyWith(
        inserts: const <SheetInsert>[
          SheetInsert(
            id: 'shape_keep_out',
            kind: SheetInsertKind.shape,
            shape: SheetShape.rectangle,
          ),
        ],
      ));
      expect(service.plans.settings.inserts, hasLength(1));
      await service.resetToDefaults(part: CurriculumPart.part1);
      expect(service.plans.settings.grammarMethod, GrammarTeachingMethod.text);
      expect(service.plans.settings.inserts, isEmpty,
          reason: 'inserted pictures/shapes are plan content');
      expect(
        service.plans.dailyEntries.firstWhere((e) => e.id == 'daily-p1-u1-grammar-1').content,
        startsWith('خطة تدريس القواعد — طريقة النص'),
      );
    });

    test('the grammar method round-trips through the saved settings', () {
      const settings = StudyPlanSettings(grammarMethod: GrammarTeachingMethod.deductive);
      expect(StudyPlanSettings.fromJson(settings.toJson()), settings);
      expect(StudyPlanSettings.fromJson(const <String, dynamic>{}).grammarMethod,
          GrammarTeachingMethod.inductive);
      expect(StudyPlanSettings.fromJson(const <String, dynamic>{'grammarMethod': 'bogus'}).grammarMethod,
          GrammarTeachingMethod.inductive);
      expect(settings.resetTypography().grammarMethod, GrammarTeachingMethod.deductive);
    });
  });

  group('AppState integration', () {
    test('exposes a lazily loaded plan service with defaults', () async {
      final state = createTestAppState();
      expect(state.studyPlans.isLoaded, isFalse);

      await state.initStudyPlans();

      expect(state.studyPlans.isLoaded, isTrue);
      expect(state.studyPlans.plans.annualRows, hasLength(19));
      expect(state.studyPlans.plans.dailyEntries, hasLength(expectedDailySheets(CurriculumPart.part1)));
    });

    test('plan edits notify listeners and persist', () async {
      final state = createTestAppState();
      await state.initStudyPlans();

      var notifications = 0;
      state.addListener(() => notifications++);

      final row = state.studyPlans.plans.annualRows.first;
      state.updateAnnualRow(row.copyWith(unitLabel: 'تغيير'));
      expect(state.studyPlans.plans.annualRows.first.unitLabel, 'تغيير');
      expect(notifications, greaterThan(0));
    });
  });

  group('A4 plan PDF', () {
    test('annual plan renders to a valid A4 PDF', () async {
      final service = StudyPlanService(
        library: content.library,
        repository: MemoryStudyPlanRepository(),
      );
      await service.load();

      final bytes = await StudyPlanPdf.buildPlanPdfBytes(
        mode: StudyPlanMode.annual,
        plans: service.plans,
        bundle: DiskAssetBundle(),
      );

      expect(bytes.isNotEmpty, isTrue);
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    });

    test('daily plan renders to a valid A4 PDF', () async {
      final service = StudyPlanService(
        library: content.library,
        repository: MemoryStudyPlanRepository(),
      );
      await service.load();

      final bytes = await StudyPlanPdf.buildPlanPdfBytes(
        mode: StudyPlanMode.daily,
        plans: service.plans,
        bundle: DiskAssetBundle(),
      );

      expect(bytes.isNotEmpty, isTrue);
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('rejects invalid typography before rendering', () async {
      final service = StudyPlanService(
        library: content.library,
        repository: MemoryStudyPlanRepository(),
      );
      await service.load();
      service.updateSettings(
        const StudyPlanSettings(bodyFontSize: 1, headingFontSize: 1),
      );

      await expectLater(
        StudyPlanPdf.buildPlanPdfBytes(
          mode: StudyPlanMode.annual,
          plans: service.plans,
          bundle: DiskAssetBundle(),
        ),
        throwsArgumentError,
      );
    });

    test('topic PDF accepts configured line spacing', () async {
      final service = StudyPlanService(
        library: content.library,
        repository: MemoryStudyPlanRepository(),
      );
      await service.load();
      service.updateSettings(service.plans.settings.copyWith(lineSpacing: 5));
      final bytes = await StudyPlanPdf.buildTopicPdfBytes(
        entry: service.plans.dailyEntries.first,
        plans: service.plans,
        bundle: DiskAssetBundle(),
      );
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    });

    test('single topic sheet renders to a valid A4 PDF', () async {
      final service = StudyPlanService(
        library: content.library,
        repository: MemoryStudyPlanRepository(),
      );
      await service.load();

      final bytes = await StudyPlanPdf.buildTopicPdfBytes(
        entry: service.plans.dailyEntries.first,
        plans: service.plans,
        bundle: DiskAssetBundle(),
      );

      expect(bytes.isNotEmpty, isTrue);
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    });

    test('long vocalized topic and edited fields span A4 pages', () async {
      final service = StudyPlanService(
        library: content.library,
        repository: MemoryStudyPlanRepository(),
      );
      await service.load();
      const line = 'أَقْسَامُ الكَلام إِيمانٌ مُؤَكَّدٌ بِيئَةٌ وآيَةٌ.\n';
      final longText = List<String>.filled(180, line).join();
      final entry = service.plans.dailyEntries.first.copyWith(
        content: longText,
        specificGoal: longText,
      );

      final bytes = await StudyPlanPdf.buildTopicPdfBytes(
        entry: entry,
        plans: service.plans,
        bundle: DiskAssetBundle(),
      );

      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      expect(entry.content, longText);
      expect(entry.specificGoal, longText);
    });
  });

  group('daily sheet fields', () {
    test('default entries fill every file-style sheet field', () {
      final entries =
          buildDefaultDailyPlan(content.library, CurriculumPart.part1);

      expect(entries, hasLength(expectedDailySheets(CurriculumPart.part1)));
      for (final entry in entries) {
        expect(entry.dayLabel, isNotEmpty);
        expect(entry.subject, isNotEmpty);
        expect(entry.topicTitle, isNotEmpty);
        expect(entry.grade, DailyPlanSheetDefaults.grade);
        expect(entry.specificGoal, isNotEmpty);
        expect(entry.warmup, isNotEmpty);
        expect(entry.aids, isNotEmpty);
        expect(entry.content, isNotEmpty);
        // The guide's general goals of the lesson type replace the fixed line.
        expect(entry.generalGoals, isNot(DailyPlanSheetDefaults.generalGoals), reason: entry.id);
        expect(entry.generalGoals, isNotEmpty, reason: entry.id);
      }
    });

    test('stored rows from the old schema keep their content and defaults', () {
      final restored = DailyPlanEntry.fromJson(<String, dynamic>{
        'id': 'old-1',
        'dayLabel': 'اليوم الأول',
        'focus': 'تمهيد وقراءة',
        'content': 'نص محفوظ',
      });

      expect(restored.dayLabel, 'اليوم الأول');
      expect(restored.content, 'نص محفوظ');
      expect(restored.grade, DailyPlanSheetDefaults.grade);
      expect(restored.generalGoals, DailyPlanSheetDefaults.generalGoals);
      expect(restored.aids, DailyPlanSheetDefaults.aids);
      expect(restored.done, isFalse);
      // Older rows leave the topic fields empty — the sheet falls back to
      // the focus-derived lines at display time.
      expect(restored.subject, isEmpty);
      expect(restored.topicTitle, isEmpty);
    });

    test('copyWith edits every sheet field and round-trips JSON', () {
      const entry = DailyPlanEntry(
        id: 'e1',
        dayLabel: 'اليوم الأول',
        focus: 'تمهيد وقراءة',
        content: 'محتوى',
      );
      final edited = entry.copyWith(
        dateText: '٢ شعبان ١٤٤٧',
        sheetTitle: 'عنوان قابل للتعديل',
        subject: 'اللغة العربية',
        topicTitle: 'درس مخصص',
        grade: 'الأول',
        generalGoals: 'أهداف مخصصة',
        specificGoal: 'هدف مخصص',
        warmup: 'تمهيد مخصص',
        aids: 'وسائل مخصصة',
        homework: 'واجب مخصص',
        notes: 'ملاحظة مخصصة',
        done: true,
      );

      expect(edited.dateText, '٢ شعبان ١٤٤٧');
      expect(edited.sheetTitle, 'عنوان قابل للتعديل');
      expect(edited.subject, 'اللغة العربية');
      expect(edited.topicTitle, 'درس مخصص');
      expect(edited.generalGoals, 'أهداف مخصصة');
      expect(edited.specificGoal, 'هدف مخصص');
      expect(edited.warmup, 'تمهيد مخصص');
      expect(edited.aids, 'وسائل مخصصة');
      expect(edited.homework, 'واجب مخصص');
      expect(edited.notes, 'ملاحظة مخصصة');
      expect(edited.done, isTrue);

      final roundTrip = DailyPlanEntry.fromJson(edited.toJson());
      expect(roundTrip.toJson(), edited.toJson());
    });

    test('focus helpers produce the sheet header lines', () {
      expect(subjectForFocus('تمهيد وقراءة'), isNotEmpty);
      expect(subjectForFocus('القواعد (١)'), isNotEmpty);
      expect(DailyPlanSheetDefaults.title, 'اللغة العربية');
      expect(DailyPlanSheetDefaults.separator, contains('*'));
    });
  });
}
