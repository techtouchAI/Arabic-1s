import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/local/auto_backup_service.dart';
import '../../data/local/content_loader.dart';
import '../../data/local/progress_store.dart';
import '../../data/local/saved_exam_store.dart';
import '../../domain/services/study_plan_service.dart';
import 'app_state.dart';
import 'saved_exam_library.dart';

abstract final class AppBootstrap {
  static Future<AppState> initialize() async {
    final loader = ContentLoader();
    final contentFuture = loader.loadAll();
    final storeFuture = ProgressStore.open();
    final savedExamStoreFuture = SavedExamStore.open();
    final prefsFuture = SharedPreferences.getInstance();

    final content = await contentFuture;
    final store = await storeFuture;
    final savedExamStore = await savedExamStoreFuture;
    final prefs = await prefsFuture;

    // The auto-backup layer wraps the two persistence choke points; every
    // committed write becomes a bounded timestamped snapshot once the
    // teacher enables the toggle in the settings screen.
    final backups = AutoBackupService(
      directory: await _backupsDirectory(),
      enabled: prefs.getBool(AutoBackupService.prefKey) ?? false,
      persistEnabled: (bool value) => prefs.setBool(AutoBackupService.prefKey, value),
    );

    return AppState(
      library: content.library,
      examBank: content.examBank,
      store: store,
      savedExams: SavedExamLibrary(AutoBackupSavedExamStore(savedExamStore, backups)),
      planRepository:
          AutoBackupPlanRepository(SharedPreferencesStudyPlanRepository(prefs), backups),
      autoBackups: backups,
    );
  }

  /// `<documents>/backups`, or null when the platform cannot provide one
  /// (the backup layer then stays inert instead of failing writes).
  static Future<Directory?> _backupsDirectory() async {
    if (kIsWeb) return null;
    try {
      final documents = await getApplicationDocumentsDirectory();
      return Directory('${documents.path}/backups');
    } catch (error) {
      debugPrint('Auto-backup directory unavailable: $error');
      return null;
    }
  }
}
