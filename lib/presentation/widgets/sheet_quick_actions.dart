/// The «+» entry point of the sheet screens: opens the page-frame styles
/// and the insert toolbox directly in a bottom sheet, outside the settings
/// panels, exactly as pressed.
///
/// Shared by the daily-topic sheet, the study-plan screen and the summary
/// print screen so every sheet offers the same quick actions.
library;

import 'package:flutter/material.dart';

import '../../core/theme/dimens.dart';
import '../../domain/models/question_print_settings.dart';
import '../../domain/models/sheet_insert.dart';
import 'sheet_insert_controls.dart';

/// AppBar button that opens [SheetQuickActionsSheet].
class SheetQuickActionsButton extends StatelessWidget {
  const SheetQuickActionsButton({
    super.key,
    required this.frameStyle,
    required this.onFrameStyle,
    required this.inserts,
    required this.onInserts,
    this.tooltip = 'إطار الصفحة وإدراج العناصر',
  });

  /// Current frame style of the sheet settings.
  final SheetFrameStyle frameStyle;

  /// Reports a newly picked frame style.
  final ValueChanged<SheetFrameStyle> onFrameStyle;

  /// Current inserts of the sheet settings.
  final List<SheetInsert> inserts;

  /// Reports the insert list after any add/remove/resize.
  final ValueChanged<List<SheetInsert>> onInserts;

  final String tooltip;

  Future<void> _open(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (BuildContext sheetContext) => SheetQuickActionsSheet(
        frameStyle: frameStyle,
        onFrameStyle: onFrameStyle,
        inserts: inserts,
        onInserts: onInserts,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: const ValueKey<String>('sheet-quick-actions'),
      tooltip: tooltip,
      icon: const Icon(Icons.add_circle_outline),
      onPressed: () => _open(context),
    );
  }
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
  });

  final SheetFrameStyle frameStyle;
  final ValueChanged<SheetFrameStyle> onFrameStyle;
  final List<SheetInsert> inserts;
  final ValueChanged<List<SheetInsert>> onInserts;

  @override
  State<SheetQuickActionsSheet> createState() =>
      _SheetQuickActionsSheetState();
}

class _SheetQuickActionsSheetState extends State<SheetQuickActionsSheet> {
  late SheetFrameStyle _frameStyle = widget.frameStyle;
  late List<SheetInsert> _inserts = widget.inserts;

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
              SheetInsertControls(
                inserts: _inserts,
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
