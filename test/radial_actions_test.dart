import 'package:bayan/presentation/widgets/radial_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('radial menu opens, dispatches, closes and supports Escape', (tester) async {
    var selected = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      floatingActionButton: RadialActions(actions: [
        RadialAction(label: 'صورة', icon: Icons.image, onPressed: () => selected = 1),
        RadialAction(label: 'تكبير', icon: Icons.zoom_in, onPressed: () => selected = 2),
        RadialAction(label: 'توسيط', icon: Icons.fit_screen, onPressed: () => selected = 3),
        RadialAction(label: 'تعديل', icon: Icons.edit, onPressed: () => selected = 4),
      ]),
    )));
    expect(find.byTooltip('خيارات الورقة'), findsOneWidget);
    await tester.tap(find.byTooltip('خيارات الورقة'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('إغلاق خيارات الورقة'), findsOneWidget);
    await tester.tap(find.byTooltip('تكبير'));
    await tester.pumpAndSettle();
    expect(selected, 2);
    expect(find.byTooltip('خيارات الورقة'), findsOneWidget);
    await tester.tap(find.byTooltip('خيارات الورقة'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byTooltip('خيارات الورقة'), findsOneWidget);
  });
}
