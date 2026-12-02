import 'dart:typed_data';

import '../../../domain/models/question_print_settings.dart';
import '../../../domain/services/textbook_review_plan.dart';
import 'embedded_docx_fonts.dart';
import 'print_document_docx.dart';

/// Unit document of textbook-exercise solutions copied from the official teacher's guide.
class TextbookReviewDocx {
  const TextbookReviewDocx._();

  static Uint8List build(TextbookReviewPlan plan, QuestionPrintFont font, EmbeddedDocxFonts faces) {
    if (plan.items.isEmpty) throw ArgumentError('No reviewed fragments');
    final doc = PrintDocumentDocx(font: font, faces: faces, bodySize: 11, headingSize: 14);
    doc.paragraph('حلول تمارين الكتاب من دليل المدرس الرسمي — ${plan.unit.displayTitle}', heading: true);
    doc.paragraph('الحلول منقولة كما وردت في دليل المدرس الرسمي المعتمد للصف الأول المتوسط، مع ذكر الجزء والصفحة؛ و«ملاحظة تدقيق» إضافة توضيحية لا تغيّر نص الدليل. قد يرد حل التمرين كاملًا تحت عنوانه. رموز التحكم غير الصالحة في XML تُعرض كرموز مرئية.');
    String? previousTopic;
    for (final item in plan.items) {
      if (previousTopic != item.topic.id) {
        doc.paragraph('${item.topic.lessonBadge} — ${item.topic.title}', heading: true);
        previousTopic = item.topic.id;
      }
      doc.paragraph(item.prompt, bold: true);
      final solution = item.solution;
      doc.paragraph(solution.status == 'insufficient'
          ? 'لا يورد دليل المدرس حلًّا: ${solution.reason}'
          : (solution.isFromTeacherGuide ? 'الحل: ${solution.answer}' : 'إجابة مقترحة: ${solution.answer}'));
      if (solution.auditNote.isNotEmpty) doc.paragraph(solution.auditNote);
      final sources = solution.guideCitation.isNotEmpty ? solution.guideCitation
          : plan.unit.topics.where((topic) => solution.sourceTopicIds.contains(topic.id))
              .map((topic) => topic.title).join('، ');
      doc.paragraph('المصدر: $sources');
    }
    return doc.save();
  }
}
