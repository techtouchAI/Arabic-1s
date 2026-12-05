/// The sheet-screen quick actions: opens the page-frame styles and the
/// insert toolbox directly in a bottom sheet when the bottom «+» is
/// pressed, outside the settings panels, exactly as pressed.
///
/// Shared by the daily-topic sheet, the study-plan screen and the summary
/// print screen so every sheet offers the same quick actions.
library;

import 'package:flutter/material.dart';

import '../../core/theme/dimens.dart';
import '../../domain/models/question_print_settings.dart';
import '../../domain/models/sheet_insert.dart';
import 'sheet_insert_controls.dart';

/// Opens [SheetQuickActionsSheet] in a bottom sheet — invoked from the
/// bottom «+» radial menu of each sheet screen so the frame styles and
/// the insert toolbox appear directly, outside the settings panels.
///
/// [onShowWatermark] adds the «العلامة المائية» switch (the teacher-name
/// watermark layer); [insertHint] is the caption under the insert list;
/// [onClosed] runs once the sheet closes — however it closes — so callers
/// can persist transient updates (slider ticks, add/remove) in one write.
Future<void> showSheetQuickActions(
  BuildContext context, {
  required SheetFrameStyle frameStyle,
  required ValueChanged<SheetFrameStyle> onFrameStyle,
  required List<SheetInsert> inserts,
  required ValueChanged<List<SheetInsert>> onInserts,
  bool? showWatermark,
  ValueChanged<bool>? onShowWatermark,
  String? insertHint,
  VoidCallback? onClosed,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) => SheetQuickActionsSheet(
      frameStyle: frameStyle,
      onFrameStyle: onFrameStyle,
      inserts: inserts,
      onInserts: onInserts,
      showWatermark: showWatermark,
      onShowWatermark: onShowWatermark,
      insertHint: insertHint,
    ),
  ).whenComplete(() => onClosed?.call());
}

/// Bottom sheet with the frame-style chips on top and the insert toolbox
/// underneath — both live, closing on «تم» or the barrier.
class SheetQuickActionsSheet extends StatefulWidget {
  const SheetQuickActionsSheet({
    super.key,
    required this.frameStyle,
    required this.onFrameStyle,
    required this.inserts,
    required this.onInserts,
    this.showWatermark,
    this.onShowWatermark,
    this.insertHint,
  });

  final SheetFrameStyle frameStyle;
  final ValueChanged<SheetFrameStyle> onFrameStyle;
  final List<SheetInsert> inserts;
  final ValueChanged<List<SheetInsert>> onInserts;

  /// Current watermark visibility; only read when [onShowWatermark] is set.
  final bool? showWatermark;

  /// Shows the watermark switch and reports each toggle. Null hides it.
  final ValueChanged<bool>? onShowWatermark;

  /// Caption shown under the insert list (e.g. how to drag/resize).
  final String? insertHint;

  @override
  State<SheetQuickActionsSheet> createState() =>
      _SheetQuickActionsSheetState();
}

class _SheetQuickActionsSheetState extends State<SheetQuickActionsSheet> {
  late SheetFrameStyle _frameStyle = widget.frameStyle;
  late List<SheetInsert> _inserts = widget.inserts;
  late bool _showWatermark = widget.showWatermark ?? true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(
            left: AppSpacing.lg,
            right: AppSpacing.lg,
            bottom: AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text('إطار الصفحة', style: theme.textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                key: const ValueKey<String>('quick-frame-style'),
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: <Widget>[
                  for (final style in SheetFrameStyle.values)
                    ChoiceChip(
                      label: Text(style.label),
                      selected: _frameStyle == style,
                      onSelected: (bool selected) {
                        if (!selected) return;
                        setState(() => _frameStyle = style);
                        widget.onFrameStyle(style);
                      },
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Divider(height: 1, color: theme.colorScheme.outlineVariant),
              const SizedBox(height: AppSpacing.sm),
              if (widget.onShowWatermark != null) ...<Widget>[
                Row(
                  key: const ValueKey<String>('quick-watermark'),
                  children: <Widget>[
                    const Icon(Icons.branding_watermark_outlined, size: 20),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'العلامة المائية (اسم المدرس)',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    Switch(
                      value: _showWatermark,
                      onChanged: (bool value) {
                        setState(() => _showWatermark = value);
                        widget.onShowWatermark!(value);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              SheetInsertControls(
                inserts: _inserts,
                hint: widget.insertHint,
                onChanged: (List<SheetInsert> next) {
                  setState(() => _inserts = next);
                  widget.onInserts(next);
                },
              ),
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  key: const ValueKey<String>('quick-actions-done'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('تم'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
