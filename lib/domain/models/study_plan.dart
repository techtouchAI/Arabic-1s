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
import 'sheet_insert.dart';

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
    this.frameStyle = SheetFrameStyle.none,
    this.marginPreset = SheetMarginPreset.auto,
    this.inserts = const <SheetInsert>[],
    this.showWatermark = true,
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

  /// Frame style drawn along the page margins so content stays inside
  /// ([SheetFrameStyle.none] keeps the classic sheet).
  final SheetFrameStyle frameStyle;

  /// Margin size of the sheets; [SheetMarginPreset.auto] keeps each
  /// renderer's current width.
  final SheetMarginPreset marginPreset;

  /// Pictures and shapes appended after the sheet content.
  final List<SheetInsert> inserts;

  /// Whether content pages carry the light teacher-name watermark. The
  /// furniture line (teacher and school at the top) is unaffected.
  final bool showWatermark;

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
    SheetFrameStyle? frameStyle,
    SheetMarginPreset? marginPreset,
    List<SheetInsert>? inserts,
    bool? showWatermark,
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
        frameStyle: frameStyle ?? this.frameStyle,
        marginPreset: marginPreset ?? this.marginPreset,
        inserts: inserts ?? this.inserts,
        showWatermark: showWatermark ?? this.showWatermark,
      );

  /// Restores the typography and spacing defaults while keeping the font,
  /// the teacher's column choices, the grammar teaching method, the frame,
  /// the margin preset, the watermark toggle and the inserted elements.
  StudyPlanSettings resetTypography() => StudyPlanSettings(
        font: font,
        visibleAnnualColumns: visibleAnnualColumns,
        visibleDailyColumns: visibleDailyColumns,
        grammarMethod: grammarMethod,
        frameStyle: frameStyle,
        marginPreset: marginPreset,
        inserts: inserts,
        showWatermark: showWatermark,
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
      frameStyle: SheetFrameStyle.values.firstWhere(
        (f) => f.name == json['frameStyle'],
        // Migrate the pre-existing boolean flag written by older builds.
        orElse: () => (json['pageFrame'] as bool? ?? false)
            ? SheetFrameStyle.solid
            : SheetFrameStyle.none,
      ),
      marginPreset: SheetMarginPreset.values.firstWhere(
        (p) => p.name == json['marginPreset'],
        orElse: () => d.marginPreset,
      ),
      inserts: ((json['inserts'] as List<dynamic>?) ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(SheetInsert.fromJson)
          .where((insert) => insert.isValid)
          .toList(growable: false),
      showWatermark: (json['showWatermark'] as bool?) ?? d.showWatermark,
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
        'frameStyle': frameStyle.name,
        'marginPreset': marginPreset.name,
        'inserts': [for (final insert in inserts) insert.toJson()],
        'showWatermark': showWatermark,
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
      other.grammarMethod == grammarMethod &&
      other.frameStyle == frameStyle &&
      other.marginPreset == marginPreset &&
      other.showWatermark == showWatermark &&
      _sameInserts(other.inserts, inserts);

  static bool _sameInserts(List<SheetInsert> a, List<SheetInsert> b) =>
      identical(a, b) ||
      (a.length == b.length &&
          List<int>.generate(a.length, (i) => i).every((i) => a[i] == b[i]));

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
        frameStyle,
        marginPreset,
        showWatermark,
        Object.hashAll(inserts),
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
    this.dailySheetVersions = const <String, int>{},
  });

  /// Layout of generated daily sheets:
  /// 1 — one sheet per textbook topic (before the guide was adopted);
  /// 2 — one sheet per guide session (حصة), following the guide's teaching plans.
  /// The official exercise solutions are a content change, not a structural
  /// one: they are tracked per sheet in [dailySheetVersions] instead.
  static const int currentDailyLayout = 2;

  /// Layout of generated annual rows:
  /// 1 — one row per unit with a column per lesson kind, teaching days,
  ///     computed start weeks and exam notes, plus an introduction and an
  ///     orthography-reference row outside the guide;
  /// 2 — the guide's semester table: the units of both parts with their
  ///     lessons, topics and lesson counts, and a blank week column.
  static const int currentAnnualLayout = 2;

  /// Content version of a daily sheet's stored text: 3 is the third
  /// generation — the per-session sheet with the official exercise answers
  /// printed on it (generation 1 was per-topic, 2 per-session without the
  /// answers). Sheets the teacher edited are compared against both the
  /// current and the pre-solution generation before the solutions are
  /// installed, so a deliberate edit is never overwritten silently.
  static const int dailySheetVersionWithSolutions = 3;

  /// Version mark of a sheet whose stored text was written by the teacher:
  /// it is never rebuilt by an automatic migration and never blocks the
  /// install offer.
  static const int dailySheetVersionEdited = -1;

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
        dailySheetVersions: <String, int>{
          for (final entry
              in ((json['dailySheetVersions'] as Map<String, dynamic>?) ??
                      const <String, dynamic>{})
                  .entries)
            if (entry.value is int) entry.key: entry.value as int,
        },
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

  /// True when guide-session sheets saved earlier still include the sheets
  /// of the units outside the guide's table (the introduction and the
  /// orthography reference). The screen offers to remove them; they are
  /// never removed silently.
  bool get hasSheetsOutsideGuide =>
      !dailyLayoutOutdated && dailyEntries.any((entry) => isOutsideGuideEntryId(entry.id));

  /// Layout the saved annual rows were generated with ([currentAnnualLayout]).
  final int annualLayout;

  /// True when the saved annual rows predate the guide's semester table; the
  /// screen offers to rebuild them, never replacing the teacher's edits
  /// silently.
  bool get annualLayoutOutdated => annualLayout < currentAnnualLayout;

  /// Content generation that produced the stored text of each guide-session
  /// sheet: [dailySheetVersionWithSolutions] with the official exercise
  /// answers, [dailySheetVersionEdited] for the teacher's own text, and a
  /// missing id for a plan saved before the solutions existed.
  final Map<String, int> dailySheetVersions;

  /// True when the daily sheets are saved with the exercise solutions: the
  /// layout is current and no guide-session sheet still holds pre-solution
  /// text (sheets the teacher edited are kept as they are and never block
  /// this flag).
  bool get hasDailyExerciseSolutions =>
      !dailyLayoutOutdated && dailySheetsWithoutSolutions.isEmpty;

  /// True when the screen should offer to install the exercise solutions:
  /// the guide-session layout is current (the regenerate offer comes first
  /// for older plans) and at least one guide sheet was saved before them.
  bool get dailyExerciseSolutionsOfferAvailable =>
      !dailyLayoutOutdated && !hasDailyExerciseSolutions;

  /// Guide-session sheets whose stored text still predates the solutions and
  /// can therefore be rebuilt automatically. Sheets marked
  /// [dailySheetVersionEdited] hold the teacher's own text and are excluded;
  /// they get their solutions when the teacher regenerates the plan.
  List<DailyPlanEntry> get dailySheetsWithoutSolutions {
    final outdated = <DailyPlanEntry>[];
    for (final entry in dailyEntries) {
      if (!isGuideSessionEntryId(entry.id)) continue;
      final version = dailySheetVersions[entry.id];
      if (version == dailySheetVersionWithSolutions ||
          version == dailySheetVersionEdited) {
        continue;
      }
      outdated.add(entry);
    }
    return outdated;
  }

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
    Map<String, int>? dailySheetVersions,
  }) =>
      StudyPlans(
        annualRows: annualRows ?? this.annualRows,
        dailyEntries: dailyEntries ?? this.dailyEntries,
        settings: settings ?? this.settings,
        dailyLayout: dailyLayout ?? this.dailyLayout,
        annualLayout: annualLayout ?? this.annualLayout,
        dailySheetVersions: dailySheetVersions ?? this.dailySheetVersions,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'annualRows':
            annualRows.map((row) => row.toJson()).toList(growable: false),
        'dailyEntries':
            dailyEntries.map((entry) => entry.toJson()).toList(growable: false),
        'settings': settings.toJson(),
        'dailyLayout': dailyLayout,
        'annualLayout': annualLayout,
        'dailySheetVersions': Map<String, int>.from(dailySheetVersions),
      };

  /// Fills a fully empty plan with the generated defaults (first open), then
  /// fixes structural inconsistencies (dangling unit references, empty ids,
  /// duplicate ids) so the printed sheet is always well-formed.
  StudyPlans sanitize(
    StudyLibrary library, {
    CurriculumPart defaultPart = CurriculumPart.part1,
  }) {
    if (annualRows.isEmpty && dailyEntries.isEmpty) {
      // First open: the generated sheets already carry the exercise
      // solutions, so they are stamped as current right away.
      final entries =
          buildDefaultDailyPlan(library, defaultPart, method: settings.grammarMethod);
      return StudyPlans(
        annualRows: buildDefaultAnnualPlan(library),
        dailyEntries: entries,
        settings: settings,
        dailySheetVersions: <String, int>{
          for (final entry in entries)
            entry.id: StudyPlans.dailySheetVersionWithSolutions,
        },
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

/// Ids of the curriculum units outside the guide's semester table (the
/// shared introduction and the orthography reference). The guide gives them
/// no sessions, so the daily plan has no sheets for them.
const Set<String> unitsOutsideGuide = <String>{'intro', 'orthography-expression'};

/// True for the id of a sheet generated for a unit outside the guide's
/// table (`daily-intro-…`, `daily-orthography-expression-…`), as plans saved
/// before the daily plan followed the guide alone still contain.
bool isOutsideGuideEntryId(String id) =>
    unitsOutsideGuide.any((unitId) => id.startsWith('daily-$unitId-'));

/// Builds the default daily plan of [part] from the official teacher's guide
/// alone.
///
/// Every unit of the part gets one sheet per session (حصة) of the guide:
/// each guide lesson of the unit (المطالعة والنصوص، القواعد، الإملاء والخط أو
/// التعبير، النص التقويمي) is split into as many sessions as the guide's
/// semester table allots it (٦٢ for the first part, ٥٦ for the second), and
/// every session follows the guide's teaching plan for that lesson type
/// step by step — grammar with the teacher's chosen [method]. Handwriting
/// (الخط) and written expression (التعبير التحريري) are sessions of their
/// own, as in the guide. Units outside the guide's table ([unitsOutsideGuide])
/// get no sheets. Existing persisted plans are never silently regenerated or
/// overwritten.
List<DailyPlanEntry> buildDefaultDailyPlan(
  StudyLibrary library,
  CurriculumPart part, {
  GrammarTeachingMethod method = GrammarTeachingMethod.inductive,
  bool includeExerciseSolutions = true,
}) {
  final entries = <DailyPlanEntry>[];
  final guide = library.guidePlan;
  // The pre-solution rendering is still reproducible: the migration of a
  // saved plan compares its sheets against this exact text before touching
  // anything the teacher may have edited.
  final solutions = includeExerciseSolutions
      ? library.dailyPlanExerciseSolutions
      : DailyPlanExerciseSolutions.empty;
  for (final unit in library.unitsForPart(part)) {
    for (final lesson in guide.unitPlan(unit.id)?.lessons ?? const <TeacherGuideLesson>[]) {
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
            solutions: solutions,
          ),
        );
      }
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

/// True for a sheet generated for one guide session of a curriculum unit
/// («daily-p1-u1-reading-1»): custom sheets the teacher added and the units
/// outside the guide's table are not guide-session sheets.
bool isGuideSessionEntryId(String id) =>
    RegExp(r'^daily-p[12]-u\d+-').hasMatch(id);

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
  DailyPlanExerciseSolutions solutions = DailyPlanExerciseSolutions.empty,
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
    warmup: guideSessionWarmup(unit, session, solutions: solutions),
    aids: session.aids,
    content: composeGuideSessionContent(
      guide: guide,
      unit: unit,
      lesson: lesson,
      session: session,
      method: method,
      solutions: solutions,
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
String guideSessionWarmup(Unit unit, GuideSession session,
    {DailyPlanExerciseSolutions solutions = DailyPlanExerciseSolutions.empty}) {
  final buffer = StringBuffer(session.warmup);
  if (session.unitWarmup.isNotEmpty) {
    buffer.write('\nتمهيد الوحدة (دليل المدرس):');
    for (final line in session.unitWarmup) {
      buffer.write('\n- $line');
    }
  }
  final textbook = <String>[
    for (final ref in session.warmupContent)
      composeTopicFragment(unit, ref, solutions: solutions),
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
  DailyPlanExerciseSolutions solutions = DailyPlanExerciseSolutions.empty,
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
      for (final ref in step.content)
        composeTopicFragment(unit, ref, solutions: solutions),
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
///
/// [solutions] inserts the official teacher's-guide answer (or its documented
/// reference / no-answer note) directly after the textbook fragment it
/// belongs to, so every exercise printed on the sheet is solved on that same
/// sheet. Passing [DailyPlanExerciseSolutions.empty] reproduces the exact
/// pre-solution text; the saved-plan migration relies on that stability.
String composeTopicFragment(Unit unit, GuideContentRef ref,
    {DailyPlanExerciseSolutions solutions = DailyPlanExerciseSolutions.empty}) {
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

  void append(String text, String field, int index, List<String> parts) {
    if (text.trim().isEmpty) return;
    parts.add(text);
    final answer = solutions.displayTextFor(unit.id, topic!.id, field, index);
    if (answer != null) {
      parts.add(answer);
    }
  }

  final bullets = topic.bullets;
  final start = ref.bulletStart.clamp(0, bullets.length);
  final end = ref.bulletEnd.clamp(start, bullets.length);
  final parts = <String>[];
  for (var i = start; i < end; i++) {
    append(bullets[i], 'bullets', i, parts);
  }
  if (ref.listItems) {
    final listTitle = topic.listTitle;
    if (listTitle != null && listTitle.trim().isNotEmpty) {
      parts.add(listTitle);
    }
    final items = topic.listItems;
    for (var i = 0; i < items.length; i++) {
      append(items[i], 'listItems', i, parts);
    }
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
