import '../../core/utils/arabic_text.dart';
import 'study_plan.dart';

/// Renderer-independent content of the annual plan table.
///
/// The table reproduces the teacher's guide semester table (الخطة الفصلية،
/// ص ١٨–٢٢): one line per lesson of a unit (الدرس، الموضوع، عدد الدروس،
/// الأسبوع), with the unit cell spanning all of its lessons as the guide
/// merges it. The A4 page composer (screen and PDF) and the Word exporter
/// consume this same description, so section grouping, numbering, cell text
/// and totals are identical everywhere. It contains logical Unicode only —
/// no layout measurements or renderer specifics.
class AnnualPlanTable {
  AnnualPlanTable._({
    required this.columns,
    required this.sections,
    required this.rowCount,
    required this.totalLessons,
  });

  factory AnnualPlanTable.fromPlans(StudyPlans plans) {
    final visible = plans.settings.visibleAnnualColumns;
    final columns = List<PlanColumn>.unmodifiable(
      StudyPlanColumns.annual.where((column) => visible.contains(column.id)),
    );
    // Without a visible lesson column a unit prints as a single line.
    final perLesson = columns.any((column) => !unitColumns.contains(column.id));
    final sections = <AnnualPlanSection>[];
    var label = '';
    var rows = <AnnualPlanTableRow>[];

    void closeSection() {
      if (rows.isNotEmpty) {
        sections.add(AnnualPlanSection._(label, List.unmodifiable(rows)));
      }
      rows = <AnnualPlanTableRow>[];
    }

    var index = 0;
    for (final row in plans.annualRows) {
      if (index == 0 || row.sectionLabel != label) {
        closeSection();
        label = row.sectionLabel;
      }
      index++;
      final unitCells = <String, AnnualPlanCell>{
        for (final column in columns)
          if (unitColumns.contains(column.id)) column.id: _unitCell(row, column.id, index),
      };
      final lessons = perLesson && row.lessons.isNotEmpty
          ? row.lessons
          : const <AnnualPlanLesson?>[null];
      rows.add(AnnualPlanTableRow._(
        rowId: row.id,
        index: index,
        lessonCount: row.totalLessons,
        lines: List<List<AnnualPlanCell>>.unmodifiable(<List<AnnualPlanCell>>[
          for (final lesson in lessons)
            List<AnnualPlanCell>.unmodifiable(<AnnualPlanCell>[
              for (final column in columns)
                unitCells[column.id] ?? _lessonCell(lesson, column.id),
            ]),
        ]),
      ));
    }
    closeSection();
    return AnnualPlanTable._(
      columns: columns,
      sections: List<AnnualPlanSection>.unmodifiable(sections),
      rowCount: index,
      totalLessons: plans.totalLessons,
    );
  }

  static const String title = 'الخطة السنوية';
  static const String subtitle =
      'الخطة الفصلية في دليل المدرس — اللغة العربية للصف الأول المتوسط';
  static const String emptyMessage = 'لا توجد وحدات — أضف سطراً من التطبيق.';

  /// Header font size of column [columnId]. Headers use the heading size,
  /// except short columns, whose header word is set at the body size (when
  /// smaller) so the header never makes them wider than their values.
  static double headerSize(String columnId, {required double heading, required double body}) =>
      compactColumns.contains(columnId) && body < heading ? body : heading;

  static final RegExp _pagePrefix = RegExp(r'^\s*ص\.?\s+');

  /// Columns describing the whole unit: their cell spans all of the unit's
  /// lesson lines. Every other column has one cell per lesson.
  static const Set<String> unitColumns = <String>{
    'index',
    'unit',
    'pages',
  };

  /// Short columns (row number, pages, lesson count, week): centred, sized
  /// to their text and never broken inside a word such as a page range.
  static const Set<String> compactColumns = <String>{
    'index',
    'pages',
    'count',
    'week',
  };

  /// Columns whose header and values never wrap: «عدد الدروس» and a count
  /// such as «درس واحد» stay on one line, as in the guide's table.
  static const Set<String> unbrokenColumns = <String>{'count'};

  /// Columns the guide leaves blank for the teacher: an empty cell prints
  /// empty instead of a dash.
  static const Set<String> blankColumns = <String>{'week'};

  final List<PlanColumn> columns;
  final List<AnnualPlanSection> sections;

  /// Number of units.
  final int rowCount;

  /// Total of the units' lesson counts.
  final int totalLessons;

  bool get isEmpty => rowCount == 0;

  /// One-line totals printed in the summary band under the table.
  String get summary => <String>[
        'المجموع: ${arabicCount(totalLessons, 'درس واحد', 'درسان', 'دروس', 'درساً')}',
        'الوحدات: ${toArabicDigits(rowCount)}',
      ].join('  •  ');

  static AnnualPlanCell _unitCell(AnnualPlanRow row, String id, int index) {
    switch (id) {
      case 'index':
        return AnnualPlanCell(id, toArabicDigits(index));
      case 'unit':
        return AnnualPlanCell(
          id,
          row.unitLabel.isEmpty ? '—' : row.unitLabel,
          secondary: row.unitTitle.trim().isEmpty ? null : row.unitTitle.trim(),
        );
      case 'pages':
        // The header already says «الصفحات»; «ص ١٧–٢٨» prints as «١٧–٢٨».
        return AnnualPlanCell(id, row.pages.replaceFirst(_pagePrefix, ''));
      default:
        throw ArgumentError.value(id, 'id', 'Unknown annual unit column');
    }
  }

  static AnnualPlanCell _lessonCell(AnnualPlanLesson? lesson, String id) {
    switch (id) {
      case 'lesson':
        return AnnualPlanCell(id, lesson?.lesson ?? '');
      case 'topic':
        return AnnualPlanCell(id, lesson?.topic ?? '');
      case 'count':
        return AnnualPlanCell(id, lessonCountLabel(lesson?.count ?? 0));
      case 'week':
        return AnnualPlanCell(id, lesson?.week ?? '');
      default:
        throw ArgumentError.value(id, 'id', 'Unknown annual plan column');
    }
  }
}

/// Consecutive units sharing one curriculum section label.
class AnnualPlanSection {
  AnnualPlanSection._(this.label, this.rows);

  final String label;
  final List<AnnualPlanTableRow> rows;

  int get lessonCount => rows.fold(0, (sum, row) => sum + row.lessonCount);

  /// Short section summary, e.g. «١٠ وحدات • ٦٢ درساً».
  String get summary => '${arabicCount(rows.length, 'وحدة', 'وحدتان', 'وحدات', 'وحدة')}'
      '  •  ${arabicCount(lessonCount, 'درس واحد', 'درسان', 'دروس', 'درساً')}';
}

/// One unit of the table: one line per lesson, unit cells spanning them.
class AnnualPlanTableRow {
  AnnualPlanTableRow._({
    required this.rowId,
    required this.index,
    required this.lessonCount,
    required this.lines,
  });

  /// The [AnnualPlanRow.id] this table row prints (used for editing).
  final String rowId;

  /// 1-based position of the unit in the whole table.
  final int index;

  /// Total of the unit's lesson counts.
  final int lessonCount;

  /// `lines[k][i]` is the cell of visible column i on lesson line k (at least
  /// one line). A cell of a [AnnualPlanTable.unitColumns] column is the same
  /// on every line and spans them all; renderers draw it once.
  final List<List<AnnualPlanCell>> lines;
}

class AnnualPlanCell {
  const AnnualPlanCell(this.columnId, this.text, {this.secondary});

  final String columnId;
  final String text;

  /// Optional smaller second line (the unit title under the unit label).
  final String? secondary;

  String get displayText => text.trim().isNotEmpty
      ? text
      : AnnualPlanTable.blankColumns.contains(columnId)
          ? ''
          : '—';
  bool get compact => AnnualPlanTable.compactColumns.contains(columnId);

  /// True when the cell spans every lesson line of its unit.
  bool get spansLines => AnnualPlanTable.unitColumns.contains(columnId);
}

/// Arabic number agreement: ١ يوم، ٢ يومان، ٣–١٠ أيام، ١١+ يوماً.
String arabicCount(
  int count,
  String one,
  String two,
  String few,
  String many,
) {
  if (count == 1) return one;
  if (count == 2) return two;
  final digits = toArabicDigits(count);
  final mod = count % 100;
  return mod >= 3 && mod <= 10 ? '$digits $few' : '$digits $many';
}
