/// Lesson distribution, teaching plans and per-lesson daily sessions
/// transcribed from the official teacher's guide (دليل المدرس الرسمي المعتمد
/// للصف الأول المتوسط).
///
/// Parsed from `assets/content/teacher_guide_plan.json`, which
/// `tools/teacher_guide_plan.py` builds from `docs/teacher-guide/` and the
/// curriculum. The annual plan takes each unit's lesson count from here; the
/// daily plan builds one sheet per guide session (حصة), following the guide's
/// teaching plan for the lesson type step by step.
library;

/// The three grammar teaching methods the guide sets out (ص ٢٤–٢٥).
enum GrammarTeachingMethod {
  inductive('inductive', 'الطريقة الاستقرائية'),
  deductive('deductive', 'الطريقة القياسية (الاستنتاجية)'),
  text('text', 'طريقة النص');

  const GrammarTeachingMethod(this.id, this.label);

  /// Identifier used in the guide plan asset and in saved settings.
  final String id;
  final String label;

  static GrammarTeachingMethod fromId(String? id) => values.firstWhere(
        (method) => method.id == id,
        orElse: () => GrammarTeachingMethod.inductive,
      );
}

/// One step of a teaching plan, e.g. «قراءة المدرس الأنموذجية».
class GuidePlanStep {
  const GuidePlanStep({required this.label, this.text = ''});

  factory GuidePlanStep.fromJson(Map<String, dynamic> json) => GuidePlanStep(
        label: (json['label'] as String?) ?? '',
        text: (json['text'] as String?) ?? '',
      );

  final String label;

  /// The guide's explanation of the step (may be empty).
  final String text;
}

/// A teaching plan of the guide (خطط تدريسية، ص ٢٣–٢٨).
class GuideTeachingPlan {
  const GuideTeachingPlan({
    required this.id,
    required this.title,
    required this.subject,
    this.guidePages = '',
    this.generalGoals = '',
    this.specificGoals = '',
    this.specificGoalsRule = '',
    this.aids = '',
    this.steps = const <GuidePlanStep>[],
  });

  factory GuideTeachingPlan.fromJson(String id, Map<String, dynamic> json) => GuideTeachingPlan(
        id: id,
        title: (json['title'] as String?) ?? '',
        subject: (json['subject'] as String?) ?? '',
        guidePages: (json['guidePages'] as String?) ?? '',
        generalGoals: (json['generalGoals'] as String?) ?? '',
        specificGoals: (json['specificGoals'] as String?) ?? '',
        specificGoalsRule: (json['specificGoalsRule'] as String?) ?? '',
        aids: (json['aids'] as String?) ?? '',
        steps: List<GuidePlanStep>.unmodifiable(
          ((json['steps'] as List<dynamic>?) ?? const <dynamic>[])
              .map((e) => GuidePlanStep.fromJson(e as Map<String, dynamic>)),
        ),
      );

  final String id;
  final String title;

  /// المادة of a sheet taught with this plan, e.g. «التعبير الشفهي».
  final String subject;
  final String guidePages;

  /// الأهداف العامة the plan states for its lesson type.
  final String generalGoals;

  /// A specific goal the plan states outright (the evaluative text).
  final String specificGoals;

  /// The plan's rule for deriving the specific goals, e.g. «تحدد من ضمن النص».
  final String specificGoalsRule;
  final String aids;
  final List<GuidePlanStep> steps;
}

/// A range of one curriculum topic placed inside a session step: bullets
/// `[bulletStart, bulletEnd)`, optionally with the topic's side list and its
/// تقويم اللسان pairs.
class GuideContentRef {
  const GuideContentRef({
    required this.topicId,
    required this.bulletStart,
    required this.bulletEnd,
    this.listItems = false,
    this.taqwim = false,
  });

  factory GuideContentRef.fromJson(Map<String, dynamic> json) => GuideContentRef(
        topicId: (json['topicId'] as String?) ?? '',
        bulletStart: (json['bulletStart'] as int?) ?? 0,
        bulletEnd: (json['bulletEnd'] as int?) ?? 0,
        listItems: (json['listItems'] as bool?) ?? false,
        taqwim: (json['taqwim'] as bool?) ?? false,
      );

  final String topicId;
  final int bulletStart;
  final int bulletEnd;
  final bool listItems;
  final bool taqwim;
}

/// A plan step taught in one session, with the textbook content and the
/// unit's own guide walkthrough that belong to it.
class GuideSessionStep {
  const GuideSessionStep({
    this.plan = '',
    required this.number,
    required this.label,
    this.text = '',
    this.content = const <GuideContentRef>[],
    this.guide = const <String>[],
  });

  factory GuideSessionStep.fromJson(Map<String, dynamic> json) => GuideSessionStep(
        plan: (json['plan'] as String?) ?? '',
        number: (json['number'] as int?) ?? 0,
        label: (json['label'] as String?) ?? '',
        text: (json['text'] as String?) ?? '',
        content: List<GuideContentRef>.unmodifiable(
          ((json['content'] as List<dynamic>?) ?? const <dynamic>[])
              .map((e) => GuideContentRef.fromJson(e as Map<String, dynamic>)),
        ),
        guide: List<String>.unmodifiable(
            ((json['guide'] as List<dynamic>?) ?? const <dynamic>[]).cast<String>()),
      );

  /// Id of the teaching plan the step belongs to.
  final String plan;

  /// The step's number in the guide's plan.
  final int number;
  final String label;

  /// The plan's explanation of the step.
  final String text;

  /// Textbook fragments taught in this step.
  final List<GuideContentRef> content;

  /// The unit's guide walkthrough for this step (توجيهات الدليل).
  final List<String> guide;
}

/// One daily session (حصة) of a guide lesson.
class GuideSession {
  const GuideSession({
    required this.plan,
    this.secondaryPlan,
    this.warmup = '',
    this.unitWarmup = const <String>[],
    this.warmupContent = const <GuideContentRef>[],
    this.aids = '',
    this.steps = const <GuideSessionStep>[],
    this.homework = '',
    this.notes = const <String>[],
  });

  factory GuideSession.fromJson(Map<String, dynamic> json) => GuideSession(
        plan: (json['plan'] as String?) ?? '',
        secondaryPlan: json['secondaryPlan'] as String?,
        warmup: (json['warmup'] as String?) ?? '',
        unitWarmup: List<String>.unmodifiable(
            ((json['unitWarmup'] as List<dynamic>?) ?? const <dynamic>[]).cast<String>()),
        warmupContent: List<GuideContentRef>.unmodifiable(
          ((json['warmupContent'] as List<dynamic>?) ?? const <dynamic>[])
              .map((e) => GuideContentRef.fromJson(e as Map<String, dynamic>)),
        ),
        aids: (json['aids'] as String?) ?? '',
        steps: List<GuideSessionStep>.unmodifiable(
          ((json['steps'] as List<dynamic>?) ?? const <dynamic>[])
              .map((e) => GuideSessionStep.fromJson(e as Map<String, dynamic>)),
        ),
        homework: (json['homework'] as String?) ?? '',
        notes: List<String>.unmodifiable(
            ((json['notes'] as List<dynamic>?) ?? const <dynamic>[]).cast<String>()),
      );

  /// Id of the teaching plan the session follows (see [TeacherGuidePlan.teachingPlans]).
  final String plan;

  /// A second plan taught in the same session (a one-lesson إملاء وخط).
  final String? secondaryPlan;

  /// The lesson's own warm-up from the unit pages, or the plan's first step.
  final String warmup;

  /// The unit's «التمهيد» guidance, on the unit's first reading session.
  final List<String> unitWarmup;

  /// Textbook text that belongs to the warm-up (the unit opener, on the
  /// lesson's first reading session).
  final List<GuideContentRef> warmupContent;
  final String aids;
  final List<GuideSessionStep> steps;
  final String homework;

  /// Guide reminders and remediation that close the lesson.
  final List<String> notes;
}

/// Kind of a lesson inside a unit, as the guide's semester table names it.
abstract final class GuideLessonKind {
  static const String reading = 'reading';
  static const String grammar = 'grammar';
  static const String orthography = 'orthography';
  static const String expression = 'expression';
  static const String evaluative = 'evaluative';

  /// Guide lesson kind of a curriculum topic category.
  static String? forTopicCategory(String category) {
    switch (category) {
      case 'opener':
      case 'reading':
        return reading;
      case 'grammar':
        return grammar;
      case 'orthography':
        return orthography;
      case 'expression':
        return expression;
      case 'evaluative':
        return evaluative;
      default:
        return null;
    }
  }
}

class TeacherGuideLesson {
  const TeacherGuideLesson({
    required this.order,
    required this.kind,
    required this.kindLabel,
    required this.lesson,
    required this.topic,
    required this.lessons,
    this.objectives = const <String>[],
    this.guidePages = '',
    this.walkthroughPages = '',
    this.auditNote,
    this.sessions = const <GuideSession>[],
    this.methods = const <String, List<GuideSession>>{},
  });

  factory TeacherGuideLesson.fromJson(Map<String, dynamic> json) => TeacherGuideLesson(
        order: (json['order'] as int?) ?? 0,
        kind: (json['kind'] as String?) ?? '',
        kindLabel: (json['kindLabel'] as String?) ?? '',
        lesson: (json['lesson'] as String?) ?? '',
        topic: (json['topic'] as String?) ?? '',
        lessons: (json['lessons'] as int?) ?? 1,
        objectives: List<String>.unmodifiable(
            ((json['objectives'] as List<dynamic>?) ?? const <dynamic>[]).cast<String>()),
        guidePages: (json['guidePages'] as String?) ?? '',
        walkthroughPages: (json['walkthroughPages'] as String?) ?? '',
        auditNote: json['auditNote'] as String?,
        sessions: _sessions(json['sessions']),
        methods: Map<String, List<GuideSession>>.unmodifiable(<String, List<GuideSession>>{
          for (final entry in ((json['methods'] as Map<String, dynamic>?) ??
                  const <String, dynamic>{})
              .entries)
            entry.key: _sessions(entry.value),
        }),
      );

  static List<GuideSession> _sessions(Object? raw) => List<GuideSession>.unmodifiable(
        ((raw as List<dynamic>?) ?? const <dynamic>[])
            .map((e) => GuideSession.fromJson(e as Map<String, dynamic>)),
      );

  final int order;
  final String kind;

  /// «المطالعة والنصوص»، «قواعد اللغة العربية»، «التعبير»…
  final String kindLabel;

  /// The guide's lesson label, e.g. «الثالث: التعبير».
  final String lesson;

  /// The topic named in the guide's semester table.
  final String topic;

  /// Lesson count (السقف الزمني) adopted from the guide's semester table.
  final int lessons;

  /// Behavioural objectives (الأهداف السلوكية) of this lesson.
  final List<String> objectives;

  /// Guide page(s) of the objectives, in Arabic digits.
  final String guidePages;

  /// Guide page(s) of the unit's walkthrough of this lesson.
  final String walkthroughPages;

  final String? auditNote;

  /// Daily sessions of the lesson (one per lesson in the semester table).
  final List<GuideSession> sessions;

  /// Grammar sessions per teaching method id.
  final Map<String, List<GuideSession>> methods;

  /// Sessions taught with [method]; non-grammar lessons have a single set.
  List<GuideSession> sessionsFor(GrammarTeachingMethod method) =>
      methods[method.id] ?? sessions;
}

class TeacherGuideUnitPlan {
  const TeacherGuideUnitPlan({
    required this.unitId,
    required this.guidePart,
    required this.totalLessons,
    required this.lessons,
  });

  factory TeacherGuideUnitPlan.fromJson(Map<String, dynamic> json) {
    final lessons = ((json['lessons'] as List<dynamic>?) ?? const <dynamic>[])
        .map((e) => TeacherGuideLesson.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
    return TeacherGuideUnitPlan(
      unitId: (json['unitId'] as String?) ?? '',
      guidePart: (json['guidePart'] as int?) ?? 1,
      totalLessons:
          (json['totalLessons'] as int?) ?? lessons.fold<int>(0, (sum, l) => sum + l.lessons),
      lessons: List<TeacherGuideLesson>.unmodifiable(lessons),
    );
  }

  final String unitId;
  final int guidePart;
  final int totalLessons;
  final List<TeacherGuideLesson> lessons;

  TeacherGuideLesson? lessonOfKind(String kind) {
    for (final lesson in lessons) {
      if (lesson.kind == kind) {
        return lesson;
      }
    }
    return null;
  }
}

class TeacherGuidePlan {
  const TeacherGuidePlan({
    this.semesterPlanPages = '',
    this.note = '',
    this.teachingPlansPages = '',
    this.grammarMethodNote = '',
    this.teachingPlans = const <String, GuideTeachingPlan>{},
    this.units = const <TeacherGuideUnitPlan>[],
  });

  factory TeacherGuidePlan.fromJson(Map<String, dynamic> json) => TeacherGuidePlan(
        semesterPlanPages: (json['semesterPlanPages'] as String?) ?? '',
        note: (json['note'] as String?) ?? '',
        teachingPlansPages: (json['teachingPlansPages'] as String?) ?? '',
        grammarMethodNote: (json['grammarMethodNote'] as String?) ?? '',
        teachingPlans: Map<String, GuideTeachingPlan>.unmodifiable(<String, GuideTeachingPlan>{
          for (final entry in ((json['teachingPlans'] as Map<String, dynamic>?) ??
                  const <String, dynamic>{})
              .entries)
            entry.key: GuideTeachingPlan.fromJson(entry.key, entry.value as Map<String, dynamic>),
        }),
        units: List<TeacherGuideUnitPlan>.unmodifiable(
          ((json['units'] as List<dynamic>?) ?? const <dynamic>[])
              .map((e) => TeacherGuideUnitPlan.fromJson(e as Map<String, dynamic>)),
        ),
      );

  static const TeacherGuidePlan empty = TeacherGuidePlan();

  /// Guide pages of the semester plan table (الخطة الفصلية), Arabic digits.
  final String semesterPlanPages;

  /// The guide's own remark printed above the semester table.
  final String note;

  /// Guide pages of the teaching plans (خطط تدريسية).
  final String teachingPlansPages;

  /// The guide's remark on the grammar methods (ص ٥).
  final String grammarMethodNote;
  final Map<String, GuideTeachingPlan> teachingPlans;
  final List<TeacherGuideUnitPlan> units;

  bool get isEmpty => units.isEmpty;

  TeacherGuideUnitPlan? unitPlan(String unitId) {
    for (final unit in units) {
      if (unit.unitId == unitId) {
        return unit;
      }
    }
    return null;
  }
}
