/// Candidate native daily-plan PDF pipeline. Not selected by the application
/// until its reader, visual and Android/Windows acceptance tests pass.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

import '../domain/models/daily_plan_document.dart';
import '../domain/models/study_plan.dart';

typedef _GenerateNative = Pointer<Void> Function(Pointer<Utf8>);
typedef _GenerateDart = Pointer<Void> Function(Pointer<Utf8>);
typedef _DataNative = Pointer<Uint8> Function(Pointer<Void>);
typedef _DataDart = Pointer<Uint8> Function(Pointer<Void>);
typedef _LengthNative = UintPtr Function(Pointer<Void>);
typedef _LengthDart = int Function(Pointer<Void>);
typedef _ErrorNative = Pointer<Utf8> Function(Pointer<Void>);
typedef _ErrorDart = Pointer<Utf8> Function(Pointer<Void>);
typedef _FreeNative = Void Function(Pointer<Void>);
typedef _FreeDart = void Function(Pointer<Void>);

abstract final class DailyPlanNativePdf {
  static Future<Uint8List> build({
    required StudyPlans plans,
    required AssetBundle bundle,
    required List<DailyPlanEntry> entries,
    required bool includeCover,
    String? teacherName,
    String? libraryPath,
  }) async {
    if (!plans.settings.isValid) {
      throw ArgumentError('Invalid daily-plan print settings.');
    }
    final font = plans.settings.font;
    final loaded = await Future.wait(<Future<ByteData>>[
      bundle.load(font.regularAsset),
      bundle.load(font.boldAsset),
    ]);
    Uint8List bytes(ByteData data) =>
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    Map<String, Object?> field(DailyPlanField value) => <String, Object?>{
          'label': value.label,
          'value': value.value,
        };
    Map<String, Object?> sheet(DailyPlanEntry entry) {
      final document = DailyPlanDocument.fromEntry(
        entry: entry,
        visibleColumns: plans.settings.visibleDailyColumns,
      );
      return <String, Object?>{
        'title': document.title,
        'metadataRows': document.metadataRows.map((row) => <String, Object?>{
              'right': field(row.right),
              'left': field(row.left),
            }).toList(),
        'focus': document.focus == null ? null : field(document.focus!),
        'separator': document.separator,
        'blocks': document.blocks.map((block) => <String, Object?>{
              'kind': block.kind.name,
              'label': block.label,
              'text': block.text,
            }).toList(),
      };
    }

    final request = jsonEncode(<String, Object?>{
      'regularFont': base64Encode(bytes(loaded[0])),
      'boldFont': base64Encode(bytes(loaded[1])),
      'bodySize': plans.settings.bodyFontSize,
      'headingSize': plans.settings.headingFontSize,
      'lineSpacing': plans.settings.lineSpacing,
      'includeCover': includeCover,
      'teacherName': teacherName,
      'sheets': entries.map(sheet).toList(),
    });
    final path = libraryPath ??
        (Platform.isWindows ? 'bayan_daily_plan_pdf.dll' : 'libbayan_daily_plan_pdf.so');
    return Isolate.run(() => _invoke(path, request));
  }

  static Uint8List _invoke(String path, String request) {
    final library = DynamicLibrary.open(path);
    final generate = library.lookupFunction<_GenerateNative, _GenerateDart>('bayan_pdf_generate');
    final data = library.lookupFunction<_DataNative, _DataDart>('bayan_pdf_data');
    final length = library.lookupFunction<_LengthNative, _LengthDart>('bayan_pdf_length');
    final error = library.lookupFunction<_ErrorNative, _ErrorDart>('bayan_pdf_error');
    final free = library.lookupFunction<_FreeNative, _FreeDart>('bayan_pdf_result_free');
    final input = request.toNativeUtf8();
    Pointer<Void> result = nullptr;
    try {
      result = generate(input);
      if (result == nullptr) throw StateError('Native PDF generator returned no result.');
      final message = error(result);
      if (message != nullptr) throw StateError(message.toDartString());
      final size = length(result);
      final address = data(result);
      if (size <= 0 || address == nullptr) throw StateError('Native PDF generator returned no PDF.');
      return Uint8List.fromList(address.asTypedList(size));
    } finally {
      calloc.free(input);
      if (result != nullptr) free(result);
    }
  }
}
