import 'study_plan.dart';

/// Renderer-independent content for one daily-plan sheet.
///
/// The preview and PDF renderer consume this same immutable description. It
/// deliberately contains logical Unicode, not shaped glyphs, visual-order
/// text, images, PDF operators, or platform-specific layout measurements.
class DailyPlanDocument {
  DailyPlanDocument._({
    required this.title,
    required this.metadataRows,
    required this.sheetMetadata,
    required this.focus,
    required this.separator,
    required this.blocks,
    required this.completed,
  });

  factory DailyPlanDocument.fromEntry({
    required DailyPlanEntry entry,
    required Set<String> visibleColumns,
  }) {
    final day = entry.dayLabel.isEmpty ? '—' : entry.dayLabel;
    final date = entry.dateText.isEmpty ? day : '$day — ${entry.dateText}';
    final subject = entry.subject.isEmpty
        ? subjectForFocus(entry.focus)
        : entry.subject;
    final topic = entry.topicTitle.isEmpty ? entry.focus : entry.topicTitle;
    final grade = entry.grade.isEmpty ? DailyPlanSheetDefaults.grade : entry.grade;
    final goals = entry.generalGoals.isEmpty
        ? DailyPlanSheetDefaults.generalGoals
        : entry.generalGoals;
    final aids = entry.aids.isEmpty ? DailyPlanSheetDefaults.aids : entry.aids;

    String label(String key, String fallback) => entry.sheetLabels[key] ?? fallback;

    return DailyPlanDocument._(
      title: entry.sheetTitle,
      metadataRows: List<DailyPlanMetadataRow>.unmodifiable(
        <DailyPlanMetadataRow>[
          DailyPlanMetadataRow(
            right: DailyPlanField(label('dayDate', 'اليوم والتاريخ'), date),
            left: DailyPlanField(label('subject', 'المادة'), subject),
          ),
          DailyPlanMetadataRow(
            right: DailyPlanField(label('topicTitle', 'الموضوع'), topic),
            left: DailyPlanField(label('grade', 'الصف والشعبة'), grade),
          ),
        ],
      ),
      // Ordered like the editable sheet; the date has its own unlabeled row.
      sheetMetadata: List<DailyPlanSheetField>.unmodifiable(<DailyPlanSheetField>[
        DailyPlanSheetField('dayLabel', 'dayDate', label('dayDate', 'اليوم والتاريخ'), entry.dayLabel),
        DailyPlanSheetField('dateText', null, '', entry.dateText),
        DailyPlanSheetField('subject', 'subject', label('subject', 'المادة'), subject),
        DailyPlanSheetField('topicTitle', 'topicTitle', label('topicTitle', 'الموضوع'), topic),
        DailyPlanSheetField('grade', 'grade', label('grade', 'الصف والشعبة'), grade),
      ]),
      focus: visibleColumns.contains('focus')
          ? DailyPlanField(label('focus', 'محور الدرس'), entry.focus)
          : null,
      separator: DailyPlanSheetDefaults.separator,
      blocks: List<DailyPlanBlock>.unmodifiable(<DailyPlanBlock>[
        DailyPlanBlock.goals(goals),
        DailyPlanBlock.field(label('specificGoal', 'الهدف الخاص'), entry.specificGoal),
        DailyPlanBlock.field(label('warmup', 'التمهيد'), entry.warmup),
        DailyPlanBlock.displayHeading(label('displayHeading', 'العرض :-')),
        DailyPlanBlock.content(entry.content),
        DailyPlanBlock.field(label('aids', 'الوسائل التعليمية'), aids),
        if (visibleColumns.contains('homework'))
          DailyPlanBlock.field(label('homework', 'الواجب'), entry.homework),
        if (visibleColumns.contains('notes') && entry.notes.isNotEmpty)
          DailyPlanBlock.field(label('notes', 'ملاحظات'), entry.notes),
      ]),
      completed: visibleColumns.contains('done') && entry.done,
    );
  }

  final String title;
  final List<DailyPlanMetadataRow> metadataRows;
  final List<DailyPlanSheetField> sheetMetadata;
  final DailyPlanField? focus;
  final String separator;
  final List<DailyPlanBlock> blocks;
  final bool completed;
}

/// A field's stable edit key, optional editable label key and displayed value.
class DailyPlanSheetField {
  const DailyPlanSheetField(this.id, this.labelId, this.label, this.value);
  final String id;
  final String? labelId;
  final String label;
  final String value;
}

class DailyPlanField {
  const DailyPlanField(this.label, this.value);

  final String label;
  final String value;
}

class DailyPlanMetadataRow {
  const DailyPlanMetadataRow({required this.right, required this.left});

  final DailyPlanField right;
  final DailyPlanField left;
}

enum DailyPlanBlockKind { goals, field, displayHeading, content }

/// A semantic block, in reading order. Text remains exactly as entered.
class DailyPlanBlock {
  const DailyPlanBlock.goals(this.text)
      : kind = DailyPlanBlockKind.goals,
        label = null;

  const DailyPlanBlock.field(this.label, this.text)
      : kind = DailyPlanBlockKind.field;

  const DailyPlanBlock.displayHeading(this.text)
      : kind = DailyPlanBlockKind.displayHeading,
        label = null;

  const DailyPlanBlock.content(this.text)
      : kind = DailyPlanBlockKind.content,
        label = null;

  final DailyPlanBlockKind kind;
  final String? label;
  final String text;
}
