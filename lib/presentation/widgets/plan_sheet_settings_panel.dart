import 'package:flutter/material.dart';

import '../../core/theme/dimens.dart';
import '../../core/utils/arabic_text.dart';
import '../../domain/models/question_print_settings.dart';
import '../../domain/models/study_plan.dart';
import '../../domain/models/sheet_insert.dart';
import '../state/app_state.dart';
import 'sheet_insert_controls.dart';

/// Complete sheet settings for the daily and annual plans: print font, body
/// and heading sizes, line and row spacing, and the visible columns.
///
/// Every value applies live to the on-screen A4 pages and to the PDF and
/// Word exports. Slider drags update the pages continuously and are saved
/// once when the drag ends.
class PlanSheetSettingsPanel extends StatelessWidget {
  const PlanSheetSettingsPanel({super.key, required this.mode});

  final StudyPlanMode mode;

  /// Shows the panel as a modal bottom sheet that never covers more than
  /// two thirds of the screen, so the sheet stays visible behind it.
  static Future<void> show(BuildContext context, {required StudyPlanMode mode}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      // A light barrier keeps the live page changes visible while adjusting.
      barrierColor: Colors.black12,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.66),
        child: PlanSheetSettingsPanel(mode: mode),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final settings = state.effectiveStudyPlans.settings;
    final annual = mode == StudyPlanMode.annual;
    final columns = annual ? StudyPlanColumns.annual : StudyPlanColumns.daily;
    final visible = annual ? settings.visibleAnnualColumns : settings.visibleDailyColumns;
    final theme = Theme.of(context);

    void live(StudyPlanSettings next) => state.updatePlanSettings(next, persistChange: false);

    return ListView(
      key: const ValueKey<String>('plan-sheet-settings'),
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.xl),
      children: <Widget>[
        Row(
          children: <Widget>[
            Icon(Icons.tune, size: 20, color: theme.colorScheme.primary),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text('إعدادات الورقة', style: theme.textTheme.titleMedium),
            ),
            TextButton.icon(
              onPressed: () => state.updatePlanSettings(settings.resetTypography()),
              icon: const Icon(Icons.restart_alt, size: 18),
              label: const Text('الافتراضي'),
            ),
          ],
        ),
        Text(
          annual
              ? 'تُطبَّق على صفحات الخطة السنوية وملفات PDF وWord.'
              : 'تُطبَّق على صفحات الخطة اليومية وملفات PDF وWord.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: AppSpacing.lg),
        DropdownButtonFormField<QuestionPrintFont>(
          key: ValueKey<String>('plan-font-${settings.font.name}'),
          initialValue: settings.font,
          decoration: const InputDecoration(
            labelText: 'خط الطباعة',
            prefixIcon: Icon(Icons.font_download_outlined),
            isDense: true,
          ),
          // Fill the full available width so long font names stay inside the
          // field instead of overflowing horizontally.
          isExpanded: true,
          items: <DropdownMenuItem<QuestionPrintFont>>[
            for (final font in QuestionPrintFont.values)
              DropdownMenuItem<QuestionPrintFont>(
                value: font,
                child: Text(
                  font.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: font.family),
                ),
              ),
          ],
          onChanged: (QuestionPrintFont? value) {
            if (value != null) state.setAppFont(value);
          },
        ),
        const SizedBox(height: AppSpacing.md),
        _SettingSlider(
          sliderKey: const ValueKey<String>('plan-body-size'),
          icon: Icons.format_size,
          label: 'حجم الخط',
          value: settings.bodyFontSize.toDouble(),
          min: StudyPlanSettings.minFontSize.toDouble(),
          max: StudyPlanSettings.maxFontSize.toDouble(),
          divisions: StudyPlanSettings.maxFontSize - StudyPlanSettings.minFontSize,
          format: _points,
          onChanged: (double v) => live(settings.copyWith(bodyFontSize: v.round())),
          onChangeEnd: (_) => state.commitPlanSettings(),
        ),
        _SettingSlider(
          sliderKey: const ValueKey<String>('plan-heading-size'),
          icon: Icons.title,
          label: 'حجم العناوين',
          value: settings.headingFontSize.toDouble(),
          min: StudyPlanSettings.minFontSize.toDouble(),
          max: StudyPlanSettings.maxFontSize.toDouble(),
          divisions: StudyPlanSettings.maxFontSize - StudyPlanSettings.minFontSize,
          format: _points,
          onChanged: (double v) => live(settings.copyWith(headingFontSize: v.round())),
          onChangeEnd: (_) => state.commitPlanSettings(),
        ),
        _SettingSlider(
          sliderKey: const ValueKey<String>('plan-line-spacing'),
          icon: Icons.format_line_spacing,
          label: 'تباعد الأسطر',
          value: settings.lineSpacing,
          min: StudyPlanSettings.minLineSpacing,
          max: StudyPlanSettings.maxLineSpacing,
          divisions: ((StudyPlanSettings.maxLineSpacing - StudyPlanSettings.minLineSpacing) * 2).round(),
          format: _points,
          onChanged: (double v) => live(settings.copyWith(lineSpacing: v)),
          onChangeEnd: (_) => state.commitPlanSettings(),
        ),
        _SettingSlider(
          sliderKey: const ValueKey<String>('plan-row-spacing'),
          icon: Icons.table_rows_outlined,
          label: annual ? 'تباعد الصفوف' : 'تباعد الحقول',
          value: settings.rowSpacing,
          min: StudyPlanSettings.minRowSpacing,
          max: StudyPlanSettings.maxRowSpacing,
          divisions: ((StudyPlanSettings.maxRowSpacing - StudyPlanSettings.minRowSpacing) * 2).round(),
          format: _points,
          onChanged: (double v) => live(settings.copyWith(rowSpacing: v)),
          onChangeEnd: (_) => state.commitPlanSettings(),
        ),
        const SizedBox(height: AppSpacing.md),
        Text('إطار الصفحة والهوامش', style: theme.textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          key: const ValueKey<String>('plan-margin-preset'),
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: <Widget>[
            for (final preset in SheetMarginPreset.values)
              ChoiceChip(
                label: Text(preset.label),
                selected: settings.marginPreset == preset,
                onSelected: (bool selected) {
                  if (!selected) return;
                  state.updatePlanSettings(
                      settings.copyWith(marginPreset: preset));
                },
              ),
          ],
        ),
        SwitchListTile(
          key: const ValueKey<String>('plan-page-frame'),
          contentPadding: EdgeInsets.zero,
          title: const Text('رسم إطار على حواف الصفحة'),
          subtitle: const Text('خط رفيع على حدود الهامش والمحتوى داخله.'),
          value: settings.pageFrame,
          onChanged: (bool value) =>
              state.updatePlanSettings(settings.copyWith(pageFrame: value)),
        ),
        const SizedBox(height: AppSpacing.sm),
        SheetInsertControls(
          inserts: settings.inserts,
          onChanged: (List<SheetInsert> next) =>
              state.updatePlanSettings(settings.copyWith(inserts: next)),
        ),
        const SizedBox(height: AppSpacing.md),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                annual ? 'أعمدة الجدول' : 'أقسام الورقة',
                style: theme.textTheme.titleSmall,
              ),
            ),
            if (annual)
              TextButton(
                key: const ValueKey<String>('annual-guide-columns'),
                onPressed: () => state.updatePlanSettings(settings.copyWith(
                  visibleAnnualColumns: StudyPlanColumns.defaultAnnualIds,
                )),
                child: const Text('أعمدة الدليل'),
              ),
            TextButton(
              onPressed: () => state.updatePlanSettings(settings.copyWith(
                visibleAnnualColumns: StudyPlanColumns.allAnnualIds,
                visibleDailyColumns: StudyPlanColumns.allDailyIds,
              )),
              child: const Text('إظهار الكل'),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: <Widget>[
            for (final column in columns)
              FilterChip(
                label: Text(column.label),
                selected: visible.contains(column.id),
                onSelected: (bool selected) => annual
                    ? state.toggleAnnualColumn(column.id, selected)
                    : state.toggleDailyColumn(column.id, selected),
              ),
          ],
        ),
      ],
    );
  }

  static String _points(double value) {
    final rounded = value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toStringAsFixed(1);
    return '${toArabicDigits(rounded)} نقطة';
  }
}

class _SettingSlider extends StatelessWidget {
  const _SettingSlider({
    required this.sliderKey,
    required this.icon,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.format,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final Key sliderKey;
  final IconData icon;
  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String Function(double value) format;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final clamped = value.clamp(min, max).toDouble();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(label, style: theme.textTheme.labelLarge)),
              Text(format(clamped), style: theme.textTheme.labelLarge),
            ],
          ),
          Slider(
            key: sliderKey,
            value: clamped,
            min: min,
            max: max,
            divisions: divisions,
            label: format(clamped),
            semanticFormatterCallback: format,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ],
      ),
    );
  }
}
