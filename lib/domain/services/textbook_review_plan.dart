import '../models/library.dart';

/// Textbook fragments that have a solution from the official teacher's guide.
/// A guide answer may cover a whole exercise and is attached to its heading.
class TextbookReviewItem {
  const TextbookReviewItem({required this.topic, required this.solution, required this.prompt});

  final Topic topic;
  final TextbookExerciseSolution solution;
  final String prompt;
}

class TextbookReviewPlan {
  TextbookReviewPlan._(this.unit, this.items);

  factory TextbookReviewPlan.forUnit(StudyLibrary library, Unit unit) {
    final items = <TextbookReviewItem>[];
    for (final topic in unit.topics) {
      for (final field in <String>['bullets', 'listItems']) {
        final fragments = field == 'bullets' ? topic.bullets : topic.listItems;
        for (var i = 0; i < fragments.length; i++) {
          final solution = library.textbookSolution(unit.id, topic.id, i, fragments[i], field: field);
          if (solution != null) {
            items.add(TextbookReviewItem(topic: topic, solution: solution, prompt: fragments[i]));
          }
        }
      }
    }
    return TextbookReviewPlan._(unit, List<TextbookReviewItem>.unmodifiable(items));
  }

  final Unit unit;
  final List<TextbookReviewItem> items;
}
