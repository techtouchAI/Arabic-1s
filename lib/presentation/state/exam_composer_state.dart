import 'dart:collection';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../domain/models/exam_paper.dart';
import '../../domain/models/library.dart';
import '../../domain/models/progress.dart';

/// Shared anti-similarity memory across independent [ExamComposerController]
/// instances, reopened composer screens, and saved exam papers.
///
/// Tracks:
/// - cycle-fair item IDs and semantic `concept` IDs across composition,
///   grammar, and orthography so neither exact prompts nor paraphrased clones
///   repeat before exhausting the eligible pool,
/// - recent lexical example anchors (e.g. proper nouns and distinctive example
///   vocabulary) so consecutive/independent models favour fresh examples,
/// - per-scope structural archetype cursors so independent models rotate
///   question layouts and styles instead of emitting frozen branch blueprints,
/// - the most recent paper per scope so controller recreation never repeats
///   any item or concept from the immediately preceding paper even on a cycle
///   boundary.
class ExamGenerationHistory {
  ExamGenerationHistory();

  static final Expando<ExamGenerationHistory> _byBank =
      Expando<ExamGenerationHistory>('ExamGenerationHistory');

  /// Returns the shared [ExamGenerationHistory] associated with [bank],
  /// creating one on first access so independent controllers operating on the
  /// same bank stay coordinated automatically.
  static ExamGenerationHistory forBank(ExamBank bank) =>
      _byBank[bank] ??= ExamGenerationHistory();

  final Set<String> recentCompositionIds = <String>{};
  final Set<String> recentCompositionConcepts = <String>{};
  final Set<String> recentGrammarIds = <String>{};
  final Set<String> recentGrammarConcepts = <String>{};
  final Set<String> recentOrthographyIds = <String>{};
  final Set<String> recentOrthographyConcepts = <String>{};

  final Queue<Set<String>> _recentAnchorWindows = Queue<Set<String>>();
  final Map<String, int> _grammarCursorByScope = <String, int>{};
  final Map<String, int> _orthoCursorByScope = <String, int>{};

  ArabicExamPaper? lastPaper;

  static const int _maxAnchorWindowPapers = 4;

  Set<String> get recentLexicalAnchors {
    final merged = <String>{};
    for (final window in _recentAnchorWindows) {
      merged.addAll(window);
    }
    return merged;
  }

  int nextGrammarArchetypeIndex(String scope, int count, Random rng) {
    if (count <= 1) {
      return 0;
    }
    final current = _grammarCursorByScope[scope] ?? rng.nextInt(count);
    _grammarCursorByScope[scope] = (current + 1) % count;
    return current % count;
  }

  int nextOrthographyArchetypeIndex(String scope, int count, Random rng) {
    if (count <= 1) {
      return 0;
    }
    final current = _orthoCursorByScope[scope] ?? rng.nextInt(count);
    _orthoCursorByScope[scope] = (current + 1) % count;
    return current % count;
  }

  void recordAnchorWindow(Set<String> anchors) {
    if (anchors.isEmpty) {
      return;
    }
    _recentAnchorWindows.addLast(Set<String>.of(anchors));
    while (_recentAnchorWindows.length > _maxAnchorWindowPapers) {
      _recentAnchorWindows.removeFirst();
    }
  }

  /// Seeds anti-repetition memory from existing saved papers (oldest to newest)
  /// so opening the composer after saving exams avoids repeating their items
  /// and concepts.
  void seedFromPapers(Iterable<ArabicExamPaper> papers, ExamBank bank) {
    final compByText = <String, CompositionBankItem>{
      for (final c in bank.compositionTopics) c.text.trim(): c,
    };
    final gramByText = <String, GrammarBankItem>{
      for (final g in bank.grammarItems) g.text.trim(): g,
    };
    final orthoBySig = <String, OrthographyBankItem>{
      for (final o in bank.orthographyItems)
        ExamComposerController._orthoSignature(o.prompt, o.items): o,
    };

    for (final paper in papers) {
      lastPaper = paper;
      final anchors = <String>{};
      for (final topic in paper.composition.topics) {
        final match = compByText[topic.trim()];
        if (match != null) {
          recentCompositionIds.add(match.id);
          final concept = _effectiveConcept(match.concept, match.id);
          recentCompositionConcepts.add(concept);
        }
      }
      for (final text
          in ExamComposerController._collectSectionTexts(paper.grammar)) {
        final match = gramByText[text];
        if (match != null) {
          recentGrammarIds.add(match.id);
          recentGrammarConcepts.add(_effectiveConcept(match.concept, match.id));
          anchors.addAll(ExamComposerController.extractLexicalAnchors(text));
        }
      }
      for (final sig in ExamComposerController._collectOrthographySignatures(
        paper.orthography,
      )) {
        final match = orthoBySig[sig];
        if (match != null) {
          recentOrthographyIds.add(match.id);
          recentOrthographyConcepts.add(
            _effectiveConcept(match.concept, match.id),
          );
          anchors.addAll(
            ExamComposerController.extractLexicalAnchors(
              '${match.prompt} ${match.items.join(' ')}',
            ),
          );
        }
      }
      recordAnchorWindow(anchors);
    }
  }

  static String _effectiveConcept(String concept, String fallbackId) {
    final trimmed = concept.trim();
    return trimmed.isEmpty ? fallbackId : trimmed;
  }
}

class _GrammarSlotSpec {
  const _GrammarSlotSpec({
    required this.degree,
    required this.prompt,
    required this.style,
    required this.itemCount,
    required this.layout,
    this.subKind,
    this.proseInPrompt = false,
    this.partOverride,
  });

  final int degree;
  final String prompt;
  final String style;
  final int itemCount;
  final ExamItemLayout layout;

  /// `null` = any subKind; `''` = base items without subKind; non-empty =
  /// exact subKind (`taqwim`, `tamtheel`, `prose_p1`, `prose_p2`, `khabar`,
  /// `role_extract`).
  final String? subKind;

  /// When `true`, `items` is empty and the chosen bank item's text becomes the
  /// branch `prompt` directly.
  final bool proseInPrompt;

  /// Optional part filter (`'part1'` / `'part2'`) used in `both` archetypes
  /// when pairing a Part-1 specialty branch with a Part-2 specialty branch.
  final String? partOverride;
}

class _OrthographyArchetype {
  const _OrthographyArchetype({
    required this.degrees,
    required this.styles,
    this.partTargets,
    this.preferListFlags,
  });

  final List<int> degrees;
  final List<String> styles;
  final List<String>? partTargets;
  final List<bool?>? preferListFlags;
}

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
    ExamGenerationHistory? history,
  })  : _rng = random ?? Random(),
        _history = history ?? ExamGenerationHistory.forBank(examBank) {
    if (initialPaper != null) {
      _paper = initialPaper;
      _hasPaper = true;
      _history.seedFromPapers(<ArabicExamPaper>[initialPaper], examBank);
    } else {
      _paper = _initialPaper(teacherProfile, activePart);
      _hasPaper = true;
    }
  }

  final ExamBank examBank;
  final Random _rng;
  final ExamGenerationHistory _history;
  late ArabicExamPaper _paper;
  bool _hasPaper = false;

  ArabicExamPaper get paper => _paper;

  static final RegExp _diacriticsAndMarks = RegExp(
    r'[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED_ـ]',
  );
  static final RegExp _nonArabicLetters = RegExp(r'[^\u0621-\u063A\u0641-\u064A]+');

  /// Common grammatical/instruction meta-words excluded when computing example
  /// vocabulary overlap, leaving genuine domain/example anchors.
  static const Set<String> _instructionStopWords = <String>{
    'استخرج',
    'استخرجي',
    'اعرب',
    'اعراب',
    'اعرابه',
    'اعرابها',
    'اعرابهما',
    'علامه',
    'علامتي',
    'علامات',
    'الاعراب',
    'الاعرابي',
    'الجمله',
    'الجملتين',
    'الجمل',
    'العباره',
    'العبارات',
    'الكلمه',
    'الكلمتين',
    'الكلمات',
    'المفرده',
    'المفردات',
    'التراكيب',
    'النص',
    'النصوص',
    'القراني',
    'الشريف',
    'الكريمه',
    'الكريمتين',
    'تعالي',
    'قوله',
    'قولنا',
    'الاتيه',
    'الاتيين',
    'التاليه',
    'مفيده',
    'مفيدتين',
    'مضبوطه',
    'بالشكل',
    'التمثيل',
    'الامثله',
    'بالمثال',
    'بجمله',
    'بجملتين',
    'ثلاث',
    'ثلاثه',
    'اربعه',
    'خمسه',
    'اثنين',
    'اثنتين',
    'احدي',
    'احداهما',
    'الفرق',
    'الخطا',
    'الاملائي',
    'اللغوي',
    'الصحيحه',
    'الصواب',
    'صحيحه',
    'كتابه',
    'اعاده',
    'السبب',
    'نوعه',
    'نوعها',
    'انواع',
    'حالات',
    'مواضع',
    'معناها',
    'معانيها',
    'معناه',
    'تقديره',
    'تحته',
    'تحتها',
    'القوسين',
    'الاقواس',
    'المطلوب',
    'المناسب',
    'الاسم',
    'الاسماء',
    'الفعل',
    'الافعال',
    'الحرف',
    'الحروف',
    'الضمير',
    'الضمائر',
    'النكره',
    'المعرفه',
    'المعارف',
    'المعرف',
    'بالاضافه',
    'مضاف',
    'مضافا',
    'المضاف',
    'اليه',
    'الاشاره',
    'المشار',
    'الموصول',
    'الماضي',
    'المضارع',
    'الامر',
    'المبني',
    'المبنيه',
    'المعرب',
    'المعربه',
    'مرفوع',
    'مرفوعا',
    'منصوب',
    'منصوبا',
    'مجزوم',
    'مجزوما',
    'مجرور',
    'مجرورا',
    'مبينا',
    'الفاعل',
    'المفعول',
    'المبتدا',
    'الخبر',
    'الناقص',
    'المشبه',
    'بالفعل',
    'الخمسه',
    'السالم',
    'المذكر',
    'المؤنث',
    'المثني',
    'المفرد',
    'الجمع',
    'التعريف',
    'التنوين',
    'الشمسيه',
    'القمريه',
    'الفتحه',
    'الضمه',
    'الكسره',
    'السكون',
    'الظاهره',
    'المقدره',
    'حذف',
    'ثبوت',
    'النون',
    'العله',
    'التفريق',
    'المربوطه',
    'المبسوطه',
    'المقصوره',
    'الممدوده',
    'المتطرفه',
    'اخواتها',
    'الضاد',
    'الظاء',
    'اللام',
    'الالف',
    'الواو',
    'الياء',
    'التاء',
    'الهاء',
    'فقط',
    'دائما',
    'ايضا',
    'ايهما',
    'بينما',
    'عندما',
    'لماذا',
    'كيف',
    'متي',
    'ماذا',
    'الذي',
    'التي',
    'الذين',
    'اللذان',
    'اللتان',
    'اللذين',
    'هؤلاء',
    'اولئك',
    'ذالك',
    'هنالك',
    'انشائك',
    'ادخل',
    'احذف',
    'استبدل',
    'حول',
    'صنف',
    'ميز',
    'وضح',
    'اذكر',
    'عدد',
    'علل',
  };

  /// Normalizes Arabic token spelling for semantic/lexical comparison.
  static String _normalizeArabicWord(String raw) {
    return raw
        .replaceAll(_diacriticsAndMarks, '')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ٱ', 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .trim();
  }

  /// Extracts distinctive content/example words from [text] so the generator
  /// can penalise reusing the same proper nouns or example vocabulary across
  /// branches and consecutive papers.
  static Set<String> extractLexicalAnchors(String text) {
    final cleaned = _normalizeArabicWord(text);
    if (cleaned.isEmpty) {
      return const <String>{};
    }
    final anchors = <String>{};
    for (final rawToken in cleaned.split(_nonArabicLetters)) {
      if (rawToken.length < 4) {
        continue;
      }
      if (_instructionStopWords.contains(rawToken)) {
        continue;
      }
      final stem = rawToken.startsWith('ال') && rawToken.length >= 6
          ? rawToken.substring(2)
          : rawToken;
      if (_instructionStopWords.contains(stem)) {
        continue;
      }
      anchors.add(stem);
    }
    return anchors;
  }

  /// Five structurally distinct Part-1 grammar archetypes preserving the
  /// official 35-mark `[[6, 4], [10], [10, 5]]` degree matrix and non-empty
  /// `Q1[أ].items`.
  static const List<List<List<_GrammarSlotSpec>>> _part1GrammarArchetypes =
      <List<List<_GrammarSlotSpec>>>[
    <List<_GrammarSlotSpec>>[
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'عيّن أسماء الإشارة والمشار إليه لثلاثٍ فقط ممّا يأتي :',
          style: 'ishara',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'أجب عن اثنين فقط ممّا يأتي :',
          style: 'apply',
          subKind: '',
          itemCount: 3,
          layout: ExamItemLayout.vertical,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'اختر الإجابة الصحيحة من بين الأقواس لخمسٍ فقط :',
          style: 'mcq',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'بيّن الفرق بين كل تعبيرين تحتهما خط لخمسٍ فقط ممّا يأتي :',
          style: 'difference',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 5,
          prompt: 'ميّز الأسماء المعربة من الأسماء المبنية فيما تحته خط :',
          style: 'murab_mabni',
          itemCount: 1,
          layout: ExamItemLayout.prose,
        ),
      ],
    ],
    <List<_GrammarSlotSpec>>[
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'أعرب ما تحته خط لثلاثٍ فقط ممّا يأتي :',
          style: 'irab',
          itemCount: 4,
          layout: ExamItemLayout.inline,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt:
              'قلْ ولا تقلْ (صحّح الخطأ اللغوي) لاثنتين فقط من العبارات الآتية :',
          style: 'apply',
          subKind: 'taqwim',
          itemCount: 3,
          layout: ExamItemLayout.vertical,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'أجب عن خمسةٍ فقط ممّا يأتي :',
          style: 'apply',
          subKind: '',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'استخرج المطلوب بين القوسين لخمسٍ فقط من الجمل الآتية :',
          style: 'extract',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 5,
          prompt: 'مثّل في جملٍ مفيدةٍ مضبوطةٍ بالشكل لخمسٍ فقط ممّا يأتي :',
          style: 'apply',
          subKind: 'tamtheel',
          itemCount: 6,
          layout: ExamItemLayout.inline,
        ),
      ],
    ],
    <List<_GrammarSlotSpec>>[
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt:
              'ما الفرق بين ما تحته خط في ثلاثٍ فقط من الجمل المتقابلة الآتية :',
          style: 'difference',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'استخرج اسم الإشارة والمشار إليه من اثنتين فقط ممّا يأتي :',
          style: 'ishara',
          itemCount: 3,
          layout: ExamItemLayout.vertical,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'استخرج المطلوب من خمسٍ فقط من النصوص والجمل الآتية :',
          style: 'extract',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'اختر الجواب الصحيح من بين الأقواس لخمسٍ فقط :',
          style: 'mcq',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 5,
          prompt: '',
          style: 'apply',
          subKind: 'prose_p1',
          itemCount: 1,
          layout: ExamItemLayout.prose,
          proseInPrompt: true,
        ),
      ],
    ],
    <List<_GrammarSlotSpec>>[
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'كوّن جملاً مفيدةً تشتمل على ثلاثةٍ فقط ممّا يأتي :',
          style: 'apply',
          subKind: 'tamtheel',
          itemCount: 4,
          layout: ExamItemLayout.inline,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'صنّف ما تحته خط إلى معرب ومبني :',
          style: 'murab_mabni',
          itemCount: 1,
          layout: ExamItemLayout.prose,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'أعرب ما تحته خط لخمسٍ فقط من الجمل الآتية :',
          style: 'irab',
          itemCount: 6,
          layout: ExamItemLayout.inline,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'أجب عمّا يأتي لخمسٍ فقط :',
          style: 'apply',
          subKind: '',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 5,
          prompt:
              'صوّب الخطأ اللغوي في خمسٍ فقط من العبارات الآتية (تقويم اللسان) :',
          style: 'apply',
          subKind: 'taqwim',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
      ],
    ],
    <List<_GrammarSlotSpec>>[
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'استخرج المطلوب بين القوسين لثلاثٍ فقط ممّا يأتي :',
          style: 'extract',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'أعرب ما تحته خط في اثنتين فقط ممّا يأتي :',
          style: 'irab',
          itemCount: 3,
          layout: ExamItemLayout.inline,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'تخيّر الإجابة الصحيحة من بين الأقواس لخمسٍ فقط :',
          style: 'mcq',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'أجب عن خمسةٍ فقط من الأسئلة النحوية الآتية :',
          style: 'apply',
          subKind: '',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 5,
          prompt: 'وضّح الفرق النحوي بين ما تحته خط في اثنتين فقط ممّا يأتي :',
          style: 'difference',
          itemCount: 3,
          layout: ExamItemLayout.vertical,
        ),
      ],
    ],
  ];

  /// Five structurally distinct Part-2 grammar archetypes preserving the
  /// official 35-mark `[[10, 5], [6, 4], [6, 4]]` degree matrix.
  static const List<List<List<_GrammarSlotSpec>>> _part2GrammarArchetypes =
      <List<List<_GrammarSlotSpec>>>[
    <List<_GrammarSlotSpec>>[
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'أجب عن خمسةٍ فقط ممّا يأتي :',
          style: 'apply',
          subKind: '',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 5,
          prompt: '',
          style: 'five_verbs',
          itemCount: 1,
          layout: ExamItemLayout.prose,
          proseInPrompt: true,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'أعرب ما تحته خط لثلاثٍ فقط ممّا يأتي :',
          style: 'irab',
          itemCount: 4,
          layout: ExamItemLayout.inline,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'ما الفرق بين ما تحته خط لاثنتين فقط ممّا يأتي :',
          style: 'difference',
          itemCount: 3,
          layout: ExamItemLayout.vertical,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'اختر الإجابة الصحيحة من بين الأقواس لثلاثٍ فقط :',
          style: 'mcq',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'استخرج الخبر وبيّن نوعه في اثنتين فقط من الجمل الآتية :',
          style: 'extract',
          subKind: 'khabar',
          itemCount: 3,
          layout: ExamItemLayout.inline,
        ),
      ],
    ],
    <List<_GrammarSlotSpec>>[
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'اختر الجواب الصحيح من بين الأقواس لخمسٍ فقط :',
          style: 'mcq',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 5,
          prompt: '',
          style: 'apply',
          subKind: 'prose_p2',
          itemCount: 1,
          layout: ExamItemLayout.prose,
          proseInPrompt: true,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'استخرج المطلوب بين القوسين لثلاثٍ فقط من الجمل الآتية :',
          style: 'extract',
          subKind: 'role_extract',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt:
              'قلْ ولا تقلْ (صحّح الخطأ اللغوي) لاثنتين فقط من العبارات الآتية :',
          style: 'apply',
          subKind: 'taqwim',
          itemCount: 3,
          layout: ExamItemLayout.vertical,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'مثّل في جملٍ مفيدةٍ مضبوطةٍ بالشكل لثلاثٍ فقط ممّا يأتي :',
          style: 'apply',
          subKind: 'tamtheel',
          itemCount: 4,
          layout: ExamItemLayout.inline,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'أعرب ما تحته خط في اثنتين فقط ممّا يأتي :',
          style: 'irab',
          itemCount: 3,
          layout: ExamItemLayout.inline,
        ),
      ],
    ],
    <List<_GrammarSlotSpec>>[
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'أعرب ما تحته خط لخمسٍ فقط من الجمل والنصوص الآتية :',
          style: 'irab',
          itemCount: 6,
          layout: ExamItemLayout.inline,
        ),
        _GrammarSlotSpec(
          degree: 5,
          prompt:
              'صوّب الخطأ اللغوي في خمسٍ فقط من العبارات الآتية (تقويم اللسان) :',
          style: 'apply',
          subKind: 'taqwim',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'أجب عن ثلاثةٍ فقط من الأسئلة النحوية الآتية :',
          style: 'apply',
          subKind: '',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'عيّن الخبر واذكر نوعه في اثنتين فقط من الجمل الآتية :',
          style: 'extract',
          subKind: 'khabar',
          itemCount: 3,
          layout: ExamItemLayout.inline,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'بيّن الفرق النحوي بين كل جملتين متقابلتين لثلاثٍ فقط :',
          style: 'difference',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'اختر الإجابة الصحيحة من بين الأقواس لأربعٍ فقط :',
          style: 'mcq',
          itemCount: 5,
          layout: ExamItemLayout.vertical,
        ),
      ],
    ],
    <List<_GrammarSlotSpec>>[
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'استخرج المطلوب بين القوسين لخمسٍ فقط من الجمل الآتية :',
          style: 'extract',
          subKind: 'role_extract',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 5,
          prompt: 'كوّن جملاً مفيدةً تشتمل على خمسةٍ فقط ممّا يأتي :',
          style: 'apply',
          subKind: 'tamtheel',
          itemCount: 6,
          layout: ExamItemLayout.inline,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'تخيّر الصواب من بين الأقواس لثلاثٍ فقط :',
          style: 'mcq',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'أجب عن اثنين فقط ممّا يأتي :',
          style: 'apply',
          subKind: '',
          itemCount: 3,
          layout: ExamItemLayout.vertical,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'أعرب ما تحته خط لثلاثٍ فقط ممّا يأتي :',
          style: 'irab',
          itemCount: 4,
          layout: ExamItemLayout.inline,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'وضّح الفرق بين التعبيرين اللذين تحتهما خط لاثنتين فقط :',
          style: 'difference',
          itemCount: 3,
          layout: ExamItemLayout.vertical,
        ),
      ],
    ],
    <List<_GrammarSlotSpec>>[
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt:
              'ما الفرق بين ما تحته خط لخمسٍ فقط من الجمل المتقابلة الآتية :',
          style: 'difference',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 5,
          prompt: '',
          style: 'apply',
          subKind: 'prose_p2',
          itemCount: 1,
          layout: ExamItemLayout.prose,
          proseInPrompt: true,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'هاتِ جملاً مفيدةً مضبوطةً بالشكل لثلاثٍ فقط ممّا يأتي :',
          style: 'apply',
          subKind: 'tamtheel',
          itemCount: 4,
          layout: ExamItemLayout.inline,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'استخرج المطلوب بين القوسين لاثنتين فقط ممّا يأتي :',
          style: 'extract',
          subKind: 'role_extract',
          itemCount: 3,
          layout: ExamItemLayout.vertical,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'أجب عمّا يأتي لثلاثٍ فقط :',
          style: 'apply',
          subKind: '',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'أعرب ما تحته خط في اثنتين فقط ممّا يأتي :',
          style: 'irab',
          itemCount: 3,
          layout: ExamItemLayout.inline,
        ),
      ],
    ],
  ];

  /// Five comprehensive (`both`) grammar archetypes balancing Part 1 and Part 2
  /// while preserving the `[[10, 5], [6, 4], [6, 4]]` degree matrix.
  static const List<List<List<_GrammarSlotSpec>>> _bothGrammarArchetypes =
      <List<List<_GrammarSlotSpec>>>[
    <List<_GrammarSlotSpec>>[
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'أجب عن خمسةٍ فقط ممّا يأتي :',
          style: 'apply',
          subKind: '',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 5,
          prompt: 'ميّز الأسماء المعربة من الأسماء المبنية فيما تحته خط :',
          style: 'murab_mabni',
          itemCount: 1,
          layout: ExamItemLayout.prose,
          partOverride: 'part1',
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'أعرب ما تحته خط لثلاثٍ فقط ممّا يأتي :',
          style: 'irab',
          itemCount: 4,
          layout: ExamItemLayout.inline,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'استخرج الخبر وبيّن نوعه في اثنتين فقط من الجمل الآتية :',
          style: 'extract',
          subKind: 'khabar',
          itemCount: 3,
          layout: ExamItemLayout.inline,
          partOverride: 'part2',
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'اختر الإجابة الصحيحة من بين الأقواس لثلاثٍ فقط :',
          style: 'mcq',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'ما الفرق بين ما تحته خط لاثنتين فقط ممّا يأتي :',
          style: 'difference',
          itemCount: 3,
          layout: ExamItemLayout.vertical,
        ),
      ],
    ],
    <List<_GrammarSlotSpec>>[
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'اختر الجواب الصحيح من بين الأقواس لخمسٍ فقط :',
          style: 'mcq',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 5,
          prompt: '',
          style: 'five_verbs',
          itemCount: 1,
          layout: ExamItemLayout.prose,
          proseInPrompt: true,
          partOverride: 'part2',
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'عيّن أسماء الإشارة والمشار إليه لثلاثٍ فقط ممّا يأتي :',
          style: 'ishara',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
          partOverride: 'part1',
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt:
              'قلْ ولا تقلْ (صحّح الخطأ اللغوي) لاثنتين فقط من العبارات الآتية :',
          style: 'apply',
          subKind: 'taqwim',
          itemCount: 3,
          layout: ExamItemLayout.vertical,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'استخرج المطلوب بين القوسين لثلاثٍ فقط من الجمل الآتية :',
          style: 'extract',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'أعرب ما تحته خط في اثنتين فقط ممّا يأتي :',
          style: 'irab',
          itemCount: 3,
          layout: ExamItemLayout.inline,
        ),
      ],
    ],
    <List<_GrammarSlotSpec>>[
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'أعرب ما تحته خط لخمسٍ فقط من الجمل والنصوص الآتية :',
          style: 'irab',
          itemCount: 6,
          layout: ExamItemLayout.inline,
        ),
        _GrammarSlotSpec(
          degree: 5,
          prompt: '',
          style: 'apply',
          subKind: 'prose_p1',
          itemCount: 1,
          layout: ExamItemLayout.prose,
          proseInPrompt: true,
          partOverride: 'part1',
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'مثّل في جملٍ مفيدةٍ مضبوطةٍ بالشكل لثلاثٍ فقط ممّا يأتي :',
          style: 'apply',
          subKind: 'tamtheel',
          itemCount: 4,
          layout: ExamItemLayout.inline,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'وضّح الفرق بين كل تعبيرين تحتهما خط لاثنتين فقط :',
          style: 'difference',
          itemCount: 3,
          layout: ExamItemLayout.vertical,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'أجب عن ثلاثةٍ فقط من الأسئلة النحوية الآتية :',
          style: 'apply',
          subKind: '',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'استخرج المطلوب بين القوسين لاثنتين فقط ممّا يأتي :',
          style: 'extract',
          subKind: 'role_extract',
          itemCount: 3,
          layout: ExamItemLayout.vertical,
          partOverride: 'part2',
        ),
      ],
    ],
    <List<_GrammarSlotSpec>>[
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt: 'استخرج المطلوب بين القوسين لخمسٍ فقط من الجمل الآتية :',
          style: 'extract',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 5,
          prompt:
              'صوّب الخطأ اللغوي في خمسٍ فقط من العبارات الآتية (تقويم اللسان) :',
          style: 'apply',
          subKind: 'taqwim',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'بيّن الفرق النحوي بين كل جملتين متقابلتين لثلاثٍ فقط :',
          style: 'difference',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'استخرج اسم الإشارة والمشار إليه من اثنتين فقط ممّا يأتي :',
          style: 'ishara',
          itemCount: 3,
          layout: ExamItemLayout.vertical,
          partOverride: 'part1',
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'كوّن جملاً مفيدةً تشتمل على ثلاثةٍ فقط ممّا يأتي :',
          style: 'apply',
          subKind: 'tamtheel',
          itemCount: 4,
          layout: ExamItemLayout.inline,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'عيّن الخبر واذكر نوعه في اثنتين فقط من الجمل الآتية :',
          style: 'extract',
          subKind: 'khabar',
          itemCount: 3,
          layout: ExamItemLayout.inline,
          partOverride: 'part2',
        ),
      ],
    ],
    <List<_GrammarSlotSpec>>[
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 10,
          prompt:
              'ما الفرق بين ما تحته خط لخمسٍ فقط من الجمل المتقابلة الآتية :',
          style: 'difference',
          itemCount: 6,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 5,
          prompt: '',
          style: 'apply',
          subKind: 'prose_p2',
          itemCount: 1,
          layout: ExamItemLayout.prose,
          proseInPrompt: true,
          partOverride: 'part2',
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'أجب عمّا يأتي لثلاثٍ فقط :',
          style: 'apply',
          subKind: '',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt: 'أعرب ما تحته خط في اثنتين فقط ممّا يأتي :',
          style: 'irab',
          itemCount: 3,
          layout: ExamItemLayout.inline,
        ),
      ],
      <_GrammarSlotSpec>[
        _GrammarSlotSpec(
          degree: 6,
          prompt: 'تخيّر الإجابة الصحيحة من بين الأقواس لثلاثٍ فقط :',
          style: 'mcq',
          itemCount: 4,
          layout: ExamItemLayout.vertical,
        ),
        _GrammarSlotSpec(
          degree: 4,
          prompt:
              'قلْ ولا تقلْ (صحّح الخطأ اللغوي) لاثنتين فقط من العبارات الآتية :',
          style: 'apply',
          subKind: 'taqwim',
          itemCount: 3,
          layout: ExamItemLayout.vertical,
        ),
      ],
    ],
  ];

  static const List<_OrthographyArchetype> _part1OrthographyArchetypes =
      <_OrthographyArchetype>[
    _OrthographyArchetype(
      degrees: <int>[5, 6, 4],
      styles: <String>['ortho_rule', 'sun_moon', 'tanween_reason'],
    ),
    _OrthographyArchetype(
      degrees: <int>[5, 5, 5],
      styles: <String>['sun_moon', 'ortho_correct', 'ortho_rule'],
    ),
    _OrthographyArchetype(
      degrees: <int>[6, 5, 4],
      styles: <String>['tanween_reason', 'ortho_rule', 'ortho_correct'],
    ),
    _OrthographyArchetype(
      degrees: <int>[5, 5, 5],
      styles: <String>['ortho_correct', 'sun_moon', 'tanween_reason'],
    ),
  ];

  static const List<_OrthographyArchetype> _part2OrthographyArchetypes =
      <_OrthographyArchetype>[
    _OrthographyArchetype(
      degrees: <int>[5, 5, 5],
      styles: <String>['ortho_rule', 'ortho_correct', 'ortho_rule'],
      preferListFlags: <bool?>[false, true, true],
    ),
    _OrthographyArchetype(
      degrees: <int>[5, 6, 4],
      styles: <String>['ortho_correct', 'ortho_rule', 'ortho_correct'],
      preferListFlags: <bool?>[true, false, true],
    ),
    _OrthographyArchetype(
      degrees: <int>[6, 5, 4],
      styles: <String>['ortho_rule', 'ortho_rule', 'ortho_correct'],
      preferListFlags: <bool?>[true, false, true],
    ),
    _OrthographyArchetype(
      degrees: <int>[5, 5, 5],
      styles: <String>['ortho_correct', 'ortho_rule', 'ortho_rule'],
      preferListFlags: <bool?>[true, true, false],
    ),
  ];

  static const List<_OrthographyArchetype> _bothOrthographyArchetypes =
      <_OrthographyArchetype>[
    _OrthographyArchetype(
      degrees: <int>[5, 6, 4],
      styles: <String>['ortho_rule', 'sun_moon', 'ortho_correct'],
      partTargets: <String>['part2', 'part1', 'part2'],
    ),
    _OrthographyArchetype(
      degrees: <int>[5, 5, 5],
      styles: <String>['tanween_reason', 'ortho_rule', 'ortho_correct'],
      partTargets: <String>['part1', 'part2', 'part1'],
    ),
    _OrthographyArchetype(
      degrees: <int>[6, 5, 4],
      styles: <String>['ortho_correct', 'ortho_rule', 'ortho_rule'],
      partTargets: <String>['part2', 'part1', 'part2'],
    ),
    _OrthographyArchetype(
      degrees: <int>[5, 5, 5],
      styles: <String>['ortho_rule', 'ortho_correct', 'sun_moon'],
      partTargets: <String>['part1', 'part2', 'part1'],
    ),
  ];

  static String _examTitleForScope(String scope) => scope == 'part1'
      ? 'أسئلة امتحان نصف السنة'
      : scope == 'part2'
          ? 'أسئلة امتحان الفصل الثاني'
          : 'أسئلة امتحان نهاية السنة';

  /// Default round/term line of a generated paper: الدور الأول for every
  /// scope (the quick chips offer الدور/الفصل options; نصف السنة was
  /// removed from them and the field stays free text).
  static const String defaultRoundLine = 'الدور الأول';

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
        roundLine: defaultRoundLine,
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
        roundLine: defaultRoundLine,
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

  static Set<String> _collectOrthographySignatures(
    ExamQuestionSection section,
  ) {
    final signatures = <String>{};
    for (final q in section.questions) {
      for (final b in q.branches) {
        signatures.add(_orthoSignature(b.prompt, b.items));
      }
    }
    return signatures;
  }

  static String _conceptOf(String concept, String fallbackId) {
    final trimmed = concept.trim();
    return trimmed.isEmpty ? fallbackId : trimmed;
  }

  List<T> _orderByUnitAndLexicalDiversity<T>(
    List<T> items, {
    required String Function(T) unitOf,
    required Set<String> Function(T) anchorsOf,
    required Set<String> paperAnchors,
    required Set<String> recentAnchors,
  }) {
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

    int lexicalPenalty(T item) {
      final anchors = anchorsOf(item);
      if (anchors.isEmpty) {
        return 0;
      }
      var score = 0;
      for (final anchor in anchors) {
        if (paperAnchors.contains(anchor)) {
          score += 4;
        } else if (recentAnchors.contains(anchor)) {
          score += 1;
        }
      }
      return score;
    }

    for (final bucket in buckets.values) {
      bucket.sort((a, b) => lexicalPenalty(a).compareTo(lexicalPenalty(b)));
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
    required String Function(T) conceptOf,
    required String Function(T) unitOf,
    required Set<String> Function(T) anchorsOf,
    required bool Function(T) isImmediatePrevItem,
    required bool Function(T) isUsedInThisPaper,
    required Set<String> usedConceptsInPaper,
    required Set<String> paperAnchors,
    required Set<String> recentIds,
    required Set<String> recentConcepts,
  }) {
    if (count <= 0 || pool.isEmpty) {
      return <T>[];
    }
    final available = pool
        .where(
          (item) =>
              !isUsedInThisPaper(item) &&
              !usedConceptsInPaper.contains(conceptOf(item)),
        )
        .toList(growable: false);
    if (available.isEmpty) {
      return <T>[];
    }

    bool isRecentlySeen(T item) =>
        recentIds.contains(idOf(item)) ||
        recentConcepts.contains(conceptOf(item));

    var fresh = available
        .where((item) => !isImmediatePrevItem(item) && !isRecentlySeen(item))
        .toList(growable: false);
    var seenNotCurrent = available
        .where((item) => !isImmediatePrevItem(item) && isRecentlySeen(item))
        .toList(growable: false);
    final currentOnly =
        available.where(isImmediatePrevItem).toList(growable: false);

    // Cycle-fair reset scoped strictly to this pool when fresh items cannot
    // satisfy `count`, while keeping the immediate previous paper excluded.
    if (fresh.length < count && seenNotCurrent.isNotEmpty) {
      for (final item in pool) {
        recentIds.remove(idOf(item));
        recentConcepts.remove(conceptOf(item));
      }
      fresh = available
          .where((item) => !isImmediatePrevItem(item))
          .toList(growable: false);
      seenNotCurrent = <T>[];
    }

    final recentAnchors = _history.recentLexicalAnchors;
    final orderedCandidates = <T>[
      ..._orderByUnitAndLexicalDiversity(
        fresh,
        unitOf: unitOf,
        anchorsOf: anchorsOf,
        paperAnchors: paperAnchors,
        recentAnchors: recentAnchors,
      ),
      ..._orderByUnitAndLexicalDiversity(
        seenNotCurrent,
        unitOf: unitOf,
        anchorsOf: anchorsOf,
        paperAnchors: paperAnchors,
        recentAnchors: recentAnchors,
      ),
      ..._orderByUnitAndLexicalDiversity(
        currentOnly,
        unitOf: unitOf,
        anchorsOf: anchorsOf,
        paperAnchors: paperAnchors,
        recentAnchors: recentAnchors,
      ),
    ];

    final picked = <T>[];
    for (final candidate in orderedCandidates) {
      if (picked.length >= count) {
        break;
      }
      final cid = conceptOf(candidate);
      if (usedConceptsInPaper.contains(cid)) {
        continue;
      }
      picked.add(candidate);
      usedConceptsInPaper.add(cid);
      recentIds.add(idOf(candidate));
      recentConcepts.add(cid);
      paperAnchors.addAll(anchorsOf(candidate));
    }
    return picked;
  }

  List<T> _pickSmartItems<T>({
    required List<T> pool,
    required int count,
    required String scope,
    required String Function(T) idOf,
    required String Function(T) conceptOf,
    required String Function(T) partOf,
    required String Function(T) unitOf,
    required Set<String> Function(T) anchorsOf,
    required bool Function(T) isImmediatePrevItem,
    required bool Function(T) isUsedInThisPaper,
    required Set<String> usedConceptsInPaper,
    required Set<String> paperAnchors,
    required Set<String> recentIds,
    required Set<String> recentConcepts,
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
          conceptOf: conceptOf,
          unitOf: unitOf,
          anchorsOf: anchorsOf,
          isImmediatePrevItem: isImmediatePrevItem,
          isUsedInThisPaper: isUsedInThisPaper,
          usedConceptsInPaper: usedConceptsInPaper,
          paperAnchors: paperAnchors,
          recentIds: recentIds,
          recentConcepts: recentConcepts,
        );
        final chosenIds = pickedP1.map(idOf).toSet();
        final pickedP2 = _pickFromSinglePool<T>(
          pool: p2,
          count: targetP2,
          idOf: idOf,
          conceptOf: conceptOf,
          unitOf: unitOf,
          anchorsOf: anchorsOf,
          isImmediatePrevItem: isImmediatePrevItem,
          isUsedInThisPaper: (item) =>
              isUsedInThisPaper(item) || chosenIds.contains(idOf(item)),
          usedConceptsInPaper: usedConceptsInPaper,
          paperAnchors: paperAnchors,
          recentIds: recentIds,
          recentConcepts: recentConcepts,
        );
        final combined = <T>[...pickedP1, ...pickedP2];
        if (combined.length < count) {
          final usedIds = combined.map(idOf).toSet();
          final topUp = _pickFromSinglePool<T>(
            pool: pool,
            count: count - combined.length,
            idOf: idOf,
            conceptOf: conceptOf,
            unitOf: unitOf,
            anchorsOf: anchorsOf,
            isImmediatePrevItem: isImmediatePrevItem,
            isUsedInThisPaper: (item) =>
                isUsedInThisPaper(item) || usedIds.contains(idOf(item)),
            usedConceptsInPaper: usedConceptsInPaper,
            paperAnchors: paperAnchors,
            recentIds: recentIds,
            recentConcepts: recentConcepts,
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
      conceptOf: conceptOf,
      unitOf: unitOf,
      anchorsOf: anchorsOf,
      isImmediatePrevItem: isImmediatePrevItem,
      isUsedInThisPaper: isUsedInThisPaper,
      usedConceptsInPaper: usedConceptsInPaper,
      paperAnchors: paperAnchors,
      recentIds: recentIds,
      recentConcepts: recentConcepts,
    );
  }

  ArabicExamPaper _buildSmartGeneratedPaper({
    required String scope,
    required ExamHeader baseHeader,
    required ExamTypography typography,
  }) {
    bool matchPart(String p) => scope == 'both' || p == scope;

    // Exclude items from BOTH this controller's current paper and the shared
    // history's immediate previous paper so recreating the controller or
    // reopening the screen never echoes the preceding paper.
    final prevCompTexts = <String>{
      if (_hasPaper) ..._paper.composition.topics.map((t) => t.trim()),
      if (_history.lastPaper != null)
        ..._history.lastPaper!.composition.topics.map((t) => t.trim()),
    };
    final prevGrammarTexts = <String>{
      if (_hasPaper) ..._collectSectionTexts(_paper.grammar),
      if (_history.lastPaper != null)
        ..._collectSectionTexts(_history.lastPaper!.grammar),
    };
    final prevOrthoSignatures = <String>{
      if (_hasPaper) ..._collectOrthographySignatures(_paper.orthography),
      if (_history.lastPaper != null)
        ..._collectOrthographySignatures(_history.lastPaper!.orthography),
    };

    final paperAnchors = <String>{};

    // 1. Composition (2 prompts, 30 marks, distinct concepts)
    final compPool = examBank.compositionTopics
        .where((c) => matchPart(c.part))
        .toList(growable: false);
    final effectiveComp =
        compPool.isNotEmpty ? compPool : examBank.compositionTopics;
    final usedCompTexts = <String>{};
    final usedCompConcepts = <String>{};
    final chosenComp = _pickSmartItems<CompositionBankItem>(
      pool: effectiveComp,
      count: 2,
      scope: scope,
      idOf: (c) => c.id,
      conceptOf: (c) => _conceptOf(c.concept, c.id),
      partOf: (c) => c.part,
      unitOf: (c) => c.unitId,
      anchorsOf: (c) => extractLexicalAnchors('${c.title} ${c.text}'),
      isImmediatePrevItem: (c) => prevCompTexts.contains(c.text.trim()),
      isUsedInThisPaper: (c) => usedCompTexts.contains(c.text.trim()),
      usedConceptsInPaper: usedCompConcepts,
      paperAnchors: paperAnchors,
      recentIds: _history.recentCompositionIds,
      recentConcepts: _history.recentCompositionConcepts,
    ).map((c) {
      usedCompTexts.add(c.text.trim());
      return c.text;
    }).toList(growable: false);

    // 2. Grammar (35 marks across rotated structural archetypes)
    final gPool = examBank.grammarItems
        .where((g) => matchPart(g.part))
        .toList(growable: false);
    final effectiveG = gPool.isNotEmpty ? gPool : examBank.grammarItems;
    final grammarSection = _generateGrammarSection(
      scope: scope,
      effectivePool: effectiveG,
      prevGrammarTexts: prevGrammarTexts,
      paperAnchors: paperAnchors,
    );

    // 3. Orthography (15 marks across rotated 3-branch style archetypes)
    final oPool = examBank.orthographyItems
        .where((o) => matchPart(o.part))
        .toList(growable: false);
    final effectiveO = oPool.isNotEmpty ? oPool : examBank.orthographyItems;
    final orthographySection = _generateOrthographySection(
      scope: scope,
      effectivePool: effectiveO,
      prevOrthoSignatures: prevOrthoSignatures,
      paperAnchors: paperAnchors,
    );

    final blueprints = examBank.officialTemplates
        .where((t) => t.part == (scope == 'part1' ? 'part1' : 'part2'))
        .toList(growable: false);
    final compositionSection = blueprints.isNotEmpty
        ? blueprints[_rng.nextInt(blueprints.length)]
            .composition
            .copyWith(topics: chosenComp)
        : ExamCompositionSection(
            degree: 30,
            prompt: 'اكتب في أحد الموضوعين الآتيين :',
            topics: chosenComp,
          );

    final generated = ArabicExamPaper(
      header: baseHeader,
      composition: compositionSection,
      grammar: grammarSection,
      orthography: orthographySection,
      typography: typography,
    );

    _history.recordAnchorWindow(paperAnchors);
    _history.lastPaper = generated;
    return generated;
  }

  ExamQuestionSection _generateGrammarSection({
    required String scope,
    required List<GrammarBankItem> effectivePool,
    required Set<String> prevGrammarTexts,
    required Set<String> paperAnchors,
  }) {
    final archetypes = scope == 'part1'
        ? _part1GrammarArchetypes
        : scope == 'part2'
            ? _part2GrammarArchetypes
            : _bothGrammarArchetypes;
    final archetypeIndex = _history.nextGrammarArchetypeIndex(
      scope,
      archetypes.length,
      _rng,
    );
    final archetype = archetypes[archetypeIndex];

    final usedGrammarTexts = <String>{};
    final usedGrammarConcepts = <String>{};
    const branchLetters = <String>['أ', 'ب', 'ج', 'د'];

    final questions = <ExamQuestionBlock>[];
    for (var qi = 0; qi < archetype.length; qi++) {
      final slotSpecs = archetype[qi];
      final branches = <ExamBranch>[];
      for (var bi = 0; bi < slotSpecs.length; bi++) {
        final spec = slotSpecs[bi];
        final letter = slotSpecs.length == 1 ? '' : branchLetters[bi];
        branches.add(
          _buildGrammarSlotBranch(
            letter: letter,
            spec: spec,
            scope: scope,
            effectivePool: effectivePool,
            prevGrammarTexts: prevGrammarTexts,
            usedGrammarTexts: usedGrammarTexts,
            usedGrammarConcepts: usedGrammarConcepts,
            paperAnchors: paperAnchors,
          ),
        );
      }
      questions.add(ExamQuestionBlock(number: qi + 1, branches: branches));
    }

    return const ExamQuestionSection(
      degree: 35,
      questions: <ExamQuestionBlock>[],
    ).withQuestions(questions);
  }

  ExamBranch _buildGrammarSlotBranch({
    required String letter,
    required _GrammarSlotSpec spec,
    required String scope,
    required List<GrammarBankItem> effectivePool,
    required Set<String> prevGrammarTexts,
    required Set<String> usedGrammarTexts,
    required Set<String> usedGrammarConcepts,
    required Set<String> paperAnchors,
  }) {
    final slotScope = spec.partOverride ?? scope;
    final basePool = spec.partOverride == null
        ? effectivePool
        : effectivePool
            .where((g) => g.part == spec.partOverride)
            .toList(growable: false);
    final scopedPool = basePool.isNotEmpty ? basePool : effectivePool;

    bool isUnused(GrammarBankItem g) =>
        !usedGrammarTexts.contains(g.text.trim()) &&
        !usedGrammarConcepts.contains(_conceptOf(g.concept, g.id));

    List<GrammarBankItem> candidatePool = scopedPool.where((g) {
      if (g.style != spec.style) {
        return false;
      }
      if (spec.subKind != null && g.subKind != spec.subKind) {
        return false;
      }
      return true;
    }).toList(growable: false);

    if (candidatePool.where(isUnused).length < spec.itemCount) {
      candidatePool = scopedPool
          .where((g) => g.style == spec.style)
          .toList(growable: false);
    }
    if (candidatePool.where(isUnused).length < spec.itemCount) {
      candidatePool = scopedPool;
    }
    if (candidatePool.where(isUnused).length < spec.itemCount) {
      candidatePool = examBank.grammarItems;
    }

    final picked = _pickSmartItems<GrammarBankItem>(
      pool: candidatePool,
      count: spec.itemCount,
      scope: slotScope,
      idOf: (g) => g.id,
      conceptOf: (g) => _conceptOf(g.concept, g.id),
      partOf: (g) => g.part,
      unitOf: (g) => g.unitId,
      anchorsOf: (g) => extractLexicalAnchors(g.text),
      isImmediatePrevItem: (g) => prevGrammarTexts.contains(g.text.trim()),
      isUsedInThisPaper: (g) => usedGrammarTexts.contains(g.text.trim()),
      usedConceptsInPaper: usedGrammarConcepts,
      paperAnchors: paperAnchors,
      recentIds: _history.recentGrammarIds,
      recentConcepts: _history.recentGrammarConcepts,
    );

    for (final item in picked) {
      usedGrammarTexts.add(item.text.trim());
    }

    if (spec.proseInPrompt && picked.isNotEmpty) {
      return ExamBranch(
        branch: letter,
        prompt: picked.first.text,
        degree: spec.degree,
        items: const <String>[],
        itemLayout: ExamItemLayout.prose,
      );
    }

    return ExamBranch(
      branch: letter,
      prompt: spec.prompt.isEmpty ? 'أجب عمّا يأتي :' : spec.prompt,
      degree: spec.degree,
      items: picked.map((e) => e.text).toList(growable: false),
      itemLayout: spec.layout,
    );
  }

  ExamQuestionSection _generateOrthographySection({
    required String scope,
    required List<OrthographyBankItem> effectivePool,
    required Set<String> prevOrthoSignatures,
    required Set<String> paperAnchors,
  }) {
    final archetypes = scope == 'part1'
        ? _part1OrthographyArchetypes
        : scope == 'part2'
            ? _part2OrthographyArchetypes
            : _bothOrthographyArchetypes;
    final archetypeIndex = _history.nextOrthographyArchetypeIndex(
      scope,
      archetypes.length,
      _rng,
    );
    final archetype = archetypes[archetypeIndex];

    final usedSignatures = <String>{};
    final usedConcepts = <String>{};
    const branchLetters = <String>['أ', 'ب', 'ج'];
    final branches = <ExamBranch>[];

    for (var i = 0; i < archetype.degrees.length; i++) {
      final degree = archetype.degrees[i];
      final targetStyle = archetype.styles[i];
      final targetPart = archetype.partTargets?[i];
      final preferList = archetype.preferListFlags?[i];

      bool isUnused(OrthographyBankItem o) =>
          !usedSignatures.contains(_orthoSignature(o.prompt, o.items)) &&
          !usedConcepts.contains(_conceptOf(o.concept, o.id));

      var pool = effectivePool;
      if (targetPart != null) {
        final byPart =
            pool.where((o) => o.part == targetPart).toList(growable: false);
        if (byPart.any(isUnused)) {
          pool = byPart;
        }
      }

      var styled =
          pool.where((o) => o.style == targetStyle).toList(growable: false);
      if (preferList != null) {
        final shaped = styled
            .where((o) => preferList ? o.items.isNotEmpty : o.items.isEmpty)
            .toList(growable: false);
        if (shaped.any(isUnused)) {
          styled = shaped;
        }
      }
      if (!styled.any(isUnused)) {
        styled = pool;
      }
      if (!styled.any(isUnused)) {
        styled = effectivePool;
      }
      if (!styled.any(isUnused)) {
        styled = examBank.orthographyItems;
      }

      final picked = _pickFromSinglePool<OrthographyBankItem>(
        pool: styled,
        count: 1,
        idOf: (o) => o.id,
        conceptOf: (o) => _conceptOf(o.concept, o.id),
        unitOf: (o) => o.unitId,
        anchorsOf: (o) =>
            extractLexicalAnchors('${o.prompt} ${o.items.join(' ')}'),
        isImmediatePrevItem: (o) =>
            prevOrthoSignatures.contains(_orthoSignature(o.prompt, o.items)),
        isUsedInThisPaper: (o) =>
            usedSignatures.contains(_orthoSignature(o.prompt, o.items)),
        usedConceptsInPaper: usedConcepts,
        paperAnchors: paperAnchors,
        recentIds: _history.recentOrthographyIds,
        recentConcepts: _history.recentOrthographyConcepts,
      );

      if (picked.isNotEmpty) {
        final chosen = picked.single;
        usedSignatures.add(_orthoSignature(chosen.prompt, chosen.items));
        branches.add(
          ExamBranch(
            branch: branchLetters[i],
            prompt: chosen.prompt,
            degree: degree,
            items: List<String>.from(chosen.items),
            itemLayout: chosen.itemLayout,
          ),
        );
      } else {
        branches.add(
          ExamBranch(
            branch: branchLetters[i],
            prompt: 'أجب عمّا يأتي :',
            degree: degree,
            items: const <String>[],
            itemLayout: ExamItemLayout.prose,
          ),
        );
      }
    }

    return const ExamQuestionSection(
      degree: 15,
      questions: <ExamQuestionBlock>[],
    ).withQuestions(<ExamQuestionBlock>[
      ExamQuestionBlock(number: 1, branches: branches),
    ]);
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
    if (questionIndex < 0 || questionIndex >= section.questions.length) {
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
    if (questionIndex < 0 || questionIndex >= section.questions.length) {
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
