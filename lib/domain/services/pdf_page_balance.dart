/// Pick a better break in the last fragment of a multi-page paragraph when
/// the following fields would otherwise occupy a nearly empty new page.
///
/// [lineBottoms] are monotonically increasing paragraph coordinates. All
/// remaining lines must already fit on the current page; this function only
/// rebalances an inevitable spill of [followingHeight], never changes font
/// size, loses a line, or adds a page. Returns the original end if no valid
/// two-page split exists.
int balanceFinalParagraphBreak({
  required List<double> lineBottoms,
  required int firstLine,
  required double sourceTop,
  required double usedOnPage,
  required double available,
  required double pageCapacity,
  required double followingHeight,
}) {
  final end = lineBottoms.length;
  if (firstLine <= 0 || end - firstLine < 2 || followingHeight <= 0 ||
      followingHeight > pageCapacity || pageCapacity <= 0) {
    return end;
  }
  final totalHeight = lineBottoms.last - sourceTop;
  if (totalHeight > available + 0.001 ||
      totalHeight + followingHeight <= available + 0.001) {
    return end;
  }
  var chosen = end;
  var bestDifference = double.infinity;
  for (var split = firstLine + 1; split < end; split++) {
    final kept = lineBottoms[split - 1] - sourceTop;
    final moved = totalHeight - kept;
    if (kept > available + 0.001 || moved + followingHeight > pageCapacity + 0.001) {
      continue;
    }
    final difference = (usedOnPage + kept - moved - followingHeight).abs();
    if (difference < bestDifference) {
      bestDifference = difference;
      chosen = split;
    }
  }
  return chosen;
}

/// Balance the last two pages when the paragraph itself already spills.
/// A break is moved earlier only if the remainder and following fields fit
/// together on the next page, so no new page is introduced.
int balancePenultimateParagraphBreak({
  required List<double> lineBottoms,
  required int firstLine,
  required int fittingEnd,
  required double sourceTop,
  required double usedOnPage,
  required double available,
  required double pageCapacity,
  required double followingHeight,
}) {
  final end = lineBottoms.length;
  if (firstLine < 0 || fittingEnd <= firstLine || fittingEnd >= end ||
      followingHeight < 0 || pageCapacity <= 0) {
    return fittingEnd;
  }
  final total = lineBottoms.last - sourceTop;
  var chosen = fittingEnd;
  var bestDifference = double.infinity;
  for (var split = firstLine + 1; split <= fittingEnd; split++) {
    final kept = lineBottoms[split - 1] - sourceTop;
    final moved = total - kept;
    if (kept > available + 0.001 || moved + followingHeight > pageCapacity + 0.001) {
      continue;
    }
    final difference = (usedOnPage + kept - moved - followingHeight).abs();
    if (difference < bestDifference) {
      bestDifference = difference;
      chosen = split;
    }
  }
  return chosen;
}
