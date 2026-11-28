import 'dart:math';

import 'package:bayan/app.dart';
import 'package:bayan/domain/models/exam_paper.dart';
import 'package:bayan/domain/models/library.dart';
import 'package:bayan/domain/models/progress.dart';
import 'package:bayan/presentation/screens/exam_composer_screen.dart';
import 'package:bayan/presentation/state/exam_composer_state.dart';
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

Set<String> _orthoSignatures(ArabicExamPaper paper) {
  final out = <String>{};
  for (final q in paper.orthography.questions) {
    for (final b in q.branches) {
      out.add('${b.prompt.trim()}||${b.items.map((e) => e.trim()).join('|')}');
    }
  }
  return out;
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
      );
      addTearDown(ctrlPart1.dispose);

      expect(ctrlPart1.paper.totalDegree, 80);
      expect(ctrlPart1.paper.grammarBalanced, isTrue);
      expect(ctrlPart1.paper.orthographyBalanced, isTrue);
      expect(ctrlPart1.paper.header.examTitleLine, 'أسئلة امتحان نصف السنة');
      expect(ctrlPart1.paper.header.roundLine, 'نصف السنة');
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
      );
      addTearDown(ctrlPart2.dispose);

      expect(ctrlPart2.paper.totalDegree, 80);
      expect(ctrlPart2.paper.grammarBalanced, isTrue);
      expect(ctrlPart2.paper.orthographyBalanced, isTrue);
      expect(ctrlPart2.paper.header.examTitleLine, 'أسئلة امتحان الفصل الثاني');
      expect(ctrlPart2.paper.header.roundLine, 'الفصل الثاني');
      expect(ctrlPart2.paper.header.academicYear, isNot('2024-2025'));
      expect(
        ctrlPart2.paper.composition.topics.every((t) => p2Comp.contains(t.trim())),
        isTrue,
      );
    });

    test('consecutive clicks replace 100% of composition, grammar (including five_verbs), and orthography', () {
      final bank = loadTestContentSync().examBank;
      for (final scope in <String>['part1', 'part2', 'both']) {
        final ctrl = ExamComposerController(
          examBank: bank,
          teacherProfile: const TeacherProfile(),
          activePart: scope == 'part1' ? CurriculumPart.part1 : CurriculumPart.part2,
          random: Random(100 + scope.hashCode),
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

          final prevGrammar = _grammarTexts(previous);
          final currGrammar = _grammarTexts(current);
          expect(
            prevGrammar.intersection(currGrammar),
            isEmpty,
            reason: '[$scope click $click] every grammar item & prose prompt must be replaced',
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
      );
      addTearDown(ctrl.dispose);

      for (var i = 0; i < 15; i++) {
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

      for (var i = 0; i < 15; i++) {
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

      for (var i = 0; i < 15; i++) {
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
  });

  testWidgets('ExamComposerScreen shows only Smart Generation controls and removes official template chips', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final state = createTestAppState();
    await tester.pumpWidget(
      DefaultAssetBundle(
        bundle: DiskAssetBundle(),
        child: BayanApp(state: state),
      ),
    );
    await _settle(tester);

    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.push(
      MaterialPageRoute<void>(builder: (_) => const ExamComposerScreen()),
    );
    await _settle(tester);

    expect(find.text('التوليد الذكي للامتحان'), findsOneWidget);
    expect(
      find.text('ولّد نسخة امتحانية متوازنة ومتجددة من بنك الأسئلة بضغطة واحدة'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('gen-exam-part1')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('gen-exam-part2')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('gen-exam-both')), findsOneWidget);

    // Official template loader block and all 4 duplicate 2024-2025 chips are removed.
    expect(find.text('النماذج الرسمية والتوليد الذكي'), findsNothing);
    expect(
      find.text('أو تحميل أحد نماذج الأسئلة الرسمية الأربعة المعتمدة:'),
      findsNothing,
    );
    expect(find.textContaining('2024-2025'), findsNothing);
    for (final tpl in state.examBank.officialTemplates) {
      expect(find.byKey(ValueKey<String>('tpl-${tpl.id}')), findsNothing);
    }

    // Smart generation buttons work smoothly from the UI.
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
