import 'dart:convert';
import 'dart:typed_data';

/// Full bundled TrueType faces for an editable OOXML document. The key is an
/// obfuscation key, not encryption. These fixed per-part GUIDs make the archive
/// deterministic; they do not identify a user or contain secret material.
class EmbeddedDocxFonts {
  const EmbeddedDocxFonts({required this.regular, required this.bold});

  final Uint8List regular;
  final Uint8List bold;

  static const String regularKey = '{4198E85F-49A6-45C4-98E4-58E8B6592C01}';
  static const String boldKey = '{4198E85F-49A6-45C4-98E4-58E8B6592C02}';

  /// ECMA-376 font obfuscation is its own inverse: XOR the first 32 bytes with
  /// the reversed 16 GUID bytes, repeated twice. The input is never mutated.
  static Uint8List obfuscate(Uint8List bytes, String guid) {
    final hex = guid.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
    if (hex.length != 32 || bytes.length < 32) {
      throw ArgumentError('A 16-byte font key and at least 32 font bytes are required');
    }
    final key = List<int>.generate(16, (i) => int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16))
        .reversed.toList(growable: false);
    final output = Uint8List.fromList(bytes);
    for (var i = 0; i < 32; i++) {
      output[i] ^= key[i % 16];
    }
    return output;
  }

  Map<String, List<int>> get parts => <String, List<int>>{
        'word/fonts/regular.odttf': obfuscate(regular, regularKey),
        'word/fonts/bold.odttf': obfuscate(bold, boldKey),
        'word/_rels/fontTable.xml.rels': utf8.encode(relationships),
      };

  static const String relationships =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rIdFontRegular" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/font" Target="fonts/regular.odttf"/>'
      '<Relationship Id="rIdFontBold" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/font" Target="fonts/bold.odttf"/>'
      '</Relationships>';

  static const String contentType =
      '<Default Extension="odttf" ContentType="application/vnd.openxmlformats-officedocument.obfuscatedFont"/>';

  static const String fontTableElements =
      '<w:embedRegular r:id="rIdFontRegular" w:fontKey="$regularKey"/>'
      '<w:embedBold r:id="rIdFontBold" w:fontKey="$boldKey"/>';
}
