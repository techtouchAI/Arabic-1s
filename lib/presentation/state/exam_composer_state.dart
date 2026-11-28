import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../domain/models/exam_paper.dart';
import '../../domain/models/library.dart';
import '../../domain/models/progress.dart';
import '../../domain/services/exam_bank_picker.dart';

/// Mutable controller for composing, customizing, and exporting official
/// First Intermediate Arabic Word (`.docx`) exam papers.
class ExamComposerController extends ChangeNotifier {
  /// Starts from [initialPaper] when reopening a saved paper, otherwise smart-
  /// generates a fresh balanced exam paper for [activePart] personalised with
  /// [teacherProfile].
  ExamComposerController({
    required this.examBank,
    required TeacherProfile teacherProfile,
    required CurriculumPart activePart,
    ArabicExamPaper? initialPaper,
    Random? random,
  }) : _rng = random ?? Random() {
    _paper = initialPaper ?? _initialPaper(teacherProfile, activePart);
    _hasPaper = true;
  }

  final ExamBank examBank;
  final Random _rng;
  late ArabicExamPaper _paper;
  bool _hasPaper = false;

  final Set<String> _recentCompositionIds = <String>{};
  final Set<String> _recentGrammarIds = <String>{};
  final Set<String> _recentOrthographyIds = <String>{};

  ArabicExamPaper get paper => _paper;

  static String _examTitleForScope(String scope) => scope == 'part1'
      ? 'أسئلة امتحان نصف السنة'
      : scope == 'part2'
          ? 'أسئلة امتحان الفصل الثاني'
          : 'أسئلة امتحان نهاية السنة';

  static String _roundForScope(String scope) => scope == 'part1'
      ? 'نصف السنة'
      : scope == 'part2'
          ? 'الفصل الثاني'
          : 'الدور الأول';

  ArabicExamPaper _initialPaper(
    TeacherProfile profile,
    CurriculumPart activePart,
  ) {
    final scope = activePart == CurriculumPart.part1 ? 'part1' : 'part2';
    return _buildSmartGeneratedPaper(
      scope: scope,
      baseHeader: ExamHeader(
        directorateLine: profile.directorate.trim().isEmpty
            ? 'المديرية العامة للتربية'
            : profile.directorate,
        schoolName: profile.schoolName.trim().isEmpty
            ? 'متوسطة ........ للبنين'
            : profile.schoolName,
        examTitleLine: _examTitleForScope(scope),
        roundLine: _roundForScope(scope),
        teacherName: profile.teacherName,
      ),
      typography: const ExamTypography(),
    );
  }

  /// Loads one of the 4 verbatim official Word templates (`الدور الأول`,
  /// `الدور الثاني`, `الدور الأول 2025`, `الدور الثاني 2025`), preserving the
  /// teacher's school, directorate, and signature.
  void loadOfficialTemplate(OfficialExamTemplate template) {
    final currentH = _paper.header;
    final templatePaper = template.toExamPaper(
      schoolName: currentH.schoolName,
      directorate: currentH.directorateLine,
      teacherName: currentH.teacherName,
    );
    _paper = templatePaper.copyWith(
      header: templatePaper.header.copyWith(
        administrationLine: currentH.administrationLine,
        showAdditionalHeaderLines: currentH.showAdditionalHeaderLines,
        studentNameLabel: currentH.studentNameLabel,
        studentNumberLabel: currentH.studentNumberLabel,
        includeStudentFields: currentH.includeStudentFields,
        countryLine: currentH.countryLine,
        ministryLine: currentH.ministryLine,
        directorateLine: currentH.directorateLine,
        schoolName: currentH.schoolName,
        subjectLine: currentH.subjectLine,
        gradeLine: currentH.gradeLine,
        examDate: currentH.examDate,
        noteLine: currentH.noteLine,
        closingWish: currentH.closingWish,
        teacherTitle: currentH.teacherTitle,
        teacherName: currentH.teacherName,
      ),
      typography: _paper.typography,
    );
    notifyListeners();
  }

  /// Auto-generates a balanced 80-mark (`30 + 35 + 15`) official paper from
  /// `exam_bank.json` for `'part1'` (نصف السنة), `'part2'` (الفصل الثاني), or
  /// `'both'` (نهاية السنة شامل).
  void generateBalancedExam({required String scope}) {
    _paper = _buildSmartGeneratedPaper(
      scope: scope,
      baseHeader: _paper.header.copyWith(
        examTitleLine: _examTitleForScope(scope),
        roundLine: _roundForScope(scope),
      ),
      typography: _paper.typography,
    );
    notifyListeners();
  }

  static Set<String> _collectSectionTexts(ExamQuestionSection section) {
    final texts = <String>{};
    for (final q in section.questions) {
      for (final b in q.branches) {
        if (b.items.isEmpty) {
          texts.add(b.prompt.trim());
        } else {
          for (final item in b.items) {
            texts.add(item.trim());
          }
        }
      }
    }
    return texts;
  }

  static String _orthoSignature(String prompt, List<String> items) =>
      '${prompt.trim()}||${items.map((e) => e.trim()).join('|')}';

  static Set<String> _collectOrthographySignatures(ExamQuestionSection section) {
    final signatures = <String>{};
    for (final q in section.questions) {
      for (final b in q.branches) {
        signatures.add(_orthoSignature(b.prompt, b.items));
      }
    }
    return signatures;
  }

  List<T> _orderByUnitDiversity<T>(
    List<T> items,
    String Function(T) unitOf,
  ) {
    if (items.length <= 1) {
      return List<T>.of(items);
    }
    final shuffled = List<T>.of(items)..shuffle(_rng);
    final buckets = <String, List<T>>{};
    var generalIdx = 0;
    for (final item in shuffled) {
      final unit = unitOf(item);
      final key = unit.isEmpty ? '__general_${generalIdx++}' : unit;
      (buckets[key] ??= <T>[]).add(item);
    }
    final keys = buckets.keys.toList(growable: false)..shuffle(_rng);
    final ordered = <T>[];
    var progressed = true;
    while (progressed) {
      progressed = false;
      for (final key in keys) {
        final bucket = buckets[key]!;
        if (bucket.isNotEmpty) {
          ordered.add(bucket.removeAt(0));
          progressed = true;
        }
      }
    }
    return ordered;
  }

  List<T> _pickFromSinglePool<T>({
    required List<T> pool,
    required int count,
    required String Function(T) idOf,
    required String Function(T) unitOf,
    required bool Function(T) isCurrentPaperItem,
    required bool Function(T) isUsedInThisPaper,
    required Set<String> recentIds,
  }) {
    if (count <= 0 || pool.isEmpty) {
      return <T>[];
    }
    final available =
        pool.where((item) => !isUsedInThisPaper(item)).toList(growable: false);
    if (available.isEmpty) {
      return <T>[];
    }

    final fresh = available
        .where(
          (item) => !isCurrentPaperItem(item) && !recentIds.contains(idOf(item)),
        )
        .toList(growable: false);
    final seenNotCurrent = available
        .where(
          (item) => !isCurrentPaperItem(item) && recentIds.contains(idOf(item)),
        )
        .toList(growable: false);
    final currentOnly =
        available.where(isCurrentPaperItem).toList(growable: false);

    if (fresh.length < count && seenNotCurrent.isNotEmpty) {
      for (final item in pool) {
        recentIds.remove(idOf(item));
      }
    }

    final orderedCandidates = <T>[
      ..._orderByUnitDiversity(fresh, unitOf),
      ..._orderByUnitDiversity(seenNotCurrent, unitOf),
      ..._orderByUnitDiversity(currentOnly, unitOf),
    ];

    final picked = orderedCandidates.take(count).toList(growable: false);
    for (final item in picked) {
      recentIds.add(idOf(item));
    }
    return picked;
  }

  List<T> _pickSmartItems<T>({
    required List<T> pool,
    required int count,
    required String scope,
    required String Function(T) idOf,
    required String Function(T) partOf,
    required String Function(T) unitOf,
    required bool Function(T) isCurrentPaperItem,
    required bool Function(T) isUsedInThisPaper,
    required Set<String> recentIds,
  }) {
    if (count <= 0 || pool.isEmpty) {
      return <T>[];
    }
    if (scope == 'both' && count >= 2) {
      final p1 =
          pool.where((item) => partOf(item) == 'part1').toList(growable: false);
      final p2 =
          pool.where((item) => partOf(item) == 'part2').toList(growable: false);
      if (p1.isNotEmpty && p2.isNotEmpty) {
        final extraToP1 = count.isOdd && _rng.nextBool();
        final targetP1 = (count ~/ 2) + (extraToP1 ? 1 : 0);
        final targetP2 = count - targetP1;

        final pickedP1 = _pickFromSinglePool<T>(
          pool: p1,
          count: targetP1,
          idOf: idOf,
          unitOf: unitOf,
          isCurrentPaperItem: isCurrentPaperItem,
          isUsedInThisPaper: isUsedInThisPaper,
          recentIds: recentIds,
        );
        final chosenIds = pickedP1.map(idOf).toSet();
        final pickedP2 = _pickFromSinglePool<T>(
          pool: p2,
          count: targetP2,
          idOf: idOf,
          unitOf: unitOf,
          isCurrentPaperItem: isCurrentPaperItem,
          isUsedInThisPaper: (item) =>
              isUsedInThisPaper(item) || chosenIds.contains(idOf(item)),
          recentIds: recentIds,
        );
        final combined = <T>[...pickedP1, ...pickedP2];
        if (combined.length < count) {
          final usedIds = combined.map(idOf).toSet();
          final topUp = _pickFromSinglePool<T>(
            pool: pool,
            count: count - combined.length,
            idOf: idOf,
            unitOf: unitOf,
            isCurrentPaperItem: isCurrentPaperItem,
            isUsedInThisPaper: (item) =>
                isUsedInThisPaper(item) || usedIds.contains(idOf(item)),
            recentIds: recentIds,
          );
          combined.addAll(topUp);
        }
        combined.shuffle(_rng);
        return combined;
      }
    }
    return _pickFromSinglePool<T>(
      pool: pool,
      count: count,
      idOf: idOf,
      unitOf: unitOf,
      isCurrentPaperItem: isCurrentPaperItem,
      isUsedInThisPaper: isUsedInThisPaper,
      recentIds: recentIds,
    );
  }

  ArabicExamPaper _buildSmartGeneratedPaper({
    required String scope,
    required ExamHeader baseHeader,
    required ExamTypography typography,
  }) {
    bool matchPart(String p) => scope == 'both' || p == scope;

    final previousPaper = _hasPaper ? _paper : null;
    final prevCompTexts = previousPaper == null
        ? const <String>{}
        : previousPaper.composition.topics.map((t) => t.trim()).toSet();
    final prevGrammarTexts = previousPaper == null
        ? const <String>{}
        : _collectSectionTexts(previousPaper.grammar);
    final prevOrthoSignatures = previousPaper == null
        ? const <String>{}
        : _collectOrthographySignatures(previousPaper.orthography);

    // 1. Composition (2 prompts, 30 marks)
    final compPool = examBank.compositionTopics
        .where((c) => matchPart(c.part))
        .toList(growable: false);
    final effectiveComp =
        compPool.isNotEmpty ? compPool : examBank.compositionTopics;
    final usedCompTexts = <String>{};
    final chosenComp = _pickSmartItems<CompositionBankItem>(
      pool: effectiveComp,
      count: 2,
      scope: scope,
      idOf: (c) => c.id,
      partOf: (c) => c.part,
      unitOf: (c) => c.unitId,
      isCurrentPaperItem: (c) => prevCompTexts.contains(c.text.trim()),
      isUsedInThisPaper: (c) => usedCompTexts.contains(c.text.trim()),
      recentIds: _recentCompositionIds,
    ).map((c) {
      usedCompTexts.add(c.text.trim());
      return c.text;
    }).toList(growable: false);

    // 2. Grammar pool (3 questions = 35 marks)
    final gPool = examBank.grammarItems
        .where((g) => matchPart(g.part))
        .toList(growable: false);
    final effectiveG = gPool.isNotEmpty ? gPool : examBank.grammarItems;
    final usedGrammarTexts = <String>{};

    List<String> byStyle(String style, int count) {
      final matching =
          effectiveG.where((g) => g.style == style).toList(growable: false);
      final src = matching.length >= count ? matching : effectiveG;
      final picked = _pickSmartItems<GrammarBankItem>(
        pool: src,
        count: count,
        scope: scope,
        idOf: (g) => g.id,
        partOf: (g) => g.part,
        unitOf: (g) => g.unitId,
        isCurrentPaperItem: (g) => prevGrammarTexts.contains(g.text.trim()),
        isUsedInThisPaper: (g) => usedGrammarTexts.contains(g.text.trim()),
        recentIds: _recentGrammarIds,
      );
      for (final item in picked) {
        usedGrammarTexts.add(item.text.trim());
      }
      return picked.map((g) => g.text).toList(growable: false);
    }

    // 3. Orthography pool (15 marks)
    final oPool = examBank.orthographyItems
        .where((o) => matchPart(o.part))
        .toList(growable: false);
    final effectiveO = oPool.isNotEmpty ? oPool : examBank.orthographyItems;
    final usedOrthoSignatures = <String>{};
    final chosenOrthoParts = <String>{};

    // Use the source papers as structural blueprints so section order, branch
    // count, layouts, and degree distribution match official exam structure.
    final blueprints = examBank.officialTemplates
        .where((t) => t.part == (scope == 'part1' ? 'part1' : 'part2'))
        .toList(growable: false);
    if (blueprints.isNotEmpty) {
      final blueprint = blueprints[_rng.nextInt(blueprints.length)];
      ExamQuestionSection generateSection(bool grammar) {
        final base = grammar ? blueprint.grammar : blueprint.orthography;
        return base.withQuestions(<ExamQuestionBlock>[
          for (var qi = 0; qi < base.questions.length; qi++)
            base.questions[qi].copyWith(branches: <ExamBranch>[
              for (var bi = 0; bi < base.questions[qi].branches.length; bi++)
                grammar
                    ? _generateBlueprintBranch(
                        base: base.questions[qi].branches[bi],
                        sources: blueprints.map((t) => t.grammar),
                        questionIndex: qi,
                        branchIndex: bi,
                        bank: effectiveG,
                        scope: scope,
                        prevGrammarTexts: prevGrammarTexts,
                        usedGrammarTexts: usedGrammarTexts,
                      )
                    : _generateOrthographyBlueprintBranch(
                        base: base.questions[qi].branches[bi],
                        sources: blueprints.map((t) => t.orthography),
                        questionIndex: qi,
                        branchIndex: bi,
                        bank: effectiveO,
                        scope: scope,
                        prevOrthoSignatures: prevOrthoSignatures,
                        usedOrthoSignatures: usedOrthoSignatures,
                        chosenOrthoParts: chosenOrthoParts,
                      ),
            ]),
        ]);
      }

      return ArabicExamPaper(
        header: baseHeader,
        composition: blueprint.composition.copyWith(topics: chosenComp),
        grammar: generateSection(true),
        orthography: generateSection(false),
        typography: typography,
      );
    }

    // Backwards-compatible fallback for custom banks without official sources.
    final grammarSection = ExamQuestionSection(
      degree: 35,
      questions: <ExamQuestionBlock>[
        ExamQuestionBlock(
          number: 1,
          branches: <ExamBranch>[
            ExamBranch(
              branch: 'أ',
              prompt: 'أجب عن أربعة فقط مما يأتي :',
              degree: 8,
              items: byStyle('apply', 5),
            ),
            ExamBranch(
              branch: 'ب',
              prompt: 'ما الفرق بين كل تعبيرين تحتهما خط لثلاث فقط مما يأتي :',
              degree: 7,
              items: byStyle('difference', 4),
            ),
          ],
        ),
        ExamQuestionBlock(
          number: 2,
          branches: <ExamBranch>[
            ExamBranch(
              branch: 'أ',
              prompt: 'أعرب ما تحته خط لخمس فقط مما يأتي :',
              degree: 5,
              items: byStyle('irab', 6),
            ),
            ExamBranch(
              branch: 'ب',
              prompt: 'اختر الإجابة الصحيحة من بين الأقواس لخمس فقط :',
              degree: 5,
              items: byStyle('mcq', 6),
            ),
          ],
        ),
        ExamQuestionBlock(
          number: 3,
          branches: <ExamBranch>[
            ExamBranch(
              branch: '',
              prompt: 'أجب عما يأتي لخمس فقط :',
              degree: 10,
              items: scope == 'part1'
                  ? byStyle('ishara', 6)
                  : scope == 'part2'
                      ? byStyle('extract', 6)
                      : <String>[
                          ...byStyle('extract', 3),
                          ...byStyle('ishara', 3),
                        ],
            ),
          ],
        ),
      ],
    );

    // Orthography fallback (1 question, 3 branches = 5 + 5 + 5 = 15 marks)
    final chosenOrtho = _pickSmartItems<OrthographyBankItem>(
      pool: effectiveO.length >= 3 ? effectiveO : examBank.orthographyItems,
      count: 3,
      scope: scope,
      idOf: (o) => o.id,
      partOf: (o) => o.part,
      unitOf: (o) => o.unitId,
      isCurrentPaperItem: (o) =>
          prevOrthoSignatures.contains(_orthoSignature(o.prompt, o.items)),
      isUsedInThisPaper: (o) =>
          usedOrthoSignatures.contains(_orthoSignature(o.prompt, o.items)),
      recentIds: _recentOrthographyIds,
    );
    const branchLetters = <String>['أ', 'ب', 'ج'];
    final orthoBranches = <ExamBranch>[];
    for (var i = 0; i < chosenOrtho.length; i++) {
      final item = chosenOrtho[i];
      usedOrthoSignatures.add(_orthoSignature(item.prompt, item.items));
      orthoBranches.add(
        ExamBranch(
          branch: branchLetters[i],
          prompt: item.prompt,
          degree: 5,
          items: item.items,
          itemLayout: item.itemLayout,
        ),
      );
    }

    return ArabicExamPaper(
      header: baseHeader,
      composition: ExamCompositionSection(
        degree: 30,
        prompt: 'اكتب في أحد الموضوعين الآتيين :',
        topics: chosenComp,
      ),
      grammar: grammarSection.withQuestions(grammarSection.questions),
      orthography: const ExamQuestionSection(
        degree: 15,
        questions: <ExamQuestionBlock>[],
      ).withQuestions(<ExamQuestionBlock>[
        ExamQuestionBlock(number: 1, branches: orthoBranches),
      ]),
      typography: typography,
    );
  }

  ExamBranch _generateBlueprintBranch({
    required ExamBranch base,
    required Iterable<ExamQuestionSection> sources,
    required int questionIndex,
    required int branchIndex,
    required List<GrammarBankItem> bank,
    required String scope,
    required Set<String> prevGrammarTexts,
    required Set<String> usedGrammarTexts,
  }) {
    final candidates = <ExamBranch>[];
    for (final section in sources) {
      if (questionIndex >= section.questions.length) continue;
      final branches = section.questions[questionIndex].branches;
      if (branchIndex >= branches.length) continue;
      final branch = branches[branchIndex];
      if (branch.degree == base.degree &&
          branch.itemLayout == base.itemLayout &&
          branch.items.length == base.items.length) {
        candidates.add(branch);
      }
    }
    final selected = candidates.isEmpty
        ? base
        : candidates[_rng.nextInt(candidates.length)];
    final style = ExamBankPicker.inferGrammarStyle(selected.prompt);
    if (style == null && selected.itemLayout == ExamItemLayout.prose) {
      return selected;
    }
    final effectiveStyle = style ?? 'apply';
    final matching = bank
        .where((item) => item.style == effectiveStyle)
        .toList(growable: false);

    // Prose branch whose question text lives directly in `prompt` (e.g.
    // `الأفعال الخمسة`: `items` is empty, `prompt` holds the full question).
    if (selected.items.isEmpty) {
      if (matching.isEmpty) {
        return selected;
      }
      final picked = _pickSmartItems<GrammarBankItem>(
        pool: matching,
        count: 1,
        scope: scope,
        idOf: (g) => g.id,
        partOf: (g) => g.part,
        unitOf: (g) => g.unitId,
        isCurrentPaperItem: (g) => prevGrammarTexts.contains(g.text.trim()),
        isUsedInThisPaper: (g) => usedGrammarTexts.contains(g.text.trim()),
        recentIds: _recentGrammarIds,
      );
      if (picked.isEmpty) {
        return selected;
      }
      final chosen = picked.single;
      usedGrammarTexts.add(chosen.text.trim());
      return selected.copyWith(
        prompt: chosen.text,
        items: const <String>[],
      );
    }

    if (matching.length < selected.items.length) {
      return selected;
    }
    final picked = _pickSmartItems<GrammarBankItem>(
      pool: matching,
      count: selected.items.length,
      scope: scope,
      idOf: (g) => g.id,
      partOf: (g) => g.part,
      unitOf: (g) => g.unitId,
      isCurrentPaperItem: (g) => prevGrammarTexts.contains(g.text.trim()),
      isUsedInThisPaper: (g) => usedGrammarTexts.contains(g.text.trim()),
      recentIds: _recentGrammarIds,
    );
    if (picked.length < selected.items.length) {
      return selected;
    }
    for (final item in picked) {
      usedGrammarTexts.add(item.text.trim());
    }
    return selected.copyWith(
      items: picked.map((e) => e.text).toList(growable: false),
    );
  }

  ExamBranch _generateOrthographyBlueprintBranch({
    required ExamBranch base,
    required Iterable<ExamQuestionSection> sources,
    required int questionIndex,
    required int branchIndex,
    required List<OrthographyBankItem> bank,
    required String scope,
    required Set<String> prevOrthoSignatures,
    required Set<String> usedOrthoSignatures,
    required Set<String> chosenOrthoParts,
  }) {
    final candidates = <ExamBranch>[];
    for (final section in sources) {
      if (questionIndex >= section.questions.length) continue;
      final branches = section.questions[questionIndex].branches;
      if (branchIndex >= branches.length) continue;
      final branch = branches[branchIndex];
      if (branch.degree == base.degree) {
        candidates.add(branch);
      }
    }
    final selected = candidates.isEmpty
        ? base
        : candidates[_rng.nextInt(candidates.length)];

    bool matchesShape(OrthographyBankItem item, {required bool checkDegree}) =>
        item.itemLayout == selected.itemLayout &&
        item.items.length == selected.items.length &&
        (!checkDegree || item.defaultDegree == selected.degree);

    var matching = bank
        .where((item) => matchesShape(item, checkDegree: true))
        .toList(growable: false);
    if (matching.isEmpty) {
      matching = bank
          .where((item) => matchesShape(item, checkDegree: false))
          .toList(growable: false);
    }
    if (matching.isEmpty) {
      return selected;
    }

    // In comprehensive (`both`) mode, ensure both Part 1 and Part 2
    // orthography lessons are represented across the 3 branches.
    var candidatePool = matching;
    if (scope == 'both' && chosenOrthoParts.length == 1) {
      final missingPart =
          chosenOrthoParts.contains('part1') ? 'part2' : 'part1';
      final oppositePool = matching
          .where((item) => item.part == missingPart)
          .toList(growable: false);
      if (oppositePool.isNotEmpty) {
        candidatePool = oppositePool;
      }
    }

    final picked = _pickFromSinglePool<OrthographyBankItem>(
      pool: candidatePool,
      count: 1,
      idOf: (o) => o.id,
      unitOf: (o) => o.unitId,
      isCurrentPaperItem: (o) =>
          prevOrthoSignatures.contains(_orthoSignature(o.prompt, o.items)),
      isUsedInThisPaper: (o) =>
          usedOrthoSignatures.contains(_orthoSignature(o.prompt, o.items)),
      recentIds: _recentOrthographyIds,
    );
    if (picked.isEmpty) {
      return selected;
    }
    final chosen = picked.single;
    usedOrthoSignatures.add(_orthoSignature(chosen.prompt, chosen.items));
    chosenOrthoParts.add(chosen.part);
    return selected.copyWith(
      prompt: chosen.prompt,
      items: List<String>.from(chosen.items),
      itemLayout: chosen.itemLayout,
    );
  }

  void _replaceSectionQuestions({
    required bool isGrammar,
    required List<ExamQuestionBlock> questions,
  }) {
    final section = isGrammar ? _paper.grammar : _paper.orthography;
    final nextSection = section.withQuestions(questions);
    _paper = isGrammar
        ? _paper.copyWith(grammar: nextSection)
        : _paper.copyWith(orthography: nextSection);
    notifyListeners();
  }

  static List<ExamBranch> _reletterBranches(List<ExamBranch> branches) {
    if (branches.isEmpty) {
      return branches;
    }
    if (branches.length == 1) {
      return <ExamBranch>[branches.first.copyWith(branch: '')];
    }
    const letters = <String>['أ', 'ب', 'ج', 'د', 'هـ', 'و'];
    return <ExamBranch>[
      for (var i = 0; i < branches.length; i++)
        branches[i].copyWith(
          branch: i < letters.length ? letters[i] : '${i + 1}',
        ),
    ];
  }

  void updateHeader(ExamHeader header) {
    _paper = _paper.copyWith(header: header);
    notifyListeners();
  }

  void updateTypography(ExamTypography typography) {
    _paper = _paper.copyWith(typography: typography);
    notifyListeners();
  }

  void updateComposition(ExamCompositionSection composition) {
    _paper = _paper.copyWith(composition: composition);
    notifyListeners();
  }

  void updateGrammarDegree(int degree) {
    _paper = _paper.copyWith(grammar: _paper.grammar.copyWith(degree: degree));
    notifyListeners();
  }

  void updateOrthographyDegree(int degree) {
    _paper = _paper.copyWith(
      orthography: _paper.orthography.copyWith(degree: degree),
    );
    notifyListeners();
  }

  void updateBranch({
    required bool isGrammar,
    required int questionIndex,
    required int branchIndex,
    required ExamBranch updated,
  }) {
    final section = isGrammar ? _paper.grammar : _paper.orthography;
    final questions = List<ExamQuestionBlock>.from(section.questions);
    final q = questions[questionIndex];
    final branches = List<ExamBranch>.from(q.branches);
    branches[branchIndex] = updated;
    questions[questionIndex] = q.copyWith(branches: branches);
    _replaceSectionQuestions(isGrammar: isGrammar, questions: questions);
  }

  void addQuestionBlock({required bool isGrammar}) {
    final section = isGrammar ? _paper.grammar : _paper.orthography;
    final questions = List<ExamQuestionBlock>.from(section.questions);
    questions.add(
      ExamQuestionBlock(
        number: questions.length + 1,
        branches: const <ExamBranch>[
          ExamBranch(
            branch: '',
            prompt: 'أجب عما يأتي :',
            degree: 5,
            items: <String>['النقطة الأولى'],
          ),
        ],
      ),
    );
    _replaceSectionQuestions(isGrammar: isGrammar, questions: questions);
  }

  void removeQuestionBlock({
    required bool isGrammar,
    required int questionIndex,
  }) {
    final section = isGrammar ? _paper.grammar : _paper.orthography;
    if (section.questions.length <= 1) {
      return;
    }
    final questions = List<ExamQuestionBlock>.from(section.questions)
      ..removeAt(questionIndex);
    for (var i = 0; i < questions.length; i++) {
      questions[i] = questions[i].copyWith(number: i + 1);
    }
    _replaceSectionQuestions(isGrammar: isGrammar, questions: questions);
  }

  void addBranchToQuestion({
    required bool isGrammar,
    required int questionIndex,
  }) {
    final section = isGrammar ? _paper.grammar : _paper.orthography;
    final questions = List<ExamQuestionBlock>.from(section.questions);
    final q = questions[questionIndex];
    final branches = List<ExamBranch>.from(q.branches)
      ..add(
        const ExamBranch(
          branch: '',
          prompt: 'أجب عما يأتي :',
          degree: 5,
          items: <String>['النقطة الأولى'],
        ),
      );
    questions[questionIndex] = q.copyWith(
      branches: _reletterBranches(branches),
    );
    _replaceSectionQuestions(isGrammar: isGrammar, questions: questions);
  }

  void removeBranchFromQuestion({
    required bool isGrammar,
    required int questionIndex,
    required int branchIndex,
  }) {
    final section = isGrammar ? _paper.grammar : _paper.orthography;
    final questions = List<ExamQuestionBlock>.from(section.questions);
    final q = questions[questionIndex];
    if (q.branches.length <= 1) {
      return;
    }
    final branches = List<ExamBranch>.from(q.branches)..removeAt(branchIndex);
    questions[questionIndex] = q.copyWith(
      branches: _reletterBranches(branches),
    );
    _replaceSectionQuestions(isGrammar: isGrammar, questions: questions);
  }

  /// Replaces the content of one branch with bank content, keeping its
  /// branch letter. The teacher stays free to edit prompt, degree, items
  /// and layout afterwards.
  void replaceBranchFromBank({
    required bool isGrammar,
    required int questionIndex,
    required int branchIndex,
    required String prompt,
    required int degree,
    required List<String> items,
    required ExamItemLayout itemLayout,
  }) {
    final section = isGrammar ? _paper.grammar : _paper.orthography;
    if (questionIndex < 0 ||
        questionIndex >= section.questions.length) {
      return;
    }
    final question = section.questions[questionIndex];
    if (branchIndex < 0 || branchIndex >= question.branches.length) {
      return;
    }
    final current = question.branches[branchIndex];
    updateBranch(
      isGrammar: isGrammar,
      questionIndex: questionIndex,
      branchIndex: branchIndex,
      updated: current.copyWith(
        prompt: prompt,
        degree: degree,
        items: List<String>.from(items),
        itemLayout: itemLayout,
      ),
    );
  }

  /// Appends a new branch built from bank content to the chosen question.
  /// The branch letter is assigned automatically (أ، ب، ج …).
  void addBranchFromBank({
    required bool isGrammar,
    required int questionIndex,
    required String prompt,
    required int degree,
    required List<String> items,
    required ExamItemLayout itemLayout,
  }) {
    final section = isGrammar ? _paper.grammar : _paper.orthography;
    if (questionIndex < 0 ||
        questionIndex >= section.questions.length) {
      return;
    }
    final questions = List<ExamQuestionBlock>.from(section.questions);
    final q = questions[questionIndex];
    final branches = List<ExamBranch>.from(q.branches)
      ..add(
        ExamBranch(
          branch: '',
          prompt: prompt,
          degree: degree,
          items: List<String>.from(items),
          itemLayout: itemLayout,
        ),
      );
    questions[questionIndex] = q.copyWith(
      branches: _reletterBranches(branches),
    );
    _replaceSectionQuestions(isGrammar: isGrammar, questions: questions);
  }

  /// Appends a new question block holding a single branch built from bank
  /// content. Used when the teacher wants a whole new question, not just
  /// another branch of an existing one.
  void addQuestionFromBank({
    required bool isGrammar,
    required String prompt,
    required int degree,
    required List<String> items,
    required ExamItemLayout itemLayout,
  }) {
    final section = isGrammar ? _paper.grammar : _paper.orthography;
    final questions = List<ExamQuestionBlock>.from(section.questions);
    questions.add(
      ExamQuestionBlock(
        number: questions.length + 1,
        branches: <ExamBranch>[
          ExamBranch(
            branch: '',
            prompt: prompt,
            degree: degree,
            items: List<String>.from(items),
            itemLayout: itemLayout,
          ),
        ],
      ),
    );
    _replaceSectionQuestions(isGrammar: isGrammar, questions: questions);
  }

  /// Appends one composition topic from the bank (or typed by hand).
  void addCompositionTopic(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return;
    }
    updateComposition(
      _paper.composition.copyWith(
        topics: <String>[..._paper.composition.topics, trimmed],
      ),
    );
  }

  /// Replaces the composition topic at [index] with bank content.
  void replaceCompositionTopic(int index, String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return;
    }
    final topics = List<String>.from(_paper.composition.topics);
    if (index < 0 || index >= topics.length) {
      return;
    }
    topics[index] = trimmed;
    updateComposition(_paper.composition.copyWith(topics: topics));
  }
}
