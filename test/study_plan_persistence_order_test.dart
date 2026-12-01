import 'dart:async';
import 'dart:convert';

import 'package:bayan/domain/models/study_plan.dart';
import 'package:bayan/domain/services/study_plan_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_harness.dart';

class BlockingRepository implements StudyPlanRepository {
  final firstWrite = Completer<void>();
  final values = <String>[];
  @override
  Future<String?> loadString(String key) async => null;
  @override
  Future<bool> setString(String key, String value) async {
    if (values.isEmpty) {
      values.add(value);
      await firstWrite.future;
    } else {
      values.add(value);
    }
    return true;
  }
}

void main() {
  test('plan snapshots are written in order despite a slow first write', () async {
    final repo = BlockingRepository();
    final service = StudyPlanService(library: loadTestContentSync().library, repository: repo);
    const first = DailyPlanEntry(id: 'one', dayLabel: 'first', focus: '', content: '');
    const initial = StudyPlans(annualRows: [], dailyEntries: [first]);
    final latest = initial.copyWith(dailyEntries: [first.copyWith(dayLabel: 'latest')]);
    final a = service.persist(initial);
    final b = service.persist(latest);
    await Future<void>.delayed(Duration.zero);
    expect(repo.values, hasLength(1));
    repo.firstWrite.complete();
    await Future.wait([a, b]);
    expect(repo.values, hasLength(2));
    final json = jsonDecode(repo.values.last) as Map<String, dynamic>;
    expect((json['dailyEntries'] as List).first['dayLabel'], 'latest');
  });
}
