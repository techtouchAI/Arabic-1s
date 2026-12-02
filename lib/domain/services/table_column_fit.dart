import 'dart:math' as math;

/// The space one table column needs, measured by a renderer.
///
/// [minimum] is the narrowest width that breaks no word (its longest word,
/// or the whole value of a column that must not wrap). [preferred] is the
/// width that shows every cell on a single line. A [fixed] column never grows
/// beyond [preferred]: short values such as page ranges, day counts or week
/// numbers stay as narrow as their text.
class TableColumnExtent {
  TableColumnExtent({
    required double minimum,
    required double preferred,
    this.fixed = false,
  })  : minimum = _checked(minimum, 'minimum'),
        preferred = math.max(_checked(minimum, 'minimum'), _checked(preferred, 'preferred'));

  final double minimum;
  final double preferred;
  final bool fixed;

  static double _checked(double value, String name) {
    if (!value.isFinite || value < 0) throw ArgumentError.value(value, name);
    return value;
  }
}

/// Distributes [available] width over [columns] so each column takes the
/// space its own text needs (the automatic table layout of CSS and Word):
///
/// 1. If even the minimums do not fit, columns shrink in proportion to them.
/// 2. If every column fits on one line, each gets its preferred width and
///    the leftover goes to the flexible text columns in proportion to their
///    content, so fixed columns stay tight.
/// 3. Otherwise each column gets its minimum plus a share of the remaining
///    width proportional to how much it would still grow — long text columns
///    widen and wrap less, short columns barely change.
///
/// The returned widths always sum to [available] (for a non-empty table).
List<double> fitTableColumns(List<TableColumnExtent> columns, double available) {
  if (!available.isFinite || available <= 0) {
    throw ArgumentError.value(available, 'available');
  }
  if (columns.isEmpty) return const <double>[];
  final minimum = columns.fold<double>(0, (sum, c) => sum + c.minimum);
  final preferred = columns.fold<double>(0, (sum, c) => sum + c.preferred);

  if (minimum >= available) {
    if (minimum <= 0) {
      return List<double>.filled(columns.length, available / columns.length);
    }
    return <double>[for (final c in columns) c.minimum * available / minimum];
  }
  if (preferred <= available) {
    final receivers = columns.any((c) => !c.fixed)
        ? <TableColumnExtent>[for (final c in columns) if (!c.fixed) c]
        : columns;
    final share = receivers.fold<double>(0, (sum, c) => sum + c.preferred);
    final extra = available - preferred;
    return <double>[
      for (final c in columns)
        c.preferred +
            (receivers.contains(c)
                ? (share > 0 ? extra * c.preferred / share : extra / receivers.length)
                : 0),
    ];
  }
  final growth = preferred - minimum;
  final room = available - minimum;
  return <double>[
    for (final c in columns) c.minimum + (c.preferred - c.minimum) * room / growth,
  ];
}
