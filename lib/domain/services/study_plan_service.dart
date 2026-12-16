/// Service behind the daily and annual study-plan sheets (الخطة اليومية
/// والخطة السنوية): deterministic generation, editable content, A4 print
/// and persistent storage.
///
/// The service owns three concerns that must stay coordinated:
/// - **Content**: the plan data (annual rows / daily entries / settings).
/// - **Print**: the plan content handed to [StudyPlanPdf], honouring
///   per-column visibility so the teacher keeps full control of the sheet.
/// - **Storage**: versioned JSON in SharedPreferences, with the same
///   fallback-to-regeneration behaviour used by the exam composer so the
///   app never loses the plan for a corrupt record.
library;

import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/library.dart';
import '../models/study_plan.dart';

class StudyPlanService {
  StudyPlanService({
    required StudyLibrary library,
    required StudyPlanRepository repository,
    this.defaultPart = CurriculumPart.part1,
  })  : _library = library,
        _repository = repository;

  static const String key = 'bayan.study_plans.v1';

  final StudyLibrary _library;
  final StudyPlanRepository _repository;
  final CurriculumPart defaultPart;
  StudyPlans? _plans;
  Future<void> _persistenceTail = Future<void>.value();

  bool get isLoaded => _plans != null;

  StudyPlans get plans => _plans ?? buildDefaultAnnual();

  StudyPlans? get cachedPlans => _plans;

  /// Builds the default annual plan from the curriculum library. The method
  /// is deterministic: it does not depend on unseeded randomness so CI can
  /// compare two generations.
  StudyPlans buildDefaultAnnual() => _stampGenerated(
        StudyPlans(
          annualRows: buildDefaultAnnualPlan(_library),
          dailyEntries: buildDefaultDailyPlan(
            _library,
            defaultPart,
          ),
        ),
      );

  /// Builds an editable daily sheet for each guide session of [part], in
  /// order, with the grammar sheets following [settings]' teaching method.
  /// The teacher's sheet settings are carried over unchanged.
  StudyPlans buildDefaultDaily(
    CurriculumPart part, {
    StudyPlanSettings settings = const StudyPlanSettings(),
  }) =>
      _stampGenerated(
        StudyPlans(
          annualRows: buildDefaultAnnualPlan(_library),
          dailyEntries:
              buildDefaultDailyPlan(_library, part, method: settings.grammarMethod),
          settings: settings,
        ),
      );

  /// Records that every sheet of a freshly generated plan set already holds
  /// the current generated text (exercise solutions included).
  StudyPlans _stampGenerated(StudyPlans plans) => plans.copyWith(
        dailySheetVersions: <String, int>{
          for (final entry in plans.dailyEntries)
            entry.id: StudyPlans.dailySheetVersionWithSolutions,
        },
      );

  /// Regenerates the current plan set, resetting daily entries to the
  /// standard sequence for [mode]. Sheet settings are kept.
  StudyPlans regenerateFor(StudyPlanMode mode, {CurriculumPart? part}) {
    final settings = _plans?.settings ?? const StudyPlanSettings();
    final generated = mode == StudyPlanMode.daily
        ? buildDefaultDaily(part ?? defaultPart, settings: settings)
        : buildDefaultAnnual().copyWith(settings: settings);
    _plans = generated;
    unawaited(persist(generated));
    return generated;
  }

  /// Rebuilds only the daily sheets of [part] from the guide (the annual plan
  /// and the settings are kept) and records the current daily layout.
  Future<StudyPlans> regenerateDaily({CurriculumPart? part}) async {
    final plans = _plans ?? buildDefaultAnnual();
    final generated = buildDefaultDailyPlan(
      _library,
      part ?? defaultPart,
      method: plans.settings.grammarMethod,
    );
    _plans = plans.copyWith(
      dailyEntries: generated,
      dailyLayout: StudyPlans.currentDailyLayout,
      dailySheetVersions: <String, int>{
        ...plans.dailySheetVersions,
        for (final entry in generated)
          entry.id: StudyPlans.dailySheetVersionWithSolutions,
      },
    );
    await persist(_plans!);
    return _plans!;
  }

  /// Installs the official exercise solutions on the daily sheets saved
  /// before they existed (see [StudyPlans.dailySheetVersions]); the screen
  /// calls it after the teacher confirms the offer.
  ///
  /// Guide-session sheets whose stored text is exactly the generated text —
  /// with or without solutions — are rebuilt with the solutions; sheets the
  /// teacher edited keep their text and are marked as kept. When nothing
  /// needs to change the plan is left untouched. The annual plan, the sheet
  /// settings and every teacher edit outside the rebuilt sheets are kept.
  Future<StudyPlans> installDailyPlanExerciseSolutions() async {
    final plans = _plans ?? buildDefaultAnnual();
    if (plans.dailyLayoutOutdated) {
      // A plan saved before the guide-session layout still has to be
      // regenerated first; its sheets cannot be matched reliably.
      return plans;
    }
    if (!plans.dailyEntries.any((entry) =>
        isGuideSessionEntryId(entry.id) &&
        plans.dailySheetVersions[entry.id] !=
            StudyPlans.dailySheetVersionWithSolutions &&
        plans.dailySheetVersions[entry.id] != StudyPlans.dailySheetVersionEdited)) {
      return plans;
    }

    // A saved plan may hold the sheets of either part and of any grammar
    // teaching method, so both are generated and matched before anything is
    // rebuilt. Generation is pure and cheap; the plan is compared, never
    // reinterpreted.
    final current = <String, Map<String, DailyPlanEntry>>{};
    final previous = <String, Map<String, DailyPlanEntry>>{};
    for (final part in CurriculumPart.values) {
      for (final method in GrammarTeachingMethod.values) {
        final withSolutions = <String, DailyPlanEntry>{
          for (final entry in buildDefaultDailyPlan(_library, part,
              method: method))
            entry.id: entry,
        };
        final withoutSolutions = <String, DailyPlanEntry>{
          for (final entry in buildDefaultDailyPlan(_library, part,
              method: method, includeExerciseSolutions: false))
            entry.id: entry,
        };
        current['${part.name}/${method.name}'] = withSolutions;
        previous['${part.name}/${method.name}'] = withoutSolutions;
      }
    }

    var changed = false;
    final entries = <DailyPlanEntry>[];
    final versions = Map<String, int>.from(plans.dailySheetVersions);
    for (final entry in plans.dailyEntries) {
      // Both sections decide: a sheet whose answers live in the «التمهيد»
      // (the unit opener exercises) has an unchanged «العرض», so comparing
      // only the content would treat it as already solved and keep the
      // pre-solution warm-up.
      DailyPlanEntry? matchedCurrent;
      for (final map in current.values) {
        final candidate = map[entry.id];
        if (candidate != null &&
            candidate.content == entry.content &&
            candidate.warmup == entry.warmup) {
          matchedCurrent = candidate;
          break;
        }
      }
      if (matchedCurrent != null) {
        // Already the generated text with solutions: keep the sheet (its
        // custom labels, day and date stay) and record the version.
        if (versions[entry.id] != StudyPlans.dailySheetVersionWithSolutions) {
          versions[entry.id] = StudyPlans.dailySheetVersionWithSolutions;
          changed = true;
        }
        entries.add(entry);
        continue;
      }

      DailyPlanEntry? freshReplacement;
      for (final key in current.keys) {
        final old = previous[key]?[entry.id];
        if (old != null &&
            old.content == entry.content &&
            old.warmup == entry.warmup) {
          freshReplacement = current[key]![entry.id];
          break;
        }
      }
      if (freshReplacement != null) {
        // Untouched pre-solution sheet: rebuild it with the solutions and
        // keep the teacher's day, date and completion marks.
        entries.add(freshReplacement.copyWith(
          dayLabel: entry.dayLabel,
          dateText: entry.dateText,
          done: entry.done,
        ));
        versions[entry.id] = StudyPlans.dailySheetVersionWithSolutions;
        changed = true;
        continue;
      }

      // Not generated text: the teacher edited it, so it is kept as is and
      // simply recorded as such; only a regeneration can add the answers.
      entries.add(entry);
      if (isGuideSessionEntryId(entry.id) &&
          versions[entry.id] != StudyPlans.dailySheetVersionEdited) {
        versions[entry.id] = StudyPlans.dailySheetVersionEdited;
        changed = true;
      }
    }

    if (!changed) {
      return plans;
    }
    _plans = plans.copyWith(
      dailyEntries: List<DailyPlanEntry>.unmodifiable(entries),
      dailySheetVersions: versions,
    );
    await persist(_plans!);
    return _plans!;
  }

  /// Removes the sheets of the units outside the guide's table (the
  /// introduction and the orthography reference) from saved guide-session
  /// sheets. Every other sheet keeps the teacher's edits; a day label still
  /// as generated («اليوم …» for its old position) follows the new position.
  Future<StudyPlans> removeSheetsOutsideGuide() async {
    final plans = _plans ?? buildDefaultAnnual();
    final kept = <DailyPlanEntry>[];
    for (var i = 0; i < plans.dailyEntries.length; i++) {
      final entry = plans.dailyEntries[i];
      if (isOutsideGuideEntryId(entry.id)) continue;
      kept.add(entry.dayLabel == dayLabelFor(i + 1)
          ? entry.copyWith(dayLabel: dayLabelFor(kept.length + 1))
          : entry);
    }
    _plans = plans.copyWith(dailyEntries: List<DailyPlanEntry>.unmodifiable(kept));
    await persist(_plans!);
    return _plans!;
  }

  /// Rebuilds only the annual rows from the guide's semester table (the
  /// daily sheets and the settings are kept) and records the current annual
  /// layout.
  Future<StudyPlans> regenerateAnnual() async {
    final plans = _plans ?? buildDefaultAnnual();
    _plans = plans.copyWith(
      annualRows: buildDefaultAnnualPlan(_library),
      annualLayout: StudyPlans.currentAnnualLayout,
    );
    await persist(_plans!);
    return _plans!;
  }

  /// Switches the grammar teaching method and rebuilds the grammar sheets
  /// with the guide's steps for [method]. Every other sheet, and the day and
  /// date of each grammar sheet, are kept as the teacher left them.
  Future<StudyPlans> setGrammarMethod(GrammarTeachingMethod method, {CurriculumPart? part}) async {
    final plans = _plans ?? buildDefaultAnnual();
    final settings = plans.settings.copyWith(grammarMethod: method);
    var entries = plans.dailyEntries;
    final replaced = <String, DailyPlanEntry>{};
    if (!plans.dailyLayoutOutdated) {
      replaced.addAll(<String, DailyPlanEntry>{
        for (final entry in buildDefaultDailyPlan(_library, part ?? defaultPart, method: method))
          if (isGuideGrammarEntryId(entry.id)) entry.id: entry,
      });
      entries = <DailyPlanEntry>[
        for (final entry in plans.dailyEntries)
          if (replaced[entry.id] case final DailyPlanEntry fresh)
            fresh.copyWith(dayLabel: entry.dayLabel, dateText: entry.dateText, done: entry.done)
          else
            entry,
      ];
    }
    // Rebuilt grammar sheets hold the generated text with solutions again.
    final versions = Map<String, int>.from(plans.dailySheetVersions);
    for (final id in replaced.keys) {
      versions[id] = StudyPlans.dailySheetVersionWithSolutions;
    }
    _plans = plans.copyWith(
      settings: settings,
      dailyEntries: List<DailyPlanEntry>.unmodifiable(entries),
      dailySheetVersions: versions,
    );
    await persist(_plans!);
    return _plans!;
  }

  Future<StudyPlans> load({String? rawJson}) async {
    final decoded = rawJson ?? await _repository.loadString(key);
    if (decoded == null || decoded.trim().isEmpty) {
      _plans = buildDefaultAnnual();
      await persist(_plans!);
      return _plans!;
    }

    Map<String, dynamic> json;
    try {
      final parsed = jsonDecode(decoded);
      if (parsed is Map<String, dynamic>) {
        json = parsed;
      } else {
        throw const FormatException('study plan document must be a map');
      }
    } catch (_) {
      _plans = buildDefaultAnnual();
      await persist(_plans!);
      return _plans!;
    }

    final loaded = StudyPlans.fromJson(json).sanitize(_library, defaultPart: defaultPart);
    _plans = loaded;
    return loaded;
  }

  /// Queue immutable snapshots so a slower earlier write cannot overwrite a
  /// newer edit. A failure is propagated to its caller without blocking later writes.
  Future<bool> persist(StudyPlans plans) {
    final snapshot = jsonEncode(plans.toJson());
    final result = _persistenceTail.then((_) => _repository.setString(key, snapshot));
    _persistenceTail = result.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return result;
  }

  /// Restores a backup document produced by [exportBackupJson], ignoring the
  /// envelope and reusing the same sanitize/load path as a normal load.
  Future<StudyPlans> restoreFromBackup(String backupJson) async {
    Map<String, dynamic> json;
    try {
      final parsed = jsonDecode(backupJson);
      if (parsed is Map<String, dynamic> &&
          parsed['plans'] is Map<String, dynamic>) {
        json = parsed['plans'] as Map<String, dynamic>;
      } else if (parsed is Map<String, dynamic>) {
        json = parsed;
      } else {
        throw const FormatException('plan backup must be a map');
      }
    } catch (_) {
      return load();
    }

    final restored = StudyPlans.fromJson(json).sanitize(_library, defaultPart: defaultPart);
    _plans = restored;
    await persist(restored);
    return restored;
  }

  /// Serializes the plan set as a human-readable backup document.
  String exportBackupJson() =>
      jsonEncode(<String, dynamic>{'version': 1, 'plans': plans.toJson()});

  // ---- Edit operations ---------------------------------------------------

  void updateAnnualRow(AnnualPlanRow row) {
    final plans = _plans ?? buildDefaultAnnual();
    _plans = plans.copyWith(
      annualRows: plans.annualRows
          .map((r) => r.id == row.id ? row : r)
          .toList(growable: false),
    );
    unawaited(persist(_plans!));
  }

  void appendAnnualRow(AnnualPlanRow row) {
    final plans = _plans ?? buildDefaultAnnual();
    _plans = plans.copyWith(
      annualRows: <AnnualPlanRow>[...plans.annualRows, row],
    );
    unawaited(persist(_plans!));
  }

  void removeAnnualRow(String id) {
    final plans = _plans ?? buildDefaultAnnual();
    _plans = plans.copyWith(
      annualRows: plans.annualRows
          .where((r) => r.id != id)
          .toList(growable: false),
    );
    unawaited(persist(_plans!));
  }

  void updateDailyEntry(DailyPlanEntry entry, {bool persistChange = true}) {
    final plans = _plans ?? buildDefaultAnnual();
    var textChanged = false;
    for (final existing in plans.dailyEntries) {
      if (existing.id == entry.id) {
        textChanged = existing.content != entry.content;
        break;
      }
    }
    final versions = Map<String, int>.from(plans.dailySheetVersions);
    if (textChanged &&
        versions[entry.id] == StudyPlans.dailySheetVersionWithSolutions) {
      // The sheet no longer holds the generated text with solutions: record
      // it as the teacher's own text so no automatic pass touches it again.
      versions[entry.id] = StudyPlans.dailySheetVersionEdited;
    }
    _plans = plans.copyWith(
      dailyEntries: plans.dailyEntries
          .map((e) => e.id == entry.id ? entry : e)
          .toList(growable: false),
      dailySheetVersions: versions,
    );
    if (persistChange) unawaited(persist(_plans!));
  }

  void appendDailyEntry(DailyPlanEntry entry) {
    final plans = _plans ?? buildDefaultAnnual();
    _plans = plans.copyWith(
      dailyEntries: <DailyPlanEntry>[...plans.dailyEntries, entry],
    );
    unawaited(persist(_plans!));
  }

  void removeDailyEntry(String id) {
    final plans = _plans ?? buildDefaultAnnual();
    _plans = plans.copyWith(
      dailyEntries: plans.dailyEntries
          .where((e) => e.id != id)
          .toList(growable: false),
    );
    unawaited(persist(_plans!));
  }

  /// Replaces the sheet settings. Pass `persistChange: false` for transient
  /// values (a slider being dragged) and persist once the change settles.
  void updateSettings(StudyPlanSettings settings, {bool persistChange = true}) {
    final plans = _plans ?? buildDefaultAnnual();
    _plans = plans.copyWith(settings: settings);
    if (persistChange) unawaited(persist(_plans!));
  }

  void setAnnualColumnVisible(String columnId, bool visible) {
    final plans = _plans ?? buildDefaultAnnual();
    final columns = plans.settings.visibleAnnualColumns.toSet()
      ..remove(columnId);
    if (visible) {
      columns.add(columnId);
    }
    _plans = plans.copyWith(
      settings: plans.settings.copyWith(visibleAnnualColumns: columns),
    );
    unawaited(persist(_plans!));
  }

  void setDailyColumnVisible(String columnId, bool visible) {
    final plans = _plans ?? buildDefaultAnnual();
    final columns = plans.settings.visibleDailyColumns.toSet()
      ..remove(columnId);
    if (visible) {
      columns.add(columnId);
    }
    _plans = plans.copyWith(
      settings: plans.settings.copyWith(visibleDailyColumns: columns),
    );
    unawaited(persist(_plans!));
  }

  /// Replaces the plan content with the generated defaults; the sheet
  /// settings (fonts, columns, grammar method) are kept.
  Future<void> resetToDefaults({CurriculumPart? part}) async {
    // Inserted pictures/shapes live on the sheets, so a reset drops them
    // with the rest of the plan content. Preference settings (grammar
    // method, frame, margins, typography) are kept — they are choices,
    // not content.
    final settings = (_plans?.settings ?? const StudyPlanSettings())
        .copyWith(inserts: const []);
    _plans = part == null
        ? buildDefaultAnnual().copyWith(settings: settings)
        : buildDefaultDaily(part, settings: settings);
    await persist(_plans!);
  }
}

/// Versioned persistence for the study plans. Mirrors the saved-exam
/// repository contract: a JSON envelope plus a corrupt-data fallback.
abstract class StudyPlanRepository {
  Future<String?> loadString(String key);
  Future<bool> setString(String key, String value);
}

class SharedPreferencesStudyPlanRepository implements StudyPlanRepository {
  SharedPreferencesStudyPlanRepository(this._preferred);

  final SharedPreferences _preferred;

  @override
  Future<String?> loadString(String key) async =>
      _preferred.getString(key);

  @override
  Future<bool> setString(String key, String value) =>
      _preferred.setString(key, value);
}

/// In-memory repository used by widget/unit tests and as a safe fallback
/// when no SharedPreferences instance is available.
class MemoryStudyPlanRepository implements StudyPlanRepository {
  MemoryStudyPlanRepository({String? initial}) {
    if (initial != null) {
      _data[StudyPlanService.key] = initial;
    }
  }

  final Map<String, String> _data = <String, String>{};

  @override
  Future<String?> loadString(String key) async => _data[key];

  @override
  Future<bool> setString(String key, String value) async {
    _data[key] = value;
    return true;
  }
}
