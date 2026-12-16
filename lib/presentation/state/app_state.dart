import 'dart:async';

import 'package:flutter/material.dart';

import '../../data/local/progress_store.dart';
import '../../data/local/saved_exam_store.dart';
import '../../data/sheet_insert_image_cache.dart';
import '../../domain/models/exam_paper.dart';
import '../../domain/models/library.dart';
import '../../domain/models/progress.dart';
import '../../domain/models/question_print_settings.dart';
import '../../domain/models/study_plan.dart';
import '../../domain/models/sheet_insert.dart';
import '../../domain/services/search_engine.dart';
import '../../domain/services/study_plan_service.dart';
import '../../data/local/auto_backup_service.dart';
import 'exam_composer_state.dart';
import 'saved_exam_library.dart';
import 'update_controller.dart';

class AppState extends ChangeNotifier {
  AppState({
    required this.library,
    required this.examBank,
    required ProgressStore store,
    StudyProgress? initialProgress,
    SavedExamLibrary? savedExams,
    StudyPlanRepository? planRepository,
    ExamGenerationHistory? examGenerationHistory,
    AutoBackupService? autoBackups,
    UpdateController? updater,
  })  : _store = store,
        _progress = initialProgress ?? store.read(),
        _planRepository =
            planRepository ?? MemoryStudyPlanRepository(),
        _autoBackups = autoBackups ?? AutoBackupService.disabled(),
        updater = updater ?? UpdateController.production(),
        searchEngine = CurriculumSearchEngine(library),
        savedExams = _resolveSavedExams(savedExams),
        examGenerationHistory = _initGenerationHistory(
          examBank: examBank,
          savedExams: savedExams,
          provided: examGenerationHistory,
        );

  static SavedExamLibrary _resolveSavedExams(SavedExamLibrary? provided) =>
      provided ?? SavedExamLibrary(MemorySavedExamStore());

  static ExamGenerationHistory _initGenerationHistory({
    required ExamBank examBank,
    required SavedExamLibrary? savedExams,
    required ExamGenerationHistory? provided,
  }) {
    final target = provided ?? ExamGenerationHistory.forBank(examBank);
    if (savedExams != null && savedExams.papers.isNotEmpty) {
      target.seedFromPapers(
        savedExams.papers.reversed.map((entry) => entry.paper),
        examBank,
      );
    }
    return target;
  }

  final StudyLibrary library;
  final ExamBank examBank;

  /// Exam papers created by the teacher, autosaved by the composer.
  final SavedExamLibrary savedExams;

  /// Cross-session / cross-screen anti-similarity memory for smart exam
  /// generation, seeded from [savedExams] so newly opened composer screens
  /// never clone previously generated or saved models.
  final ExamGenerationHistory examGenerationHistory;
  final CurriculumSearchEngine searchEngine;
  final ProgressStore _store;
  final StudyPlanRepository _planRepository;

  /// Rolling on-device snapshots of the plan and the saved papers (see
  /// [AutoBackupService]); inert until the teacher enables the toggle.
  final AutoBackupService _autoBackups;

  /// The one update check/download/install owner shared by the start-up
  /// dialog and «الإعدادات ← تحديث التطبيق».
  final UpdateController updater;

  StudyProgress _progress;
  int _selectedNavIndex = 0;

  StudyProgress get progress => _progress;
  int get selectedNavIndex => _selectedNavIndex;

  bool get needsOnboarding =>
      !_progress.onboardingCompleted || _progress.selectedPart == null;

  CurriculumPart get activePart =>
      _progress.selectedPart ?? CurriculumPart.part1;

  String get partTitle => activePart.title;

  TeacherProfile get teacherProfile => _progress.teacherProfile;
  ThemeMode get themeMode => _progress.themeMode;
  double get textScale => _progress.textScale;
  QuestionPrintFont get appFont => _progress.appFont;

  /// Units belonging to the currently active semester (`part1` or `part2`).
  List<Unit> get partUnits => library.unitsForPart(activePart);

  /// All units visible in the current context (intro + active part + orthography).
  List<Unit> get visibleUnits {
    final intro = library.unitById('intro');
    final ortho = library.unitById('orthography-expression');
    return <Unit>[
      if (intro != null) intro,
      ...partUnits,
      if (ortho != null) ortho,
    ];
  }

  List<GrammarLesson> get partLessons => library.lessonsForPart(activePart);

  List<GlossaryTerm> get partGlossary => library.glossaryForPart(activePart);

  Unit? get resumeUnit {
    final lastId = _progress.lastUnitId;
    if (lastId != null) {
      final found = library.unitById(lastId);
      if (found != null &&
          (found.part == activePart.id || found.part == 'both')) {
        return found;
      }
    }
    return partUnits.isNotEmpty ? partUnits.first : null;
  }

  void setNavIndex(int index) {
    if (_selectedNavIndex == index) {
      return;
    }
    _selectedNavIndex = index;
    notifyListeners();
  }

  void completeOnboarding({
    required CurriculumPart part,
    String teacherName = '',
    String schoolName = '',
    String directorate = 'المديرية العامة للتربية',
  }) {
    _update(
      _progress.copyWith(
        selectedPart: part,
        onboardingCompleted: true,
        teacherProfile: TeacherProfile(
          teacherName: teacherName.trim(),
          schoolName: schoolName.trim(),
          directorate: directorate.trim().isEmpty
              ? 'المديرية العامة للتربية'
              : directorate.trim(),
        ),
      ),
    );
  }

  void selectPart(CurriculumPart part) {
    _update(
      _progress.copyWith(
        selectedPart: part,
        onboardingCompleted: true,
      ),
    );
  }

  void updateTeacherProfile(TeacherProfile profile) {
    _update(_progress.copyWith(teacherProfile: profile));
  }

  void setThemeMode(ThemeMode mode) {
    _update(_progress.copyWith(themeMode: mode));
  }

  void setAppFont(QuestionPrintFont font) {
    _update(_progress.copyWith(appFont: font));
  }

  void setTextScale(double scale) {
    final clamped = scale.clamp(0.85, 1.40);
    _update(_progress.copyWith(textScale: clamped));
  }

  void adjustTextScale(double delta) {
    setTextScale(double.parse((_progress.textScale + delta).toStringAsFixed(2)));
  }

  void markUnitVisited(String unitId) {
    final updatedRead = Set<String>.from(_progress.readUnitIds)..add(unitId);
    _update(
      _progress.copyWith(
        lastUnitId: unitId,
        readUnitIds: updatedRead,
      ),
    );
  }

  bool isUnitRead(String unitId) => _progress.readUnitIds.contains(unitId);

  bool isBookmarked(String key) =>
      _progress.bookmarks.any((b) => b.key == key);

  void toggleBookmark(BookmarkItem item) {
    final list = List<BookmarkItem>.from(_progress.bookmarks);
    final idx = list.indexWhere((b) => b.key == item.key);
    if (idx >= 0) {
      list.removeAt(idx);
    } else {
      list.insert(0, item);
    }
    _update(_progress.copyWith(bookmarks: list));
  }

  void recordQuizScore({
    required String scopeLabel,
    required int correct,
    required int total,
  }) {
    final next = <QuizScore>[
      QuizScore(
        scopeLabel: scopeLabel,
        correct: correct,
        total: total,
        timestampIso: DateTime.now().toIso8601String(),
      ),
      ..._progress.quizHistory,
    ];
    _update(
      _progress.copyWith(
        quizHistory: next.take(25).toList(growable: false),
      ),
    );
  }

  Future<void> resetStudyProgress() async {
    _progress = StudyProgress(
      selectedPart: _progress.selectedPart,
      onboardingCompleted: _progress.onboardingCompleted,
      teacherProfile: _progress.teacherProfile,
      themeMode: _progress.themeMode,
      textScale: _progress.textScale,
      appFont: _progress.appFont,
      // The one-time developer dialog stays dismissed after a reset.
      developerInfoSeen: _progress.developerInfoSeen,
    );
    notifyListeners();
    await _store.write(_progress);
  }

  /// Marks the one-time developer-info dialog as dismissed and persists it.
  void markDeveloperInfoSeen() {
    if (_progress.developerInfoSeen) return;
    _update(_progress.copyWith(developerInfoSeen: true));
  }

  void _update(StudyProgress next) {
    _progress = next;
    notifyListeners();
    unawaited(_store.write(_progress));
  }

  // ---- Study plans (الخطة اليومية والخطة السنوية) ------------------------

  /// Lazy service for the daily and annual plan sheets. Built on first use
  /// so the state object stays cheap for screens that never touch plans.
  StudyPlanService get studyPlans =>
      _planService ??= StudyPlanService(
        library: library,
        repository: _planRepository,
        defaultPart: activePart,
      );

  StudyPlanService? _planService;

  /// Apply the shared font without overwriting an existing plan's stored
  /// typography. All other plan settings and content stay unchanged.
  StudyPlans get effectiveStudyPlans {
    final plans = studyPlans.plans;
    return plans.copyWith(settings: plans.settings.copyWith(font: appFont));
  }

  /// Loads the persisted plans, regenerating defaults on first run or when
  /// the stored document is unreadable.
  Future<StudyPlanService> initStudyPlans() async {
    final service = studyPlans;
    await service.load();
    // Decode any saved insert pictures once so the first composed sheet
    // already shows them instead of placeholders.
    await SheetInsertImageCache.warm(service.plans.settings.inserts);
    notifyListeners();
    return service;
  }

  /// Resets the plan content back to the generated defaults.
  Future<void> resetStudyPlans() async {
    await studyPlans.resetToDefaults(part: activePart);
    notifyListeners();
  }

  /// Regenerates the plan set, resetting daily entries to the standard
  /// sequence for [mode].
  void regeneratePlans(StudyPlanMode mode) {
    studyPlans.regenerateFor(mode, part: activePart);
    notifyListeners();
  }

  /// Rebuilds the daily sheets from the teacher's guide, keeping the annual
  /// plan and the settings.
  Future<void> regenerateDailyPlan() async {
    await studyPlans.regenerateDaily(part: activePart);
    notifyListeners();
  }

  /// Removes the daily sheets of the units outside the guide's table,
  /// keeping every other sheet as the teacher left it.
  Future<void> removeDailySheetsOutsideGuide() async {
    await studyPlans.removeSheetsOutsideGuide();
    notifyListeners();
  }

  /// Installs the official exercise solutions on the daily sheets saved
  /// before they existed, after the teacher confirms the offer. Edited
  /// sheets keep their text.
  Future<void> installDailyPlanSolutions() async {
    await studyPlans.installDailyPlanExerciseSolutions();
    notifyListeners();
  }

  /// Rebuilds the annual plan from the guide's semester table, keeping the
  /// daily sheets and the settings.
  Future<void> regenerateAnnualPlan() async {
    await studyPlans.regenerateAnnual();
    notifyListeners();
  }

  /// Switches the grammar teaching method and rebuilds the grammar sheets.
  Future<void> setGrammarMethod(GrammarTeachingMethod method) async {
    await studyPlans.setGrammarMethod(method, part: activePart);
    notifyListeners();
  }

  void updateAnnualRow(AnnualPlanRow row) {
    studyPlans.updateAnnualRow(row);
    notifyListeners();
  }

  void appendAnnualRow(AnnualPlanRow row) {
    studyPlans.appendAnnualRow(row);
    notifyListeners();
  }

  void removeAnnualRow(String id) {
    studyPlans.removeAnnualRow(id);
    notifyListeners();
  }

  void updateDailyEntry(DailyPlanEntry entry, {bool persistChange = true}) {
    studyPlans.updateDailyEntry(entry, persistChange: persistChange);
    notifyListeners();
  }

  void appendDailyEntry(DailyPlanEntry entry) {
    studyPlans.appendDailyEntry(entry);
    notifyListeners();
  }

  void removeDailyEntry(String id) {
    studyPlans.removeDailyEntry(id);
    notifyListeners();
  }

  /// Applies new sheet typography/spacing. The shared print font is an
  /// effective view (see [setAppFont]), not a migration of stored plans.
  /// Pass `persistChange: false` while a value is still being adjusted.
  void updatePlanSettings(StudyPlanSettings settings, {bool persistChange = true}) {
    final stored = studyPlans.plans.settings;
    final next = settings.copyWith(font: stored.font);
    if (next == stored && !persistChange) return;
    studyPlans.updateSettings(next, persistChange: persistChange);
    notifyListeners();
  }

  /// Persists the current plan settings (after transient slider updates).
  void commitPlanSettings() {
    final service = studyPlans;
    unawaited(service.persist(service.plans));
  }

  /// Applies a dragged/resized insert to the stored plan without writing to
  /// disk on every gesture step — the viewer calls this on each move, and
  /// [commitPlanSettings] persists once when the gesture ends.
  void updatePlanInsert(String id, int pageIndex, Rect rect,
      {bool persistChange = false}) {
    final settings = studyPlans.plans.settings;
    final inserts = [
      for (final insert in settings.inserts)
        if (insert.id == id)
          insert.copyWith(
            x: rect.left,
            y: rect.top,
            widthPt: rect.width,
            heightPt: rect.height,
            page: pageIndex,
          )
        else
          insert,
    ];
    updatePlanSettings(settings.copyWith(inserts: inserts),
        persistChange: persistChange);
  }

  /// Removes one inserted picture/shape from the sheet (persisted at once).
  void removePlanInsert(String id) {
    final settings = studyPlans.plans.settings;
    updatePlanSettings(settings.copyWith(
      inserts: <SheetInsert>[
        for (final insert in settings.inserts)
          if (insert.id != id) insert,
      ],
    ));
  }

  /// Swaps the drawing of one inserted shape (persisted at once).
  void changePlanInsertShape(String id, SheetShape shape) {
    final settings = studyPlans.plans.settings;
    updatePlanSettings(settings.copyWith(
      inserts: <SheetInsert>[
        for (final insert in settings.inserts)
          if (insert.id == id) insert.copyWith(shape: shape) else insert,
      ],
    ));
  }

  /// Whether automatic snapshots run after every committed write.
  bool get autoBackupEnabled => _autoBackups.enabled;

  /// Enables/disables the auto-backup layer and persists the choice.
  void setAutoBackupEnabled(bool value) {
    _autoBackups.enabled = value;
    final persist = _autoBackups.persistEnabled;
    if (persist != null) unawaited(persist(value));
    notifyListeners();
  }

  void toggleAnnualColumn(String columnId, bool visible) {
    studyPlans.setAnnualColumnVisible(columnId, visible);
    notifyListeners();
  }

  void toggleDailyColumn(String columnId, bool visible) {
    studyPlans.setDailyColumnVisible(columnId, visible);
    notifyListeners();
  }

  @override
  void dispose() {
    updater.dispose();
    super.dispose();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({
    super.key,
    required AppState state,
    required super.child,
  }) : super(notifier: state);

  static AppState of(BuildContext context) {
    final AppState? scope = maybeOf(context);
    assert(scope != null, 'AppScope not found');
    return scope!;
  }

  /// The [AppState] above [context], or null in a subtree that has none
  /// (a widget test that pumps one card on its own, for instance).
  static AppState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()?.notifier;
}
