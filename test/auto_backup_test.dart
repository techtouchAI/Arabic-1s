import 'dart:convert';
import 'dart:io';

import 'package:bayan/data/local/auto_backup_service.dart';
import 'package:bayan/data/local/saved_exam_store.dart';
import 'package:bayan/domain/models/saved_exam.dart';
import 'package:bayan/domain/services/study_plan_service.dart';
import 'package:bayan/presentation/screens/settings_screen.dart';
import 'package:bayan/presentation/state/app_state.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_harness.dart';

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('bayan_backups_test');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  // A clock that advances on every read, so rapid snapshots always get
  // distinct, chronologically ordered file names.
  AutoBackupService service({
    Directory? directory,
    bool enabled = true,
    int maxPerKind = 10,
    Future<void> Function(bool value)? persistEnabled,
    int tick = 0,
  }) {
    var counter = tick;
    return AutoBackupService(
      directory: directory ?? tempDir,
      enabled: enabled,
      maxPerKind: maxPerKind,
      persistEnabled: persistEnabled,
      clock: () => DateTime(2026, 1, 1).add(Duration(milliseconds: counter++)),
    );
  }

  List<File> snapshotsOf(String kind) => tempDir
      .listSync()
      .whereType<File>()
      .where((file) =>
          file.uri.pathSegments.last.startsWith('${kind}_') &&
          file.uri.pathSegments.last.endsWith('.json'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  group('AutoBackupService', () {
    test('writes a timestamped snapshot per kind and prunes the oldest', () async {
      final backups = service(maxPerKind: 3);
      for (var i = 0; i < 5; i++) {
        await backups.snapshot(AutoBackupService.planKind, '{"seq":$i}');
      }
      final planFiles = snapshotsOf(AutoBackupService.planKind);
      expect(planFiles, hasLength(3), reason: 'maxPerKind keeps a bounded history');
      expect(planFiles.first.readAsStringSync(), '{"seq":2}',
          reason: 'the oldest snapshots were pruned');
      expect(planFiles.last.readAsStringSync(), '{"seq":4}');
      expect(planFiles.last.uri.pathSegments.last, startsWith('plan_'));
    });

    test('stays inert while disabled or without a directory', () async {
      final disabled = service(enabled: false);
      await disabled.snapshot(AutoBackupService.planKind, '{}');
      expect(tempDir.listSync(), isEmpty);

      final noDirectory = AutoBackupService(directory: null, enabled: true);
      await noDirectory.snapshot(AutoBackupService.planKind, '{}');
      expect(noDirectory.isActive, isFalse);
      expect(tempDir.listSync(), isEmpty);
    });

    test('a failing write is swallowed instead of breaking the caller', () async {
      // A regular file sits where the directory should be: create/write
      // fails and the service must swallow it.
      final blockedPath = '${tempDir.path}/blocked';
      File(blockedPath).writeAsStringSync('x');
      final backups =
          AutoBackupService(directory: Directory(blockedPath), enabled: true);
      await expectLater(
        backups.snapshot(AutoBackupService.planKind, '{}'),
        completes,
      );
    });
  });

  group('persistence decorators', () {
    test('plan repository snapshots every successful write', () async {
      final inner = MemoryStudyPlanRepository();
      final backups = service();
      final repo = AutoBackupPlanRepository(inner, backups);

      expect(await repo.setString(StudyPlanService.key, '{"plan":1}'), isTrue);
      final files = snapshotsOf(AutoBackupService.planKind);
      expect(files, hasLength(1));
      expect(files.single.readAsStringSync(), '{"plan":1}');
      expect(await repo.loadString(StudyPlanService.key), '{"plan":1}',
          reason: 'reads keep coming from the real repository');
    });

    test('a failed plan write leaves no snapshot behind', () async {
      final repo = AutoBackupPlanRepository(_FailingPlanRepository(), service());
      expect(await repo.setString(StudyPlanService.key, '{"plan":1}'), isFalse);
      expect(snapshotsOf(AutoBackupService.planKind), isEmpty);
    });

    test('exam store snapshots the portable backup envelope', () async {
      final inner = MemorySavedExamStore();
      final backups = service();
      final store = AutoBackupSavedExamStore(inner, backups);

      await store.write(const <SavedExamPaper>[]);
      expect(inner.writeCount, 1, reason: 'the write still reaches the store');
      expect(inner.read(), isEmpty);

      final files = snapshotsOf(AutoBackupService.examsKind);
      expect(files, hasLength(1));
      final envelope =
          jsonDecode(files.single.readAsStringSync()) as Map<String, dynamic>;
      expect(envelope['app'], SavedExamStore.backupApp);
      expect(envelope['kind'], SavedExamStore.backupKind);
      expect(envelope['paperCount'], 0);
      expect(envelope['papers'], isEmpty);
    });

    test('the toggle in AppState flips the service and is persisted', () async {
      bool? persisted;
      final backups = service(enabled: false, persistEnabled: (value) async {
        persisted = value;
      });
      final state = createTestAppState(autoBackups: backups);
      addTearDown(state.dispose);

      var notifications = 0;
      state.addListener(() => notifications++);

      expect(state.autoBackupEnabled, isFalse);
      state.setAutoBackupEnabled(true);
      expect(state.autoBackupEnabled, isTrue);
      expect(backups.enabled, isTrue);
      expect(persisted, isTrue, reason: 'the choice survives a restart');
      expect(notifications, 1);
      state.setAutoBackupEnabled(false);
      expect(persisted, isFalse);
    });
  });

  group('settings screen', () {
    testWidgets('the auto-backup switch toggles the layer end to end',
        (WidgetTester tester) async {
      // Tall enough that the ListView builds every section, including the
      // backup toggle near the bottom.
      tester.view.physicalSize = const Size(400, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      bool? persisted;
      final backups = service(enabled: false, persistEnabled: (value) async {
        persisted = value;
      });
      final state = createTestAppState(autoBackups: backups);
      addTearDown(state.dispose);

      await tester.pumpWidget(AppScope(
        state: state,
        child: const MaterialApp(
          home: Scaffold(body: SettingsScreen()),
        ),
      ));
      await tester.pumpAndSettle();

      final toggle = find.byKey(const ValueKey<String>('auto-backup-switch'));
      expect(toggle, findsOneWidget, reason: 'the option is offered');

      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(state.autoBackupEnabled, isTrue);
      expect(backups.enabled, isTrue, reason: 'the next write will snapshot');
      expect(persisted, isTrue);
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    });
  });
}

class _FailingPlanRepository implements StudyPlanRepository {
  @override
  Future<String?> loadString(String key) async => null;

  @override
  Future<bool> setString(String key, String value) async => false;
}
