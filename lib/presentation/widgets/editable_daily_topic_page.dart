import 'package:flutter/material.dart';

import '../../core/theme/daily_plan_sheet_style.dart';
import '../../domain/models/study_plan.dart';
import '../../domain/models/daily_plan_document.dart';

/// A request to focus the editable field of a sheet area. A new request
/// object (even for the same field) focuses it again.
class EditableFieldFocusRequest {
  EditableFieldFocusRequest(this.target);

  /// The sheet area: an entry field id such as `warmup`, or
  /// `displayHeading` for the display heading label.
  final String target;
}

/// Editable representation of the same model used by the A4 pages and the
/// PDF and Word exports. Every value and label of the sheet is a text field
/// in the configured print font, size, line spacing and row spacing.
class EditableDailyTopicPage extends StatelessWidget {
  const EditableDailyTopicPage({
    super.key,
    required this.entry,
    required this.settings,
    required this.onFieldChanged,
    required this.onLabelChanged,
    this.paper = true,
    this.focusRequest,
    this.onFocusTarget,
  });

  final DailyPlanEntry entry;
  final StudyPlanSettings settings;
  final void Function(String field, String value) onFieldChanged;
  final void Function(String label, String value) onLabelChanged;

  /// Draws the fields on a white A4-proportioned paper. Disable inside an
  /// editor panel where the A4 pages are shown separately.
  final bool paper;

  /// Focuses (and scrolls to) the field of a tapped sheet area.
  final EditableFieldFocusRequest? focusRequest;

  /// Reports the sheet area whose field gained focus (null when focus
  /// leaves the form), so the A4 pages can highlight it.
  final ValueChanged<String?>? onFocusTarget;

  @override
  Widget build(BuildContext context) {
    final sheet = DailyPlanDocument.fromEntry(
      entry: entry, visibleColumns: settings.visibleDailyColumns,
    );
    final body = settings.bodyFontSize.toDouble();
    final textStyle = TextStyle(fontFamily: settings.font.family, fontSize: body,
      height: 1.2 + settings.lineSpacing / body, color: const Color(0xff232229));
    final labelStyle = textStyle.copyWith(color: DailyPlanSheetStyle.label, fontWeight: FontWeight.bold);
    final rowGap = settings.rowSpacing / 2;

    Widget inline({
      required String keyId,
      required String value,
      required String semantic,
      required TextStyle style,
      required ValueChanged<String> onChanged,
      required String target,
      bool primary = true,
      bool centered = false,
    }) =>
        _InlineField(
          key: ValueKey<String>(keyId),
          value: value,
          label: semantic,
          style: style,
          centered: centered,
          onChanged: onChanged,
          focusRequest: primary && focusRequest?.target == target ? focusRequest : null,
          onFocused: onFocusTarget == null ? null : (bool focused) => onFocusTarget!(focused ? target : null),
        );

    String labelOf(String id) => entry.sheetLabels[id] ?? DailyPlanSheetDefaults.labels[id] ?? '';

    Widget field(String id, String value, {String? labelId, bool heading = false, bool hasLabel = true}) {
      final key = labelId ?? id;
      final label = hasLabel ? labelOf(key) : '';
      return Padding(
        padding: EdgeInsets.symmetric(vertical: rowGap),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (hasLabel) ...[
            Expanded(flex: DailyPlanSheetStyle.labelFlex, child: inline(
              keyId: 'editable-label-$key',
              value: label,
              semantic: 'عنوان $label',
              style: labelStyle,
              target: id,
              primary: false,
              onChanged: (value) => onLabelChanged(key, value),
            )),
            Text(' :- ', style: labelStyle),
          ],
          Expanded(flex: DailyPlanSheetStyle.valueFlex, child: inline(
            keyId: 'editable-$id',
            value: value,
            semantic: label.isEmpty ? id : label,
            style: heading ? labelStyle : textStyle,
            target: id,
            onChanged: (value) => onFieldChanged(id, value),
          )),
        ]),
      );
    }

    final children = <Widget>[
      inline(
        keyId: 'editable-sheetTitle',
        value: entry.sheetTitle,
        semantic: 'عنوان الورقة',
        style: textStyle.copyWith(fontSize: settings.headingFontSize * 1.5, fontWeight: FontWeight.bold,
            height: 1.2 + settings.lineSpacing / (settings.headingFontSize * 1.5)),
        centered: true,
        target: 'sheetTitle',
        onChanged: (value) => onFieldChanged('sheetTitle', value),
      ),
      const SizedBox(height: 10),
      for (final item in sheet.sheetMetadata)
        item.labelId == null
            ? field(item.id, item.value, hasLabel: false)
            : field(item.id, item.value, labelId: item.labelId),
      if (settings.visibleDailyColumns.contains('focus')) field('focus', entry.focus),
      Text(DailyPlanSheetDefaults.separator, textAlign: TextAlign.center, style: textStyle,
          maxLines: 1, overflow: TextOverflow.clip),
      field('generalGoals',
          entry.generalGoals.isEmpty ? DailyPlanSheetDefaults.generalGoals : entry.generalGoals,
          heading: true, hasLabel: false),
      field('specificGoal', entry.specificGoal),
      field('warmup', entry.warmup),
      Padding(
        padding: EdgeInsets.symmetric(vertical: rowGap),
        child: inline(
          keyId: 'editable-label-displayHeading',
          value: labelOf('displayHeading'),
          semantic: 'عنوان العرض',
          style: labelStyle,
          target: 'displayHeading',
          onChanged: (value) => onLabelChanged('displayHeading', value),
        ),
      ),
      field('content', entry.content, hasLabel: false),
      field('aids', entry.aids.isEmpty ? DailyPlanSheetDefaults.aids : entry.aids),
      if (settings.visibleDailyColumns.contains('homework')) field('homework', entry.homework),
      if (settings.visibleDailyColumns.contains('notes')) field('notes', entry.notes),
    ];

    final form = Directionality(
      textDirection: TextDirection.rtl,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
    if (!paper) return form;
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      return Container(
        key: const ValueKey<String>('editable-topic-paper'),
        constraints: BoxConstraints(minHeight: width * 297 / 210),
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 30),
        decoration: BoxDecoration(color: Colors.white, boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: .18), blurRadius: 8, offset: const Offset(0, 3)),
        ]),
        child: form,
      );
    });
  }
}

class _InlineField extends StatefulWidget {
  const _InlineField({super.key, required this.value, required this.label,
    required this.style, required this.onChanged, this.centered = false,
    this.focusRequest, this.onFocused});
  final String value;
  final String label;
  final TextStyle style;
  final bool centered;
  final ValueChanged<String> onChanged;
  final EditableFieldFocusRequest? focusRequest;
  final ValueChanged<bool>? onFocused;

  @override
  State<_InlineField> createState() => _InlineFieldState();
}

class _InlineFieldState extends State<_InlineField> {
  late final TextEditingController _controller;
  late final FocusNode _focus;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
    _focus = FocusNode()..addListener(_focusChanged);
    _handleFocusRequest(null);
  }

  void _focusChanged() => widget.onFocused?.call(_focus.hasFocus);

  void _handleFocusRequest(EditableFieldFocusRequest? previous) {
    final request = widget.focusRequest;
    if (request == null || identical(request, previous)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(widget.focusRequest, request)) return;
      _focus.requestFocus();
      _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
      Scrollable.ensureVisible(
        context,
        alignment: 0.2,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void didUpdateWidget(_InlineField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value && widget.value != _controller.text && !_focus.hasFocus) {
      _controller.text = widget.value;
    }
    _handleFocusRequest(oldWidget.focusRequest);
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus
      ..removeListener(_focusChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    focusNode: _focus,
    textDirection: TextDirection.rtl,
    textAlign: widget.centered ? TextAlign.center : TextAlign.right,
    keyboardType: TextInputType.multiline,
    minLines: 1,
    maxLines: null,
    style: widget.style,
    onChanged: widget.onChanged,
    decoration: InputDecoration(
      isDense: true,
      contentPadding: EdgeInsets.zero,
      border: InputBorder.none,
      focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Color(0xff006f88), width: 2)),
      hintText: 'اضغط للتعديل',
      hintStyle: widget.style.copyWith(color: Colors.grey),
      semanticCounterText: widget.label,
    ),
  );
}
