/// Immutable models for the teacher's daily and annual study plans
/// (الخطة اليومية والخطة السنوية), printable as professional A4 PDF sheets.
///
/// The annual plan reproduces the teacher's guide semester table (الخطة
/// الفصلية، دليل المدرس ص ١٨–٢٢): for each unit of the two parts, its lessons,
/// their topics and lesson counts, with the week column left for the teacher
/// to fill; the daily plan is a teacher-editable sequence of day entries. Every field is editable afterwards, so the teacher keeps
/// full control of the content printed on each A4 sheet.
library;

import '../../core/utils/arabic_text.dart';
import 'library.dart';
import 'question_print_settings.dart';

enum StudyPlanMode {
  daily('daily', 'الخطة اليومية'),
  annual('annual', 'الخطة السنوية');

  const StudyPlanMode(this.id, this.label);

  final String id;
  final String label;

  static StudyPlanMode fromId(String? raw) {
    for (final value in StudyPlanMode.values) {
      if (value.id == raw) {
        return value;
      }
    }
    return StudyPlanMode.annual;
  }
}

/// One column of a printed plan sheet; the teacher toggles visibility per
/// column. Printed widths are fitted to each column's actual text.
class PlanColumn {
  const PlanColumn(this.id, this.label);

  final String id;
  final String label;
}

abstract final class StudyPlanColumns {
  static const List<PlanColumn> annual = <PlanColumn>[
    PlanColumn('index', '#'),
    PlanColumn('unit', 'الوحدة'),
    PlanColumn('pages', 'الصفحات'),
    PlanColumn('lesson', 'الدرس'),
    PlanColumn('topic', 'الموضوع'),
    PlanColumn('count', 'عدد الدروس'),
    PlanColumn('week', 'الأسبوع'),
  ];

  static const List<PlanColumn> daily = <PlanColumn>[
    PlanColumn('day', 'اليوم'),
    PlanColumn('date', 'التاريخ'),
    PlanColumn('focus', 'محور الدرس'),
    PlanColumn('content', 'محتوى الدرس'),
    PlanColumn('homework', 'الواجب'),
    PlanColumn('notes', 'ملاحظات'),
    PlanColumn('done', 'تم'),
  ];

  static PlanColumn? annualColumn(String id) {
    for (final column in annual) {
      if (column.id == id) {
        return column;
      }
    }
    return null;
  }

  static PlanColumn? dailyColumn(String id) {
    for (final column in daily) {
      if (column.id == id) {
        return column;
      }
    }
    return null;
  }

  /// All column ids for each sheet, as const sets usable in default
  /// constructor arguments.
  static const Set<String> allAnnualIds = <String>{
    'index',
    'unit',
    'pages',
    'lesson',
    'topic',
    'count',
    'week',
  };

  /// The columns of the guide's semester table, in its order: الوحدة،
  /// الدرس، الموضوع، عدد الدروس، الأسبوع. The row number and the textbook
  /// pages are optional extras the teacher may show.
  static const Set<String> defaultAnnualIds = <String>{
    'unit',
    'lesson',
    'topic',
    'count',
    'week',
  };

  /// Maps annual column ids saved before the guide's table was adopted
  /// (one column per lesson kind, teaching days and an exam note) onto the
  /// guide's columns; ids of columns that no longer exist are dropped.
  static Set<String> migrateAnnualIds(Iterable<String> saved) {
    final ids = saved.toSet();
    const lessonKinds = <String>{'reading', 'grammar', 'orthography'};
    return <String>{
      for (final id in ids)
        if (allAnnualIds.contains(id)) id,
      if (ids.any(lessonKinds.contains)) ...<String>{'lesson', 'topic'},
      if (ids.contains('days')) 'count',
    };
  }

  static const Set<String> allDailyIds = <String>{
    'day',
    'date',
    'focus',
    'content',
    'homework',
    'notes',
    'done',
  };
}

/// Official daily-plan focus labels, in the order a unit is taught.
abstract final class StudyPlanFocus {
  static const List<String> options = <String>[
    'تمهيد وقراءة',
    'تحليل النص والاستيعاب',
    'القواعد (١)',
    'القواعد (٢)',
    'الإملاء والتعبير',
    'التقويم والتمرينات',
    'مراجعة',
  ];

  static const List<String> defaultSequence = <String>[
    'تمهيد وقراءة',
    'تحليل النص والاستيعاب',
    'القواعد (١)',
    'القواعد (٢)',
    'الإملاء والتعبير',
    'التقويم والتمرينات',
  ];
}

/// Typography, spacing and content-visibility settings for the plan sheets.
///
/// Every measurement is in PDF points (1/72 inch) so the on-screen A4 pages,
/// the PDF export and the Word export all use the same physical sizes.
class StudyPlanSettings {
  const StudyPlanSettings({
    this.font = QuestionPrintFont.plex,
    this.bodyFontSize = 11,
    this.headingFontSize = 14,
    this.compactLines = false,
    this.lineSpacing = 0,
    this.rowSpacing = defaultRowSpacing,
    this.visibleAnnualColumns = StudyPlanColumns.defaultAnnualIds,
    this.visibleDailyColumns = StudyPlanColumns.allDailyIds,
    this.grammarMethod = GrammarTeachingMethod.inductive,
  });

  static const int minFontSize = 9;
  static const int maxFontSize = 20;
  static const double minLineSpacing = 0;
  static const double maxLineSpacing = 12;
  static const double minRowSpacing = 0;
  static const double maxRowSpacing = 16;
  static const double defaultRowSpacing = 4;

  final QuestionPrintFont font;
  final int bodyFontSize;
  final int headingFontSize;
  final bool compactLines;

  /// Additional spacing between lines, in PDF points.
  final double lineSpacing;

  /// Vertical spacing, in PDF points, between consecutive rows: the gap
  /// between daily-sheet fields and the top/bottom padding of every
  /// annual-table row.
  final double rowSpacing;
  final Set<String> visibleAnnualColumns;
  final Set<String> visibleDailyColumns;

  /// The guide method the grammar sheets of the daily plan follow.
  final GrammarTeachingMethod grammarMethod;

  static bool isValidFontSize(int? value) =>
      value != null && value >= minFontSize && value <= maxFontSize;

  static bool _inRange(double value, double min, double max) =>
      value.isFinite && value >= min && value <= max;

  bool get isValid =>
      isValidFontSize(bodyFontSize) &&
      isValidFontSize(headingFontSize) &&
      _inRange(lineSpacing, minLineSpacing, maxLineSpacing) &&
      _inRange(rowSpacing, minRowSpacing, maxRowSpacing);

  StudyPlanSettings copyWith({
    QuestionPrintFont? font,
    int? bodyFontSize,
    int? headingFontSize,
    bool? compactLines,
    double? lineSpacing,
    double? rowSpacing,
    Set<String>? visibleAnnualColumns,
    Set<String>? visibleDailyColumns,
    GrammarTeachingMethod? grammarMethod,
  }) =>
      StudyPlanSettings(
        font: font ?? this.font,
        bodyFontSize: bodyFontSize ?? this.bodyFontSize,
        headingFontSize: headingFontSize ?? this.headingFontSize,
        compactLines: compactLines ?? this.compactLines,
        lineSpacing: lineSpacing ?? this.lineSpacing,
        rowSpacing: rowSpacing ?? this.rowSpacing,
        visibleAnnualColumns:
            visibleAnnualColumns ?? this.visibleAnnualColumns,
        visibleDailyColumns: visibleDailyColumns ?? this.visibleDailyColumns,
        grammarMethod: grammarMethod ?? this.grammarMethod,
      );

  /// Restores the typography and spacing defaults while keeping the font,
  /// the teacher's column choices and the grammar teaching method.
  StudyPlanSettings resetTypography() => StudyPlanSettings(
        font: font,
        visibleAnnualColumns: visibleAnnualColumns,
        visibleDailyColumns: visibleDailyColumns,
        grammarMethod: grammarMethod,
      );

  factory StudyPlanSettings.fromJson(Map<String, dynamic> json) {
    const d = StudyPlanSettings();
    final body = ((json['bodyFontSize'] as int?) ?? d.bodyFontSize)
        .clamp(minFontSize, maxFontSize);
    final heading = ((json['headingFontSize'] as int?) ?? d.headingFontSize)
        .clamp(minFontSize, maxFontSize);
    final fontName = json['font'] as String?;
    double spacing(Object? raw, double fallback, double min, double max) {
      final parsed = raw is num ? raw.toDouble() : fallback;
      return parsed.isFinite ? parsed.clamp(min, max).toDouble() : fallback;
    }

    return StudyPlanSettings(
      font: QuestionPrintFont.values.firstWhere(
        (f) => f.name == fontName,
        orElse: () => d.font,
      ),
      bodyFontSize: body,
      headingFontSize: heading,
      compactLines: (json['compactLines'] as bool?) ?? d.compactLines,
      lineSpacing: spacing(
          json['lineSpacing'], d.lineSpacing, minLineSpacing, maxLineSpacing),
      rowSpacing: spacing(
          json['rowSpacing'], d.rowSpacing, minRowSpacing, maxRowSpacing),
      // Older saved settings name the columns of the previous annual layout;
      // they are mapped onto the guide's semester-table columns.
      visibleAnnualColumns: StudyPlanColumns.migrateAnnualIds(
          ((json['visibleAnnualColumns'] as List<dynamic>?) ?? const <dynamic>[])
              .map((e) => e as String)),
      visibleDailyColumns: ((json['visibleDailyColumns'] as List<dynamic>?) ??
              const <dynamic>[])
          .map((e) => e as String)
          .toSet(),
      grammarMethod: GrammarTeachingMethod.fromId(json['grammarMethod'] as String?),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'font': font.name,
        'bodyFontSize': bodyFontSize,
        'headingFontSize': headingFontSize,
        'compactLines': compactLines,
        'lineSpacing': lineSpacing,
        'rowSpacing': rowSpacing,
        'visibleAnnualColumns': visibleAnnualColumns.toList(growable: false),
        'visibleDailyColumns': visibleDailyColumns.toList(growable: false),
        'grammarMethod': grammarMethod.id,
      };

  static bool _sameSet(Set<String> a, Set<String> b) =>
      identical(a, b) || (a.length == b.length && a.containsAll(b));

  @override
  bool operator ==(Object other) =>
      other is StudyPlanSettings &&
      other.font == font &&
      other.bodyFontSize == bodyFontSize &&
      other.headingFontSize == headingFontSize &&
      other.compactLines == compactLines &&
      other.lineSpacing == lineSpacing &&
      other.rowSpacing == rowSpacing &&
      _sameSet(other.visibleAnnualColumns, visibleAnnualColumns) &&
      _sameSet(other.visibleDailyColumns, visibleDailyColumns) &&
      other.grammarMethod == grammarMethod;

  @override
  int get hashCode => Object.hash(
        font,
        bodyFontSize,
        headingFontSize,
        compactLines,
        lineSpacing,
        rowSpacing,
        Object.hashAllUnordered(visibleAnnualColumns),
        Object.hashAllUnordered(visibleDailyColumns),
        grammarMethod,
      );
}

/// One line of the guide's semester table (الخطة الفصلية): a lesson of a
/// unit, its topic, the number of lessons the guide gives it and the week,
/// which the guide leaves blank for the teacher to fill.
class AnnualPlanLesson {
  const AnnualPlanLesson({
    required this.lesson,
    required this.topic,
    required this.count,
    this.week = '',
  });

  /// Restores a lesson written by [toJson]; missing keys keep empty values.
  factory AnnualPlanLesson.fromJson(Map<String, dynamic> json) => AnnualPlanLesson(
        lesson: (json['lesson'] as String?) ?? '',
        topic: (json['topic'] as String?) ?? '',
        count: ((json['count'] as int?) ?? 0).clamp(0, maxCount),
        week: (json['week'] as String?) ?? '',
      );

  /// Largest lesson count accepted from the editor or a saved record.
  static const int maxCount = 20;

  /// The guide's lesson label, e.g. «الأول: المطالعة والنصوص».
  final String lesson;

  /// The topic named in the guide's table.
  final String topic;

  /// عدد الدروس; 0 means not stated.
  final int count;

  /// الأسبوع, free text written by the teacher (blank in the guide).
  final String week;

  AnnualPlanLesson copyWith({String? lesson, String? topic, int? count, String? week}) =>
      AnnualPlanLesson(
        lesson: lesson ?? this.lesson,
        topic: topic ?? this.topic,
        count: count ?? this.count,
        week: week ?? this.week,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'lesson': lesson,
        'topic': topic,
        'count': count,
        'week': week,
      };

  @override
  bool operator ==(Object other) =>
      other is AnnualPlanLesson &&
      other.lesson == lesson &&
      other.topic == topic &&
      other.count == count &&
      other.week == week;

  @override
  int get hashCode => Object.hash(lesson, topic, count, week);
}

/// Lesson count as the guide's table writes it: «درس واحد»، «درسان»،
/// «٣ دروس»; empty when the count is not stated.
String lessonCountLabel(int count) => count <= 0
    ? ''
    : count == 1
        ? 'درس واحد'
        : count == 2
            ? 'درسان'
            : count % 100 >= 3 && count % 100 <= 10
                ? '${toArabicDigits(count)} دروس'
                : '${toArabicDigits(count)} درساً';

/// One unit of the annual plan with the lines of the guide's semester table
/// that belong to it.
class AnnualPlanRow {
  const AnnualPlanRow({
    required this.id,
    required this.sectionLabel,
    required this.unitId,
    required this.unitLabel,
    required this.unitTitle,
    this.pages = '',
    this.lessons = const <AnnualPlanLesson>[],
  });

  /// Restores a row written by [toJson]; missing keys keep empty values so a
  /// partially damaged record still opens. A row saved by the previous
  /// layout (one field per lesson kind) keeps its texts as lessons without a
  /// count, until the teacher rebuilds the plan from the guide.
  factory AnnualPlanRow.fromJson(Map<String, dynamic> json) {
    final rawLessons = json['lessons'];
    return AnnualPlanRow(
      id: (json['id'] as String?) ?? '',
      sectionLabel: (json['sectionLabel'] as String?) ?? '',
      unitId: (json['unitId'] as String?) ?? '',
      unitLabel: (json['unitLabel'] as String?) ?? '',
      unitTitle: (json['unitTitle'] as String?) ?? '',
      pages: (json['pages'] as String?) ?? '',
      lessons: List<AnnualPlanLesson>.unmodifiable(rawLessons is List<dynamic>
          ? rawLessons.map((e) => AnnualPlanLesson.fromJson(e as Map<String, dynamic>))
          : _legacyLessons(json)),
    );
  }

  static List<AnnualPlanLesson> _legacyLessons(Map<String, dynamic> json) {
    const fields = <(String, String)>[
      ('readingTitle', 'المطالعة والنصوص'),
      ('grammarTitle', 'قواعد اللغة العربية'),
      ('orthographyTitle', 'الإملاء والتعبير'),
    ];
    final lessons = <AnnualPlanLesson>[];
    for (final (key, label) in fields) {
      final topic = ((json[key] as String?) ?? '').trim();
      if (topic.isNotEmpty) {
        lessons.add(AnnualPlanLesson(lesson: label, topic: topic, count: 0));
      }
    }
    final week = json['startWeek'];
    if (lessons.isNotEmpty && week is int) {
      lessons[0] = lessons[0].copyWith(week: toArabicDigits(week));
    }
    return lessons;
  }

  final String id;
  final String sectionLabel;
  final String unitId;
  final String unitLabel;
  final String unitTitle;
  final String pages;

  /// The unit's lines of the guide's table, in the guide's order.
  final List<AnnualPlanLesson> lessons;

  /// Total of the unit's lesson counts.
  int get totalLessons => lessons.fold(0, (sum, lesson) => sum + lesson.count);

  AnnualPlanRow copyWith({
    String? id,
    String? sectionLabel,
    String? unitId,
    String? unitLabel,
    String? unitTitle,
    String? pages,
    List<AnnualPlanLesson>? lessons,
  }) =>
      AnnualPlanRow(
        id: id ?? this.id,
        sectionLabel: sectionLabel ?? this.sectionLabel,
        unitId: unitId ?? this.unitId,
        unitLabel: unitLabel ?? this.unitLabel,
        unitTitle: unitTitle ?? this.unitTitle,
        pages: pages ?? this.pages,
        lessons: lessons ?? this.lessons,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'sectionLabel': sectionLabel,
        'unitId': unitId,
        'unitLabel': unitLabel,
        'unitTitle': unitTitle,
        'pages': pages,
        'lessons': lessons.map((lesson) => lesson.toJson()).toList(growable: false),
      };
}

/// One day entry of the daily plan, laid out on screen and on paper like the
/// sample خطة يومية sheet: a title, a header (اليوم/الموضوع/المادة/الصف),
/// الأهداف العامة، الهدف الخاص، التمهيد، العرض (the complete topic content)
/// and الوسائل التعليمية — every field freely editable by the teacher.
class DailyPlanEntry {
  const DailyPlanEntry({
    required this.id,
    required this.dayLabel,
    this.dateText = '',
    this.sheetTitle = DailyPlanSheetDefaults.title,
    this.sheetLabels = const <String, String>{},
    required this.focus,
    required this.content,
    this.subject = '',
    this.topicTitle = '',
    this.grade = DailyPlanSheetDefaults.grade,
    this.generalGoals = DailyPlanSheetDefaults.generalGoals,
    this.specificGoal = '',
    this.warmup = '',
    this.aids = DailyPlanSheetDefaults.aids,
    this.homework = '',
    this.notes = '',
    this.done = false,
  });

  factory DailyPlanEntry.fromJson(Map<String, dynamic> json) {
    const d = DailyPlanEntry(
      id: '',
      dayLabel: '',
      focus: '',
      content: '',
    );
    return DailyPlanEntry(
      id: (json['id'] as String?) ?? d.id,
      dayLabel: (json['dayLabel'] as String?) ?? d.dayLabel,
      dateText: (json['dateText'] as String?) ?? d.dateText,
      sheetTitle: (json['sheetTitle'] as String?) ?? d.sheetTitle,
      sheetLabels: (json['sheetLabels'] is Map)
          ? Map<String, String>.unmodifiable(Map<String, String>.fromEntries(
              (json['sheetLabels'] as Map).entries
                  .where((e) => e.key is String && e.value is String)
                  .map((e) => MapEntry(e.key as String, e.value as String))))
          : const <String, String>{},
      focus: (json['focus'] as String?) ?? d.focus,
      content: (json['content'] as String?) ?? d.content,
      subject: (json['subject'] as String?) ?? d.subject,
      topicTitle: (json['topicTitle'] as String?) ?? d.topicTitle,
      grade: (json['grade'] as String?) ?? d.grade,
      generalGoals: (json['generalGoals'] as String?) ?? d.generalGoals,
      specificGoal: (json['specificGoal'] as String?) ?? d.specificGoal,
      warmup: (json['warmup'] as String?) ?? d.warmup,
      aids: (json['aids'] as String?) ?? d.aids,
      homework: (json['homework'] as String?) ?? d.homework,
      notes: (json['notes'] as String?) ?? d.notes,
      done: (json['done'] as bool?) ?? d.done,
    );
  }

  final String id;
  final String dayLabel;
  final String dateText;
  final String sheetTitle;

  /// Optional, persisted custom labels; missing keys use the standard wording.
  final Map<String, String> sheetLabels;
  final String focus;

  /// المادة shown in the sheet header (القواعد / المطالعة / الإملاء / التقويم).
  final String subject;

  /// الموضوع shown in the sheet header — the curriculum topic of the day.
  final String topicTitle;

  /// الصف والشعبة shown in the sheet header.
  final String grade;

  /// الأهداف العامة heading line (defaults to the fixed sample text).
  final String generalGoals;

  /// الهدف الخاص line.
  final String specificGoal;

  /// التمهيد line.
  final String warmup;

  /// الوسائل التعليمية line (defaults to the sample aids list).
  final String aids;

  /// The العرض section — the complete content of the day's topics, never
  /// truncated.
  final String content;
  final String homework;
  final String notes;
  final bool done;

  DailyPlanEntry copyWith({
    String? id,
    String? dayLabel,
    String? dateText,
    String? sheetTitle,
    Map<String, String>? sheetLabels,
    String? focus,
    String? subject,
    String? topicTitle,
    String? grade,
    String? generalGoals,
    String? specificGoal,
    String? warmup,
    String? aids,
    String? content,
    String? homework,
    String? notes,
    bool? done,
  }) =>
      DailyPlanEntry(
        id: id ?? this.id,
        dayLabel: dayLabel ?? this.dayLabel,
        dateText: dateText ?? this.dateText,
        sheetTitle: sheetTitle ?? this.sheetTitle,
        sheetLabels: sheetLabels ?? this.sheetLabels,
        focus: focus ?? this.focus,
        subject: subject ?? this.subject,
        topicTitle: topicTitle ?? this.topicTitle,
        grade: grade ?? this.grade,
        generalGoals: generalGoals ?? this.generalGoals,
        specificGoal: specificGoal ?? this.specificGoal,
        warmup: warmup ?? this.warmup,
        aids: aids ?? this.aids,
        content: content ?? this.content,
        homework: homework ?? this.homework,
        notes: notes ?? this.notes,
        done: done ?? this.done,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'dayLabel': dayLabel,
        'dateText': dateText,
        'sheetTitle': sheetTitle,
        'sheetLabels': sheetLabels,
        'focus': focus,
        'subject': subject,
        'topicTitle': topicTitle,
        'grade': grade,
        'generalGoals': generalGoals,
        'specificGoal': specificGoal,
        'warmup': warmup,
        'aids': aids,
        'content': content,
        'homework': homework,
        'notes': notes,
        'done': done,
      };
}

/// Fixed strings shared by the on-screen daily sheet and the printed PDF,
/// matching the sample خطة يومية file.
abstract final class DailyPlanSheetDefaults {
  static const String title = 'اللغة العربية';
  static const String generalGoals = 'الأهداف العامة ثابتة.';
  static const String aids = 'الكتاب ، قلم السبورة ، السبورة .';
  static const String grade = 'الأول';
  static const String separator = '****************************************';

  /// Standard wording of every editable sheet label, keyed by label id.
  /// A teacher's custom wording is stored in [DailyPlanEntry.sheetLabels].
  static const Map<String, String> labels = <String, String>{
    'dayDate': 'اليوم والتاريخ',
    'subject': 'المادة',
    'topicTitle': 'الموضوع',
    'grade': 'الصف والشعبة',
    'focus': 'محور الدرس',
    'specificGoal': 'الهدف الخاص',
    'warmup': 'التمهيد',
    'displayHeading': 'العرض :-',
    'aids': 'الوسائل التعليمية',
    'homework': 'الواجب',
    'notes': 'ملاحظات',
  };
}

/// The teacher's complete plan set: annual rows, daily entries and settings.
class StudyPlans {
  const StudyPlans({
    required this.annualRows,
    required this.dailyEntries,
    this.settings = const StudyPlanSettings(),
    this.dailyLayout = currentDailyLayout,
    this.annualLayout = currentAnnualLayout,
  });

  /// Layout of generated daily sheets:
  /// 1 — one sheet per textbook topic (before the guide was adopted);
  /// 2 — one sheet per guide session (حصة), following the guide's teaching plans.
  static const int currentDailyLayout = 2;

  /// Layout of generated annual rows:
  /// 1 — one row per unit with a column per lesson kind, teaching days,
  ///     computed start weeks and exam notes, plus an introduction and an
  ///     orthography-reference row outside the guide;
  /// 2 — the guide's semester table: the units of both parts with their
  ///     lessons, topics and lesson counts, and a blank week column.
  static const int currentAnnualLayout = 2;

  factory StudyPlans.fromJson(Map<String, dynamic> json) => StudyPlans(
        annualRows: ((json['annualRows'] as List<dynamic>?) ?? const <dynamic>[])
            .map((e) => AnnualPlanRow.fromJson(e as Map<String, dynamic>))
            .toList(growable: false),
        dailyEntries:
            ((json['dailyEntries'] as List<dynamic>?) ?? const <dynamic>[])
                .map((e) => DailyPlanEntry.fromJson(e as Map<String, dynamic>))
                .toList(growable: false),
        settings: json['settings'] is Map<String, dynamic>
            ? StudyPlanSettings.fromJson(json['settings'] as Map<String, dynamic>)
            : const StudyPlanSettings(),
        // Documents saved before the layout was recorded used layout 1.
        dailyLayout: (json['dailyLayout'] as int?) ?? 1,
        annualLayout: (json['annualLayout'] as int?) ?? 1,
      );

  final List<AnnualPlanRow> annualRows;
  final List<DailyPlanEntry> dailyEntries;
  final StudyPlanSettings settings;

  /// Layout the saved daily sheets were generated with ([currentDailyLayout]).
  final int dailyLayout;

  /// True when the saved daily sheets predate the guide's session layout; the
  /// screen offers to rebuild them (the teacher's edits are never replaced
  /// silently).
  bool get dailyLayoutOutdated => dailyLayout < currentDailyLayout;

  /// Layout the saved annual rows were generated with ([currentAnnualLayout]).
  final int annualLayout;

  /// True when the saved annual rows predate the guide's semester table; the
  /// screen offers to rebuild them, never replacing the teacher's edits
  /// silently.
  bool get annualLayoutOutdated => annualLayout < currentAnnualLayout;

  int get annualRowCount => annualRows.length;
  int get dailyEntryCount => dailyEntries.length;

  /// Total of the lesson counts of every unit (١١٨ in the guide: ٦٢ + ٥٦).
  int get totalLessons => annualRows.fold(0, (sum, row) => sum + row.totalLessons);

  StudyPlans copyWith({
    List<AnnualPlanRow>? annualRows,
    List<DailyPlanEntry>? dailyEntries,
    StudyPlanSettings? settings,
    int? dailyLayout,
    int? annualLayout,
  }) =>
      StudyPlans(
        annualRows: annualRows ?? this.annualRows,
        dailyEntries: dailyEntries ?? this.dailyEntries,
        settings: settings ?? this.settings,
        dailyLayout: dailyLayout ?? this.dailyLayout,
        annualLayout: annualLayout ?? this.annualLayout,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'annualRows':
            annualRows.map((row) => row.toJson()).toList(growable: false),
        'dailyEntries':
            dailyEntries.map((entry) => entry.toJson()).toList(growable: false),
        'settings': settings.toJson(),
        'dailyLayout': dailyLayout,
        'annualLayout': annualLayout,
      };

  /// Fills a fully empty plan with the generated defaults (first open), then
  /// fixes structural inconsistencies (dangling unit references, empty ids,
  /// duplicate ids) so the printed sheet is always well-formed.
  StudyPlans sanitize(
    StudyLibrary library, {
    CurriculumPart defaultPart = CurriculumPart.part1,
  }) {
    if (annualRows.isEmpty && dailyEntries.isEmpty) {
      return StudyPlans(
        annualRows: buildDefaultAnnualPlan(library),
        dailyEntries: buildDefaultDailyPlan(library, defaultPart, method: settings.grammarMethod),
        settings: settings,
      );
    }
    final usedIds = <String>{};

    String nextId(String base) {
      if (base.isNotEmpty && !usedIds.contains(base)) {
        usedIds.add(base);
        return base;
      }
      var i = usedIds.length + 1;
      String candidate = '$base-$i';
      while (usedIds.contains(candidate)) {
        i++;
        candidate = '$base-$i';
      }
      usedIds.add(candidate);
      return candidate;
    }

    final cleanRows = <AnnualPlanRow>[];
    for (var i = 0; i < annualRows.length; i++) {
      final row = annualRows[i];
      if (row.unitId.isEmpty && row.unitLabel.isEmpty) {
        continue;
      }
      cleanRows.add(
        row.copyWith(
          id: nextId(row.id.isEmpty ? 'annual-${i + 1}' : row.id),
          unitId: library.unitById(row.unitId) == null ? '' : row.unitId,
        ),
      );
    }

    final cleanEntries = <DailyPlanEntry>[];
    for (var i = 0; i < dailyEntries.length; i++) {
      final entry = dailyEntries[i];
      cleanEntries.add(
        entry.copyWith(
          id: nextId(entry.id.isEmpty ? 'daily-${i + 1}' : entry.id),
        ),
      );
    }

    return copyWith(
      annualRows: List<AnnualPlanRow>.unmodifiable(cleanRows),
      dailyEntries: List<DailyPlanEntry>.unmodifiable(cleanEntries),
    );
  }
}

/// Builds the annual plan exactly as the official teacher's guide sets it
/// out in its semester table (الخطة الفصلية، دليل المدرس ص ١٨–٢٢): the ten
/// units of the first part, then the nine units of the second, each with
/// its lessons, their topics and their lesson counts (٦٢ + ٥٦ = ١١٨). The
/// week column is blank, as in the guide, for the teacher to fill. Nothing
/// outside the guide's table (dates, exams, holidays, extra rows) is added.
List<AnnualPlanRow> buildDefaultAnnualPlan(StudyLibrary library) {
  final rows = <AnnualPlanRow>[];
  final guide = library.guidePlan;

  void addPart(CurriculumPart part, String sectionLabel) {
    for (final unit in library.unitsForPart(part)) {
      final plan = guide.unitPlan(unit.id);
      rows.add(
        AnnualPlanRow(
          id: 'annual-${rows.length + 1}',
          sectionLabel: sectionLabel,
          unitId: unit.id,
          unitLabel: unit.unitLabel.isNotEmpty
              ? unit.unitLabel
              : 'الوحدة ${toArabicDigits(unit.order)}',
          unitTitle: unit.displayTitle,
          pages: unit.pageRange,
          lessons: List<AnnualPlanLesson>.unmodifiable(<AnnualPlanLesson>[
            for (final lesson in plan?.lessons ?? const <TeacherGuideLesson>[])
              AnnualPlanLesson(lesson: lesson.lesson, topic: lesson.topic, count: lesson.lessons),
          ]),
        ),
      );
    }
  }

  addPart(CurriculumPart.part1, 'الجزء الأول (الفصل الدراسي الأول)');
  addPart(CurriculumPart.part2, 'الجزء الثاني (الفصل الدراسي الثاني)');
  return List<AnnualPlanRow>.unmodifiable(rows);
}

/// Arabic day label: «اليوم الأول»، «اليوم الثاني»، … «اليوم ١٢».
String dayLabelFor(int index) {
  const ordinals = <String>[
    'الأول',
    'الثاني',
    'الثالث',
    'الرابع',
    'الخامس',
    'السادس',
    'السابع',
    'الثامن',
    'التاسع',
    'العاشر',
  ];
  final word = index >= 1 && index <= ordinals.length ? ordinals[index - 1] : null;
  return word == null ? 'اليوم ${toArabicDigits(index)}' : 'اليوم $word';
}

/// Activity text planned for one focus label inside a unit.
String activityForFocus(String focus, Unit unit) {
  switch (focus) {
    case 'تمهيد وقراءة':
      return 'التمهيد وقراءة نص الوحدة';
    case 'تحليل النص والاستيعاب':
      return 'تحليل النص ونشاط الفهم والاستيعاب';
    case 'القواعد (١)':
      return 'دراسة قواعد: ${unit.grammarTitle}';
    case 'القواعد (٢)':
      return 'تطبيقات وتمرينات القواعد';
    case 'الإملاء والتعبير':
      return 'درس الإملاء والخط والتعبير';
    case 'التقويم والتمرينات':
      return 'التمرينات والنص التقويمي';
    default:
      return 'مراجعة ${unit.displayTitle}';
  }
}

/// Subject (المادة) shown in the daily sheet header for a focus label.
String subjectForFocus(String focus) {
  switch (focus) {
    case 'القواعد (١)':
    case 'القواعد (٢)':
      return 'القواعد';
    case 'الإملاء والتعبير':
      return 'الإملاء';
    case 'التقويم والتمرينات':
      return 'التقويم';
    case 'تمهيد وقراءة':
    case 'تحليل النص والاستيعاب':
      return 'المطالعة';
    default:
      return 'المطالعة';
  }
}

/// Curriculum topics of [unit] that belong to [focus] — the official mapping
/// used to compose the complete العرض content of one day.
List<Topic> topicsForFocus(Unit unit, String focus) {
  bool hasAnalysis(String title) => title.contains('التحليل');
  switch (focus) {
    case 'تمهيد وقراءة':
      return [
        for (final topic in unit.topics)
          if (topic.category == 'opener' ||
              (topic.category == 'reading' && !hasAnalysis(topic.title)))
            topic,
      ];
    case 'تحليل النص والاستيعاب':
      return [
        for (final topic in unit.topics)
          if (topic.category == 'reading' &&
              (hasAnalysis(topic.title) || topic.kind == 'exercises'))
            topic,
      ];
    case 'القواعد (١)':
      return [
        for (final topic in unit.topics)
          if (topic.category == 'grammar' && topic.kind == 'prose') topic,
      ];
    case 'القواعد (٢)':
      return [
        for (final topic in unit.topics)
          if (topic.category == 'grammar' &&
              (topic.kind == 'rules' || topic.kind == 'exercises'))
            topic,
      ];
    case 'الإملاء والتعبير':
      return [
        for (final topic in unit.topics)
          if (topic.category == 'orthography' ||
              topic.category == 'expression')
            topic,
      ];
    case 'التقويم والتمرينات':
      return [
        for (final topic in unit.topics)
          if (topic.category == 'evaluative') topic,
      ];
    default:
      return unit.topics;
  }
}

/// Composes the complete, untruncated text of [topics] (bullets, list and
/// تقويم pairs) — the body of the العرض section.
String composeDailyContent(List<Topic> topics) {
  final buffer = StringBuffer();
  for (final topic in topics) {
    if (buffer.isNotEmpty) {
      buffer.write('\n\n');
    }
    final parts = <String>[
      for (final bullet in topic.bullets)
        if (bullet.trim().isNotEmpty) bullet,
    ];
    final listTitle = topic.listTitle;
    if (listTitle != null && listTitle.trim().isNotEmpty) {
      parts.add(listTitle);
    }
    parts.addAll(topic.listItems.where((item) => item.trim().isNotEmpty));
    for (final pair in topic.taqwim) {
      if (pair.say.trim().isNotEmpty) {
        parts.add('قُلْ: ${pair.say}');
      }
      if (pair.dontSay.trim().isNotEmpty) {
        parts.add('ولا تَقُلْ: ${pair.dontSay}');
      }
    }
    buffer.write(parts.join('\n'));
  }
  return buffer.toString();
}

/// الموضوع shown in the daily sheet header for a focus inside [unit].
String topicTitleForFocus(Unit unit, String focus) {
  switch (focus) {
    case 'تمهيد وقراءة':
    case 'تحليل النص والاستيعاب':
      return unit.readingTitle.isNotEmpty ? unit.readingTitle : unit.displayTitle;
    case 'القواعد (١)':
    case 'القواعد (٢)':
      return unit.grammarTitle.isNotEmpty ? unit.grammarTitle : unit.displayTitle;
    case 'الإملاء والتعبير':
      final third = unit.thirdLessonTitle;
      return third != null && third.isNotEmpty ? third : unit.displayTitle;
    case 'التقويم والتمرينات':
      final evaluative = unit.evaluativeTitle;
      return evaluative != null && evaluative.isNotEmpty
          ? evaluative
          : unit.displayTitle;
    default:
      return unit.displayTitle;
  }
}

/// Deterministic الهدف الخاص line for a focus and its topic title.
String specificGoalForFocus(String focus, String topicTitle) {
  switch (focus) {
    case 'تمهيد وقراءة':
      return 'تعريف الطالب بموضوع «$topicTitle» وتمهيده لقراءة النص.';
    case 'تحليل النص والاستيعاب':
      return 'تحليل نص «$topicTitle» واستنتاج أهدافه وأفكاره.';
    case 'القواعد (١)':
    case 'القواعد (٢)':
      return 'توضيح أحكام «$topicTitle» وتطبيقها في جمل مفيدة.';
    case 'الإملاء والتعبير':
      return 'تدريب الطلاب على كتابة «$topicTitle» كتابة صحيحة.';
    case 'التقويم والتمرينات':
      return 'قياس مدى إتقان الطلاب لمحتوى «$topicTitle».';
    default:
      return 'مراجعة شاملة لمحتوى «$topicTitle».';
  }
}

/// Deterministic التمهيد line for a focus inside [unit].
String warmupForFocus(String focus, Unit unit) {
  switch (focus) {
    case 'تمهيد وقراءة':
      return 'التحية والافتتاح وربط الدرس السابق بموضوع ${unit.displayTitle}.';
    case 'تحليل النص والاستيعاب':
      return 'مراجعة سريعة لأهم أفكار نص ${unit.readingTitle}.';
    case 'القواعد (١)':
    case 'القواعد (٢)':
      return 'استرجاع أمثلة من نص ${unit.readingTitle} يلاحظ فيها الطلاب أثر القواعد.';
    case 'الإملاء والتعبير':
      return 'تدريب سريع على كلمات من ${unit.displayTitle}.';
    case 'التقويم والتمرينات':
      return 'أسئلة شفوية قصيرة حول ${unit.displayTitle}.';
    default:
      return 'تهيئة الطلاب لدرس ${unit.displayTitle}.';
  }
}

/// Focus used for an individual curriculum topic. Existing focus labels remain
/// supported for plans saved before topic-by-topic generation.
String focusForTopic(Topic topic) {
  switch (topic.category) {
    case 'opener':
      return 'تمهيد وقراءة';
    case 'reading':
      return topic.kind == 'exercises' || topic.title.contains('التحليل')
          ? 'تحليل النص والاستيعاب'
          : 'تمهيد وقراءة';
    case 'grammar':
      return topic.kind == 'rules' || topic.kind == 'exercises'
          ? 'القواعد (٢)'
          : 'القواعد (١)';
    case 'orthography':
    case 'expression':
      return 'الإملاء والتعبير';
    case 'evaluative':
      return 'التقويم والتمرينات';
    default:
      return topic.category;
  }
}

/// Subject (المادة) of a curriculum topic: an expression topic is «التعبير»,
/// not «الإملاء», even though both share the third-lesson focus.
String subjectForTopic(Topic topic, String focus) =>
    topic.category == 'expression' ? 'التعبير' : subjectForFocus(focus);

/// الهدف الخاص of a topic sheet: the focus goal followed by the behavioural
/// objectives (الأهداف السلوكية) the official guide sets for that lesson.
String specificGoalForTopic(StudyLibrary library, Unit unit, Topic topic, String focus) {
  final goal = topic.category == 'expression'
      ? 'تمكين الطالب من التعبير الشفهي والتحريري عن موضوع «${topic.title}» بأسلوب سليم.'
      : specificGoalForFocus(focus, topic.title);
  final kind = GuideLessonKind.forTopicCategory(topic.category);
  final lesson = kind == null ? null : library.guidePlan.unitPlan(unit.id)?.lessonOfKind(kind);
  if (lesson == null || lesson.objectives.isEmpty) {
    return goal;
  }
  final pages = lesson.guidePages.isEmpty ? '' : ' ص ${lesson.guidePages}';
  final buffer = StringBuffer(goal)
    ..write('\nالأهداف السلوكية (دليل المدرس$pages): يتوقع من الطالب أن:');
  for (var i = 0; i < lesson.objectives.length; i++) {
    buffer.write('\n${toArabicDigits(i + 1)}- ${lesson.objectives[i]}');
  }
  return buffer.toString();
}

/// التمهيد of a topic sheet, following the first step of the guide's
/// teaching plan for that lesson type (دليل المدرس ص ٢٣–٢٨).
String warmupForTopic(Unit unit, Topic topic, String focus) {
  final reading = unit.readingTitle.isNotEmpty ? unit.readingTitle : unit.displayTitle;
  switch (topic.category) {
    case 'opener':
    case 'reading':
      return focus == 'تحليل النص والاستيعاب'
          ? 'مراجعة سريعة لأهم أفكار نص «$reading» على شكل أسئلة، تمهيداً لاستخلاص الدروس والعبر وتحليل النص.'
          : 'التمهيد بالاعتماد على تمهيد الوحدة «${unit.displayTitle}» مصوغاً على شكل أسئلة، ثم قراءة المدرس الأنموذجية فالقراءة الصامتة.';
    case 'grammar':
      return 'مراجعة الدرس السابق أو معلومات درس القراءة على شكل أسئلة تُكتب أجوبتها على السبورة، وتؤخذ الأمثلة من نص «$reading».';
    case 'orthography':
      return 'أسئلة عن المادة السابقة، وتؤخذ مادة الإملاء من النص الرئيس «$reading».';
    case 'expression':
      return 'المقدمة أو التمهيد لموضوع «${topic.title}»، ثم عرض الموضوع مع عناصره الأساسية على السبورة.';
    case 'evaluative':
      return 'ترجمة لحياة كاتب النص، أو مراجعة الأفكار الموجودة في النص الرئيس «$reading».';
    default:
      return warmupForFocus(focus, unit);
  }
}

/// الواجب of a topic sheet, as the last step of the guide's teaching plan.
String homeworkForTopic(Unit unit, Topic topic, String focus) {
  switch (topic.category) {
    case 'opener':
    case 'reading':
      return 'حل التمرينات الخاصة بالموضوع (${activityForFocus(focus, unit)})';
    case 'grammar':
      return 'حل تمرينات القواعد: ${unit.grammarTitle}';
    case 'orthography':
      return 'حل التمرينات الخاصة بالإملاء والخط';
    case 'expression':
      return 'كتابة الموضوع تحريرياً في دفتر التعبير';
    case 'evaluative':
      return 'حفظ الأبيات المطلوبة إن كان النص شعرياً، وحل تمرينات النص التقويمي';
    default:
      return activityForFocus(focus, unit);
  }
}

/// Units visible to a teacher for this part, including the shared introduction
/// and the orthography reference in the same order as the rest of the app.
List<Unit> dailyPlanUnitsForPart(StudyLibrary library, CurriculumPart part) {
  final intro = library.unitById('intro');
  final reference = library.unitById('orthography-expression');
  return <Unit>[
    if (intro != null) intro,
    ...library.unitsForPart(part),
    if (reference != null) reference,
  ];
}

/// Builds the default daily plan of [part].
///
/// Every core unit gets one sheet per session (حصة) of the official teacher's
/// guide: each guide lesson of the unit (المطالعة والنصوص، القواعد، الإملاء
/// والخط أو التعبير، النص التقويمي) is split into as many sessions as the
/// guide's semester table allots it, and every session follows the guide's
/// teaching plan for that lesson type step by step — grammar with the
/// teacher's chosen [method]. Handwriting (الخط) and written expression
/// (التعبير التحريري) are sessions of their own, as in the guide. The shared
/// introduction and the orthography reference, which are outside the guide's
/// table, keep one sheet per topic. Existing persisted plans are never
/// silently regenerated or overwritten.
List<DailyPlanEntry> buildDefaultDailyPlan(
  StudyLibrary library,
  CurriculumPart part, {
  GrammarTeachingMethod method = GrammarTeachingMethod.inductive,
}) {
  final entries = <DailyPlanEntry>[];
  final guide = library.guidePlan;
  for (final unit in dailyPlanUnitsForPart(library, part)) {
    final unitPlan = guide.unitPlan(unit.id);
    if (unitPlan != null && unitPlan.lessons.any((l) => l.sessions.isNotEmpty)) {
      for (final lesson in unitPlan.lessons) {
        final sessions = lesson.sessionsFor(method);
        for (var i = 0; i < sessions.length; i++) {
          entries.add(
            guideSessionEntry(
              guide: guide,
              unit: unit,
              lesson: lesson,
              session: sessions[i],
              sessionIndex: i,
              sessionCount: sessions.length,
              method: method,
              dayIndex: entries.length + 1,
            ),
          );
        }
      }
      continue;
    }
    for (final topic in unit.topics) {
      final focus = focusForTopic(topic);
      final content = composeDailyContent(<Topic>[topic]);
      entries.add(
        DailyPlanEntry(
          id: 'daily-${unit.id}-${topic.id}',
          dayLabel: dayLabelFor(entries.length + 1),
          focus: focus,
          subject: subjectForTopic(topic, focus),
          topicTitle: topic.title,
          specificGoal: specificGoalForTopic(library, unit, topic, focus),
          warmup: warmupForTopic(unit, topic, focus),
          content: content,
          homework: '${unit.displayTitle} — ${homeworkForTopic(unit, topic, focus)}',
        ),
      );
    }
  }
  return List<DailyPlanEntry>.unmodifiable(entries);
}

/// Stable id of the sheet of session [sessionIndex] (0-based) of a guide
/// lesson, e.g. `daily-p1-u1-grammar-2`.
String guideSessionEntryId(String unitId, String lessonKind, int sessionIndex) =>
    'daily-$unitId-$lessonKind-${sessionIndex + 1}';

/// True for the sheet ids of grammar sessions, which depend on the method.
bool isGuideGrammarEntryId(String id) =>
    RegExp(r'^daily-.+-grammar-\d+$').hasMatch(id);

/// One daily sheet for a session of a guide lesson.
DailyPlanEntry guideSessionEntry({
  required TeacherGuidePlan guide,
  required Unit unit,
  required TeacherGuideLesson lesson,
  required GuideSession session,
  required int sessionIndex,
  required int sessionCount,
  required GrammarTeachingMethod method,
  required int dayIndex,
}) {
  final plan = guide.teachingPlans[session.plan];
  final secondary = session.secondaryPlan == null ? null : guide.teachingPlans[session.secondaryPlan];
  final count = sessionCount > 1
      ? ' — الحصة ${toArabicDigits(sessionIndex + 1)} من ${toArabicDigits(sessionCount)}'
      : '';
  final subject = <String>[
    plan?.subject ?? lesson.kindLabel,
    if (secondary != null) secondary.subject,
  ].join(' و');
  return DailyPlanEntry(
    id: guideSessionEntryId(unit.id, lesson.kind, sessionIndex),
    dayLabel: dayLabelFor(dayIndex),
    focus: '${lesson.kindLabel}$count',
    subject: subject,
    topicTitle: guideSessionTopicTitle(unit, lesson, session),
    generalGoals: _joinNonEmpty(<String>[
      plan?.generalGoals ?? '',
      if (secondary != null && secondary.generalGoals != plan?.generalGoals) secondary.generalGoals,
    ], '\n'),
    specificGoal: guideSpecificGoal(plan, lesson),
    warmup: guideSessionWarmup(unit, session),
    aids: session.aids,
    content: composeGuideSessionContent(
      guide: guide,
      unit: unit,
      lesson: lesson,
      session: session,
      method: method,
    ),
    homework: session.homework,
    notes: session.notes.join('\n'),
  );
}

/// الموضوع of a session sheet: the topic the guide's semester table names for
/// the lesson; a handwriting session names its own skill.
String guideSessionTopicTitle(Unit unit, TeacherGuideLesson lesson, GuideSession session) {
  if (session.plan == 'handwriting') {
    return 'الخط — ${unit.displayTitle}';
  }
  if (lesson.topic.isNotEmpty) {
    return lesson.topic;
  }
  switch (lesson.kind) {
    case GuideLessonKind.reading:
      return unit.readingTitle.isNotEmpty ? unit.readingTitle : unit.displayTitle;
    case GuideLessonKind.grammar:
      return unit.grammarTitle.isNotEmpty ? unit.grammarTitle : unit.displayTitle;
    case GuideLessonKind.evaluative:
      return unit.evaluativeTitle ?? unit.displayTitle;
    default:
      return unit.thirdLessonTitle ?? unit.displayTitle;
  }
}

/// الهدف الخاص: the plan's own specific goal (the evaluative text) and the
/// lesson's behavioural objectives from the unit pages — the guide derives the
/// specific goals of every other lesson from its text («تحدد من ضمن النص»).
String guideSpecificGoal(GuideTeachingPlan? plan, TeacherGuideLesson lesson) {
  final buffer = StringBuffer();
  if (plan != null && plan.specificGoals.isNotEmpty) {
    buffer.write(plan.specificGoals);
  }
  if (lesson.objectives.isNotEmpty) {
    if (buffer.isNotEmpty) buffer.write('\n');
    final pages = lesson.guidePages.isEmpty ? '' : ' ص ${lesson.guidePages}';
    buffer.write('الأهداف السلوكية (دليل المدرس$pages): يتوقع من الطالب أن:');
    for (var i = 0; i < lesson.objectives.length; i++) {
      buffer.write('\n${toArabicDigits(i + 1)}- ${lesson.objectives[i]}');
    }
  }
  return buffer.toString();
}

/// التمهيد of a session: the lesson's own warm-up from the guide, followed on
/// the unit's first reading session by the unit's «التمهيد» guidance and the
/// textbook's unit opener, so that «العرض» starts at step ٢ on every sheet.
String guideSessionWarmup(Unit unit, GuideSession session) {
  final buffer = StringBuffer(session.warmup);
  if (session.unitWarmup.isNotEmpty) {
    buffer.write('\nتمهيد الوحدة (دليل المدرس):');
    for (final line in session.unitWarmup) {
      buffer.write('\n- $line');
    }
  }
  final textbook = <String>[
    for (final ref in session.warmupContent) composeTopicFragment(unit, ref),
  ].where((part) => part.isNotEmpty).toList(growable: false);
  if (textbook.isNotEmpty) {
    buffer
      ..write('\nمن الكتاب المدرسي (افتتاح الوحدة):\n')
      ..write(textbook.join('\n\n'));
  }
  return buffer.toString();
}

/// العرض of a session: the steps of the guide's teaching plan taught in this
/// session, in the guide's numbering, each with the plan's explanation, the
/// unit's guide walkthrough for that step and the textbook content that
/// belongs to it — complete and untruncated.
String composeGuideSessionContent({
  required TeacherGuidePlan guide,
  required Unit unit,
  required TeacherGuideLesson lesson,
  required GuideSession session,
  required GrammarTeachingMethod method,
}) {
  final buffer = StringBuffer();
  void heading(String planId) {
    final plan = guide.teachingPlans[planId];
    if (plan == null) return;
    if (buffer.isNotEmpty) buffer.write('\n\n');
    final pages = plan.guidePages.isEmpty ? '' : ' ص ${plan.guidePages}';
    final title = planId.startsWith('grammar-')
        ? 'خطة تدريس القواعد — ${method.label}'
        : plan.title;
    buffer.write('$title (دليل المدرس$pages)');
  }

  var currentPlan = '';
  for (final step in session.steps) {
    // A merged session (a one-lesson إملاء وخط) lists each plan under its title.
    final stepPlan = step.plan.isEmpty ? session.plan : step.plan;
    if (stepPlan != currentPlan) {
      heading(stepPlan);
      currentPlan = stepPlan;
    }
    buffer.write('\n\n${toArabicDigits(step.number)}- ${step.label}');
    if (step.text.isNotEmpty) {
      buffer.write(' (${step.text})');
    }
    if (step.guide.isNotEmpty) {
      final pages = lesson.walkthroughPages.isEmpty ? '' : ' ص ${lesson.walkthroughPages}';
      buffer.write('\nتوجيهات الدليل$pages:');
      for (final line in step.guide) {
        buffer.write('\n$line');
      }
    }
    final textbook = <String>[
      for (final ref in step.content) composeTopicFragment(unit, ref),
    ].where((part) => part.isNotEmpty).toList(growable: false);
    if (textbook.isNotEmpty) {
      buffer.write('\nمن الكتاب المدرسي:\n');
      buffer.write(textbook.join('\n\n'));
    }
  }
  return buffer.toString();
}

/// The text of one textbook fragment placed in a guide step: the bullet range,
/// then the topic's side list and تقويم اللسان pairs when the step owns them.
String composeTopicFragment(Unit unit, GuideContentRef ref) {
  Topic? topic;
  for (final candidate in unit.topics) {
    if (candidate.id == ref.topicId) {
      topic = candidate;
      break;
    }
  }
  if (topic == null) {
    return '';
  }
  final bullets = topic.bullets;
  final start = ref.bulletStart.clamp(0, bullets.length);
  final end = ref.bulletEnd.clamp(start, bullets.length);
  final parts = <String>[
    for (final bullet in bullets.sublist(start, end))
      if (bullet.trim().isNotEmpty) bullet,
  ];
  if (ref.listItems) {
    final listTitle = topic.listTitle;
    if (listTitle != null && listTitle.trim().isNotEmpty) {
      parts.add(listTitle);
    }
    parts.addAll(topic.listItems.where((item) => item.trim().isNotEmpty));
  }
  if (ref.taqwim) {
    for (final pair in topic.taqwim) {
      if (pair.say.trim().isNotEmpty) {
        parts.add('قُلْ: ${pair.say}');
      }
      if (pair.dontSay.trim().isNotEmpty) {
        parts.add('ولا تَقُلْ: ${pair.dontSay}');
      }
    }
  }
  return parts.join('\n');
}

String _joinNonEmpty(List<String> parts, String separator) =>
    parts.where((part) => part.isNotEmpty).join(separator);
