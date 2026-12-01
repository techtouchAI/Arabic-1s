import 'dart:typed_data';

import 'package:bayan/data/local/exam_document_exporter.dart';
import 'package:bayan/data/local/pdf_file_exporter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ExamDocumentExporter.mediaStoreChannel, null);
  });

  test('Android PDF export sends bytes to Downloads rather than print UI', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    MethodCall? seen;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ExamDocumentExporter.mediaStoreChannel, (call) async {
      seen = call;
      return 'Downloads/Bayan/daily_plan.pdf';
    });
    final bytes = Uint8List.fromList([37, 80, 68, 70]);
    final result = await PdfFileExporter.save(bytes, 'daily_plan.pdf');
    expect(result.kind, ExportOutcomeKind.savedToFile);
    expect(seen!.method, 'savePdfToDownloads');
    expect(seen!.arguments['fileName'], 'daily_plan.pdf');
    expect(seen!.arguments['bytes'], bytes);
  });

  test('cancelled Android document picker does not share or claim success', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(ExamDocumentExporter.mediaStoreChannel, (call) async => null);
    final result = await PdfFileExporter.save(Uint8List.fromList([1]), 'daily_plan.pdf');
    expect(result.kind, ExportOutcomeKind.cancelled);
  });

  test('refuses empty content and unsafe file names', () async {
    await expectLater(PdfFileExporter.save(Uint8List(0), 'a.pdf'), throwsArgumentError);
    await expectLater(PdfFileExporter.save(Uint8List(1), '../a.pdf'), throwsArgumentError);
  });
}
