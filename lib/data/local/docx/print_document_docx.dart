import 'dart:convert';
import 'dart:typed_data';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/daily_plan_sheet_style.dart';
import '../../../core/utils/arabic_text.dart';
import '../../../domain/models/question_print_settings.dart';
import 'embedded_docx_fonts.dart';
import 'stored_zip_writer.dart';

/// Common editable A4 Word document for printable app content. Word performs
/// pagination; its layout is not assumed to be identical to a PDF renderer.
class PrintDocumentDocx {
  PrintDocumentDocx({
    required this.font,
    required this.faces,
    required this.bodySize,
    required this.headingSize,
    this.compact = false,
    this.extraLineSpacing = 0,
    this.rowSpacing,
  });

  final QuestionPrintFont font;
  final EmbeddedDocxFonts faces;
  final int bodySize;
  final int headingSize;
  final bool compact;
  final double extraLineSpacing;

  /// Space after each paragraph in points (the plan sheets' row spacing);
  /// null keeps the compact/regular defaults.
  final double? rowSpacing;
  final StringBuffer _body = StringBuffer();

  /// Width of a full-width table on the A4 page, in twentieths of a point.
  static const int tableWidthDxa = 10466;

  /// Left and right margin inside every table cell (5 pt, as on the sheet).
  static const int _sidePadding = 100;

  void paragraph(String text, {bool heading = false, bool bold = false,
      bool centered = false, bool underlines = false}) {
    _body.write(_paragraph(text, heading: heading, bold: bold,
        centered: centered, underlines: underlines));
  }

  /// A labeled RTL field preserves the logical Unicode value and colors the label.
  void field(String label, String value) {
    _body.write(_paragraph(value.isEmpty ? '—' : value, fieldLabel: label));
  }

  static String _rgb(int argb) => (argb & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase();
  static String get _sheetFill => _rgb(AppColors.paperElevated.toARGB32());
  static String get _sheetBorder => _rgb(AppColors.border.toARGB32());
  static String get _sheetAccent => _rgb(DailyPlanSheetStyle.label.toARGB32());

  /// Editable paragraph with the daily sheet's paper tint and border.
  void sheetParagraph(String text, {bool heading = false, bool centered = false, bool accent = false}) {
    _body.write(_paragraph(text, heading: heading, centered: centered,
      boxed: true, color: accent ? _sheetAccent : null));
  }

  /// Editable two-column daily sheet row, ordered right-to-left like the editor.
  /// Word may split a large row across pages to retain all the text.
  void sheetField(String label, String value) {
    const width = 10466;
    const labelWidth = width * DailyPlanSheetStyle.labelFlex ~/ DailyPlanSheetStyle.totalFlex;
    const valueWidth = width - labelWidth;
    String cell(int cellWidth, String paragraph) => '<w:tc><w:tcPr>'
        '<w:tcW w:w="$cellWidth" w:type="dxa"/>'
        '<w:shd w:val="clear" w:fill="$_sheetFill"/><w:tcBorders>'
        '<w:top w:val="single" w:sz="4" w:color="$_sheetBorder"/>'
        '<w:left w:val="single" w:sz="4" w:color="$_sheetBorder"/>'
        '<w:bottom w:val="single" w:sz="4" w:color="$_sheetBorder"/>'
        '<w:right w:val="single" w:sz="4" w:color="$_sheetBorder"/>'
        '</w:tcBorders></w:tcPr>$paragraph</w:tc>';
    _body.write('<w:tbl><w:tblPr><w:tblW w:w="$width" w:type="dxa"/>'
        '<w:bidiVisual/><w:tblLayout w:type="fixed"/></w:tblPr>'
        '<w:tblGrid><w:gridCol w:w="$labelWidth"/><w:gridCol w:w="$valueWidth"/></w:tblGrid>'
        '<w:tr>${cell(labelWidth, _paragraph('', fieldLabel: label))}'
        '${cell(valueWidth, _paragraph(value.isEmpty ? '—' : value))}</w:tr></w:tbl>');
  }

  /// The daily PDF places these metadata fields in two columns. Use a fixed,
  /// borderless RTL table so Word can reflow long values without clipping.
  void metadataRow(String rightLabel, String rightValue, String leftLabel, String leftValue) {
    const cellWidth = 5233;
    String cell(String label, String value) => '<w:tc><w:tcPr>'
        '<w:tcW w:w="$cellWidth" w:type="dxa"/></w:tcPr>'
        '${_paragraph(value.isEmpty ? '—' : value, fieldLabel: label)}</w:tc>';
    _body.write('<w:tbl><w:tblPr><w:tblW w:w="10466" w:type="dxa"/>'
        '<w:bidiVisual/><w:tblLayout w:type="fixed"/></w:tblPr>'
        '<w:tblGrid><w:gridCol w:w="$cellWidth"/><w:gridCol w:w="$cellWidth"/></w:tblGrid>'
        '<w:tr>${cell(rightLabel, rightValue)}${cell(leftLabel, leftValue)}</w:tr></w:tbl>');
  }

  void pageBreak() => _body.write('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');

  /// A bordered RTL table. Header rows repeat on every printed page.
  /// [cellPadding] is the top and bottom cell margin in points (the sheet's
  /// row spacing); each row's cell spans must cover all [weights] columns.
  void table(List<DocxTableRow> rows, List<double> weights,
      {double cellPadding = 0, String borderColor = '94A3B8'}) {
    if (weights.isEmpty) return;
    if (rows.any((r) => r.cells.fold<int>(0, (sum, c) => sum + c.span) != weights.length)) {
      throw ArgumentError('Table columns must have matching widths and cells');
    }
    const width = tableWidthDxa;
    final total = weights.fold<double>(0, (sum, value) => sum + value);
    if (total <= 0 || weights.any((w) => !w.isFinite || w <= 0)) {
      throw ArgumentError('Table widths must be positive and finite');
    }
    if (!cellPadding.isFinite || cellPadding < 0) {
      throw ArgumentError.value(cellPadding, 'cellPadding');
    }
    final widths = weights.map((w) => (width * w / total).round()).toList();
    final padding = (cellPadding * 20).round();
    String border(String side) => '<w:$side w:val="single" w:sz="4" w:color="$borderColor"/>';
    _body.write('<w:tbl><w:tblPr><w:tblW w:w="$width" w:type="dxa"/><w:bidiVisual/>'
        '<w:tblLayout w:type="fixed"/><w:tblBorders>${border('top')}${border('left')}'
        '${border('bottom')}${border('right')}${border('insideH')}${border('insideV')}'
        '</w:tblBorders><w:tblCellMar><w:top w:w="$padding" w:type="dxa"/>'
        '<w:left w:w="$_sidePadding" w:type="dxa"/><w:bottom w:w="$padding" w:type="dxa"/>'
        '<w:right w:w="$_sidePadding" w:type="dxa"/></w:tblCellMar></w:tblPr><w:tblGrid>');
    for (final w in widths) { _body.write('<w:gridCol w:w="$w"/>'); }
    _body.write('</w:tblGrid>');
    for (final row in rows) {
      _body.write('<w:tr>${row.header ? '<w:trPr><w:cantSplit/><w:tblHeader/></w:trPr>' : ''}');
      var column = 0;
      for (final cell in row.cells) {
        final cellWidth = widths.sublist(column, column + cell.span).fold<int>(0, (a, b) => a + b);
        column += cell.span;
        final fill = row.fill;
        final merge = switch (cell.verticalMerge) {
          DocxVerticalMerge.restart => '<w:vMerge w:val="restart"/>',
          DocxVerticalMerge.continued => '<w:vMerge/>',
          null => '',
        };
        _body.write('<w:tc><w:tcPr><w:tcW w:w="$cellWidth" w:type="dxa"/>'
            '${cell.span > 1 ? '<w:gridSpan w:val="${cell.span}"/>' : ''}'
            '$merge'
            '${fill != null ? '<w:shd w:val="clear" w:color="auto" w:fill="$fill"/>' : ''}'
            '<w:vAlign w:val="center"/></w:tcPr>'
            '${_paragraph(cell.text, heading: cell.heading, bold: cell.bold,
                centered: cell.centered, color: cell.color, after: 0, size: cell.size)}');
        final secondary = cell.secondary;
        if (secondary != null && secondary.isNotEmpty) {
          _body.write(_paragraph(secondary, centered: cell.centered, color: '5C5866',
              after: 0, size: bodySize * 0.9));
        }
        _body.write('</w:tc>');
      }
      _body.write('</w:tr>');
    }
    _body.write('</w:tbl>');
  }

  /// A centred, tinted one-line band (the totals under a table).
  void band(String text, {required String fill, String? color}) {
    _body.write(_paragraph(text, bold: true, centered: true, color: color, fill: fill));
  }

  String _paragraph(String text, {bool heading = false, bool bold = false,
      bool centered = false, bool underlines = false, String? fieldLabel,
      bool boxed = false, String? color, String? fill, int? after, double? size}) {
    final points = size ?? (heading ? headingSize : bodySize).toDouble();
    final halfPoints = (points * 2).round();
    final family = _escape(font.wordFamily);
    final segments = underlines ? parseUnderlinedSegments(text) : null;
    final runs = StringBuffer();
    void addRun(String value, bool underline, {bool label = false}) {
      final content = value.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');
      for (var i = 0; i < content.length; i++) {
        if (i > 0) runs.write('<w:r><w:br/></w:r>');
        runs.write('<w:r><w:rPr><w:rFonts w:ascii="$family" w:hAnsi="$family" w:cs="$family"/>'
            '${(bold || heading || label) ? '<w:b/><w:bCs/>' : ''}'
            '${label ? '<w:color w:val="A13E2C"/>' : color != null ? '<w:color w:val="$color"/>' : ''}'
            '<w:sz w:val="$halfPoints"/><w:szCs w:val="$halfPoints"/>'
            '${underline ? '<w:u w:val="single"/>' : ''}'
            '<w:rtl/><w:lang w:bidi="ar-IQ"/></w:rPr>'
            '<w:t xml:space="preserve">${_escape(content[i])}</w:t></w:r>');
      }
    }
    if (fieldLabel != null) addRun('$fieldLabel :- ', false, label: true);
    if (segments == null) { addRun(text, false); } else {
      for (final segment in segments) { addRun(segment.text, segment.underlined); }
    }
    final rows = rowSpacing;
    final spacingAfter = after ?? (rows != null ? (rows * 20).round() : compact ? 40 : 100);
    // Word's "atLeast" line height is in twentieths of a point.
    final line = (points * 1.2 * 20 + extraLineSpacing * 20).round();
    final background = fill ?? (boxed ? _sheetFill : null);
    final decoration = background != null ? '<w:shd w:val="clear" w:fill="$background"/><w:pBdr>'
        '<w:top w:val="single" w:sz="4" w:color="$_sheetBorder"/>'
        '<w:left w:val="single" w:sz="4" w:color="$_sheetBorder"/>'
        '<w:bottom w:val="single" w:sz="4" w:color="$_sheetBorder"/>'
        '<w:right w:val="single" w:sz="4" w:color="$_sheetBorder"/>'
        '</w:pBdr>' : '';
    return '<w:p><w:pPr><w:bidi/>$decoration'
        '<w:spacing w:after="$spacingAfter" w:line="$line" w:lineRule="atLeast"/>'
        '<w:jc w:val="${centered ? 'center' : 'right'}"/></w:pPr>$runs</w:p>';
  }

  Uint8List save() {
    final family = _escape(font.wordFamily);
    final document = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>'
        '$_body<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
        '<w:pgMar w:top="720" w:right="720" w:bottom="720" w:left="720" w:header="360" w:footer="360" w:gutter="0"/>'
        '<w:bidi/></w:sectPr></w:body></w:document>';
    final fontTable = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:fonts xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<w:font w:name="$family"><w:charset w:val="00"/><w:family w:val="auto"/>'
        '${EmbeddedDocxFonts.fontTableElements}</w:font></w:fonts>';
    return buildStoredZip(<String, List<int>>{
      '[Content_Types].xml': utf8.encode(_contentTypes),
      '_rels/.rels': utf8.encode(_rootRelationships),
      'word/document.xml': utf8.encode(document),
      'word/_rels/document.xml.rels': utf8.encode(_documentRelationships),
      'word/fontTable.xml': utf8.encode(fontTable),
      'word/settings.xml': utf8.encode(_settings),
      ...faces.parts,
    });
  }

  static String _escape(String value) {
    final safe = StringBuffer();
    for (final rune in value.runes) {
      if (rune < 32 && rune != 9 && rune != 10 && rune != 13) {
        safe.writeCharCode(0x2400 + rune);
      } else if (rune == 0xfffe || rune == 0xffff) {
        safe.write('\uFFFD');
      } else { safe.writeCharCode(rune); }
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

/// One row of [PrintDocumentDocx.table].
class DocxTableRow {
  const DocxTableRow(this.cells, {this.fill, this.header = false});

  final List<DocxTableCell> cells;

  /// Background as RRGGBB hex, or null for none.
  final String? fill;

  /// Repeated at the top of every page.
  final bool header;
}

/// One cell of a [DocxTableRow].
class DocxTableCell {
  const DocxTableCell(
    this.text, {
    this.secondary,
    this.bold = false,
    this.heading = false,
    this.centered = false,
    this.color,
    this.span = 1,
    this.size,
    this.verticalMerge,
  }) : assert(span >= 1);

  final String text;

  /// Optional smaller muted second line.
  final String? secondary;
  final bool bold;

  /// Uses the heading size (bold).
  final bool heading;
  final bool centered;

  /// Text colour as RRGGBB hex.
  final String? color;

  /// Number of grid columns the cell covers.
  final int span;

  /// Font size in points; null uses the heading or body size.
  final double? size;

  /// Merges the cell with the cells of the same column in the rows below
  /// ([DocxVerticalMerge.restart]) or into the merge above it
  /// ([DocxVerticalMerge.continued]); null for an unmerged cell.
  final DocxVerticalMerge? verticalMerge;
}

/// Vertical merge of a [DocxTableCell] (`w:vMerge`).
enum DocxVerticalMerge { restart, continued }
