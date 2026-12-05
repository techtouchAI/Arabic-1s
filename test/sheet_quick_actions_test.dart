/// The sheet quick-actions bottom sheet: the watermark switch only shows
/// when a screen provides its callback, and it reports each toggle.
library;

import 'package:bayan/domain/models/question_print_settings.dart';
import 'package:bayan/domain/models/sheet_insert.dart';
import 'package:bayan/presentation/widgets/sheet_quick_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> openSheet(WidgetTester tester,
      {ValueChanged<bool>? onShowWatermark}) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (BuildContext context) => ElevatedButton(
            onPressed: () => showSheetQuickActions(
              context,
              frameStyle: SheetFrameStyle.none,
              onFrameStyle: (SheetFrameStyle _) {},
              inserts: const <SheetInsert>[],
              onInserts: (List<SheetInsert> _) {},
              onShowWatermark: onShowWatermark,
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('the watermark switch shows and reports its toggles',
      (WidgetTester tester) async {
    bool? reported;
    await openSheet(tester,
        onShowWatermark: (bool value) => reported = value);
    expect(find.byKey(const ValueKey<String>('quick-watermark')),
        findsOneWidget);
    // Starts on (the default) and tapping it reports the new value.
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(reported, isFalse);
  });

  testWidgets('no watermark switch without a callback',
      (WidgetTester tester) async {
    await openSheet(tester);
    expect(find.byKey(const ValueKey<String>('quick-watermark')),
        findsNothing);
    expect(find.byType(Switch), findsNothing);
  });
}
