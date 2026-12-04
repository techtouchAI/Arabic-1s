import 'dart:math';

import 'package:bayan/app.dart';
import 'package:bayan/data/local/saved_exam_store.dart';
import 'package:bayan/domain/models/exam_paper.dart';
import 'package:bayan/domain/models/library.dart';
import 'package:bayan/domain/models/progress.dart';
import 'package:bayan/presentation/screens/exam_composer_screen.dart';
import 'package:bayan/presentation/state/exam_composer_state.dart';
import 'package:bayan/presentation/state/saved_exam_library.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_harness.dart';

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

Set<String> _grammarTexts(ArabicExamPaper paper) {
  final out = <String>{};
  for (final q in paper.grammar.questions) {
    for (final b in q.branches) {
      if (b.items.isEmpty) {
        out.add(b.prompt.trim());
      } else {
        for (final item in b.items) {
          out.add(item.trim());
        }
      }
    }
  }
  return out;
}

List<String> _grammarTextList(ArabicExamPaper paper) {
  final out = <String>[];
  for (final q in paper.grammar.questions) {
    for (final b in q.branches) {
      if (b.items.isEmpty) {
        out.add(b.prompt.trim());
      } else {
        for (final item in b.items) {
          out.add(item.trim());
        }
      }
    }
  }
  return out;
}

Set<String> _orthoSignatures(ArabicExamPaper paper) {
  final out = <String>{};
  for (final q in paper.orthography.questions) {
    for (final b in q.branches) {
      out.add('${b.prompt.trim()}||${b.items.map((e) => e.trim()).join('|')}');
    }
  }
  return out;
}

String _grammarArchetypeSignature(ArabicExamPaper paper) {
  final parts = <String>[];
  for (final q in paper.grammar.questions) {
    for (final b in q.branches) {
      final stemKey = b.items.isEmpty ? 'PROSE_PROMPT' : b.prompt.trim();
      parts.add('${q.number}:${b.branch}:${b.degree}:${b.itemLayout.id}:${b.items.length}:$stemKey');
    }
  }
  return parts.join('||');
}

double _jaccard<T>(Set<T> a, Set<T> b) {
  if (a.isEmpty && b.isEmpty) {
    return 0;
  }
  final union = a.union(b);
  if (union.isEmpty) {
    return 0;
  }
  return a.intersection(b).length / union.length;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Smart exam generation accuracy, isolation, and anti-repetition', () {
    test('initial paper smart-generates clean activePart exam without 2024-2025 static template', () {
      final bank = loadTestContentSync().examBank;
      final p1Comp = bank.compositionTopics
          .where((c) => c.part == 'part1')
          .map((c) => c.text.trim())
          .toSet();
      final p2Comp = bank.compositionTopics
          .where((c) => c.part == 'part2')
          .map((c) => c.text.trim())
          .toSet();

      final ctrlPart1 = ExamComposerController(
        examBank: bank,
        teacherProfile: const TeacherProfile(
          teacherName: 'أحمد الأسدي',
          schoolName: 'متوسطة الحلة للبنين',
        ),
        activePart: CurriculumPart.part1,
        random: Random(11),
        history: ExamGenerationHistory(),
      );
      addTearDown(ctrlPart1.dispose);

      expect(ctrlPart1.paper.totalDegree, 80);
      expect(ctrlPart1.paper.grammarBalanced, isTrue);
      expect(ctrlPart1.paper.orthographyBalanced, isTrue);
      expect(ctrlPart1.paper.header.examTitleLine, 'أسئلة امتحان نصف السنة');
      expect(ctrlPart1.paper.header.roundLine, 'الدور الأول');
      expect(ctrlPart1.paper.header.academicYear, isNot('2024-2025'));
      expect(
        ctrlPart1.paper.composition.topics.every((t) => p1Comp.contains(t.trim())),
        isTrue,
      );

      final ctrlPart2 = ExamComposerController(
        examBank: bank,
        teacherProfile: const TeacherProfile(),
        activePart: CurriculumPart.part2,
        random: Random(22),
        history: ExamGenerationHistory(),
      );
      addTearDown(ctrlPart2.dispose);

      expect(ctrlPart2.paper.totalDegree, 80);
      expect(ctrlPart2.paper.grammarBalanced, isTrue);
      expect(ctrlPart2.paper.orthographyBalanced, isTrue);
      expect(ctrlPart2.paper.header.examTitleLine, 'أسئلة امتحان الفصل الثاني');
      expect(ctrlPart2.paper.header.roundLine, 'الدور الأول');
      expect(ctrlPart2.paper.header.academicYear, isNot('2024-2025'));
      expect(
        ctrlPart2.paper.composition.topics.every((t) => p2Comp.contains(t.trim())),
        isTrue,
      );
    });

    test('consecutive clicks replace 100% of composition, grammar, orthography, and semantic concepts', () {
      final bank = loadTestContentSync().examBank;
      final gramConceptByText = <String, String>{
        for (final g in bank.grammarItems) g.text.trim(): g.concept,
      };
      final compConceptByText = <String, String>{
        for (final c in bank.compositionTopics) c.text.trim(): c.concept,
      };

      for (final scope in <String>['part1', 'part2', 'both']) {
        final ctrl = ExamComposerController(
          examBank: bank,
          teacherProfile: const TeacherProfile(),
          activePart: scope == 'part1' ? CurriculumPart.part1 : CurriculumPart.part2,
          random: Random(100 + scope.hashCode),
          history: ExamGenerationHistory(),
        );
        addTearDown(ctrl.dispose);

        var previous = ctrl.paper;
        for (var click = 0; click < 10; click++) {
          ctrl.generateBalancedExam(scope: scope);
          final current = ctrl.paper;

          expect(current.totalDegree, 80);
          expect(current.grammarBalanced, isTrue);
          expect(current.orthographyBalanced, isTrue);

          final prevComp = previous.composition.topics.map((e) => e.trim()).toSet();
          final currComp = current.composition.topics.map((e) => e.trim()).toSet();
          expect(currComp.length, 2);
          expect(
            prevComp.intersection(currComp),
            isEmpty,
            reason: '[$scope click $click] composition topics must not repeat consecutively',
          );

          final prevCompConcepts = prevComp.map((t) => compConceptByText[t]!).toSet();
          final currCompConcepts = currComp.map((t) => compConceptByText[t]!).toSet();
          expect(currCompConcepts.length, 2);
          expect(prevCompConcepts.intersection(currCompConcepts), isEmpty);

          final prevGrammar = _grammarTexts(previous);
          final currGrammar = _grammarTexts(current);
          expect(
            prevGrammar.intersection(currGrammar),
            isEmpty,
            reason: '[$scope click $click] every grammar item & prose prompt must be replaced',
          );

          final prevGramConcepts = prevGrammar.map((t) => gramConceptByText[t]!).toSet();
          final currGramConcepts = currGrammar.map((t) => gramConceptByText[t]!).toSet();
          expect(
            prevGramConcepts.intersection(currGramConcepts),
            isEmpty,
            reason: '[$scope click $click] semantic grammar concepts must not repeat consecutively',
          );

          final prevOrtho = _orthoSignatures(previous);
          final currOrtho = _orthoSignatures(current);
          expect(currOrtho.length, 3);
          expect(
            prevOrtho.intersection(currOrtho),
            isEmpty,
            reason: '[$scope click $click] all 3 orthography branches must be replaced',
          );

          previous = current;
        }
      }
    });

    test('strict curriculum scope isolation for part1 and part2, and balanced coverage for both', () {
      final bank = loadTestContentSync().examBank;
      final p1Comp = bank.compositionTopics
          .where((c) => c.part == 'part1')
          .map((c) => c.text.trim())
          .toSet();
      final p2Comp = bank.compositionTopics
          .where((c) => c.part == 'part2')
          .map((c) => c.text.trim())
          .toSet();
      final p1Grammar = bank.grammarItems
          .where((g) => g.part == 'part1')
          .map((g) => g.text.trim())
          .toSet();
      final p2Grammar = bank.grammarItems
          .where((g) => g.part == 'part2')
          .map((g) => g.text.trim())
          .toSet();
      final p1Ortho = bank.orthographyItems
          .where((o) => o.part == 'part1')
          .map((o) => '${o.prompt.trim()}||${o.items.map((e) => e.trim()).join('|')}')
          .toSet();
      final p2Ortho = bank.orthographyItems
          .where((o) => o.part == 'part2')
          .map((o) => '${o.prompt.trim()}||${o.items.map((e) => e.trim()).join('|')}')
          .toSet();

      final ctrl = ExamComposerController(
        examBank: bank,
        teacherProfile: const TeacherProfile(),
        activePart: CurriculumPart.part1,
        random: Random(777),
        history: ExamGenerationHistory(),
      );
      addTearDown(ctrl.dispose);

      for (var i = 0; i < 20; i++) {
        ctrl.generateBalancedExam(scope: 'part1');
        expect(
          ctrl.paper.composition.topics.every((t) => p1Comp.contains(t.trim())),
          isTrue,
        );
        expect(
          _grammarTexts(ctrl.paper).every(p1Grammar.contains),
          isTrue,
        );
        expect(
          _orthoSignatures(ctrl.paper).every(p1Ortho.contains),
          isTrue,
        );
      }

      for (var i = 0; i < 20; i++) {
        ctrl.generateBalancedExam(scope: 'part2');
        expect(
          ctrl.paper.composition.topics.every((t) => p2Comp.contains(t.trim())),
          isTrue,
        );
        expect(
          _grammarTexts(ctrl.paper).every(p2Grammar.contains),
          isTrue,
        );
        expect(
          _orthoSignatures(ctrl.paper).every(p2Ortho.contains),
          isTrue,
        );
      }

      for (var i = 0; i < 20; i++) {
        ctrl.generateBalancedExam(scope: 'both');
        final compSet = ctrl.paper.composition.topics.map((t) => t.trim()).toSet();
        expect(compSet.any(p1Comp.contains), isTrue);
        expect(compSet.any(p2Comp.contains), isTrue);

        final grSet = _grammarTexts(ctrl.paper);
        expect(grSet.any(p1Grammar.contains), isTrue);
        expect(grSet.any(p2Grammar.contains), isTrue);

        final orthoSet = _orthoSignatures(ctrl.paper);
        expect(orthoSet.any(p1Ortho.contains), isTrue);
        expect(orthoSet.any(p2Ortho.contains), isTrue);
      }
    });

    test('large-batch independent controller recreation maintains low semantic/lexical similarity and rotates all 5 archetypes', () {
      // Load a dedicated ExamBank instance to test automatic cross-controller
      // coordination via ExamGenerationHistory.forBank(bank) without passing
      // an explicit history parameter.
      final bank = loadTestContentSync().examBank;
      final gramConceptByText = <String, String>{
        for (final g in bank.grammarItems) g.text.trim(): g.concept,
      };
      final orthoConceptBySig = <String, String>{
        for (final o in bank.orthographyItems)
          '${o.prompt.trim()}||${o.items.map((e) => e.trim()).join('|')}': o.concept,
      };

      const modelsPerPart = 24;
      for (final activePart in CurriculumPart.values) {
        final history = ExamGenerationHistory();
        final papers = <ArabicExamPaper>[];
        final grammarSets = <Set<String>>[];
        final conceptSets = <Set<String>>[];
        final anchorSets = <Set<String>>[];
        final seenComp = <String>{};
        final seenGrammar = <String>{};
        final seenOrtho = <String>{};

        for (var idx = 0; idx < modelsPerPart; idx++) {
          // Brand-new independent controller every time (simulates closing and
          // recreating ExamComposerController across separate sessions).
          final ctrl = ExamComposerController(
            examBank: bank,
            teacherProfile: const TeacherProfile(),
            activePart: activePart,
            random: Random(5000 + idx * 37 + activePart.index),
            history: history,
          );
          final paper = ctrl.paper;
          ctrl.dispose();

          expect(paper.totalDegree, 80);
          expect(paper.grammarBalanced, isTrue);
          expect(paper.orthographyBalanced, isTrue);
          expect(paper.grammar.questions.first.branches.first.items, isNotEmpty);

          // Intra-paper uniqueness: zero duplicate items or semantic concepts.
          final gList = _grammarTextList(paper);
          final gSet = gList.toSet();
          expect(gSet.length, gList.length);
          final gConcepts = gSet.map((t) => gramConceptByText[t]!).toSet();
          expect(gConcepts.length, gList.length);

          final oSigs = _orthoSignatures(paper);
          expect(oSigs.length, 3);
          final oConcepts = oSigs.map((s) => orthoConceptBySig[s]!).toSet();
          expect(oConcepts.length, 3);

          // Consecutive recreated controllers must have 0% overlap.
          if (papers.isNotEmpty) {
            final prev = papers.last;
            expect(
              prev.composition.topics.toSet().intersection(
                    paper.composition.topics.toSet(),
                  ),
              isEmpty,
            );
            expect(_grammarTexts(prev).intersection(gSet), isEmpty);
            expect(_orthoSignatures(prev).intersection(oSigs), isEmpty);
          }

          final anchors = <String>{
            for (final text in gSet)
              ...ExamComposerController.extractLexicalAnchors(text),
          };

          papers.add(paper);
          grammarSets.add(gSet);
          conceptSets.add(<String>{...gConcepts, ...oConcepts});
          anchorSets.add(anchors);
          seenComp.addAll(paper.composition.topics.map((e) => e.trim()));
          seenGrammar.addAll(gSet);
          seenOrtho.addAll(oSigs);
        }

        // First 5 independent models must rotate through all 5 distinct
        // structural grammar archetypes (zero frozen templates).
        final firstFiveArchetypes = papers
            .take(5)
            .map(_grammarArchetypeSignature)
            .toSet();
        expect(firstFiveArchetypes.length, 5);

        // Pool breadth across 24 independent models.
        expect(seenComp.length, greaterThanOrEqualTo(16));
        expect(seenGrammar.length, greaterThanOrEqualTo(120));
        expect(seenOrtho.length, greaterThanOrEqualTo(24));

        // Pairwise Jaccard similarity across all C(24, 2) = 276 model pairs.
        var totalGrammarJaccard = 0.0;
        var totalConceptJaccard = 0.0;
        var totalAnchorJaccard = 0.0;
        var pairCount = 0;
        for (var i = 0; i < modelsPerPart; i++) {
          for (var j = i + 1; j < modelsPerPart; j++) {
            totalGrammarJaccard += _jaccard(grammarSets[i], grammarSets[j]);
            totalConceptJaccard += _jaccard(conceptSets[i], conceptSets[j]);
            totalAnchorJaccard += _jaccard(anchorSets[i], anchorSets[j]);
            pairCount++;
          }
        }
        final avgGrammarJaccard = totalGrammarJaccard / pairCount;
        final avgConceptJaccard = totalConceptJaccard / pairCount;
        final avgAnchorJaccard = totalAnchorJaccard / pairCount;

        expect(
          avgGrammarJaccard,
          lessThan(0.12),
          reason: '[$activePart] average pairwise grammar item Jaccard too high: $avgGrammarJaccard',
        );
        expect(
          avgConceptJaccard,
          lessThan(0.12),
          reason: '[$activePart] average pairwise semantic concept Jaccard too high: $avgConceptJaccard',
        );
        expect(
          avgAnchorJaccard,
          lessThan(0.16),
          reason: '[$activePart] average pairwise lexical anchor Jaccard too high: $avgAnchorJaccard',
        );
      }

      // Also verify default automatic bank-scoped sharing when `history` is omitted.
      final autoCtrl1 = ExamComposerController(
        examBank: bank,
        teacherProfile: const TeacherProfile(),
        activePart: CurriculumPart.part1,
        random: Random(901),
      );
      final autoPaper1 = autoCtrl1.paper;
      autoCtrl1.dispose();

      final autoCtrl2 = ExamComposerController(
        examBank: bank,
        teacherProfile: const TeacherProfile(),
        activePart: CurriculumPart.part1,
        random: Random(901), // Even with the exact same RNG seed!
      );
      final autoPaper2 = autoCtrl2.paper;
      autoCtrl2.dispose();

      expect(_grammarTexts(autoPaper1).intersection(_grammarTexts(autoPaper2)), isEmpty);
      expect(
        autoPaper1.composition.topics.toSet().intersection(
              autoPaper2.composition.topics.toSet(),
            ),
        isEmpty,
      );
      expect(
        _orthoSignatures(autoPaper1).intersection(_orthoSignatures(autoPaper2)),
        isEmpty,
      );
      expect(
        _grammarArchetypeSignature(autoPaper1),
        isNot(_grammarArchetypeSignature(autoPaper2)),
      );
    });

    test('AppState seeds generation history from SavedExamLibrary so new sessions avoid already saved papers', () {
      final content = loadTestContentSync();
      final savedLibrary = SavedExamLibrary(MemorySavedExamStore());
      final seedHistory = ExamGenerationHistory();

      final savedPapers = <ArabicExamPaper>[];
      for (var i = 0; i < 3; i++) {
        final ctrl = ExamComposerController(
          examBank: content.examBank,
          teacherProfile: const TeacherProfile(),
          activePart: CurriculumPart.part2,
          random: Random(300 + i),
          history: seedHistory,
        );
        savedPapers.add(ctrl.paper);
        savedLibrary.save(ctrl.paper);
        ctrl.dispose();
      }

      // Simulate cold app restart loading SavedExamLibrary into a fresh AppState.
      final freshState = createTestAppState(
        selectedPart: CurriculumPart.part2,
        savedExams: savedLibrary,
        examGenerationHistory: ExamGenerationHistory(),
      );

      final nextCtrl = ExamComposerController(
        examBank: freshState.examBank,
        teacherProfile: freshState.teacherProfile,
        activePart: freshState.activePart,
        random: Random(300),
        history: freshState.examGenerationHistory,
      );
      addTearDown(nextCtrl.dispose);

      final usedSavedComp = <String>{
        for (final p in savedPapers) ...p.composition.topics.map((e) => e.trim()),
      };
      final usedSavedGrammar = <String>{
        for (final p in savedPapers) ..._grammarTexts(p),
      };
      final usedSavedOrtho = <String>{
        for (final p in savedPapers) ..._orthoSignatures(p),
      };

      expect(
        nextCtrl.paper.composition.topics
            .map((e) => e.trim())
            .toSet()
            .intersection(usedSavedComp),
        isEmpty,
      );
      expect(_grammarTexts(nextCtrl.paper).intersection(usedSavedGrammar), isEmpty);
      expect(_orthoSignatures(nextCtrl.paper).intersection(usedSavedOrtho), isEmpty);
    });
  });

  testWidgets('ExamComposerScreen removes template chips and generates distinct models across repeated screen reopenings', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = createTestAppState(
      examGenerationHistory: ExamGenerationHistory(),
    );
    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: DiskAssetBundle(),
        child: BayanApp(state: state),
      ),
    );
    await _settle(tester);

    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    final reopenedGrammarSets = <Set<String>>[];
    final reopenedCompSets = <Set<String>>[];

    // Open, inspect, close, and reopen ExamComposerScreen 5 times.
    for (var openIdx = 0; openIdx < 5; openIdx++) {
      nav.push(
        MaterialPageRoute<void>(builder: (_) => const ExamComposerScreen()),
      );
      await _settle(tester);

      if (openIdx == 0) {
        expect(find.text('التوليد الذكي للامتحان'), findsOneWidget);
        expect(
          find.text('ولّد نسخة امتحانية متوازنة ومتجددة من بنك الأسئلة بضغطة واحدة'),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey<String>('gen-exam-part1')), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('gen-exam-part2')), findsOneWidget);
        expect(find.byKey(const ValueKey<String>('gen-exam-both')), findsOneWidget);

        expect(find.text('النماذج الرسمية والتوليد الذكي'), findsNothing);
        expect(
          find.text('أو تحميل أحد نماذج الأسئلة الرسمية الأربعة المعتمدة:'),
          findsNothing,
        );
        expect(find.textContaining('2024-2025'), findsNothing);
        for (final tpl in state.examBank.officialTemplates) {
          expect(find.byKey(ValueKey<String>('tpl-${tpl.id}')), findsNothing);
        }
      }

      expect(find.textContaining('المجموع الكلي: ٨٠ درجة'), findsWidgets);
      final latestPaper = state.examGenerationHistory.lastPaper!;
      final gSet = _grammarTexts(latestPaper);
      final cSet = latestPaper.composition.topics.map((e) => e.trim()).toSet();

      if (reopenedGrammarSets.isNotEmpty) {
        expect(
          reopenedGrammarSets.last.intersection(gSet),
          isEmpty,
          reason: '[reopen $openIdx] reopened screen must not repeat previous screen grammar',
        );
        expect(
          reopenedCompSets.last.intersection(cSet),
          isEmpty,
          reason: '[reopen $openIdx] reopened screen must not repeat previous screen composition',
        );
      }
      reopenedGrammarSets.add(gSet);
      reopenedCompSets.add(cSet);

      if (openIdx < 4) {
        nav.pop();
        await _settle(tester);
      }
    }

    // Smart generation buttons continue to work smoothly from the UI.
    for (final key in const <String>[
      'gen-exam-part2',
      'gen-exam-both',
      'gen-exam-part1',
    ]) {
      final btn = find.byKey(ValueKey<String>(key));
      await tester.ensureVisible(btn);
      await _settle(tester);
      await tester.tap(btn);
      await _settle(tester);
      expect(tester.takeException(), isNull);
    }
    expect(find.textContaining('المجموع الكلي: ٨٠ درجة'), findsWidgets);
  });
}
