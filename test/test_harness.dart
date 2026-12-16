import 'dart:convert';
import 'dart:io';

import 'package:bayan/data/local/auto_backup_service.dart';
import 'package:bayan/data/local/content_loader.dart';
import 'package:bayan/data/local/progress_store.dart';
import 'package:bayan/data/local/release_update_service.dart';
import 'package:bayan/domain/models/exam_paper.dart';
import 'package:bayan/domain/models/library.dart';
import 'package:bayan/domain/models/progress.dart';
import 'package:bayan/presentation/state/app_state.dart';
import 'package:bayan/presentation/state/exam_composer_state.dart';
import 'package:bayan/presentation/state/saved_exam_library.dart';
import 'package:bayan/presentation/state/update_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class DiskAssetBundle extends AssetBundle {
  @override
  Future<ByteData> load(String key) {
    final bytes = File(key).readAsBytesSync();
    return SynchronousFuture<ByteData>(ByteData.sublistView(bytes));
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) {
    return SynchronousFuture<String>(File(key).readAsStringSync());
  }
}

LoadedAppContent? _cachedContent;

LoadedAppContent loadTestContentSync() {
  if (_cachedContent != null) {
    return _cachedContent!;
  }
  Map<String, dynamic> readJson(String name) =>
      jsonDecode(File('assets/content/$name').readAsStringSync())
          as Map<String, dynamic>;

  final curriculumJson = readJson('curriculum.json');
  final lessonsJson = readJson('lessons.json');
  final glossaryJson = readJson('glossary.json');
  final examBankJson = readJson('exam_bank.json');
  final solutionsJson = readJson('textbook_exercise_solutions.json');
  final guidePlanJson = readJson('teacher_guide_plan.json');
  final dailySolutionsJson = readJson('daily_plan_exercise_solutions.json');

  final library = StudyLibrary(
    title: curriculumJson['title'] as String,
    subtitle: curriculumJson['subtitle'] as String,
    sections: (curriculumJson['sections'] as List<dynamic>)
        .map((e) => SectionMeta.fromJson(e as Map<String, dynamic>))
        .toList(growable: false),
    units: (curriculumJson['units'] as List<dynamic>)
        .map((e) => Unit.fromJson(e as Map<String, dynamic>))
        .toList(growable: false),
    lessons: (lessonsJson['lessons'] as List<dynamic>)
        .map((e) => GrammarLesson.fromJson(e as Map<String, dynamic>))
        .toList(growable: false),
    glossary: (glossaryJson['terms'] as List<dynamic>)
        .map((e) => GlossaryTerm.fromJson(e as Map<String, dynamic>))
        .toList(growable: false),
    exerciseSolutions: (solutionsJson['entries'] as List<dynamic>)
        .where((e) => const <String>{'answered', 'insufficient'}.contains(
              (e as Map<String, dynamic>)['status'],
            ))
        .map((e) => TextbookExerciseSolution.fromJson(e as Map<String, dynamic>))
        .toList(growable: false),
    guidePlan: TeacherGuidePlan.fromJson(guidePlanJson),
    dailyPlanExerciseSolutions:
        DailyPlanExerciseSolutions.fromJson(dailySolutionsJson),
  );

  final examBank = ExamBank.fromJson(examBankJson);
  _cachedContent = LoadedAppContent(library: library, examBank: examBank);
  return _cachedContent!;
}

Future<LoadedAppContent> loadTestContent() async => loadTestContentSync();

AppState createTestAppState({
  CurriculumPart? selectedPart = CurriculumPart.part1,
  bool onboardingCompleted = true,
  String teacherName = 'حيدر محمد الكعبي',
  String schoolName = 'متوسطة المتنبي للبنين',
  double textScale = 1.0,
  SavedExamLibrary? savedExams,
  ExamGenerationHistory? examGenerationHistory,
  bool developerInfoSeen = true,
  AutoBackupService? autoBackups,
  UpdateController? updater,
}) {
  final content = loadTestContentSync();
  final initial = StudyProgress(
    selectedPart: selectedPart,
    onboardingCompleted: onboardingCompleted,
    teacherProfile: TeacherProfile(
      teacherName: teacherName,
      schoolName: schoolName,
    ),
    textScale: textScale,
    // Flow tests interact with the shell directly; the one-time developer
    // dialog is covered by its own test with the flag off.
    developerInfoSeen: developerInfoSeen,
  );
  return AppState(
    library: content.library,
    examBank: content.examBank,
    store: MemoryProgressStore(initial),
    initialProgress: initial,
    savedExams: savedExams,
    examGenerationHistory: examGenerationHistory,
    autoBackups: autoBackups,
    updater: updater,
  );
}

/// A release source that never touches the network: it answers with [release]
/// (or throws [failure]) and records the downloads the UI requested.
class FakeReleaseSource implements ReleaseSource {
  FakeReleaseSource({
    this.release,
    this.failure,
    this.downloadFailure,
    this.totalBytes = 1024,
  });

  final Map<String, dynamic>? release;
  final UpdateException? failure;
  final UpdateException? downloadFailure;
  final int totalBytes;

  final List<String> downloadedUrls = <String>[];
  int checks = 0;

  @override
  Future<Map<String, dynamic>?> fetchLatestRelease() async {
    checks++;
    final UpdateException? error = failure;
    if (error != null) throw error;
    return release;
  }

  @override
  Future<File> download(
    String url, {
    required String fileName,
    required void Function(int received, int total) onProgress,
  }) async {
    downloadedUrls.add(url);
    final UpdateException? error = downloadFailure;
    if (error != null) throw error;
    onProgress(totalBytes ~/ 2, totalBytes);
    final Directory dir = Directory.systemTemp.createTempSync('bayan_update');
    final File file = File('${dir.path}/$fileName')
      ..writeAsBytesSync(List<int>.filled(totalBytes, 7));
    onProgress(totalBytes, totalBytes);
    return file;
  }
}

/// One release payload in the shape of `GET /releases/latest`.
Map<String, dynamic> fakeReleaseJson({
  String tag = 'bayan-v1.0.2',
  String name = 'بَيَان · 1.0.2',
  String versionCode = '3',
  String body = 'إصلاحات وتحسينات.',
  String apkName = 'bayan-android-1.0.2.apk',
  bool withApk = true,
  bool withZip = true,
}) =>
    <String, dynamic>{
      'tag_name': tag,
      'name': name,
      'body': '$body\n\n- **versionCode:** $versionCode',
      'html_url': 'https://github.com/techtouchAI/Arabic-1s/releases/tag/$tag',
      'published_at': '2026-12-10T23:23:48Z',
      'assets': <Map<String, dynamic>>[
        if (withApk)
          <String, dynamic>{
            'name': apkName,
            'browser_download_url':
                'https://github.com/techtouchAI/Arabic-1s/releases/download/$tag/$apkName',
          },
        if (withZip)
          <String, dynamic>{
            'name': 'bayan-windows-1.0.2-x64.zip',
            'browser_download_url':
                'https://github.com/techtouchAI/Arabic-1s/releases/download/$tag/bayan-windows-1.0.2-x64.zip',
          },
      ],
    };
