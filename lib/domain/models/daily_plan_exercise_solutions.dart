/// The answer book printed on the daily-plan sheets (الخطة اليومية).
///
/// `assets/content/daily_plan_exercise_solutions.json` is built deterministically
/// by `tools/daily_plan_exercise_solutions.py` from the official teacher's
/// guide. Every record is bound to one textbook fragment (unit, topic, field,
/// fragment index) that the daily plan prints; the builder inserts the
/// record's [displayText] immediately after that fragment. A record is either
/// an answer copied from the guide, a pointer to a combined section answer, or
/// a documented note that the guide gives no answer at all — the app never
/// invents an answer.
library;

/// Immutable lookup of insertion texts by textbook fragment.
///
/// The key is the logical fragment identity, not a shaped/visual string, so the
/// same index serves the on-screen sheet, the PDF and the Word export.
class DailyPlanExerciseSolutions {
  const DailyPlanExerciseSolutions(this._byKey);

  /// No insertions: used while migrating a saved plan and by tests that build
  /// the pre-solution content of a sheet.
  static const DailyPlanExerciseSolutions empty =
      DailyPlanExerciseSolutions(<String, String>{});

  factory DailyPlanExerciseSolutions.fromJson(Map<String, dynamic> json) {
    final raw = json['entries'] as List<dynamic>? ?? const <dynamic>[];
    final byKey = <String, String>{};
    for (final item in raw) {
      if (item is! Map<String, dynamic>) continue;
      final text = item['displayText'] as String? ?? '';
      if (text.trim().isEmpty) continue;
      final unitId = item['unitId'] as String? ?? '';
      final topicId = item['topicId'] as String? ?? '';
      final field = item['field'] as String? ?? 'bullets';
      final index = item['bulletIndex'] as int?;
      if (unitId.isEmpty || topicId.isEmpty || index == null) continue;
      byKey[key(unitId, topicId, field, index)] = text;
    }
    return DailyPlanExerciseSolutions(Map<String, String>.unmodifiable(byKey));
  }

  /// Stable identity of a curriculum fragment, shared with the Python tool.
  static String key(String unitId, String topicId, String field, int index) =>
      '$unitId/$topicId/$field/$index';

  final Map<String, String> _byKey;

  /// Text to print after the fragment, or `null` when it needs no insertion.
  String? displayTextFor(String unitId, String topicId, String field, int index) =>
      _byKey[key(unitId, topicId, field, index)];

  bool get isEmpty => _byKey.isEmpty;
  int get length => _byKey.length;
}
