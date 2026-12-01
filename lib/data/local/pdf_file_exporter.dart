import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'exam_document_exporter.dart';

/// Saves generated PDF bytes without opening the printing interface.
abstract final class PdfFileExporter {
  static const _channel = ExamDocumentExporter.mediaStoreChannel;

  static Future<ExportOutcome> save(Uint8List bytes, String fileName) async {
    if (bytes.isEmpty || !RegExp(r'^[A-Za-z0-9_-]+\.pdf$').hasMatch(fileName)) {
      throw ArgumentError('Invalid PDF or file name');
    }
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final path = await _channel.invokeMethod<String>('savePdfToDownloads',
          <String, Object>{'bytes': bytes, 'fileName': fileName});
      if (path == null) return const ExportOutcome(kind: ExportOutcomeKind.cancelled);
      return ExportOutcome(kind: ExportOutcomeKind.savedToFile, filePath: path);
    }
    if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux || defaultTargetPlatform == TargetPlatform.macOS)) {
      final location = await getSaveLocation(suggestedName: fileName,
          acceptedTypeGroups: const [XTypeGroup(label: 'PDF', extensions: ['pdf'])]);
      if (location == null) return const ExportOutcome(kind: ExportOutcomeKind.cancelled);
      final path = location.path.toLowerCase().endsWith('.pdf') ? location.path : '${location.path}.pdf';
      await File(path).writeAsBytes(bytes, flush: true);
      return ExportOutcome(kind: ExportOutcomeKind.savedToFile, filePath: path);
    }
    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}/$fileName');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles([XFile(file.path, mimeType: 'application/pdf', name: fileName)]);
    return ExportOutcome(kind: ExportOutcomeKind.shared, filePath: file.path);
  }
}
