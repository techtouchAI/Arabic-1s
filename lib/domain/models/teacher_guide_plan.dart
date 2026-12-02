/// Lesson distribution and behavioural objectives transcribed from the
/// official teacher's guide (دليل المدرس الرسمي المعتمد للصف الأول المتوسط).
///
/// Parsed from `assets/content/teacher_guide_plan.json`, which
/// `tools/teacher_guide_plan.py` builds from `docs/teacher-guide/`. The
/// annual plan takes each unit's lesson count from here and the daily sheets
/// take each lesson's behavioural objectives.
library;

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
    this.auditNote,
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
        auditNote: json['auditNote'] as String?,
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

  final String? auditNote;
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
    this.units = const <TeacherGuideUnitPlan>[],
  });

  factory TeacherGuidePlan.fromJson(Map<String, dynamic> json) => TeacherGuidePlan(
        semesterPlanPages: (json['semesterPlanPages'] as String?) ?? '',
        note: (json['note'] as String?) ?? '',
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
