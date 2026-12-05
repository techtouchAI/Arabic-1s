import 'dart:convert';
import 'dart:math' as math;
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
    this.marginDxa = defaultMarginDxa,
    this.frameStyle = SheetFrameStyle.none,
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

  /// Page margin of the section in twentieths of a point (720 = the classic
  /// 36 pt Word margin; the plan sheet presets resolve to this or tighter).
  final int marginDxa;

  /// Frame style drawn along the page margins (`w:pgBorders`).
  final SheetFrameStyle frameStyle;

  final StringBuffer _body = StringBuffer();

  /// Embedded pictures appended through [image].
  final List<List<int>> _media = <List<int>>[];
  final StringBuffer _imageRelationships = StringBuffer();
  int _imageCount = 0;

  /// Classic A4 content margin of 36 pt, in twentieths of a point.
  static const int defaultMarginDxa = 720;

  /// A4 page width in twentieths of a point.
  static const int pageWidthDxa = 11906;

  /// Width of a full-width table on the A4 page with the default margin,
  /// in twentieths of a point.
  static const int tableWidthDxa = 10466;

  /// Content width for the active margin: the page minus both margins.
  int get contentWidthDxa => pageWidthDxa - 2 * marginDxa;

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
    final width = contentWidthDxa;
    final labelWidth = width * DailyPlanSheetStyle.labelFlex ~/ DailyPlanSheetStyle.totalFlex;
    final valueWidth = width - labelWidth;
    // The cell keeps the same inner padding as the sheet's bordered boxes
    // on screen: 6 pt = 120 twentieths of a point on every side.
    String cell(int cellWidth, String paragraph) => '<w:tc><w:tcPr>'
        '<w:tcW w:w="$cellWidth" w:type="dxa"/>'
        '<w:shd w:val="clear" w:fill="$_sheetFill"/><w:tcBorders>'
        '<w:top w:val="single" w:sz="4" w:color="$_sheetBorder"/>'
        '<w:left w:val="single" w:sz="4" w:color="$_sheetBorder"/>'
        '<w:bottom w:val="single" w:sz="4" w:color="$_sheetBorder"/>'
        '<w:right w:val="single" w:sz="4" w:color="$_sheetBorder"/>'
        '</w:tcBorders>'
        '<w:tcMar><w:top w:w="120" w:type="dxa"/>'
        '<w:left w:w="120" w:type="dxa"/>'
        '<w:bottom w:w="120" w:type="dxa"/>'
        '<w:right w:w="120" w:type="dxa"/></w:tcMar>'
        '</w:tcPr>$paragraph</w:tc>';
    _body.write('<w:tbl><w:tblPr><w:tblW w:w="$width" w:type="dxa"/>'
        '<w:bidiVisual/><w:tblLayout w:type="fixed"/></w:tblPr>'
        '<w:tblGrid><w:gridCol w:w="$labelWidth"/><w:gridCol w:w="$valueWidth"/></w:tblGrid>'
        '<w:tr>${cell(labelWidth, _paragraph('', fieldLabel: label))}'
        '${cell(valueWidth, _paragraph(value.isEmpty ? '—' : value))}</w:tr></w:tbl>');
  }

  /// Top furniture line of a sheet: teacher at the right edge and school at
  /// the left edge on one shared baseline. Blank names print nothing.
  void furnitureLine(String teacher, String school) {
    final teacherText = teacher.trim();
    final schoolText = school.trim();
    if (teacherText.isEmpty && schoolText.isEmpty) return;
    final width = contentWidthDxa;
    final cellWidth = width ~/ 2;
    final sizeHalfPt = (bodySize * 0.8 * 2).round();
    String cell(String text, String align) {
      if (text.isEmpty) {
        return '<w:tc><w:tcPr><w:tcW w:w="$cellWidth" w:type="dxa"/></w:tcPr>'
            '<w:p><w:pPr><w:bidi/></w:pPr></w:p></w:tc>';
      }
      return '<w:tc><w:tcPr><w:tcW w:w="$cellWidth" w:type="dxa"/></w:tcPr>'
          '<w:p><w:pPr><w:bidi/>'
          '<w:spacing w:before="0" w:after="0" w:line="${bodySize * 24}" w:lineRule="exact"/>'
          '<w:jc w:val="$align"/></w:pPr>'
          '<w:r><w:rPr><w:rFonts w:ascii="${_escape(font.wordFamily)}" '
          'w:hAnsi="${_escape(font.wordFamily)}" w:cs="${_escape(font.wordFamily)}"/>'
          '<w:color w:val="5C5866"/><w:sz w:val="$sizeHalfPt"/>'
          '<w:szCs w:val="$sizeHalfPt"/><w:rtl/><w:lang w:bidi="ar-IQ"/></w:rPr>'
          '<w:t xml:space="preserve">${_escape(text)}</w:t></w:r></w:p></w:tc>';
    }
    _body.write('<w:tbl><w:tblPr><w:tblW w:w="$width" w:type="dxa"/>'
        '<w:bidiVisual/><w:tblLayout w:type="fixed"/>'
        '<w:tblBorders>'
        '<w:top w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:left w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:bottom w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:right w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:insideH w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '<w:insideV w:val="none" w:sz="0" w:space="0" w:color="auto"/>'
        '</w:tblBorders></w:tblPr>'
        '<w:tblGrid><w:gridCol w:w="$cellWidth"/><w:gridCol w:w="$cellWidth"/></w:tblGrid>'
        '<w:tr>${cell(teacherText, 'right')}${cell(schoolText, 'left')}</w:tr>'
        '</w:tbl>');
  }

  /// Embeds an inline PNG/JPEG picture fitted inside its point box.
  void image(List<int> bytes, {required double widthPt, required double heightPt}) {
    _imageCount += 1;
    final id = _imageCount;
    final relationshipId = 'rId${1000 + id}';
    _media.add(bytes);
    _imageRelationships.write(
      '<Relationship Id="$relationshipId" '
      'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/image" '
      'Target="media/image$id.png"/>',
    );
    var boxWidth = widthPt;
    var boxHeight = heightPt;
    final pixelSize = _imagePixelSize(bytes);
    if (pixelSize != null && pixelSize.$1 > 0 && pixelSize.$2 > 0) {
      final fit = math.min(widthPt / pixelSize.$1, heightPt / pixelSize.$2);
      boxWidth = pixelSize.$1 * fit;
      boxHeight = pixelSize.$2 * fit;
    }
    // One point = 12 700 EMUs.
    final extentX = (boxWidth * 12700).round();
    final extentY = (boxHeight * 12700).round();
    _body.write(
      '<w:p><w:pPr><w:bidi/><w:spacing w:before="60" w:after="60"/></w:pPr>'
      '<w:r><w:drawing>'
      '<wp:inline distT="0" distB="0" distL="0" distR="0" '
      'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing">'
      '<wp:extent cx="$extentX" cy="$extentY"/>'
      '<wp:effectExtent l="0" t="0" r="0" b="0"/>'
      '<wp:docPr id="$id" name="Picture $id"/>'
      '<a:graphic xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
      '<a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/picture">'
      '<pic:pic xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture">'
      '<pic:nvPicPr><pic:cNvPr id="$id" name="Picture $id"/><pic:cNvPicPr/></pic:nvPicPr>'
      '<pic:blipFill><a:blip xmlns:r="http://schemas.openxmlformats.org/'
      'officeDocument/2006/relationships" r:embed="$relationshipId"/>'
      '<a:stretch><a:fillRect/></a:stretch></pic:blipFill>'
      '<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="$extentX" cy="$extentY"/></a:xfrm>'
      '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr>'
      '</pic:pic></a:graphicData></a:graphic></wp:inline>'
      '</w:drawing></w:r></w:p>',
    );
  }

  /// Reads the IHDR width/height of PNG bytes; null when not a PNG.
  static (int, int)? _imagePixelSize(List<int> bytes) {
    if (bytes.length < 24) return null;
    // 8-byte signature, then length+type of the first chunk (IHDR).
    const signature = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    for (var i = 0; i < signature.length; i++) {
      if (bytes[i] != signature[i]) return null;
    }
    if (bytes[12] != 0x49 || bytes[13] != 0x48 ||
        bytes[14] != 0x44 || bytes[15] != 0x52) {
      return null;
    }
    int word(int offset) =>
        (bytes[offset] << 24) |
        (bytes[offset + 1] << 16) |
        (bytes[offset + 2] << 8) |
        bytes[offset + 3];
    return (word(16), word(20));
  }

  /// The daily PDF places these metadata fields in two columns. Use a fixed,
  /// borderless RTL table so Word can reflow long values without clipping.
  void metadataRow(String rightLabel, String rightValue, String leftLabel, String leftValue) {
    final cellWidth = contentWidthDxa ~/ 2;
    String cell(String label, String value) => '<w:tc><w:tcPr>'
        '<w:tcW w:w="$cellWidth" w:type="dxa"/></w:tcPr>'
        '${_paragraph(value.isEmpty ? '—' : value, fieldLabel: label)}</w:tc>';
    _body.write('<w:tbl><w:tblPr><w:tblW w:w="$contentWidthDxa" w:type="dxa"/>'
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
    final width = contentWidthDxa;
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
    // The frame sits four steps (contentInset) outside the content box,
    // clamped inside the page.
    final borderValue = frameStyle.docxBorderValue;
    final frameSpace =
        math.max(4, (marginDxa / 20 - SheetFrameStyle.contentInset).round());
    final frame = borderValue == null
        ? ''
        : '<w:pgBorders w:offsetFrom="page">'
            '<w:top w:val="$borderValue" w:sz="4" w:space="$frameSpace" w:color="94A3B8"/>'
            '<w:left w:val="$borderValue" w:sz="4" w:space="$frameSpace" w:color="94A3B8"/>'
            '<w:bottom w:val="$borderValue" w:sz="4" w:space="$frameSpace" w:color="94A3B8"/>'
            '<w:right w:val="$borderValue" w:sz="4" w:space="$frameSpace" w:color="94A3B8"/>'
            '</w:pgBorders>';
    final document = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>'
        '$_body<w:sectPr><w:pgSz w:w="$pageWidthDxa" w:h="16838"/>'
        '<w:pgMar w:top="$marginDxa" w:right="$marginDxa" w:bottom="$marginDxa" '
        'w:left="$marginDxa" w:header="360" w:footer="360" w:gutter="0"/>'
        '$frame'
        '<w:bidi/></w:sectPr></w:body></w:document>';
    final fontTable = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:fonts xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<w:font w:name="$family"><w:charset w:val="00"/><w:family w:val="auto"/>'
        '${EmbeddedDocxFonts.fontTableElements}</w:font></w:fonts>';
    final imageTypes = _media.isEmpty
        ? ''
        : '<Default Extension="png" ContentType="image/png"/>'
            '<Default Extension="jpeg" ContentType="image/jpeg"/>'
            '<Default Extension="jpg" ContentType="image/jpeg"/>';
    final relationships = _media.isEmpty
        ? _documentRelationships
        : _documentRelationships.replaceFirst(
            '</Relationships>', '$_imageRelationships</Relationships>');
    return buildStoredZip(<String, List<int>>{
      '[Content_Types].xml': utf8.encode(
          _contentTypes.replaceFirst('</Types>', '$imageTypes</Types>')),
      '_rels/.rels': utf8.encode(_rootRelationships),
      'word/document.xml': utf8.encode(document),
      'word/_rels/document.xml.rels': utf8.encode(relationships),
      'word/fontTable.xml': utf8.encode(fontTable),
      'word/settings.xml': utf8.encode(_settings),
      for (var i = 0; i < _media.length; i++)
        'word/media/image${i + 1}.png': _media[i],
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
