import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../domain/models/question_print_settings.dart';

/// The common A4 typography and bundled fonts used by student PDF documents.
class PdfPrintStyle {
  PdfPrintStyle._(this.regular, this.bold, this.settings, this.extraLineSpacing);

  final pw.Font regular;
  final pw.Font bold;
  final QuestionPrintSettings settings;
  final double extraLineSpacing;

  static const margin = pw.EdgeInsets.all(32);
  static const pageFormat = PdfPageFormat.a4;

  static Future<PdfPrintStyle> load(QuestionPrintSettings settings, AssetBundle bundle,
      {double extraLineSpacing = 0}) async {
    final regular = pw.Font.ttf(await bundle.load(settings.font.regularAsset));
    final bold = pw.Font.ttf(await bundle.load(settings.font.boldAsset));
    return PdfPrintStyle._(regular, bold, settings, extraLineSpacing);
  }

  pw.ThemeData get theme => pw.ThemeData.withFont(base: regular, bold: bold);
  pw.TextStyle get body => pw.TextStyle(
        font: regular, fontBold: bold, fontSize: settings.bodyFontSize.toDouble(),
        lineSpacing: settings.pdfLineSpacing + extraLineSpacing,
      );
  pw.TextStyle get heading => pw.TextStyle(
        font: bold, fontSize: settings.headingFontSize.toDouble(),
        fontWeight: pw.FontWeight.bold,
        lineSpacing: settings.pdfLineSpacing + extraLineSpacing,
      );
}
