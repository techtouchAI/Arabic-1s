import 'dart:typed_data';

import '../../../domain/models/question_print_settings.dart';
import '../../../domain/services/textbook_review_plan.dart';
import 'embedded_docx_fonts.dart';
import 'print_document_docx.dart';

/// Partial review document; its answers remain explicitly unapproved drafts.
class TextbookReviewDocx {
  const TextbookReviewDocx._();

  static Uint8List build(TextbookReviewPlan plan, QuestionPrintFont font, EmbeddedDocxFonts faces) {
    if (plan.items.isEmpty) throw ArgumentError('No reviewed fragments');
    final doc = PrintDocumentDocx(font: font, faces: faces, bodySize: 11, headingSize: 14);
    doc.paragraph('مسودات إجابات الكتاب غير المعتمدة — ${plan.unit.displayTitle}', heading: true);
    doc.paragraph('الإجابات مقترحة ولم تُعتمد بمراجعة تربوية مستقلة. مراجعة الكتاب لم تكتمل. لا تمثل هذه الوثيقة حلولاً كاملة. رموز التحكم غير الصالحة في XML تُعرض كرموز مرئية.');
    String? previousTopic;
    for (final item in plan.items) {
      if (previousTopic != item.topic.id) {
        doc.paragraph('${item.topic.lessonBadge} — ${item.topic.title}', heading: true);
        previousTopic = item.topic.id;
      }
      doc.paragraph(item.prompt, bold: true);
      final solution = item.solution;
      doc.paragraph(solution.status == 'insufficient'
          ? 'المادة غير كافية للإجابة: ${solution.reason}'
          : 'إجابة مقترحة: ${solution.answer}');
      final sources = plan.unit.topics.where((topic) => solution.sourceTopicIds.contains(topic.id))
          .map((topic) => topic.title).join('، ');
      doc.paragraph('المصدر: $sources');
    }
    return doc.save();
  }
}
