import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/dimens.dart';
import '../../domain/models/study_plan.dart';

/// One daily-plan topic rendered exactly like a page of the sample خطة
/// يومية file:
///
/// - centered subject title (اللغة العربية),
/// - header rows: اليوم والتاريخ + المادة، ثم الموضوع + الصف والشعبة,
/// - an asterisks separator,
/// - section headings visually distinct from the body (الأهداف العامة،
///   الهدف الخاص، التمهيد، العرض، الوسائل التعليمية) with colored labels,
/// - the العرض section shows [DailyPlanEntry.content] in full — it wraps
///   and is never truncated.
///
/// Every text comes from the entry, so the whole sheet is freely editable
/// through the day editor. The page itself is read-only display chrome.
class DailyTopicPage extends StatelessWidget {
  const DailyTopicPage({
    super.key,
    required this.entry,
    required this.visible,
    required this.headingSize,
    required this.bodySize,
    required this.paper,
    required this.border,
    this.lineSpacing = 0,
    this.onEdit,
  });

  final DailyPlanEntry entry;
  final Set<String> visible;
  final double headingSize;
  final double bodySize;
  final double lineSpacing;
  final Color paper;
  final Color border;

  /// When non-null, an edit (تعديل) button is shown beside the title so the
  /// teacher can open the full day editor from inside the sheet.
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final ink = isDark ? AppColors.nightInk : AppColors.ink;
    final muted = isDark ? AppColors.nightMuted : AppColors.inkMuted;
    // Headings use the sample file's warm red so they stand apart from the
    // black body content (للتمييز).
    final heading = isDark ? AppColors.terracottaLight : AppColors.terracotta;

    final subject = entry.subject.isNotEmpty
        ? entry.subject
        : subjectForFocus(entry.focus);
    final topicTitle = entry.topicTitle.isNotEmpty
        ? entry.topicTitle
        : entry.focus;
    final grade =
        entry.grade.isNotEmpty ? entry.grade : DailyPlanSheetDefaults.grade;
    final generalGoals = entry.generalGoals.isNotEmpty
        ? entry.generalGoals
        : DailyPlanSheetDefaults.generalGoals;
    final aids = entry.aids.isNotEmpty
        ? entry.aids
        : DailyPlanSheetDefaults.aids;
    final dayAndDate = entry.dateText.isEmpty
        ? (entry.dayLabel.isEmpty ? '—' : entry.dayLabel)
        : '${entry.dayLabel.isEmpty ? '—' : entry.dayLabel} — ${entry.dateText}';

    final showDone = visible.contains('done') && entry.done;
    final showEdit = onEdit != null;
    final trailingWidth =
        (showDone ? 30.0 : 0.0) + (showEdit ? 48.0 : 0.0);

    final bodyTextStyle = TextStyle(
      fontSize: bodySize,
      height: 1.2 + lineSpacing / bodySize,
      color: ink,
    );
    final headingTextStyle = TextStyle(
      fontSize: bodySize * 1.05,
      fontWeight: FontWeight.w800,
      color: heading,
      height: 1.2 + lineSpacing / bodySize,
    );

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: paper,
        border: Border.all(color: border, width: 0.5),
        borderRadius: BorderRadius.circular(AppRadii.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Title row — the title stays optically centered between the
          // optional leading badges and the trailing edit button.
          Row(
            children: <Widget>[
              if (showDone) ...[
                _doneBadge(heading),
                const SizedBox(width: AppSpacing.xs),
              ],
              if (showEdit)
                IconButton(
                  tooltip: 'تعديل',
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  onPressed: onEdit,
                ),
              Expanded(
                child: Center(
                  child: Text(
                    DailyPlanSheetDefaults.title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: headingSize * 1.35,
                      fontWeight: FontWeight.w800,
                      color: ink,
                    ),
                  ),
                ),
              ),
              SizedBox(width: trailingWidth),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: <Widget>[
              Expanded(child: _meta('اليوم والتاريخ', dayAndDate, heading, ink, bodySize)),
              Expanded(child: _meta('المادة', subject, heading, ink, bodySize)),
            ],
          ),
          Row(
            children: <Widget>[
              Expanded(child: _meta('الموضوع', topicTitle, heading, ink, bodySize)),
              Expanded(child: _meta('الصف والشعبة', grade, heading, ink, bodySize)),
            ],
          ),
          if (visible.contains('focus'))
            _meta('محور الدرس', entry.focus, heading, ink, bodySize),
          const SizedBox(height: AppSpacing.xs),
          Center(
            child: Text(
              DailyPlanSheetDefaults.separator,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: bodySize * 0.8, color: muted),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(generalGoals, style: headingTextStyle),
          const SizedBox(height: AppSpacing.xs),
          _inline('الهدف الخاص', entry.specificGoal, heading, ink, bodySize),
          _inline('التمهيد', entry.warmup, heading, ink, bodySize),
          const SizedBox(height: AppSpacing.xs),
          Text('العرض :-', style: headingTextStyle),
          const SizedBox(height: 2),
          // The complete topic content — a standalone Text so the whole
          // string is present (wraps, never truncated).
          Text(entry.content, style: bodyTextStyle),
          const SizedBox(height: AppSpacing.xs),
          _inline('الوسائل التعليمية', aids, heading, ink, bodySize),
          if (visible.contains('homework')) ...[
            const SizedBox(height: AppSpacing.xs),
            _inline('الواجب', entry.homework, heading, ink, bodySize),
          ],
          if (visible.contains('notes') && entry.notes.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            _inline('ملاحظات', entry.notes, heading, ink, bodySize),
          ],
        ],
      ),
    );
  }

  /// Header line: colored bold label + ' :- ' + ink value, wrapping as one
  /// Text so a finder sees exactly one widget per line.
  Widget _meta(
    String label,
    String value,
    Color heading,
    Color ink,
    double bodySize,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1.5),
      child: Text.rich(
        TextSpan(
          children: <InlineSpan>[
            TextSpan(
              text: '$label :- ',
              style: TextStyle(
                fontSize: bodySize * 0.95,
                fontWeight: FontWeight.w700,
                color: heading,
              ),
            ),
            TextSpan(
              text: value.isEmpty ? '—' : value,
              style: TextStyle(fontSize: bodySize, color: ink),
            ),
          ],
        ),
      ),
    );
  }

  /// Section line in the same colored-label + ink-value style as the header.
  Widget _inline(
    String label,
    String value,
    Color heading,
    Color ink,
    double bodySize,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text.rich(
        TextSpan(
          children: <InlineSpan>[
            TextSpan(
              text: '$label :- ',
              style: TextStyle(
                fontSize: bodySize,
                fontWeight: FontWeight.w800,
                color: heading,
              ),
            ),
            TextSpan(
              text: value.isEmpty ? '—' : value,
              style: TextStyle(fontSize: bodySize, color: ink),
            ),
          ],
        ),
      ),
    );
  }

  Widget _doneBadge(Color color) {
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        border: Border.all(color: color.withValues(alpha: 0.4), width: 0.5),
        borderRadius: BorderRadius.circular(6),
      ),
      child: const Text(
        '✓',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
    );
  }
}
