/// Typography settings for printing unit questions & model answers as A4 PDF.
library;

import 'sheet_insert.dart';

enum QuestionPrintFont {
  plex(
    'IBMPlexSansArabic',
    'IBM Plex Sans Arabic (واضح وحديث)',
    'assets/fonts/IBMPlexSansArabic-Regular.ttf',
    'assets/fonts/IBMPlexSansArabic-Bold.ttf',
  ),
  amiri(
    'Amiri',
    'Amiri (نسخ مطبعي كلاسيكي)',
    'assets/fonts/Amiri-Regular.ttf',
    'assets/fonts/Amiri-Bold.ttf',
  ),
  cairo(
    'Cairo',
    'Cairo (عصري متوازن)',
    'assets/fonts/Cairo-Regular.ttf',
    'assets/fonts/Cairo-Bold.ttf',
  ),
  tajawal(
    'Tajawal',
    'Tajawal (مريح للقراءة)',
    'assets/fonts/Tajawal-Regular.ttf',
    'assets/fonts/Tajawal-Bold.ttf',
  ),
  almarai(
    'Almarai',
    'Almarai (مختصر أنيق)',
    'assets/fonts/Almarai-Regular.ttf',
    'assets/fonts/Almarai-Bold.ttf',
  ),
  kufi(
    'NotoKufiArabic',
    'Noto Kufi Arabic (كوفي هندسي)',
    'assets/fonts/NotoKufiArabic-Regular.ttf',
    'assets/fonts/NotoKufiArabic-Bold.ttf',
  );

  const QuestionPrintFont(
    this.family,
    this.label,
    this.regularAsset,
    this.boldAsset,
  );

  final String family;
  final String label;
  final String regularAsset;
  final String boldAsset;

  /// The embedded font's OpenType family name used by Word, which may differ
  /// from Flutter's local family alias.
  String get wordFamily => switch (this) {
        QuestionPrintFont.plex => 'IBM Plex Sans Arabic',
        QuestionPrintFont.kufi => 'Noto Kufi Arabic',
        _ => family,
      };
}

/// Visual style of the hairline page frame drawn along the margins of the
/// plan sheets and the student summary.
///
/// The frame always keeps [contentInset] points of clearance from the
/// content box so it never touches the text.
enum SheetFrameStyle {
  /// No frame (the classic sheet).
  none('بدون'),

  /// One continuous hairline.
  solid('مستمر'),

  /// Dashed hairline.
  dashed('متقطع'),

  /// Two parallel hairlines.
  doubleLine('مزدوج');

  const SheetFrameStyle(this.label);

  /// Short Arabic name shown on the frame chips.
  final String label;

  /// Clearance between the content box and the frame, in points — four
  /// steps of the 4 pt notch (2 existing + 2 more, per the spec).
  static const double contentInset = 16;

  /// Dash/gap lengths of the [dashed] style, in points.
  static const double dashOn = 6;
  static const double dashOff = 4;

  /// `w:pgBorders` value for the Word export; null when no frame.
  String? get docxBorderValue => switch (this) {
        SheetFrameStyle.none => null,
        SheetFrameStyle.solid => 'single',
        SheetFrameStyle.dashed => 'dashed',
        SheetFrameStyle.doubleLine => 'double',
      };
}

/// Page-margin size offered for the plan sheets and the student summary.
///
/// [auto] keeps each renderer's current width (A4 composer 28pt, Word
/// 720 twips, summary PDF 32pt); the other presets are fixed point sizes
/// applied identically everywhere.
enum SheetMarginPreset {
  auto('تلقائي'),
  normal('عادي'),
  tight('ضيق'),
  moderate('معتدل');

  const SheetMarginPreset(this.label);

  /// Short Arabic name shown on the margin chips.
  final String label;

  /// The margin in PDF points for this preset, keeping [current] when the
  /// preset is [auto].
  double resolve({required double current}) => switch (this) {
        SheetMarginPreset.auto => current,
        SheetMarginPreset.normal => 44,
        SheetMarginPreset.tight => 16,
        SheetMarginPreset.moderate => 36,
      };
}

/// What the student-summary printer produces.
enum QuestionPrintMode {
  /// Official-style questions with model answers underneath each question.
  questionsAnswers,

  /// Grammar summary only (rules, examples and irab) without any questions.
  summaryOnly;

  /// Short Arabic label shown in the mode selector.
  String get label => switch (this) {
        QuestionPrintMode.questionsAnswers => 'أسئلة وأجوبة',
        QuestionPrintMode.summaryOnly => 'ملخص فقط',
      };
}

class QuestionPrintSettings {
  const QuestionPrintSettings({
    this.font = QuestionPrintFont.plex,
    this.bodyFontSize = defaultBodyFontSize,
    this.headingFontSize = defaultHeadingFontSize,
    this.includeAnswers = true,
    this.compactLines = false,
    this.frameStyle = SheetFrameStyle.none,
    this.marginPreset = SheetMarginPreset.auto,
    this.inserts = const <SheetInsert>[],
  });

  static const int minFontSize = 9;
  static const int maxFontSize = 24;
  static const int defaultBodyFontSize = 12;
  static const int defaultHeadingFontSize = 15;

  final QuestionPrintFont font;
  final int bodyFontSize;
  final int headingFontSize;
  final bool includeAnswers;

  /// Tight line spacing for dense handouts; shared by both print modes.
  final bool compactLines;

  /// Frame style drawn along the page margins (summary mode only).
  final SheetFrameStyle frameStyle;

  /// Margin size of the summary pages (summary mode only).
  final SheetMarginPreset marginPreset;

  /// Pictures and shapes appended after the summary content
  /// (summary mode only).
  final List<SheetInsert> inserts;

  static bool isValidFontSize(int? value) =>
      value != null && value >= minFontSize && value <= maxFontSize;

  bool get isValid =>
      isValidFontSize(bodyFontSize) && isValidFontSize(headingFontSize);

  /// PDF line spacing in points (compact mode packs lines closer together).
  double get pdfLineSpacing => compactLines ? 1.5 : 4;

  /// Vertical gap after each question / summary line in points.
  double get pdfItemGap => compactLines ? 3 : 8;

  /// Vertical gap before each section / topic heading in points.
  double get pdfHeadingGap => compactLines ? 6 : 10;
}
