import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/models/exam_paper.dart';
import 'docx/embedded_docx_fonts.dart';
import 'docx/exam_docx_builder.dart';

enum ExportOutcomeKind { savedToFile, shared, cancelled }

class ExportOutcome {
  const ExportOutcome({required this.kind, this.filePath});

  final ExportOutcomeKind kind;
  final String? filePath;
}

class ExamDocumentExporter {
  const ExamDocumentExporter();

  static const String docxMimeType =
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
  static const String pngMimeType = 'image/png';
  static const MethodChannel mediaStoreChannel = MethodChannel(
    'com.techtouchai.bayan/media_store',
  );

  static String _suggestedBaseName(ArabicExamPaper paper) {
    final sanitizedRound = paper.header.roundLine
        .replaceAll(RegExp(r'[^\u0621-\u064A0-9a-zA-Z _-]'), '')
        .trim()
        .replaceAll(' ', '_');
    return sanitizedRound.isEmpty
        ? 'أسئلة_اللغة_العربية_الأول_المتوسط'
        : 'أسئلة_العربية_الأول_المتوسط_$sanitizedRound';
  }

  /// Bundled choices include both full faces; legacy system-font choices keep
  /// their existing behaviour and cannot be embedded without a licensed file.
  static Future<Uint8List> buildDocxBytes(ArabicExamPaper paper, {AssetBundle? bundle}) async {
    final font = paper.typography.font.bundledFont;
    if (font == null) return ExamDocxBuilder.build(paper);
    final assets = bundle ?? rootBundle;
    final regular = await assets.load(font.regularAsset);
    final bold = await assets.load(font.boldAsset);
    return ExamDocxBuilder.build(paper, embeddedFonts: EmbeddedDocxFonts(
      regular: regular.buffer.asUint8List(regular.offsetInBytes, regular.lengthInBytes),
      bold: bold.buffer.asUint8List(bold.offsetInBytes, bold.lengthInBytes),
    ));
  }

  Future<ExportOutcome> exportDocx(ArabicExamPaper paper) async {
    final Uint8List bytes = await buildDocxBytes(paper);
    final suggestedName = '${_suggestedBaseName(paper)}.docx';
    return exportDocxBytes(bytes, suggestedName: suggestedName,
        subject: '${paper.header.examTitleLine} — اللغة العربية للأول المتوسط');
  }

  /// Shared file/share flow for already-built Word documents.
  Future<ExportOutcome> exportDocxBytes(Uint8List bytes, {
    required String suggestedName,
    required String subject,
  }) async {
    // Desktop platforms (Windows / Linux / macOS): native Save-As file dialog.
    if (!kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      final FileSaveLocation? location = await getSaveLocation(
        suggestedName: suggestedName,
        acceptedTypeGroups: const <XTypeGroup>[
          XTypeGroup(
            label: 'Microsoft Word (.docx)',
            extensions: <String>['docx'],
          ),
        ],
      );
      if (location == null) {
        return const ExportOutcome(kind: ExportOutcomeKind.cancelled);
      }
      var targetPath = location.path;
      if (!targetPath.toLowerCase().endsWith('.docx')) {
        targetPath = '$targetPath.docx';
      }
      final file = File(targetPath);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
      return ExportOutcome(
        kind: ExportOutcomeKind.savedToFile,
        filePath: file.path,
      );
    }

    // Android / mobile: write to temporary file and open native system share sheet.
    final tempDir = await getTemporaryDirectory();
    final tempFile = File('${tempDir.path}/$suggestedName');
    await tempFile.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles(
      <XFile>[
        XFile(
          tempFile.path,
          mimeType: docxMimeType,
          name: suggestedName,
        ),
      ],
      subject: subject,
    );
    return ExportOutcome(
      kind: ExportOutcomeKind.shared,
      filePath: tempFile.path,
    );
  }

  Future<ExportOutcome> exportPng(
    Uint8List pngBytes,
    ArabicExamPaper paper,
  ) async {
    return exportPngBytes(pngBytes, suggestedName: '${_suggestedBaseName(paper)}.png',
        subject: '${paper.header.examTitleLine} — صورة ورقة الأسئلة');
  }

  Future<ExportOutcome> exportPngBytes(Uint8List pngBytes, {
    required String suggestedName,
    required String subject,
  }) async {
    final platform = defaultTargetPlatform;
    final isDesktop = !kIsWeb &&
        (platform == TargetPlatform.windows ||
            platform == TargetPlatform.linux ||
            platform == TargetPlatform.macOS);

    // Desktop platforms (Windows / Linux / macOS): native Save-As file dialog.
    if (isDesktop) {
      final FileSaveLocation? location = await getSaveLocation(
        suggestedName: suggestedName,
        acceptedTypeGroups: const <XTypeGroup>[
          XTypeGroup(
            label: 'PNG Image (.png)',
            extensions: <String>['png'],
          ),
        ],
      );
      if (location == null) {
        return const ExportOutcome(kind: ExportOutcomeKind.cancelled);
      }
      var targetPath = location.path;
      if (!targetPath.toLowerCase().endsWith('.png')) {
        targetPath = '$targetPath.png';
      }
      final file = File(targetPath);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(pngBytes, flush: true);
      return ExportOutcome(
        kind: ExportOutcomeKind.savedToFile,
        filePath: file.path,
      );
    }

    // Android 10+: save directly to device Gallery (Pictures/Bayan) with zero permissions.
    if (!kIsWeb && platform == TargetPlatform.android) {
      try {
        final String? savedPath = await mediaStoreChannel.invokeMethod<String>(
          'saveImageToGallery',
          <String, Object>{
            'bytes': pngBytes,
            'fileName': suggestedName,
          },
        );
        if (savedPath != null && savedPath.isNotEmpty) {
          return ExportOutcome(
            kind: ExportOutcomeKind.savedToFile,
            filePath: savedPath,
          );
        }
        return const ExportOutcome(kind: ExportOutcomeKind.cancelled);
      } on MissingPluginException {
        // Fall through to system share sheet when native channel is unavailable.
      } on PlatformException {
        // Fall through to system share sheet if MediaStore is unavailable.
      }
    }

    return _sharePngBytes(pngBytes, suggestedName, subject);
  }

  Future<ExportOutcome> sharePng(
    Uint8List pngBytes,
    ArabicExamPaper paper,
  ) async {
    return _sharePngBytes(pngBytes, '${_suggestedBaseName(paper)}.png',
        '${paper.header.examTitleLine} — صورة ورقة الأسئلة');
  }

  Future<ExportOutcome> _sharePngBytes(Uint8List pngBytes, String suggestedName, String subject) async {
    final tempDir = await getTemporaryDirectory();
    final tempFile = File('${tempDir.path}/$suggestedName');
    await tempFile.writeAsBytes(pngBytes, flush: true);
    await Share.shareXFiles(
      <XFile>[
        XFile(
          tempFile.path,
          mimeType: pngMimeType,
          name: suggestedName,
        ),
      ],
      subject: subject,
    );
    return ExportOutcome(
      kind: ExportOutcomeKind.shared,
      filePath: tempFile.path,
    );
  }
}
