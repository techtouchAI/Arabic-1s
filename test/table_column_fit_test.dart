import 'package:bayan/domain/services/table_column_fit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  double sum(List<double> values) => values.fold<double>(0, (a, b) => a + b);

  test('gives each column its one-line width and the leftover to text columns', () {
    final widths = fitTableColumns(<TableColumnExtent>[
      TableColumnExtent(minimum: 20, preferred: 20, fixed: true),
      TableColumnExtent(minimum: 30, preferred: 60),
      TableColumnExtent(minimum: 30, preferred: 120),
    ], 300);
    expect(widths[0], 20);
    expect(widths[1], closeTo(60 + 100 * 60 / 180, 1e-9));
    expect(widths[2], closeTo(120 + 100 * 120 / 180, 1e-9));
    expect(sum(widths), closeTo(300, 1e-9));
  });

  test('shares tight space by how much each column would still grow', () {
    final widths = fitTableColumns(<TableColumnExtent>[
      TableColumnExtent(minimum: 20, preferred: 20, fixed: true),
      TableColumnExtent(minimum: 40, preferred: 80),
      TableColumnExtent(minimum: 40, preferred: 200),
    ], 200);
    expect(widths[0], 20);
    expect(widths[1], closeTo(40 + 40 * 100 / 200, 1e-9));
    expect(widths[2], closeTo(40 + 160 * 100 / 200, 1e-9));
    expect(sum(widths), closeTo(200, 1e-9));
  });

  test('scales minimums proportionally when nothing else fits', () {
    final widths = fitTableColumns(<TableColumnExtent>[
      TableColumnExtent(minimum: 100, preferred: 100, fixed: true),
      TableColumnExtent(minimum: 300, preferred: 400),
    ], 200);
    expect(widths, <double>[50, 150]);
  });

  test('all-fixed tables still fill the width', () {
    final widths = fitTableColumns(<TableColumnExtent>[
      TableColumnExtent(minimum: 10, preferred: 10, fixed: true),
      TableColumnExtent(minimum: 30, preferred: 30, fixed: true),
    ], 80);
    expect(widths, <double>[20, 60]);
  });

  test('preferred is never below minimum and invalid input is rejected', () {
    expect(TableColumnExtent(minimum: 50, preferred: 10).preferred, 50);
    expect(() => TableColumnExtent(minimum: -1, preferred: 10), throwsArgumentError);
    expect(() => fitTableColumns(<TableColumnExtent>[], 0), throwsArgumentError);
    expect(fitTableColumns(<TableColumnExtent>[], 100), isEmpty);
  });
}
