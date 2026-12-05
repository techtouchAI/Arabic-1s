/// Automatic on-device snapshots of the teacher's saved exam papers and
/// study plan.
///
/// The two persistence choke points ([StudyPlanRepository] for the plan and
/// [SavedExamStore] for the papers) are wrapped by decorators that hand every
/// committed write to [AutoBackupService]; the service keeps a bounded,
/// timestamped history per kind under `<documents>/backups` and never lets a
/// backup failure break the write it follows. The whole layer is inert until
/// the teacher enables it in the settings screen.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../domain/models/saved_exam.dart';
import '../../domain/services/study_plan_service.dart';
import 'saved_exam_store.dart';

/// Writes timestamped JSON snapshots into a backup directory and prunes the
/// history of each kind to the newest [maxPerKind] files.
class AutoBackupService {
  AutoBackupService({
    required this.directory,
    bool enabled = false,
    this.persistEnabled,
    this.maxPerKind = 10,
    DateTime Function() clock = DateTime.now,
  })  : enabled = enabled,
        _clock = clock;

  /// A service that never writes (tests, unsupported platforms).
  factory AutoBackupService.disabled() =>
      AutoBackupService(directory: null, enabled: false);

  /// Directory holding the snapshots; null disables the layer entirely.
  final Directory? directory;

  /// Whether snapshots are taken on every committed write. Toggled from the
  /// settings screen through [AppState.setAutoBackupEnabled].
  bool enabled;

  /// Persists the toggle itself (wired to SharedPreferences in bootstrap).
  final Future<void> Function(bool value)? persistEnabled;

  /// Newest snapshots kept per kind before the oldest are deleted.
  final int maxPerKind;

  final DateTime Function() _clock;

  /// Snapshot kinds: one rolling history for the plan, one for the papers.
  static const String planKind = 'plan';
  static const String examsKind = 'exams';

  /// Preference key of the teacher-facing toggle.
  static const String prefKey = 'auto_backup_enabled';

  /// True when this service would actually write (enabled + a real directory).
  bool get isActive => enabled && directory != null;

  /// Writes [json] as `<kind>_<timestamp>.json` and prunes older snapshots of
  /// the same kind. Never throws: a failed backup must not fail the
  /// persistence call that triggered it.
  Future<void> snapshot(String kind, String json) async {
    final dir = directory;
    if (!enabled || dir == null) return;
    try {
      await dir.create(recursive: true);
      final file = File('${dir.path}/${kind}_${_stamp(_clock())}.json');
      await file.writeAsString(json, flush: true);
      await _prune(dir, kind);
    } catch (error, stack) {
      debugPrint('Auto-backup of $kind failed: $error');
      debugPrintStack(stackTrace: stack);
    }
  }

  static String _stamp(DateTime moment) {
    final local = moment.toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    String three(int value) => value.toString().padLeft(3, '0');
    return '${local.year}${two(local.month)}${two(local.day)}_'
        '${two(local.hour)}${two(local.minute)}${two(local.second)}_'
        '${three(local.millisecond)}';
  }

  Future<void> _prune(Directory dir, String kind) async {
    final snapshots = await dir
        .list()
        .where((entry) =>
            entry is File &&
            entry.uri.pathSegments.last.startsWith('${kind}_') &&
            entry.uri.pathSegments.last.endsWith('.json'))
        .cast<File>()
        .toList();
    if (snapshots.length <= maxPerKind) return;
    // The stamp is chronological, so sorting by name orders by age.
    snapshots.sort((a, b) => a.path.compareTo(b.path));
    for (final stale in snapshots.sublist(0, snapshots.length - maxPerKind)) {
      try {
        await stale.delete();
      } catch (error) {
        // A locked/already-gone file only leaves one extra snapshot.
        debugPrint('Could not delete stale backup ${stale.path}: $error');
      }
    }
  }
}

/// Pass-through plan repository that snapshots every successful write while
/// auto-backup is enabled. [AutoBackupService] is the single source of truth
/// for the toggle, so flipping it in settings applies to the next write.
class AutoBackupPlanRepository implements StudyPlanRepository {
  AutoBackupPlanRepository(this.inner, this.backups);

  final StudyPlanRepository inner;
  final AutoBackupService backups;

  @override
  Future<String?> loadString(String key) => inner.loadString(key);

  @override
  Future<bool> setString(String key, String value) async {
    final stored = await inner.setString(key, value);
    if (stored) {
      await backups.snapshot(AutoBackupService.planKind, value);
    }
    return stored;
  }
}

/// Pass-through exam store that snapshots every successful write as the same
/// portable envelope the manual «نسخة احتياطية» export produces, so an
/// automatic snapshot can be imported with the existing picker.
class AutoBackupSavedExamStore implements SavedExamStore {
  AutoBackupSavedExamStore(this.inner, this.backups);

  final SavedExamStore inner;
  final AutoBackupService backups;

  @override
  List<SavedExamPaper> read() => inner.read();

  @override
  Future<void> write(List<SavedExamPaper> papers) async {
    await inner.write(papers);
    await backups.snapshot(
      AutoBackupService.examsKind,
      SavedExamStore.encodeBackup(papers),
    );
  }
}
