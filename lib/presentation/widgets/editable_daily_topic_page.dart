import 'package:flutter/material.dart';

import '../../domain/models/study_plan.dart';

/// Editable representation of the same model used by daily PDF and Word export.
/// The paper grows as text is entered; PDF export independently paginates A4.
class EditableDailyTopicPage extends StatelessWidget {
  const EditableDailyTopicPage({super.key, required this.entry, required this.settings,
    required this.onFieldChanged, required this.onLabelChanged});

  final DailyPlanEntry entry;
  final StudyPlanSettings settings;
  final void Function(String field, String value) onFieldChanged;
  final void Function(String label, String value) onLabelChanged;

  @override
  Widget build(BuildContext context) {
    final body = settings.bodyFontSize.toDouble();
    final textStyle = TextStyle(fontFamily: settings.font.family, fontSize: body,
      height: 1.2 + settings.lineSpacing / body, color: const Color(0xff232229));
    final labelStyle = textStyle.copyWith(color: const Color(0xffa13e2c), fontWeight: FontWeight.bold);
    Widget field(String id, String label, String value, {bool heading = false, String? labelId}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (label.isNotEmpty) ...[
            Expanded(flex: 2, child: _InlineField(
              key: ValueKey<String>('editable-label-${labelId ?? id}'),
              value: entry.sheetLabels[labelId ?? id] ?? label,
              label: 'عنوان $label', style: labelStyle,
              onChanged: (value) => onLabelChanged(labelId ?? id, value),
            )),
            Text(' :- ', style: labelStyle),
          ],
          Expanded(flex: 3, child: _InlineField(
            key: ValueKey<String>('editable-$id'),
            value: value,
            label: label.isEmpty ? id : label,
            style: heading ? labelStyle : textStyle,
            onChanged: (value) => onFieldChanged(id, value),
          )),
        ]),
      );
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth;
      return Container(
        key: const ValueKey<String>('editable-topic-paper'),
        constraints: BoxConstraints(minHeight: width * 297 / 210),
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 30),
        decoration: BoxDecoration(color: Colors.white, boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: .18), blurRadius: 8, offset: const Offset(0, 3)),
        ]),
        child: Directionality(textDirection: TextDirection.rtl, child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _InlineField(
              key: const ValueKey<String>('editable-sheetTitle'),
              value: entry.sheetTitle, label: 'عنوان الورقة',
              style: textStyle.copyWith(fontSize: settings.headingFontSize * 1.5, fontWeight: FontWeight.bold),
              centered: true,
              onChanged: (value) => onFieldChanged('sheetTitle', value),
            ),
            const SizedBox(height: 12),
            field('dayLabel', 'اليوم والتاريخ', entry.dayLabel, labelId: 'dayDate'),
            field('dateText', '', entry.dateText),
            field('subject', 'المادة', entry.subject.isEmpty ? subjectForFocus(entry.focus) : entry.subject),
            field('topicTitle', 'الموضوع', entry.topicTitle.isEmpty ? entry.focus : entry.topicTitle),
            field('grade', 'الصف والشعبة', entry.grade.isEmpty ? DailyPlanSheetDefaults.grade : entry.grade),
            if (settings.visibleDailyColumns.contains('focus')) field('focus', 'محور الدرس', entry.focus),
            Text(DailyPlanSheetDefaults.separator, textAlign: TextAlign.center, style: textStyle),
            field('generalGoals', '', entry.generalGoals.isEmpty ? DailyPlanSheetDefaults.generalGoals : entry.generalGoals, heading: true),
            field('specificGoal', 'الهدف الخاص', entry.specificGoal),
            field('warmup', 'التمهيد', entry.warmup),
            _InlineField(
              key: const ValueKey<String>('editable-label-displayHeading'),
              value: entry.sheetLabels['displayHeading'] ?? 'العرض :-',
              label: 'عنوان العرض', style: labelStyle,
              onChanged: (value) => onLabelChanged('displayHeading', value),
            ),
            field('content', '', entry.content),
            field('aids', 'الوسائل التعليمية', entry.aids.isEmpty ? DailyPlanSheetDefaults.aids : entry.aids),
            if (settings.visibleDailyColumns.contains('homework')) field('homework', 'الواجب', entry.homework),
            if (settings.visibleDailyColumns.contains('notes')) field('notes', 'ملاحظات', entry.notes),
          ],
        )),
      );
    });
  }
}

class _InlineField extends StatefulWidget {
  const _InlineField({super.key, required this.value, required this.label,
    required this.style, required this.onChanged, this.centered = false});
  final String value;
  final String label;
  final TextStyle style;
  final bool centered;
  final ValueChanged<String> onChanged;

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
    _focus = FocusNode();
  }

  @override
  void didUpdateWidget(_InlineField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value && widget.value != _controller.text && !_focus.hasFocus) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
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
