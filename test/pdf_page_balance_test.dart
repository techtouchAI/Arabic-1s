import 'package:bayan/domain/services/pdf_page_balance.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<double> lines(int count) => List<double>.generate(count, (i) => (i + 1) * 10.0);

  int split({
    int count = 20,
    int first = 0,
    double available = 100,
    double capacity = 100,
    double following = 0,
    double minimumTail = 0,
  }) =>
      paragraphPageBreak(
        lineBottoms: lines(count),
        firstLine: first,
        sourceTop: first * 10.0,
        available: available,
        pageCapacity: capacity,
        followingHeight: following,
        minimumTail: minimumTail,
      );

  test('fills the page with every line that fits', () {
    expect(split(), 10);
  });

  test('does not balance pages: a long remainder keeps the first page full', () {
    // The former balancer moved this break to line 8, leaving a gap.
    expect(split(count: 15, following: 20, minimumTail: 20), 10);
  });

  test('never leaves a lone widow line at the top of the next page', () {
    expect(split(count: 11), 9);
  });

  test('carries the fewest lines needed to avoid a nearly empty final page', () {
    expect(split(first: 10, following: 20, minimumTail: 50), 17);
  });

  test('keeps everything when the closing fields fit on the same page', () {
    expect(split(first: 10, available: 120, capacity: 120, following: 20, minimumTail: 50), 20);
  });

  test('never carries a tail that would stop fitting on the next page', () {
    expect(split(first: 10, following: 95, minimumTail: 200), 20);
  });

  test('a tail that continues past the next page is not treated as final', () {
    expect(split(count: 40, following: 10, minimumTail: 50), 10);
  });

  test('a paragraph that would open with a lone orphan line starts on the next page', () {
    expect(split(count: 10, available: 15), 0);
  });

  test('returns the first line when nothing fits', () {
    expect(split(available: 5), 0);
  });

  test('a single line at the top of an empty page is always placed', () {
    expect(split(count: 10, available: 15, capacity: 15), 1);
  });

  test('rejects invalid geometry', () {
    expect(() => split(capacity: 0), throwsArgumentError);
    expect(() => split(first: 20), throwsRangeError);
  });
}
