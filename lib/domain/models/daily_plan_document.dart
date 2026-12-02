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

    String label(String key) =>
        entry.sheetLabels[key] ?? DailyPlanSheetDefaults.labels[key]!;

    return DailyPlanDocument._(
      title: entry.sheetTitle,
      metadataRows: List<DailyPlanMetadataRow>.unmodifiable(
        <DailyPlanMetadataRow>[
          DailyPlanMetadataRow(
            right: DailyPlanField(label('dayDate'), date),
            left: DailyPlanField(label('subject'), subject),
          ),
          DailyPlanMetadataRow(
            right: DailyPlanField(label('topicTitle'), topic),
            left: DailyPlanField(label('grade'), grade),
          ),
        ],
      ),
      // Ordered like the editable sheet; the date has its own unlabeled row.
      sheetMetadata: List<DailyPlanSheetField>.unmodifiable(<DailyPlanSheetField>[
        DailyPlanSheetField('dayLabel', 'dayDate', label('dayDate'), entry.dayLabel),
        DailyPlanSheetField('dateText', null, '', entry.dateText),
        DailyPlanSheetField('subject', 'subject', label('subject'), subject),
        DailyPlanSheetField('topicTitle', 'topicTitle', label('topicTitle'), topic),
        DailyPlanSheetField('grade', 'grade', label('grade'), grade),
      ]),
      focus: visibleColumns.contains('focus')
          ? DailyPlanField(label('focus'), entry.focus)
          : null,
      separator: DailyPlanSheetDefaults.separator,
      blocks: List<DailyPlanBlock>.unmodifiable(<DailyPlanBlock>[
        DailyPlanBlock.goals(goals),
        DailyPlanBlock.field(label('specificGoal'), entry.specificGoal, id: 'specificGoal'),
        DailyPlanBlock.field(label('warmup'), entry.warmup, id: 'warmup'),
        DailyPlanBlock.displayHeading(label('displayHeading')),
        DailyPlanBlock.content(entry.content),
        DailyPlanBlock.field(label('aids'), aids, id: 'aids'),
        if (visibleColumns.contains('homework'))
          DailyPlanBlock.field(label('homework'), entry.homework, id: 'homework'),
        if (visibleColumns.contains('notes') && entry.notes.isNotEmpty)
          DailyPlanBlock.field(label('notes'), entry.notes, id: 'notes'),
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
///
/// [id] is the stable entry field the block edits (for example `warmup`);
/// the label of a field block is stored under the same key in
/// [DailyPlanEntry.sheetLabels]. The display heading edits only its label.
class DailyPlanBlock {
  const DailyPlanBlock.goals(this.text)
      : kind = DailyPlanBlockKind.goals,
        id = 'generalGoals',
        label = null;

  const DailyPlanBlock.field(this.label, this.text, {this.id = ''})
      : kind = DailyPlanBlockKind.field;

  const DailyPlanBlock.displayHeading(this.text)
      : kind = DailyPlanBlockKind.displayHeading,
        id = 'displayHeading',
        label = null;

  const DailyPlanBlock.content(this.text)
      : kind = DailyPlanBlockKind.content,
        id = 'content',
        label = null;

  final DailyPlanBlockKind kind;
  final String id;
  final String? label;
  final String text;
}
