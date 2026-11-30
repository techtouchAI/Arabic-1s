import 'dart:convert';
import 'dart:typed_data';

import '../../../domain/models/question_print_settings.dart';
import '../../../domain/services/textbook_review_plan.dart';
import 'embedded_docx_fonts.dart';
import 'stored_zip_writer.dart';

/// Partial review document; unlike the exam exporter it includes textbook
/// fragments and their source references, not the separate revision bank.
class TextbookReviewDocx {
  const TextbookReviewDocx._();

  static Uint8List build(TextbookReviewPlan plan, QuestionPrintFont font, EmbeddedDocxFonts faces) {
    if (plan.items.isEmpty) throw ArgumentError('No reviewed fragments');
    final family = _escape(font.wordFamily);
    final body = StringBuffer()
      ..write(_paragraph('مسودات إجابات الكتاب غير المعتمدة — ${plan.unit.displayTitle}', family, bold: true))
      ..write(_paragraph('الإجابات مقترحة ولم تُعتمد بمراجعة تربوية مستقلة. مراجعة الكتاب لم تكتمل. لا تمثل هذه الوثيقة حلولاً كاملة. رموز التحكم غير الصالحة في XML تُعرض كرموز مرئية.', family));
    String? previousTopic;
    for (final item in plan.items) {
      if (previousTopic != item.topic.id) {
        body.write(_paragraph('${item.topic.lessonBadge} — ${item.topic.title}', family, bold: true));
        previousTopic = item.topic.id;
      }
      body.write(_paragraph(item.prompt, family, bold: true));
      final solution = item.solution;
      body.write(_paragraph(solution.status == 'insufficient'
          ? 'المادة غير كافية للإجابة: ${solution.reason}'
          : 'إجابة مقترحة: ${solution.answer}', family));
      final sources = plan.unit.topics.where((topic) => solution.sourceTopicIds.contains(topic.id))
          .map((topic) => topic.title).join('، ');
      body.write(_paragraph('المصدر: $sources', family));
    }
    final document = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>'
        '$body<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
        '<w:pgMar w:top="720" w:right="720" w:bottom="720" w:left="720" w:header="360" w:footer="360" w:gutter="0"/>'
        '<w:bidi/></w:sectPr></w:body></w:document>';
    final fontTable = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:fonts xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<w:font w:name="$family"><w:charset w:val="00"/><w:family w:val="auto"/>'
        '${EmbeddedDocxFonts.fontTableElements}</w:font></w:fonts>';
    final entries = <String, List<int>>{
      '[Content_Types].xml': utf8.encode(_contentTypes),
      '_rels/.rels': utf8.encode(_rootRelationships),
      'word/document.xml': utf8.encode(document),
      'word/_rels/document.xml.rels': utf8.encode(_documentRelationships),
      'word/fontTable.xml': utf8.encode(fontTable),
      'word/settings.xml': utf8.encode(_settings),
      ...faces.parts,
    };
    return buildStoredZip(entries);
  }

  static String _paragraph(String text, String font, {bool bold = false}) {
    final runs = text.split('\n').map((line) => '<w:r><w:rPr><w:rFonts w:ascii="$font" '
        'w:hAnsi="$font" w:cs="$font"/><w:rtl/>${bold ? '<w:b/><w:bCs/>' : ''}'
        '</w:rPr><w:t xml:space="preserve">${_escape(line)}</w:t></w:r>').join('<w:r><w:br/></w:r>');
    return '<w:p><w:pPr><w:bidi/></w:pPr>$runs</w:p>';
  }

  static String _escape(String value) {
    final safe = StringBuffer();
    for (final rune in value.runes) {
      // XML 1.0 cannot represent C0 controls other than TAB/LF/CR. Preserve
      // their location visibly rather than silently emit an invalid document.
      if (rune < 32 && rune != 9 && rune != 10 && rune != 13) {
        safe.writeCharCode(0x2400 + rune);
      } else if (rune == 0xfffe || rune == 0xffff) {
        safe.write('\uFFFD');
      } else {
        safe.writeCharCode(rune);
      }
    }
    return safe.toString().replaceAll('&', '&amp;').replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;').replaceAll('"', '&quot;').replaceAll("'", '&apos;');
  }

  static const _contentTypes = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '${EmbeddedDocxFonts.contentType}'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '<Override PartName="/word/fontTable.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.fontTable+xml"/>'
      '<Override PartName="/word/settings.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.settings+xml"/>'
      '</Types>';
  static const _rootRelationships = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '</Relationships>';
  static const _documentRelationships = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/fontTable" Target="fontTable.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/settings" Target="settings.xml"/>'
      '</Relationships>';
  static const _settings = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:settings xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:embedTrueTypeFonts/></w:settings>';
}
