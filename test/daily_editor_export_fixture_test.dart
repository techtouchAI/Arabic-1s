import 'dart:io';
import 'dart:ui' as ui;

import 'package:bayan/core/theme/app_theme.dart';
import 'package:bayan/presentation/widgets/editable_daily_topic_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pdf_visual_fixture_test.dart' as fixture;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final output = Platform.environment['PDF_VISUAL_FIXTURES'];
  testWidgets('capture the real editable daily sheet for export comparison', (tester) async {
    await tester.binding.setSurfaceSize(const Size(595, 2000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: Scaffold(
      body: Align(alignment: Alignment.topLeft, child: RepaintBoundary(key: key,
        child: SizedBox(width: 595, child: EditableDailyTopicPage(
          entry: fixture.shortEntry, settings: fixture.settings,
          onFieldChanged: (_, __) {}, onLabelChanged: (_, __) {},
        )),
      )),
    )));
    await tester.pumpAndSettle();
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final bytes = await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      try {
        return await image.toByteData(format: ui.ImageByteFormat.png);
      } finally {
        image.dispose();
      }
    });
    expect(bytes, isNotNull);
    File('$output/editor-short.png').writeAsBytesSync(
      bytes!.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes));
  }, skip: output == null);
}
