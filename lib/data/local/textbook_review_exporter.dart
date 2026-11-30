import 'dart:typed_data';

import 'package:flutter/services.dart';

import '../../domain/models/question_print_settings.dart';
import '../../domain/services/textbook_review_plan.dart';
import 'docx/embedded_docx_fonts.dart';
import 'docx/textbook_review_docx.dart';
import 'exam_document_exporter.dart';

class TextbookReviewExporter {
  const TextbookReviewExporter();

  static Future<Uint8List> buildDocxBytes(
    TextbookReviewPlan plan,
    QuestionPrintFont font, {
    AssetBundle? bundle,
  }) async {
    final assets = bundle ?? rootBundle;
    final regular = await assets.load(font.regularAsset);
    final bold = await assets.load(font.boldAsset);
    return TextbookReviewDocx.build(plan, font, EmbeddedDocxFonts(
      regular: regular.buffer.asUint8List(regular.offsetInBytes, regular.lengthInBytes),
      bold: bold.buffer.asUint8List(bold.offsetInBytes, bold.lengthInBytes),
    ));
  }

  Future<ExportOutcome> exportDocx(TextbookReviewPlan plan, QuestionPrintFont font,
      {AssetBundle? bundle}) async {
    final bytes = await buildDocxBytes(plan, font, bundle: bundle);
    return const ExamDocumentExporter().exportDocxBytes(bytes,
        suggestedName: 'مقاطع_مراجعة_${plan.unit.id}.docx',
        subject: 'إجابات مقترحة جزئية — ${plan.unit.displayTitle}');
  }
}
