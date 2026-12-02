import '../../core/utils/arabic_text.dart';
import 'study_plan.dart';

/// Renderer-independent content of the annual plan table.
///
/// The A4 page composer (screen and PDF) and the Word exporter consume this
/// same description, so section grouping, numbering, cell text and totals
/// are identical everywhere. It contains logical Unicode only — no layout
/// measurements or renderer specifics.
class AnnualPlanTable {
  AnnualPlanTable._({
    required this.columns,
    required this.sections,
    required this.rowCount,
    required this.totalTeachingDays,
    required this.durationWeeks,
  });

  factory AnnualPlanTable.fromPlans(StudyPlans plans) {
    final visible = plans.settings.visibleAnnualColumns;
    final columns = List<PlanColumn>.unmodifiable(
      StudyPlanColumns.annual.where((column) => visible.contains(column.id)),
    );
    final sections = <AnnualPlanSection>[];
    var label = '';
    var rows = <AnnualPlanTableRow>[];
    var durationWeeks = 0;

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
      final lastWeek = row.startWeek + (row.teachingDays + 4) ~/ 5 - 1;
      if (lastWeek > durationWeeks) durationWeeks = lastWeek;
      rows.add(AnnualPlanTableRow._(
        rowId: row.id,
        index: index,
        teachingDays: row.teachingDays,
        cells: List<AnnualPlanCell>.unmodifiable(<AnnualPlanCell>[
          for (final column in columns) _cell(row, column.id, index),
        ]),
      ));
    }
    closeSection();
    return AnnualPlanTable._(
      columns: columns,
      sections: List<AnnualPlanSection>.unmodifiable(sections),
      rowCount: index,
      totalTeachingDays: plans.totalTeachingDays,
      durationWeeks: durationWeeks,
    );
  }

  static const String title = 'الخطة السنوية';
  static const String subtitle =
      'المنهج التكاملي — اللغة العربية للصف الأول المتوسط';
  static const String emptyMessage = 'لا توجد وحدات — أضف سطراً من التطبيق.';

  /// Header font size of column [columnId]. Headers use the heading size,
  /// except short columns, whose header word is set at the body size (when
  /// smaller) so the header never makes them wider than their values.
  static double headerSize(String columnId, {required double heading, required double body}) =>
      compactColumns.contains(columnId) && body < heading ? body : heading;

  static final RegExp _pagePrefix = RegExp(r'^\s*ص\.?\s+');

  /// Short columns (row number, pages, days, week): centred, sized to their
  /// text and never broken inside a word such as a page range.
  static const Set<String> compactColumns = <String>{
    'index',
    'pages',
    'days',
    'week',
  };

  final List<PlanColumn> columns;
  final List<AnnualPlanSection> sections;
  final int rowCount;
  final int totalTeachingDays;

  /// Last school week reached by any row (start week + its teaching weeks).
  final int durationWeeks;

  bool get isEmpty => rowCount == 0;

  /// One-line totals printed in the summary band under the table.
  String get summary => <String>[
        'المجموع: ${arabicCount(totalTeachingDays, 'يوم دراسي', 'يومان دراسيان', 'أيام دراسية', 'يوماً دراسياً')}',
        'الوحدات: ${toArabicDigits(rowCount)}',
        'المدة: ${arabicCount(durationWeeks, 'أسبوع', 'أسبوعان', 'أسابيع', 'أسبوعاً')}',
      ].join('  •  ');

  static AnnualPlanCell _cell(AnnualPlanRow row, String id, int index) {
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
      case 'reading':
        return AnnualPlanCell(id, row.readingTitle);
      case 'grammar':
        return AnnualPlanCell(id, row.grammarTitle);
      case 'orthography':
        return AnnualPlanCell(id, row.orthographyTitle);
      case 'days':
        return AnnualPlanCell(id, toArabicDigits(row.teachingDays));
      case 'week':
        return AnnualPlanCell(id, toArabicDigits(row.startWeek));
      case 'exam':
        return AnnualPlanCell(id, row.examFocus);
      default:
        throw ArgumentError.value(id, 'id', 'Unknown annual plan column');
    }
  }
}

/// Consecutive rows sharing one curriculum section label.
class AnnualPlanSection {
  AnnualPlanSection._(this.label, this.rows);

  final String label;
  final List<AnnualPlanTableRow> rows;

  int get teachingDays => rows.fold(0, (sum, row) => sum + row.teachingDays);

  /// Short section summary, e.g. «١٠ وحدات • ٦٠ يوماً».
  String get summary => '${arabicCount(rows.length, 'وحدة', 'وحدتان', 'وحدات', 'وحدة')}'
      '  •  ${arabicCount(teachingDays, 'يوم', 'يومان', 'أيام', 'يوماً')}';
}

class AnnualPlanTableRow {
  AnnualPlanTableRow._({
    required this.rowId,
    required this.index,
    required this.teachingDays,
    required this.cells,
  });

  /// The [AnnualPlanRow.id] this table row prints (used for editing).
  final String rowId;

  /// 1-based position in the whole table.
  final int index;
  final int teachingDays;
  final List<AnnualPlanCell> cells;
}

class AnnualPlanCell {
  const AnnualPlanCell(this.columnId, this.text, {this.secondary});

  final String columnId;
  final String text;

  /// Optional smaller second line (the unit title under the unit label).
  final String? secondary;

  String get displayText => text.trim().isEmpty ? '—' : text;
  bool get compact => AnnualPlanTable.compactColumns.contains(columnId);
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
