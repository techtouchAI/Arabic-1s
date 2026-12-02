/// Immutable models for the teacher's daily and annual study plans
/// (الخطة اليومية والخطة السنوية), printable as professional A4 PDF sheets.
///
/// The annual plan is generated in formal curriculum order (مقدمة المنهج،
/// الجزء الأول، الجزء الثاني، مرجع الإملاء) with per-unit teaching days,
/// start weeks and exam focus; the daily plan is a teacher-editable sequence
/// of day entries. Every field is editable afterwards, so the teacher keeps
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
    PlanColumn('reading', 'المطالعة'),
    PlanColumn('grammar', 'القواعد'),
    PlanColumn('orthography', 'الإملاء والتعبير'),
    PlanColumn('days', 'الأيام'),
    PlanColumn('week', 'الأسبوع'),
    PlanColumn('exam', 'محور التقويم'),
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
    'reading',
    'grammar',
    'orthography',
    'days',
    'week',
    'exam',
  };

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
    this.visibleAnnualColumns = StudyPlanColumns.allAnnualIds,
    this.visibleDailyColumns = StudyPlanColumns.allDailyIds,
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
      );

  /// Restores the typography and spacing defaults while keeping the font and
  /// the teacher's column choices.
  StudyPlanSettings resetTypography() => StudyPlanSettings(
        font: font,
        visibleAnnualColumns: visibleAnnualColumns,
        visibleDailyColumns: visibleDailyColumns,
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
      // Ids of columns that no longer exist (the removed annual notes
      // column) are dropped from older saved settings.
      visibleAnnualColumns: ((json['visibleAnnualColumns'] as List<dynamic>?) ??
              const <dynamic>[])
          .map((e) => e as String)
          .where(StudyPlanColumns.allAnnualIds.contains)
          .toSet(),
      visibleDailyColumns: ((json['visibleDailyColumns'] as List<dynamic>?) ??
              const <dynamic>[])
          .map((e) => e as String)
          .toSet(),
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
      _sameSet(other.visibleDailyColumns, visibleDailyColumns);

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
      );
}

/// One row of the annual plan: a curriculum unit with its teaching schedule.
class AnnualPlanRow {
  const AnnualPlanRow({
    required this.id,
    required this.sectionLabel,
    required this.unitId,
    required this.unitLabel,
    required this.unitTitle,
    required this.pages,
    required this.readingTitle,
    required this.grammarTitle,
    this.orthographyTitle = '',
    required this.teachingDays,
    required this.startWeek,
    required this.examFocus,
  });

  /// Restores a row written by [toJson]; missing keys keep sensible defaults
  /// so a partially damaged record still opens.
  factory AnnualPlanRow.fromJson(Map<String, dynamic> json) {
    const d = AnnualPlanRow(
      id: '',
      sectionLabel: '',
      unitId: '',
      unitLabel: '',
      unitTitle: '',
      pages: '',
      readingTitle: '',
      grammarTitle: '',
      teachingDays: 6,
      startWeek: 1,
      examFocus: '',
    );
    return AnnualPlanRow(
      id: (json['id'] as String?) ?? d.id,
      sectionLabel: (json['sectionLabel'] as String?) ?? d.sectionLabel,
      unitId: (json['unitId'] as String?) ?? d.unitId,
      unitLabel: (json['unitLabel'] as String?) ?? d.unitLabel,
      unitTitle: (json['unitTitle'] as String?) ?? d.unitTitle,
      pages: (json['pages'] as String?) ?? d.pages,
      readingTitle: (json['readingTitle'] as String?) ?? d.readingTitle,
      grammarTitle: (json['grammarTitle'] as String?) ?? d.grammarTitle,
      orthographyTitle:
          (json['orthographyTitle'] as String?) ?? d.orthographyTitle,
      teachingDays:
          ((json['teachingDays'] as int?) ?? d.teachingDays).clamp(1, 60),
      startWeek: ((json['startWeek'] as int?) ?? d.startWeek).clamp(1, 52),
      examFocus: (json['examFocus'] as String?) ?? d.examFocus,
    );
  }

  final String id;
  final String sectionLabel;
  final String unitId;
  final String unitLabel;
  final String unitTitle;
  final String pages;
  final String readingTitle;
  final String grammarTitle;
  final String orthographyTitle;
  final int teachingDays;
  final int startWeek;
  final String examFocus;

  AnnualPlanRow copyWith({
    String? id,
    String? sectionLabel,
    String? unitId,
    String? unitLabel,
    String? unitTitle,
    String? pages,
    String? readingTitle,
    String? grammarTitle,
    String? orthographyTitle,
    int? teachingDays,
    int? startWeek,
    String? examFocus,
  }) =>
      AnnualPlanRow(
        id: id ?? this.id,
        sectionLabel: sectionLabel ?? this.sectionLabel,
        unitId: unitId ?? this.unitId,
        unitLabel: unitLabel ?? this.unitLabel,
        unitTitle: unitTitle ?? this.unitTitle,
        pages: pages ?? this.pages,
        readingTitle: readingTitle ?? this.readingTitle,
        grammarTitle: grammarTitle ?? this.grammarTitle,
        orthographyTitle: orthographyTitle ?? this.orthographyTitle,
        teachingDays: teachingDays ?? this.teachingDays,
        startWeek: startWeek ?? this.startWeek,
        examFocus: examFocus ?? this.examFocus,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'sectionLabel': sectionLabel,
        'unitId': unitId,
        'unitLabel': unitLabel,
        'unitTitle': unitTitle,
        'pages': pages,
        'readingTitle': readingTitle,
        'grammarTitle': grammarTitle,
        'orthographyTitle': orthographyTitle,
        'teachingDays': teachingDays,
        'startWeek': startWeek,
        'examFocus': examFocus,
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
  });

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
      );

  final List<AnnualPlanRow> annualRows;
  final List<DailyPlanEntry> dailyEntries;
  final StudyPlanSettings settings;

  int get annualRowCount => annualRows.length;
  int get dailyEntryCount => dailyEntries.length;

  int get totalTeachingDays =>
      annualRows.fold(0, (sum, row) => sum + row.teachingDays);

  int get totalWeeks => annualRows.fold(
        0,
        (sum, row) => sum > row.startWeek ? sum : row.startWeek,
      );

  StudyPlans copyWith({
    List<AnnualPlanRow>? annualRows,
    List<DailyPlanEntry>? dailyEntries,
    StudyPlanSettings? settings,
  }) =>
      StudyPlans(
        annualRows: annualRows ?? this.annualRows,
        dailyEntries: dailyEntries ?? this.dailyEntries,
        settings: settings ?? this.settings,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'annualRows':
            annualRows.map((row) => row.toJson()).toList(growable: false),
        'dailyEntries':
            dailyEntries.map((entry) => entry.toJson()).toList(growable: false),
        'settings': settings.toJson(),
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
        dailyEntries: buildDefaultDailyPlan(library, defaultPart),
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

/// Teaching days of a core unit when the guide plan is unavailable.
const int fallbackUnitTeachingDays = 6;

/// Lesson breakdown of one unit as the guide's semester table states it,
/// e.g. «المطالعة والنصوص ٢، قواعد اللغة العربية ٢، التعبير ٢، النص التقويمي ١».
String guideLessonBreakdown(TeacherGuideUnitPlan plan) => plan.lessons
    .map((lesson) => '${lesson.kindLabel} ${toArabicDigits(lesson.lessons)}')
    .join('، ');

/// Builds the formal annual plan in official curriculum order:
/// مقدمة المنهج، الجزء الأول (١٠ وحدات)، الجزء الثاني (٩ وحدات)،
/// then the الإملاء والخط والتعبير reference.
///
/// Each core unit is scheduled for the number of lessons the official
/// teacher's guide assigns to it in its semester plan (الخطة الفصلية، دليل
/// المدرس ص ١٨–٢٢) — one lesson per teaching day — and the exam focus cell
/// names the guide's per-lesson breakdown. The introduction (٢) and the
/// orthography reference (٤) are app-only rows outside the guide's table.
List<AnnualPlanRow> buildDefaultAnnualPlan(StudyLibrary library) {
  final rows = <AnnualPlanRow>[];
  var teachingDays = 0;
  final guide = library.guidePlan;

  int daysFor(Unit unit) =>
      guide.unitPlan(unit.id)?.totalLessons ?? fallbackUnitTeachingDays;

  String focusFor(Unit unit, String exam) {
    final plan = guide.unitPlan(unit.id);
    if (plan == null || plan.lessons.isEmpty) {
      return exam;
    }
    return '$exam — ${guideLessonBreakdown(plan)}';
  }

  void addRow(
    Unit unit,
    String sectionLabel,
    int unitDays,
    String examFocus,
  ) {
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
        readingTitle: unit.readingTitle,
        grammarTitle: unit.grammarTitle,
        orthographyTitle: unit.thirdLessonTitle ?? '',
        teachingDays: unitDays,
        startWeek: startWeekForDays(teachingDays),
        examFocus: examFocus,
      ),
    );
    teachingDays += unitDays;
  }

  final intro = library.unitById('intro');
  if (intro != null) {
    addRow(intro, 'مقدمة المنهج التكاملي', 2, 'تمهيد المنهج');
  }
  for (final unit in library.unitsForPart(CurriculumPart.part1)) {
    addRow(
      unit,
      'الجزء الأول — الفصل الدراسي الأول',
      daysFor(unit),
      focusFor(unit, 'امتحان نصف السنة'),
    );
  }
  for (final unit in library.unitsForPart(CurriculumPart.part2)) {
    addRow(
      unit,
      'الجزء الثاني — الفصل الدراسي الثاني',
      daysFor(unit),
      focusFor(unit, 'امتحان نهاية السنة'),
    );
  }
  final orthography = library.unitById('orthography-expression');
  if (orthography != null) {
    addRow(orthography, 'مرجع الإملاء والخط والتعبير', 4, 'مرجع الإملاء');
  }
  return List<AnnualPlanRow>.unmodifiable(rows);
}

/// First school week (1–52) that starts at or after [daysBefore] teaching
/// days have already been scheduled (a five-day school week).
int startWeekForDays(int daysBefore) {
  if (daysBefore <= 0) {
    return 1;
  }
  return (daysBefore + 4) ~/ 5 + 1;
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

/// Builds one editable sheet per curriculum topic, in unit and topic order.
/// Existing persisted plans are not silently regenerated or overwritten.
List<DailyPlanEntry> buildDefaultDailyPlan(
  StudyLibrary library,
  CurriculumPart part,
) {
  final entries = <DailyPlanEntry>[];
  for (final unit in dailyPlanUnitsForPart(library, part)) {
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
