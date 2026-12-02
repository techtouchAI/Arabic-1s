/// Typographic break control for a paragraph that flows across A4 pages.
///
/// Pages are filled greedily: every line that fits stays on the current page,
/// so a page is never left half empty while its paragraph continues on the
/// next one. A break moves earlier only
///
/// * to keep at least [minimumLines] lines of the paragraph on each side of
///   the break (no orphan line at a page bottom, no widow line at a page
///   top), and
/// * when [minimumTail] is positive, to avoid a nearly empty final page: if
///   the remainder of the paragraph plus the [followingHeight] of the content
///   that closes the document would occupy less than [minimumTail] on the next
///   page, the fewest lines needed are carried over with it.
///
/// [lineBottoms] are monotonically increasing paragraph coordinates of each
/// line bottom (the last one is the paragraph height). Lines before
/// [firstLine] were placed on earlier pages; [sourceTop] is the coordinate
/// where the current fragment begins. [available] is the free height on the
/// current page and [pageCapacity] the content height of an empty page.
///
/// Returns the exclusive end of the lines placed on the current page. It is
/// [firstLine] when not even one line fits, or when the paragraph would start
/// with a lone orphan line under other content; the caller then starts a new
/// page. The result never drops a line, and a tail is never carried so far
/// that it stops fitting on the next page.
int paragraphPageBreak({
  required List<double> lineBottoms,
  required int firstLine,
  required double sourceTop,
  required double available,
  required double pageCapacity,
  double followingHeight = 0,
  double minimumTail = 0,
  int minimumLines = 2,
}) {
  final count = lineBottoms.length;
  if (firstLine < 0 || firstLine >= count) {
    throw RangeError.range(firstLine, 0, count - 1, 'firstLine');
  }
  if (!available.isFinite || !pageCapacity.isFinite || pageCapacity <= 0 ||
      !followingHeight.isFinite || followingHeight < 0 ||
      !minimumTail.isFinite || minimumTail < 0 || minimumLines < 1) {
    throw ArgumentError('Invalid page geometry for a paragraph break');
  }
  const epsilon = 0.001;
  double kept(int end) => lineBottoms[end - 1] - sourceTop;

  var fit = firstLine;
  while (fit < count && kept(fit + 1) <= available + epsilon) {
    fit++;
  }
  if (fit == firstLine) return firstLine;

  final total = lineBottoms.last - sourceTop;
  // Whole remainder and the closing content fit here: nothing spills.
  if (fit == count && total + followingHeight <= available + epsilon) {
    return count;
  }

  bool acceptable(int end) {
    final carried = total - kept(end);
    if (end < fit && carried + followingHeight > pageCapacity + epsilon) {
      return false;
    }
    final keptLines = end - firstLine;
    final carriedLines = count - end;
    if (end < count) {
      if (keptLines < minimumLines && firstLine + minimumLines <= count - minimumLines) {
        return false;
      }
      if (carriedLines < minimumLines && count - firstLine >= 2 * minimumLines) {
        return false;
      }
    }
    if (minimumTail <= 0) return true;
    final tail = carried + followingHeight;
    // A tail that continues past the next page is not the final page.
    return tail >= minimumTail - epsilon || tail > pageCapacity + epsilon;
  }

  for (var end = fit; end > firstLine; end--) {
    if (acceptable(end)) return end;
  }
  // A paragraph that would open with a lone line at the bottom of a page
  // that already holds other content starts on the next page instead.
  if (firstLine == 0 && fit < minimumLines && count > fit &&
      available < pageCapacity - epsilon) {
    return firstLine;
  }
  return fit;
}
