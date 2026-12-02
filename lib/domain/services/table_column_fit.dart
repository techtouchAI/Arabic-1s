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
/// space its own text needs and rows stay as short as possible:
///
/// 1. If even the minimums do not fit, columns shrink in proportion to them.
/// 2. If every column fits on one line, each gets its preferred width and
///    the leftover goes to the flexible text columns in proportion to their
///    content, so fixed columns stay tight.
/// 3. Otherwise fixed columns keep their minimum and the flexible columns
///    are widened to wrap into the same, smallest possible number of lines:
///    each gets `max(minimum, preferred / k)` for the least `k` that fits.
///    A row is as tall as its most-wrapped cell, so equalizing the wrap
///    factor minimizes the row heights.
///
/// The returned widths always sum to [available] (for a non-empty table).
List<double> fitTableColumns(List<TableColumnExtent> columns, double available) {
  if (!available.isFinite || available <= 0) {
    throw ArgumentError.value(available, 'available');
  }
  if (columns.isEmpty) return const <double>[];
  final minimum = columns.fold<double>(0, (sum, c) => sum + c.minimum);
  final preferred = columns.fold<double>(0, (sum, c) => sum + c.preferred);
  final hasFlexible = columns.any((c) => !c.fixed);
  bool receives(TableColumnExtent c) => !hasFlexible || !c.fixed;

  List<double> spread(List<double> widths) {
    final extra = available - widths.fold<double>(0, (sum, w) => sum + w);
    var share = 0.0;
    for (var i = 0; i < columns.length; i++) {
      if (receives(columns[i])) share += widths[i];
    }
    var count = 0;
    for (final c in columns) {
      if (receives(c)) count++;
    }
    return <double>[
      for (var i = 0; i < columns.length; i++)
        widths[i] +
            (receives(columns[i])
                ? (share > 0 ? extra * widths[i] / share : extra / count)
                : 0),
    ];
  }

  if (minimum >= available) {
    if (minimum <= 0) {
      return List<double>.filled(columns.length, available / columns.length);
    }
    return <double>[for (final c in columns) c.minimum * available / minimum];
  }
  if (preferred <= available) {
    return spread(<double>[for (final c in columns) c.preferred]);
  }

  List<double> wrapped(double k) => <double>[
        for (final c in columns)
          c.fixed && hasFlexible ? c.minimum : math.max(c.minimum, c.preferred / k),
      ];
  double total(double k) => wrapped(k).fold<double>(0, (sum, w) => sum + w);

  // total(k) falls as k grows: total(1) = preferred > available and at the
  // largest preferred/minimum ratio every column is at its minimum.
  var low = 1.0;
  var high = 1.0;
  for (final c in columns) {
    if (c.minimum > 0) high = math.max(high, c.preferred / c.minimum);
  }
  if (total(high) > available) {
    // Only a flexible column with a zero minimum can keep the total above
    // the room here; share the remaining room by growth instead.
    final growth = preferred - minimum;
    final room = available - minimum;
    return <double>[
      for (final c in columns) c.minimum + (c.preferred - c.minimum) * room / growth,
    ];
  }
  for (var i = 0; i < 64; i++) {
    final middle = (low + high) / 2;
    if (total(middle) > available) {
      low = middle;
    } else {
      high = middle;
    }
  }
  return spread(wrapped(high));
}
