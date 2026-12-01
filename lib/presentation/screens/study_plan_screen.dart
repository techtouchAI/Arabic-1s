/// Daily and annual study-plan screen (الخطة اليومية والخطة السنوية).
///
/// The screen is the single place where a teacher designs and prints both
/// plan sheets:
/// - A faithful A4-ratio live preview of the sheet, so the A4 print is
///   immediately visible while designing.
/// - Full control over the content: every annual row and daily entry is
///   editable, rows/entries can be added or removed, and per-column
///   visibility plus typography are configurable.
/// - A4 print/PDF through [StudyPlanPdf], reusing the app's tested
///   print pipeline and embedded Arabic fonts.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/dimens.dart';
import '../../core/utils/arabic_text.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/section_header.dart';
import '../../data/study_plan_pdf.dart';
import '../../data/local/print_document_exporter.dart';
import '../../data/local/exam_document_exporter.dart';
import '../../data/local/pdf_file_exporter.dart';
import '../../domain/models/question_print_settings.dart';
import '../../domain/models/study_plan.dart';
import '../state/app_state.dart';
import 'daily_topic_sheet_screen.dart';

class StudyPlanScreen extends StatefulWidget {
  const StudyPlanScreen({super.key});

  @override
  State<StudyPlanScreen> createState() => _StudyPlanScreenState();
}

class _StudyPlanScreenState extends State<StudyPlanScreen> {
  StudyPlanMode _mode = StudyPlanMode.daily;
  bool _printing = false;
  bool _showPages = true;
  StudyPlans? _previewSource;
  StudyPlanMode? _previewMode;
  QuestionPrintFont? _previewFont;
  String? _previewTeacher;
  Future<Uint8List> Function(PdfPageFormat)? _previewBuilder;
  bool _initRequested = false;

  @override
  void initState() {
    super.initState();
    // The plan service loads asynchronously from SharedPreferences; kick it
    // off after the first frame so the InheritedNotifier can rebuild us
    // once loading finishes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_initRequested) {
        _initRequested = true;
        final state = AppScope.of(context);
        if (!state.studyPlans.isLoaded) {
          state.initStudyPlans();
        }
      }
    });
  }

  StudyPlans get _plans => AppScope.of(context).effectiveStudyPlans;

  Future<void> _print() async {
    final state = AppScope.of(context);
    final service = state.studyPlans;
    if (!service.isLoaded || _printing) {
      return;
    }
    final mode = _mode;
    final plans = _plans;
    setState(() => _printing = true);
    try {
      final bytes = await StudyPlanPdf.buildPlanPdfBytes(
        mode: mode, plans: plans, bundle: rootBundle,
        teacherName: state.teacherProfile.teacherName,
      );
      final result = await PdfFileExporter.save(bytes, '${mode.id}_plan.pdf');
      if (mounted && result.kind != ExportOutcomeKind.cancelled) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
          result.kind == ExportOutcomeKind.shared ? 'اختر مكان حفظ PDF' : 'تم حفظ ملف PDF',
        )));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذّر حفظ الخطة: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _printing = false);
      }
    }
  }

  Future<void> _exportWord() async {
    if (_printing || !AppScope.of(context).studyPlans.isLoaded) return;
    final plans = _plans;
    final mode = _mode;
    final teacherName = AppScope.of(context).teacherProfile.teacherName;
    setState(() => _printing = true);
    try {
      final bytes = await PrintDocumentExporter.plan(plans, mode, teacherName: teacherName);
      final result = await PrintDocumentExporter.share(bytes, '${mode.id}_plan.docx', mode.label);
      if (mounted && result.kind != ExportOutcomeKind.cancelled) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تجهيز ملف Word')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر تصدير Word: $error')));
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  /// Opens the sheet-options panel as a modal bottom sheet. The panel overlays
  /// the preview/editor instead of taking a slice of the page layout, so the
  /// plan content is never compressed or pushed down when the options open.
  Future<void> _openPrintOptions() async {
    final state = AppScope.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 480),
        child: _PrintOptions(
          mode: _mode,
          onChanged: state.updatePlanSettings,
          onToggleAnnual: state.toggleAnnualColumn,
          onToggleDaily: state.toggleDailyColumn,
        ),
      ),
    );
  }

  /// Opens the annual-row editor as a modal popup. Editing happens in a
  /// bottom sheet so the plan sheet itself is never split or resized.
  Future<void> _openAnnualEditor(AnnualPlanRow row) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext context) {
        final state = AppScope.of(context);
        return _EditorSheet(
          title: 'تحرير الوحدة',
          child: _AnnualRowCard(
            row: row,
            onChange: state.updateAnnualRow,
            onDelete: () {
              state.removeAnnualRow(row.id);
              Navigator.of(context).pop();
            },
          ),
        );
      },
    );
  }

  /// Opens the daily-entry editor as a modal popup, keeping the plan sheet
  /// as the single full-width display. The entry is re-read from the state
  /// on every rebuild so live edits (including from the topic sheet) show
  /// up in the form immediately.
  Future<void> _openDailyEditor(DailyPlanEntry entry) async {
    final entryId = entry.id;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (BuildContext context) {
        final state = AppScope.of(context);
        DailyPlanEntry? live;
        for (final candidate in state.studyPlans.plans.dailyEntries) {
          if (candidate.id == entryId) {
            live = candidate;
            break;
          }
        }
        if (live == null) {
          return const SizedBox.shrink();
        }
        return _EditorSheet(
          title: 'تحرير اليوم',
          child: _DailyEntryCard(
            entry: live,
            onChange: state.updateDailyEntry,
            onDelete: () {
              state.removeDailyEntry(entryId);
              Navigator.of(context).pop();
            },
          ),
        );
      },
    );
  }

  /// Opens the editor for the entry with [entryId] — the callback used by
  /// the full-screen topic sheet.
  void _openDailyEntryById(String entryId) {
    for (final entry in _plans.dailyEntries) {
      if (entry.id == entryId) {
        _openDailyEditor(entry);
        return;
      }
    }
  }

  /// Pushes the full-screen A4 topic sheet for one daily entry.
  void _openDailyTopic(String entryId) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => DailyTopicSheetScreen(
          entryId: entryId,
          onEdit: _openDailyEntryById,
        ),
      ),
    );
  }

  Future<void> _reset() async {
    final state = AppScope.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('إعادة ضبط الخطط'),
        content: const Text(
          'سيتم استبدال محتوى الخطة اليومية والسنوية بالتقسيم الافتراضي. هل تريد المتابعة؟',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('إعادة الضبط'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await state.resetStudyPlans();
    }
  }

  void _addAnnualRow(AppState state) {
    final plans = _plans;
    final index = plans.annualRows.length + 1;
    final row = AnnualPlanRow(
      id: 'annual-custom-$index',
      sectionLabel: 'سطر مخصص',
      unitId: '',
      unitLabel: 'سطر جديد',
      unitTitle: '',
      pages: '',
      readingTitle: '',
      grammarTitle: '',
      teachingDays: 6,
      startWeek: plans.totalWeeks + 1,
      examFocus: '',
      notes: '',
    );
    state.appendAnnualRow(row);
    _openAnnualEditor(row);
  }

  void _addDailyEntry(AppState state) {
    final plans = _plans;
    final index = plans.dailyEntries.length + 1;
    final entry = DailyPlanEntry(
      id: 'daily-custom-$index',
      dayLabel: dayLabelFor(index),
      focus: StudyPlanFocus.options.first,
      content: '',
    );
    state.appendDailyEntry(entry);
    _openDailyEditor(entry);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (!state.studyPlans.isLoaded) {
      return Scaffold(
        appBar: AppBar(title: const Text('الخطط الدراسية')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    // A stable callback avoids rebuilding and rasterizing a potentially long
    // plan when an unrelated notifier changes or a dialog opens. The model is
    // immutable and replaced on every edit; the effective font is separate.
    final source = state.studyPlans.plans;
    final teacher = state.teacherProfile.teacherName;
    if (!identical(_previewSource, source) || _previewMode != _mode ||
        _previewFont != state.appFont || _previewTeacher != teacher) {
      final snapshot = _plans;
      final mode = _mode;
      _previewSource = source;
      _previewMode = mode;
      _previewFont = state.appFont;
      _previewTeacher = teacher;
      _previewBuilder = (_) => StudyPlanPdf.buildPlanPdfBytes(
        mode: mode, plans: snapshot, bundle: rootBundle, teacherName: teacher,
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('الخطط الدراسية'),
        actions: <Widget>[
          IconButton(
            tooltip: 'تصدير الخطة إلى Word',
            icon: const Icon(Icons.description_outlined),
            onPressed: _printing ? null : _exportWord,
          ),
          IconButton(
            tooltip: 'خيارات الطباعة',
            icon: const Icon(Icons.tune),
            onPressed: _openPrintOptions,
          ),
          Padding(
            padding: const EdgeInsets.only(right: AppSpacing.md),
            child: FilledButton.icon(
              onPressed: _printing ? null : _print,
              icon: _printing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download),
              label: Text(_printing ? 'جاري التجهيز...' : 'تنزيل PDF'),
            ),
          ),
        ],
      ),
      body: AppPage(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            DefaultTabController(
              length: 2,
              child: TabBar(
                // Not scrollable: both plan tabs always stay visible and
                // tappable on narrow phones instead of scrolling off-screen.
                isScrollable: false,
                onTap: (int index) => setState(() =>
                    _mode =
                        index == 0 ? StudyPlanMode.daily : StudyPlanMode.annual),
                tabs: const <Widget>[
                  Tab(text: 'الخطة اليومية'),
                  Tab(text: 'الخطة السنوية'),
                ],
              ),
            ),
            // Compact toolbar: summary + add/reset actions. It sits above the
            // single full-width sheet; the sheet is never split in two.
            SectionHeader(
              title: _mode == StudyPlanMode.annual
                  ? '${_plans.annualRows.length} وحدة — '
                      '${toArabicDigits(_plans.totalTeachingDays)} يوماً دراسياً'
                  : '${_plans.dailyEntries.length} يوماً مجدولاً',
              accent: Theme.of(context).colorScheme.primary,
              trailing: Wrap(
                alignment: WrapAlignment.end,
                spacing: AppSpacing.xs,
                children: <Widget>[
                  if (_mode == StudyPlanMode.annual) IconButton.outlined(
                    key: const ValueKey<String>('toggle-plan-editor'),
                    tooltip: _showPages ? 'تعديل عناصر الخطة' : 'معاينة صفحات A4',
                    icon: Icon(_showPages ? Icons.edit_note : Icons.picture_as_pdf_outlined),
                    onPressed: () => setState(() => _showPages = !_showPages),
                  ),
                  IconButton.outlined(
                    tooltip: 'إعادة الضبط',
                    icon: const Icon(Icons.refresh),
                    onPressed: _reset,
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => _mode == StudyPlanMode.annual
                        ? _addAnnualRow(state)
                        : _addDailyEntry(state),
                    icon: const Icon(Icons.add),
                    label: Text(
                      _mode == StudyPlanMode.annual ? 'سطر' : 'يوم',
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _mode == StudyPlanMode.daily
                  ? _DailyTitleList(
                      entries: _plans.dailyEntries,
                      showDone: _plans.settings.visibleDailyColumns.contains('done'),
                      onOpen: _openDailyTopic,
                      onEdit: _openDailyEditor,
                    )
                  : _showPages
                      ? KeyedSubtree(
                          key: const ValueKey<String>('plan-a4-pages'),
                          child: PdfPreview(
                            key: ObjectKey(_previewBuilder),
                            initialPageFormat: PdfPageFormat.a4,
                            canChangePageFormat: false,
                            canChangeOrientation: false,
                            canDebug: false,
                            useActions: false,
                            maxPageWidth: 860,
                            build: _previewBuilder!,
                          ),
                        )
                      : _PlanDisplay(
                          mode: _mode,
                          plans: _plans,
                          onEditAnnual: _openAnnualEditor,
                          onEditDaily: _openDailyEditor,
                          onOpenDaily: _openDailyTopic,
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The daily index creates only visible rows and never renders plan pages.
class _DailyTitleList extends StatelessWidget {
  const _DailyTitleList({required this.entries, required this.showDone, required this.onOpen, required this.onEdit});
  final List<DailyPlanEntry> entries;
  final bool showDone;
  final void Function(String) onOpen;
  final void Function(DailyPlanEntry) onEdit;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const Center(child: Text('لا توجد أيام — اضغط «يوم» لإضافة يوم جديد'));
    return ListView.builder(
      key: const ValueKey<String>('daily-title-list'),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        return Card(child: ListTile(
          key: ValueKey<String>('daily-topic-${entry.id}'),
          title: Text(entry.topicTitle.isEmpty ? entry.focus : entry.topicTitle),
          subtitle: Text(entry.dayLabel),
          onTap: () => onOpen(entry.id),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (showDone && entry.done) const Icon(Icons.check_circle_outline),
            IconButton(tooltip: 'تعديل', icon: const Icon(Icons.edit_outlined),
                onPressed: () => onEdit(entry)),
          ]),
        ));
      },
    );
  }
}

// ---- Plan sheet display ---------------------------------------------------

/// The single full-width A4-ratio plan sheet. The sheet is the only content
/// area of the screen (no split preview/editor): it fills the available width
/// and keeps the exact A4 aspect ratio; long content scrolls inside the sheet
/// and the whole sheet scrolls when it is taller than the viewport.
class _PlanDisplay extends StatelessWidget {
  const _PlanDisplay({
    required this.mode,
    required this.plans,
    required this.onEditAnnual,
    required this.onEditDaily,
    required this.onOpenDaily,
  });

  final StudyPlanMode mode;
  final StudyPlans plans;
  final void Function(AnnualPlanRow row) onEditAnnual;
  final void Function(DailyPlanEntry entry) onEditDaily;
  final void Function(String entryId) onOpenDaily;

  /// A4 page geometry (mm). The on-screen sheet keeps this exact ratio so
  /// the display matches the printed/exported A4 page.
  static const double _a4WidthMm = 210.0;
  static const double _a4HeightMm = 297.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final paper = isDark ? AppColors.nightElevated : AppColors.paperElevated;
    final border = isDark ? AppColors.nightBorder : AppColors.border;
    final teal = isDark ? AppColors.tealLight : AppColors.deepTeal;

    return Card(
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          // Fill the available width: no minimum-width clamp, so every
          // column/topic is visible without horizontal scrolling or crushed
          // text. The height follows the exact A4 ratio; content that does
          // not fit scrolls inside the sheet.
          final baseWidth = constraints.maxWidth;
          final baseHeight = baseWidth * (_a4HeightMm / _a4WidthMm);
          return SingleChildScrollView(
            scrollDirection: Axis.vertical,
            child: Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                key: const ValueKey<String>('a4-sheet'),
                width: baseWidth,
                height: baseHeight,
                child: _PlanSheet(
                  mode: mode,
                  plans: plans,
                  teal: teal,
                  paper: paper,
                  border: border,
                  onEditAnnual: onEditAnnual,
                  onEditDaily: onEditDaily,
                  onOpenDaily: onOpenDaily,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A single A4 sheet: header band, scrollable plan content and footer.
class _PlanSheet extends StatelessWidget {
  const _PlanSheet({
    required this.mode,
    required this.plans,
    required this.teal,
    required this.paper,
    required this.border,
    required this.onEditAnnual,
    required this.onEditDaily,
    required this.onOpenDaily,
  });

  final StudyPlanMode mode;
  final StudyPlans plans;
  final Color teal;
  final Color paper;
  final Color border;
  final void Function(AnnualPlanRow row) onEditAnnual;
  final void Function(DailyPlanEntry entry) onEditDaily;
  final void Function(String entryId) onOpenDaily;

  @override
  Widget build(BuildContext context) {
    final settings = plans.settings;
    final headingSize = settings.headingFontSize.toDouble();
    final bodySize = settings.bodyFontSize.toDouble();
    final subtitle = mode == StudyPlanMode.annual
        ? 'المنهج التكاملي — اللغة العربية للصف الأول المتوسط'
        : 'جدول التدريس اليومي — '
            '${toArabicDigits(plans.dailyEntries.length)} يوماً';

    return Container(
      width: double.infinity,
      height: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: paper,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: border),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: teal,
                borderRadius: BorderRadius.circular(AppRadii.md),
              ),
              child: Column(
                children: <Widget>[
                  Text(
                    mode == StudyPlanMode.annual
                        ? 'الخطة السنوية'
                        : 'الخطة اليومية',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: headingSize * 1.2,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Color(0xFFE6F4F5),
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
                children: mode == StudyPlanMode.annual
                    ? _annualChildren(
                      plans: plans,
                      teal: teal,
                      border: border,
                      bodySize: bodySize,
                      onEditAnnual: onEditAnnual,
                    )
                    : _dailyChildren(
                      plans: plans,
                      border: border,
                      bodySize: bodySize,
                      onEditDaily: onEditDaily,
                      onOpenDaily: onOpenDaily,
                    ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            const Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'منصة بيان للتعليم',
                    style: TextStyle(fontSize: 8.5),
                  ),
                ),
                Text(
                  'A4',
                  style: TextStyle(fontSize: 8.5),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _annualChildren({
    required StudyPlans plans,
    required Color teal,
    required Color border,
    required double bodySize,
    required void Function(AnnualPlanRow row) onEditAnnual,
  }) {
    final visible = plans.settings.visibleAnnualColumns;
    final children = <Widget>[];

    if (plans.annualRows.isEmpty) {
      children.add(_emptyHint(
        'لا توجد وحدات — اضغط «سطر» لإضافة سطر جديد',
        border,
      ));
      return children;
    }

    String? currentSection;
    for (final row in plans.annualRows) {
      if (row.sectionLabel != currentSection) {
        currentSection = row.sectionLabel;
        children.add(_sectionDivider(currentSection, teal));
      }
      children.add(
        _AnnualUnitCard(
          row: row,
          visible: visible,
          teal: teal,
          border: border,
          bodySize: bodySize,
          onEdit: () => onEditAnnual(row),
        ),
      );
    }

    children.add(
      Container(
        margin: const EdgeInsets.only(top: AppSpacing.sm),
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
        decoration: BoxDecoration(
          color: const Color(0xFFCCFBF1),
          border: Border.all(color: border, width: 0.5),
          borderRadius: BorderRadius.circular(AppRadii.sm),
        ),
        child: Align(
          alignment: Alignment.center,
          child: Text(
            'المجموع: '
            '${toArabicDigits(plans.totalTeachingDays)} يوماً دراسياً',
            style: TextStyle(
              fontSize: bodySize,
              fontWeight: FontWeight.w700,
              color: teal,
            ),
          ),
        ),
      ),
    );
    return children;
  }

  List<Widget> _dailyChildren({
    required StudyPlans plans,
    required Color border,
    required double bodySize,
    required void Function(DailyPlanEntry entry) onEditDaily,
    required void Function(String entryId) onOpenDaily,
  }) {
    if (plans.dailyEntries.isEmpty) {
      return <Widget>[
        _emptyHint('لا توجد أيام — اضغط «يوم» لإضافة يوم جديد', border),
      ];
    }

    // Keep the index compact; the complete editable A4 sheet is opened on tap.
    return <Widget>[
      for (final entry in plans.dailyEntries)
        Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.sm),
          decoration: BoxDecoration(
            border: Border.all(color: border),
            borderRadius: BorderRadius.circular(AppRadii.md),
          ),
          child: InkWell(
            key: ValueKey<String>('daily-topic-${entry.id}'),
            borderRadius: BorderRadius.circular(AppRadii.md),
            onTap: () => onOpenDaily(entry.id),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(entry.dayLabel, style: TextStyle(fontSize: bodySize)),
                          Text(
                            entry.topicTitle.isEmpty ? entry.focus : entry.topicTitle,
                            style: TextStyle(fontSize: bodySize * 1.1, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (plans.settings.visibleDailyColumns.contains('done') && entry.done)
                    const Icon(Icons.check_circle_outline),
                  IconButton(
                    tooltip: 'تعديل',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => onEditDaily(entry),
                  ),
                  const Icon(Icons.chevron_left),
                ],
              ),
            ),
          ),
        ),
    ];
  }

  Widget _sectionDivider(String label, Color teal) {
    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.sm, bottom: AppSpacing.xs),
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.xs),
      decoration: BoxDecoration(
        color: teal.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(AppRadii.sm),
        border: Border.all(color: teal.withValues(alpha: 0.35), width: 0.5),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: teal,
        ),
      ),
    );
  }

  Widget _emptyHint(String text, Color border) {
    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.lg),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: border, width: 0.5),
        borderRadius: BorderRadius.circular(AppRadii.md),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }
}

  /// A bordered labelled cell (label above value). The value wraps and is
  /// never truncated, so all information stays readable. The cell has no
  /// margin so it can be placed inside a flex row safely; callers add spacing.
  Widget _labeledCell(
    String label,
    String value, {
    required Color border,
    required Color muted,
    required double bodySize,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm, vertical: AppSpacing.sm),
      decoration: BoxDecoration(
        border: Border.all(color: border, width: 0.5),
        borderRadius: BorderRadius.circular(AppRadii.sm),
      ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            fontSize: bodySize * 0.8,
            fontWeight: FontWeight.w600,
            color: muted,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value.isEmpty ? '—' : value,
          style: TextStyle(
            fontSize: bodySize,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    ),
  );
}

/// Stacks [cells] as full-width labelled cells with even spacing. A plain
/// column keeps every cell readable at any width without flex constraints.
Widget _fieldsRow(List<Widget> cells) {
  if (cells.isEmpty) {
    return const SizedBox.shrink();
  }
  if (cells.length == 1) {
    return cells.first;
  }
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      for (var i = 0; i < cells.length; i++) ...[
        cells[i],
        if (i != cells.length - 1) const SizedBox(height: AppSpacing.sm),
      ],
    ],
  );
}

Widget _indexBadge(String id, Color teal) {
  return Container(
    width: 26,
    height: 26,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: teal.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(AppRadii.sm),
    ),
    child: Text(
      toArabicDigits(id.split('-').last),
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w800,
        color: teal,
      ),
    ),
  );
}

Widget _chip(String label, String value, Color teal, Color border) {
  return Container(
    padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm, vertical: 2),
    margin: const EdgeInsets.only(right: AppSpacing.xs, bottom: AppSpacing.xs),
    decoration: BoxDecoration(
      color: teal.withValues(alpha: 0.08),
      border: Border.all(color: border, width: 0.5),
      borderRadius: BorderRadius.circular(AppRadii.sm),
    ),
    child: Text(
      '$label: $value',
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w600,
        color: teal,
      ),
    ),
  );
}

/// Read-only, print-like card for one annual unit inside the sheet: unit
/// header with schedule chips, then labelled fields for every visible column.
class _AnnualUnitCard extends StatelessWidget {
  const _AnnualUnitCard({
    required this.row,
    required this.visible,
    required this.teal,
    required this.border,
    required this.bodySize,
    required this.onEdit,
  });

  final AnnualPlanRow row;
  final Set<String> visible;
  final Color teal;
  final Color border;
  final double bodySize;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink =
        theme.brightness == Brightness.dark ? AppColors.nightInk : AppColors.ink;
    final muted =
        theme.brightness == Brightness.dark ? AppColors.nightMuted : AppColors.inkMuted;
    final unitLabel = row.unitLabel.isEmpty ? 'الوحدة' : row.unitLabel;
    final hasSchedule =
        visible.contains('pages') ||
        visible.contains('week') ||
        visible.contains('days');

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        border: Border.all(color: border, width: 0.5),
        borderRadius: BorderRadius.circular(AppRadii.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (visible.contains('index')) ...[
                _indexBadge(row.id, teal),
                const SizedBox(width: AppSpacing.sm),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      unitLabel,
                      style: TextStyle(
                        fontSize: bodySize * 1.2,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                    if (row.unitTitle.isNotEmpty)
                      Text(
                        row.unitTitle,
                        style: TextStyle(
                          fontSize: bodySize * 0.85,
                          color: muted,
                        ),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'تعديل',
                icon: const Icon(Icons.edit_outlined, size: 18),
                onPressed: onEdit,
              ),
            ],
          ),
          if (hasSchedule) ...[
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: <Widget>[
                if (visible.contains('pages'))
                  _chip('الصفحات', row.pages, teal, border),
                if (visible.contains('week'))
                  _chip('الأسبوع', toArabicDigits(row.startWeek), teal, border),
                if (visible.contains('days'))
                  _chip('أيام التدريس', toArabicDigits(row.teachingDays), teal, border),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          _fieldsRow(<Widget>[
            if (visible.contains('reading'))
              _labeledCell(
                'المطالعة',
                row.readingTitle,
                border: border,
                muted: muted,
                bodySize: bodySize,
              ),
            if (visible.contains('grammar'))
              _labeledCell(
                'القواعد',
                row.grammarTitle,
                border: border,
                muted: muted,
                bodySize: bodySize,
              ),
          ]),
          const SizedBox(height: AppSpacing.sm),
          _fieldsRow(<Widget>[
            if (visible.contains('orthography'))
              _labeledCell(
                'الإملاء والتعبير',
                row.orthographyTitle,
                border: border,
                muted: muted,
                bodySize: bodySize,
              ),
            if (visible.contains('exam'))
              _labeledCell(
                'محور التقويم',
                row.examFocus,
                border: border,
                muted: muted,
                bodySize: bodySize,
              ),
          ]),
          const SizedBox(height: AppSpacing.sm),
          if (visible.contains('notes'))
            _labeledCell(
              'ملاحظات',
              row.notes,
              border: border,
              muted: muted,
              bodySize: bodySize,
            ),
        ],
      ),
    );
  }
}

/// Modal popup wrapper for the row/entry editor forms. Editing happens in a
/// bottom sheet, so the plan sheet stays the single full-width display.
class _EditorSheet extends StatelessWidget {
  const _EditorSheet({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final paper = isDark ? AppColors.nightElevated : AppColors.paperElevated;
    final border = isDark ? AppColors.nightBorder : AppColors.border;

    return Container(
      decoration: BoxDecoration(
        color: paper,
        border: Border.all(color: border, width: 0.5),
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadii.lg),
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 560),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md, vertical: AppSpacing.sm),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: border, width: 0.5)),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('إغلاق'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
// ---- Print options -------------------------------------------------------

class _PrintOptions extends StatelessWidget {
  const _PrintOptions({
    required this.mode,
    required this.onChanged,
    required this.onToggleAnnual,
    required this.onToggleDaily,
  });

  final StudyPlanMode mode;
  final ValueChanged<StudyPlanSettings> onChanged;
  final void Function(String, bool) onToggleAnnual;
  final void Function(String, bool) onToggleDaily;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final settings = state.effectiveStudyPlans.settings;
    final columns =
        mode == StudyPlanMode.annual ? StudyPlanColumns.annual : StudyPlanColumns.daily;
    final visible = mode == StudyPlanMode.annual
        ? settings.visibleAnnualColumns
        : settings.visibleDailyColumns;
    return Card(
      child: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.settings, size: 18),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text('خيارات ال sheet',
                    style: Theme.of(context).textTheme.titleMedium,
                    textAlign: TextAlign.start),
              ),
              TextButton(
                onPressed: () =>
                    onChanged(settings.copyWith(
                      visibleAnnualColumns: StudyPlanColumns.annual
                          .map((c) => c.id)
                          .toSet(),
                      visibleDailyColumns: StudyPlanColumns.daily
                          .map((c) => c.id)
                          .toSet(),
                    )),
                child: const Text('إظهار الكل'),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          DropdownButtonFormField<QuestionPrintFont>(
            key: ValueKey<String>('plan-font-${settings.font.name}'),
            initialValue: settings.font,
            decoration: const InputDecoration(
              labelText: 'خط الطباعة',
              isDense: true,
            ),
            // Fill the full available width so long font names stay inside the
            // field instead of overflowing horizontally.
            isExpanded: true,
            items: QuestionPrintFont.values
                .map((f) => DropdownMenuItem<QuestionPrintFont>(
                      value: f,
                      child: Text(f.label),
                    ))
                .toList(growable: false),
            onChanged: (QuestionPrintFont? value) {
              if (value != null) {
                state.setAppFont(value);
              }
            },
          ),
          const SizedBox(height: AppSpacing.md),
          _FontSizeSlider(
            label: 'حجم الخط',
            value: settings.bodyFontSize,
            onChanged: (int value) =>
                onChanged(settings.copyWith(bodyFontSize: value)),
          ),
          const SizedBox(height: AppSpacing.sm),
          _FontSizeSlider(
            label: 'حجم العناوين',
            value: settings.headingFontSize,
            onChanged: (int value) =>
                onChanged(settings.copyWith(headingFontSize: value)),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: <Widget>[
              SizedBox(
                width: 120,
                child: Text('تباعد الأسطر',
                    style: Theme.of(context).textTheme.labelMedium),
              ),
              Expanded(
                child: Slider(
                  key: const ValueKey<String>('plan-line-spacing'),
                  value: settings.lineSpacing,
                  min: StudyPlanSettings.minLineSpacing,
                  max: StudyPlanSettings.maxLineSpacing,
                  divisions: 24,
                  label: settings.lineSpacing.toStringAsFixed(1),
                  onChanged: (double value) =>
                      onChanged(settings.copyWith(lineSpacing: value)),
                ),
              ),
              SizedBox(
                width: 40,
                child: Text(settings.lineSpacing.toStringAsFixed(1)),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          const Text('أعمدة ال sheet',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: columns
                .map((c) {
                  final isVisible = visible.contains(c.id);
                  return FilterChip(
                    label: Text(c.label),
                    selected: isVisible,
                    onSelected: (bool selected) {
                      if (mode == StudyPlanMode.annual) {
                        onToggleAnnual(c.id, selected);
                      } else {
                        onToggleDaily(c.id, selected);
                      }
                    },
                  );
                })
                .toList(growable: false),
          ),
        ],
      ),
    );
  }
}

class _FontSizeSlider extends StatelessWidget {
  const _FontSizeSlider({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        SizedBox(
          width: 120,
          child: Text(label, style: Theme.of(context).textTheme.labelMedium),
        ),
        Expanded(
          child: Slider(
            value: value.toDouble(),
            min: StudyPlanSettings.minFontSize.toDouble(),
            max: StudyPlanSettings.maxFontSize.toDouble(),
            divisions: StudyPlanSettings.maxFontSize - StudyPlanSettings.minFontSize,
            label: value.toString(),
            onChanged: (double v) => onChanged(v.round()),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        SizedBox(
          width: 40,
          child: Text(
            toArabicDigits(value),
            style: Theme.of(context).textTheme.labelMedium,
          ),
        ),
      ],
    );
  }
}

// ---- Annual row editor form (opened as a modal popup) -------------------

class _AnnualRowCard extends StatefulWidget {
  const _AnnualRowCard({
    required this.row,
    required this.onChange,
    required this.onDelete,
  });

  final AnnualPlanRow row;
  final ValueChanged<AnnualPlanRow> onChange;
  final VoidCallback onDelete;

  @override
  State<_AnnualRowCard> createState() => _AnnualRowCardState();
}

class _AnnualRowCardState extends State<_AnnualRowCard> {
  late final Map<String, TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    _controllers = <String, TextEditingController>{
      'unitLabel': TextEditingController(text: widget.row.unitLabel),
      'pages': TextEditingController(text: widget.row.pages),
      'reading': TextEditingController(text: widget.row.readingTitle),
      'grammar': TextEditingController(text: widget.row.grammarTitle),
      'orthography':
          TextEditingController(text: widget.row.orthographyTitle),
      'exam': TextEditingController(text: widget.row.examFocus),
      'notes': TextEditingController(text: widget.row.notes),
      'startWeek':
          TextEditingController(text: toArabicDigits(widget.row.startWeek)),
      'teachingDays':
          TextEditingController(text: toArabicDigits(widget.row.teachingDays)),
    };
  }

  @override
  void didUpdateWidget(_AnnualRowCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.row != oldWidget.row) {
      _controllers['unitLabel']!.text = widget.row.unitLabel;
      _controllers['pages']!.text = widget.row.pages;
      _controllers['reading']!.text = widget.row.readingTitle;
      _controllers['grammar']!.text = widget.row.grammarTitle;
      _controllers['orthography']!.text = widget.row.orthographyTitle;
      _controllers['exam']!.text = widget.row.examFocus;
      _controllers['notes']!.text = widget.row.notes;
      _controllers['startWeek']!.text = toArabicDigits(widget.row.startWeek);
      _controllers['teachingDays']!.text =
          toArabicDigits(widget.row.teachingDays);
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _commit({
    String? unitLabel,
    String? pages,
    String? reading,
    String? grammar,
    String? orthography,
    String? exam,
    String? notes,
    int? teachingDays,
    int? startWeek,
  }) {
    widget.onChange(
      widget.row.copyWith(
        unitLabel: unitLabel,
        pages: pages,
        readingTitle: reading,
        grammarTitle: grammar,
        orthographyTitle: orthography,
        examFocus: exam,
        notes: notes,
        teachingDays: teachingDays,
        startWeek: startWeek,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    widget.row.unitLabel.isEmpty
                        ? 'سطر'
                        : widget.row.unitLabel,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'حذف',
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: widget.onDelete,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            _field(
              'الوحدة',
              _controllers['unitLabel']!,
              (String v) => _commit(unitLabel: v),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: <Widget>[
                Expanded(
                  child: _field(
                    'الصفحات',
                    _controllers['pages']!,
                    (String v) => _commit(pages: v),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _numberField(
                    'الأسبوع',
                    _controllers['startWeek']!,
                    widget.row.startWeek,
                    (int v) => _commit(startWeek: v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            _field(
              'المطالعة',
              _controllers['reading']!,
              (String v) => _commit(reading: v),
            ),
            const SizedBox(height: AppSpacing.sm),
            _field(
              'القواعد',
              _controllers['grammar']!,
              (String v) => _commit(grammar: v),
            ),
            const SizedBox(height: AppSpacing.sm),
            _field(
              'الإملاء والتعبير',
              _controllers['orthography']!,
              (String v) => _commit(orthography: v),
            ),
            const SizedBox(height: AppSpacing.sm),
            _field(
              'محور التقويم',
              _controllers['exam']!,
              (String v) => _commit(exam: v),
            ),
            const SizedBox(height: AppSpacing.sm),
            _field(
              'ملاحظات',
              _controllers['notes']!,
              (String v) => _commit(notes: v),
            ),
            const SizedBox(height: AppSpacing.sm),
            _numberField(
              'أيام التدريس',
              _controllers['teachingDays']!,
              widget.row.teachingDays,
              (int v) => _commit(teachingDays: v),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller,
    ValueChanged<String> onChanged,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 3),
        TextField(
          textDirection: TextDirection.rtl,
          controller: controller,
          onChanged: onChanged,
        ),
      ],
    );
  }

  Widget _numberField(
    String label,
    TextEditingController controller,
    int current,
    ValueChanged<int> onChanged,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 3),
        TextField(
          textDirection: TextDirection.rtl,
          keyboardType: TextInputType.number,
          controller: controller,
          onChanged: (String v) => onChanged(int.tryParse(v) ?? current),
        ),
      ],
    );
  }
}

// ---- Daily entry editor form (opened as a modal popup) ------------------

class _DailyEntryCard extends StatefulWidget {
  const _DailyEntryCard({
    required this.entry,
    required this.onChange,
    required this.onDelete,
  });

  final DailyPlanEntry entry;
  final ValueChanged<DailyPlanEntry> onChange;
  final VoidCallback onDelete;

  @override
  State<_DailyEntryCard> createState() => _DailyEntryCardState();
}

class _DailyEntryCardState extends State<_DailyEntryCard> {
  late final Map<String, TextEditingController> _controllers;

  /// Sheet fields, in the sample file's order — every one of them editable.
  static const List<String> _keys = <String>[
    'dayLabel',
    'dateText',
    'subject',
    'topicTitle',
    'grade',
    'focus',
    'generalGoals',
    'specificGoal',
    'warmup',
    'content',
    'aids',
    'homework',
    'notes',
  ];

  @override
  void initState() {
    super.initState();
    _controllers = <String, TextEditingController>{
      for (final key in _keys) key: TextEditingController(),
    };
    _syncAll();
  }

  @override
  void didUpdateWidget(_DailyEntryCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.entry != oldWidget.entry) {
      _syncAll();
    }
  }

  /// Only overwrite a controller when the stored value actually differs, so
  /// typing in the form never resets the cursor on each keystroke.
  void _syncAll() {
    final entry = widget.entry;
    _set('dayLabel', entry.dayLabel);
    _set('dateText', entry.dateText);
    _set('subject', entry.subject);
    _set('topicTitle', entry.topicTitle);
    _set('grade', entry.grade);
    _set('focus', entry.focus);
    _set('generalGoals', entry.generalGoals);
    _set('specificGoal', entry.specificGoal);
    _set('warmup', entry.warmup);
    _set('content', entry.content);
    _set('aids', entry.aids);
    _set('homework', entry.homework);
    _set('notes', entry.notes);
  }

  void _set(String key, String value) {
    final controller = _controllers[key]!;
    if (controller.text != value) {
      controller.text = value;
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _commit({
    String? dayLabel,
    String? dateText,
    String? subject,
    String? topicTitle,
    String? grade,
    String? focus,
    String? generalGoals,
    String? specificGoal,
    String? warmup,
    String? content,
    String? aids,
    String? homework,
    String? notes,
    bool? done,
  }) {
    widget.onChange(
      widget.entry.copyWith(
        dayLabel: dayLabel,
        dateText: dateText,
        subject: subject,
        topicTitle: topicTitle,
        grade: grade,
        focus: focus,
        generalGoals: generalGoals,
        specificGoal: specificGoal,
        warmup: warmup,
        content: content,
        aids: aids,
        homework: homework,
        notes: notes,
        done: done,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    widget.entry.dayLabel.isEmpty
                        ? 'يوم'
                        : widget.entry.dayLabel,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Checkbox(
                  value: widget.entry.done,
                  onChanged: (bool? value) => _commit(done: value ?? false),
                ),
                IconButton(
                  tooltip: 'حذف',
                  icon: const Icon(Icons.delete_outline, size: 18),
                  onPressed: widget.onDelete,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: <Widget>[
                Expanded(
                  child: _field(
                    'اليوم',
                    'dayLabel',
                    (String v) => _commit(dayLabel: v),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _field(
                    'التاريخ',
                    'dateText',
                    (String v) => _commit(dateText: v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: <Widget>[
                Expanded(
                  child: _field(
                    'المادة',
                    'subject',
                    (String v) => _commit(subject: v),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _field(
                    'الموضوع',
                    'topicTitle',
                    (String v) => _commit(topicTitle: v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: <Widget>[
                Expanded(
                  child: _field(
                    'الصف والشعبة',
                    'grade',
                    (String v) => _commit(grade: v),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _field(
                    'محور الدرس',
                    'focus',
                    (String v) => _commit(focus: v),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            _field(
              'الأهداف العامة',
              'generalGoals',
              (String v) => _commit(generalGoals: v),
              maxLines: 2,
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: <Widget>[
                Expanded(
                  child: _field(
                    'الهدف الخاص',
                    'specificGoal',
                    (String v) => _commit(specificGoal: v),
                    maxLines: 2,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: _field(
                    'التمهيد',
                    'warmup',
                    (String v) => _commit(warmup: v),
                    maxLines: 2,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            _field(
              'محتوى الدرس (العرض)',
              'content',
              (String v) => _commit(content: v),
              maxLines: 4,
            ),
            const SizedBox(height: AppSpacing.sm),
            _field(
              'الوسائل التعليمية',
              'aids',
              (String v) => _commit(aids: v),
            ),
            const SizedBox(height: AppSpacing.sm),
            _field(
              'الواجب',
              'homework',
              (String v) => _commit(homework: v),
              maxLines: 2,
            ),
            const SizedBox(height: AppSpacing.sm),
            _field(
              'ملاحظات',
              'notes',
              (String v) => _commit(notes: v),
              maxLines: 2,
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    String label,
    String key,
    ValueChanged<String> onChanged, {
    int maxLines = 1,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 3),
        TextField(
          textDirection: TextDirection.rtl,
          controller: _controllers[key],
          maxLines: maxLines,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
