import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bayan/domain/models/study_plan.dart';
import 'package:bayan/presentation/widgets/daily_plan_paged_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final Uint8List pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4//8/AAX+Av4N70a4AAAAAElFTkSuQmCC',
);

StudyPlans manyPlans() => StudyPlans(
  annualRows: const [],
  dailyEntries: List<DailyPlanEntry>.generate(200, (i) => DailyPlanEntry(
      id: 'topic-$i', dayLabel: 'day $i', focus: 'focus $i', content: 'content $i')),
  settings: const StudyPlanSettings(),
);

void main() {
  testWidgets('opens and scrolls a long plan without generating all topics', (tester) async {
    tester.view.physicalSize = const Size(390, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <String>[];
    Future<void> render({required StudyPlans plans, required AssetBundle bundle,
        required bool cover, DailyPlanEntry? entry, String? teacherName,
        required bool Function(Uint8List) onPage}) async {
      calls.add(cover ? 'cover' : entry?.id ?? 'empty');
      onPage(pixel);
    }
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: DailyPlanPagedPreview(
      plans: manyPlans(), bundle: rootBundle, teacherName: '', renderer: render,
    ))));
    await tester.pump();
    await tester.pump();
    expect(calls, contains('cover'));
    expect(calls.length, lessThan(5), reason: 'opening must not render the entire plan');
    expect(calls, isNot(contains('topic-199')));
    await tester.drag(find.byKey(const ValueKey<String>('daily-lazy-pages')), const Offset(0, -550));
    await tester.pumpAndSettle();
    expect(calls, contains('topic-0'));
    expect(calls, isNot(contains('topic-199')));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('superseded requests stop at a page boundary and never overlap', (tester) async {
    final first = Completer<void>();
    var active = 0;
    var maxActive = 0;
    var acceptedOldPage = true;
    var calls = 0;
    Future<void> render({required StudyPlans plans, required AssetBundle bundle,
        required bool cover, DailyPlanEntry? entry, String? teacherName,
        required bool Function(Uint8List) onPage}) async {
      active++;
      if (active > maxActive) maxActive = active;
      calls++;
      if (calls == 1) {
        await first.future;
        acceptedOldPage = onPage(pixel);
      } else {
        onPage(pixel);
      }
      active--;
    }
    Widget view(Key key) => MaterialApp(home: Scaffold(body: DailyPlanPagedPreview(
      key: key, plans: manyPlans(), bundle: rootBundle, teacherName: '', renderer: render,
    )));
    await tester.pumpWidget(view(const ValueKey('old')));
    await tester.pump();
    expect(calls, 1);
    await tester.pumpWidget(view(const ValueKey('new')));
    await tester.pump();
    expect(calls, 1, reason: 'new job must wait for the in-flight page');
    first.complete();
    await tester.pump();
    await tester.pump();
    expect(acceptedOldPage, isFalse);
    expect(maxActive, 1);
    expect(calls, greaterThanOrEqualTo(2));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
