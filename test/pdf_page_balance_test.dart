import 'package:bayan/domain/services/pdf_page_balance.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  int split({required int first, required double available, required double following,
      double used = 0, double capacity = 100}) => balanceFinalParagraphBreak(
        lineBottoms: List<double>.generate(20, (i) => (i + 1) * 10.0),
        firstLine: first, sourceTop: first * 10.0, usedOnPage: used,
        available: available, pageCapacity: capacity, followingHeight: following,
      );

  test('balances an unavoidable trailing-field spill without dropping lines', () {
    final value = split(first: 10, available: 100, following: 20);
    expect(value, 16);
    expect(value - 10, greaterThan(0));
    expect(20 - value, greaterThan(0));
    expect((20 - value) * 10 + 20, lessThanOrEqualTo(100));
  });

  test('does not change a paragraph that is not already split', () {
    expect(split(first: 0, available: 200, following: 20, capacity: 200), 20);
  });

  test('does not force a break when trailing content fits', () {
    expect(split(first: 10, available: 100, following: 0), 20);
    expect(split(first: 10, available: 120, following: 20, capacity: 120), 20);
  });

  test('does not create an extra page when tail cannot fit together', () {
    expect(split(first: 10, available: 100, following: 101), 20);
    expect(split(first: 10, available: 100, following: 100), 20);
  });

  test('balances an already necessary last page without adding a page', () {
    final bottoms = List<double>.generate(15, (i) => (i + 1) * 10.0);
    final result = balancePenultimateParagraphBreak(
      lineBottoms: bottoms, firstLine: 0, fittingEnd: 10, sourceTop: 0,
      usedOnPage: 0, available: 100, pageCapacity: 100, followingHeight: 10,
    );
    expect(result, 8);
    expect(150 - bottoms[result - 1] + 10, lessThanOrEqualTo(100));
  });

  test('does not change a break when remainder cannot fit on the next page', () {
    final result = balancePenultimateParagraphBreak(
      lineBottoms: List<double>.generate(30, (i) => (i + 1) * 10.0),
      firstLine: 0, fittingEnd: 10, sourceTop: 0, usedOnPage: 0,
      available: 100, pageCapacity: 100, followingHeight: 10,
    );
    expect(result, 10);
  });

}
