/// PDF rendering for the daily and annual study-plan sheets.
///
/// Both plans are composed by [PlanSheetComposer] — the composition the app
/// paints on screen as real A4 pages — so the printed file reproduces the
/// on-screen sheet exactly: same pagination, font, font sizes, line spacing
/// and row spacing, with embedded Arabic fonts and no external assets.
///
/// The daily plan follows the arrangement of the sample خطة يومية file:
/// a cover page (خطة يومية / اللغة العربية / للصف الأول المتوسط / الأستاذ)
/// followed by the A4 pages of each topic with the header rows, the colored
/// section headings (الأهداف العامة، الهدف الخاص، التمهيد، العرض، الوسائل
/// التعليمية) and the complete topic content under العرض.
///
/// The annual plan is one organized table: a title band and column header
/// repeated on every page, a row per curriculum section, numbered unit rows
/// and a totals band.
library;

import 'package:flutter/services.dart';

import '../domain/models/study_plan.dart';
import 'daily_plan_shaped_pdf.dart';

class StudyPlanPdf {
  const StudyPlanPdf._();

  static void _validate(StudyPlanSettings settings) {
    if (!settings.isValid) {
      throw ArgumentError.value(
        settings,
        'settings',
        'Font sizes must be within '
            '${StudyPlanSettings.minFontSize}..${StudyPlanSettings.maxFontSize}; '
            'line spacing within '
            '${StudyPlanSettings.minLineSpacing}..${StudyPlanSettings.maxLineSpacing}; '
            'row spacing within '
            '${StudyPlanSettings.minRowSpacing}..${StudyPlanSettings.maxRowSpacing}',
      );
    }
  }

  /// Renders [plans] for [mode] to A4 PDF bytes. Typography, spacing and
  /// column visibility come from the plan settings; an invalid setting is
  /// rejected before rendering so the printed sheet is never malformed.
  /// [teacherName] is printed on the daily cover, on the annual title band
  /// and on the top furniture line of every content page together with
  /// [schoolName] (teacher at the right edge, school at the left).
  static Future<Uint8List> buildPlanPdfBytes({
    required StudyPlanMode mode,
    required StudyPlans plans,
    required AssetBundle bundle,
    String? teacherName,
    String? schoolName,
  }) async {
    _validate(plans.settings);
    if (mode == StudyPlanMode.daily) {
      return DailyPlanShapedPdf.build(
        plans: plans,
        bundle: bundle,
        entries: plans.dailyEntries,
        includeCover: true,
        teacherName: teacherName,
        schoolName: schoolName,
      );
    }
    return DailyPlanShapedPdf.buildAnnual(
      plans: plans,
      bundle: bundle,
      teacherName: teacherName,
      schoolName: schoolName,
    );
  }

  /// Renders a single daily-plan topic to its own A4 PDF — the same
  /// arranged sheet pages the whole-plan export prints for this entry.
  static Future<Uint8List> buildTopicPdfBytes({
    required DailyPlanEntry entry,
    required StudyPlans plans,
    required AssetBundle bundle,
    String? teacherName,
    String? schoolName,
  }) async {
    _validate(plans.settings);
    return DailyPlanShapedPdf.build(
      plans: plans,
      bundle: bundle,
      entries: <DailyPlanEntry>[entry],
      includeCover: false,
      teacherName: teacherName,
      schoolName: schoolName,
    );
  }
}
