import 'package:flutter/painting.dart';

/// Shared proportions and label color of the editable daily sheet.
abstract final class DailyPlanSheetStyle {
  static const Color label = Color(0xffa13e2c);
  static const int labelFlex = 2;
  static const int valueFlex = 3;
  static const int totalFlex = labelFlex + valueFlex;
}
