/// Daily and annual study-plan screen (الخطة اليومية والخطة السنوية).
///
/// The screen is the single place where a teacher designs and prints both
/// plan sheets:
/// - The annual plan as real A4 pages: the exact composition the PDF prints
///   (pagination, font, sizes, line and row spacing), painted live with
///   free pinch/drag/wheel zoom. Tapping a row opens its editor.
/// - Full control over the content: every annual row and daily entry is
///   editable, rows/entries can be added or removed, and per-column
///   visibility plus typography are configurable.
/// - A4 print/PDF through [StudyPlanPdf], reusing the app's tested
///   print pipeline and embedded Arabic fonts.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/dimens.dart';
import '../../core/utils/arabic_text.dart';
import '../../core/widgets/app_page.dart';
import '../../core/widgets/section_header.dart';
import '../../data/plan_sheet_composer.dart';
import '../../data/sheet_insert_image_cache.dart';
import '../../data/study_plan_pdf.dart';
import '../../data/local/print_document_exporter.dart';
import '../../data/local/exam_document_exporter.dart';
import '../../data/local/pdf_file_exporter.dart';
import '../../domain/models/annual_plan_table.dart';
import '../../domain/models/study_plan.dart';
import '../../domain/models/teacher_guide_plan.dart';
import '../state/app_state.dart';
import '../widgets/plan_page_viewer.dart';
import '../widgets/plan_sheet_pages.dart';
import '../widgets/plan_sheet_settings_panel.dart';
import '../widgets/radial_actions.dart';
import '../widgets/sheet_quick_actions.dart';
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
  final PlanViewerController _annualViewer = PlanViewerController();
  bool _initRequested = false;

  @override
  void dispose() {
    _annualViewer.dispose();
    super.dispose();
  }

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
        schoolName: state.teacherProfile.schoolName,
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
    final profile = AppScope.of(context).teacherProfile;
    setState(() => _printing = true);
    try {
      final bytes = await PrintDocumentExporter.plan(
        plans,
        mode,
        teacherName: profile.teacherName,
        schoolName: profile.schoolName,
      );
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

  /// Opens the sheet settings as a modal bottom sheet. The panel overlays
  /// the pages instead of taking a slice of the layout, and every change is
  /// applied live to the pages behind it.
  Future<void> _openPrintOptions() =>
      PlanSheetSettingsPanel.show(context, mode: _mode);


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

  /// Rebuilds the daily sheets from the teacher's guide after confirmation.
  Future<void> _regenerateDaily() async {
    final state = AppScope.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('إعادة إنشاء الخطة اليومية وفق الدليل'),
        content: const Text(
          'ستُستبدل أوراق الخطة اليومية بورقة لكل حصة من حصص دليل المدرس، '
          'وفق خطته التدريسية لكل نوع من الدروس. الخطة السنوية والإعدادات لا تتغير. هل تريد المتابعة؟',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('إعادة الإنشاء'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await state.regenerateDailyPlan();
    }
  }

  /// Offers to install the official exercise solutions on the saved daily
  /// sheets after confirmation.
  Future<void> _installDailySolutions() async {
    final state = AppScope.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('تثبيت حلول التمرينات في الخطة'),
        content: const Text(
          'سيُثبَت جواب كل تمرين من حلول دليل المدرس الرسمي بعد التمرين نفسه في '
          'أوراق الخطة اليومية، ويظهر كذلك في المعاينة وملفات PDF وWord. الأوراق '
          'التي عدّلتَها يدوياً تبقى بتعديلاتك دون تغيير. الخطة السنوية والإعدادات '
          'لا تتغير. هل تريد المتابعة؟',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('تثبيت الحلول'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await state.installDailyPlanSolutions();
    }
  }

  /// Removes the daily sheets outside the guide's table after confirmation.
  Future<void> _removeSheetsOutsideGuide() async {
    final state = AppScope.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('حذف الأوراق التي ليست في الدليل'),
        content: const Text(
          'ستُحذف أوراق مقدمة المنهج ومرجع الإملاء والتعبير من الخطة اليومية، لأنها ليست في '
          'الخطة الفصلية لدليل المدرس. بقية الأوراق تبقى بتعديلاتها. هل تريد المتابعة؟',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('حذف'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await state.removeDailySheetsOutsideGuide();
    }
  }

  /// Rebuilds the annual plan from the guide's semester table after
  /// confirmation.
  Future<void> _regenerateAnnual() async {
    final state = AppScope.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('إعادة إنشاء الخطة السنوية وفق الدليل'),
        content: const Text(
          'ستُستبدل أسطر الخطة السنوية بجدول الخطة الفصلية في دليل المدرس: وحدات الجزأين '
          'بدروسها وموضوعاتها وعدد دروسها، وعمود الأسبوع فارغ لتملأه. '
          'الخطة اليومية والإعدادات لا تتغير. هل تريد المتابعة؟',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('إعادة الإنشاء'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await state.regenerateAnnualPlan();
    }
  }

  /// Lets the teacher pick the guide's grammar teaching method; the grammar
  /// sheets are rebuilt with that method's steps.
  Future<void> _chooseGrammarMethod() async {
    final state = AppScope.of(context);
    final current = _plans.settings.grammarMethod;
    final note = state.library.guidePlan.grammarMethodNote;
    final chosen = await showDialog<GrammarTeachingMethod>(
      context: context,
      builder: (BuildContext context) => SimpleDialog(
        title: const Text('طريقة تدريس القواعد'),
        children: <Widget>[
          if (note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.sm),
              child: Text(note, style: Theme.of(context).textTheme.bodySmall),
            ),
          for (final method in GrammarTeachingMethod.values)
            SimpleDialogOption(
              key: ValueKey<String>('grammar-method-${method.id}'),
              onPressed: () => Navigator.of(context).pop(method),
              child: Row(
                children: <Widget>[
                  Icon(
                    method == current ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                    size: 20,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: Text(method.label)),
                ],
              ),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
            child: Text('تُعاد كتابة أوراق القواعد بخطوات الطريقة المختارة؛ وتبقى بقية الأوراق كما هي.'),
          ),
        ],
      ),
    );
    if (chosen != null && chosen != current && mounted) {
      await state.setGrammarMethod(chosen);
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
      lessons: const <AnnualPlanLesson>[
        AnnualPlanLesson(lesson: '', topic: '', count: 1),
      ],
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
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: RadialActions(actions: <RadialAction>[
        RadialAction(label: 'إطارات وإدراج', icon: Icons.add_to_photos_outlined,
          onPressed: () => showSheetQuickActions(
            context,
            frameStyle: _plans.settings.frameStyle,
            onFrameStyle: (style) => AppScope.of(context).updatePlanSettings(
                _plans.settings.copyWith(frameStyle: style)),
            inserts: _plans.settings.inserts,
            // Slider ticks and add/remove stay in memory; the sheet's
            // close commits them once (see onClosed below).
            onInserts: (next) => AppScope.of(context).updatePlanSettings(
                _plans.settings.copyWith(inserts: next),
                persistChange: false),
            showWatermark: _plans.settings.showWatermark,
            onShowWatermark: (value) => AppScope.of(context).updatePlanSettings(
                _plans.settings.copyWith(showWatermark: value)),
            insertHint:
                'اسحب أي عنصر على الورقة لتحريكه، واسحب المربّع في زاويته لتغيير حجمه بحرية.',
            onClosed: AppScope.of(context).commitPlanSettings,
          )),
        RadialAction(label: 'إعدادات الورقة', icon: Icons.tune,
          onPressed: _openPrintOptions),
      ]),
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
                  ? '${arabicCount(_plans.annualRows.length, 'وحدة', 'وحدتان', 'وحدات', 'وحدة')} — '
                      '${arabicCount(_plans.totalLessons, 'درس واحد', 'درسان', 'دروس', 'درساً')}'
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
                  if (_mode == StudyPlanMode.daily) IconButton.outlined(
                    key: const ValueKey<String>('grammar-method'),
                    tooltip: 'طريقة تدريس القواعد: ${_plans.settings.grammarMethod.label}',
                    icon: const Icon(Icons.school_outlined),
                    onPressed: _chooseGrammarMethod,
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
            if (_mode == StudyPlanMode.daily && _plans.dailyLayoutOutdated)
              MaterialBanner(
                key: const ValueKey<String>('daily-layout-outdated'),
                leading: const Icon(Icons.auto_fix_high_outlined),
                content: const Text(
                  'الخطة اليومية المحفوظة مبنية على التقسيم السابق (ورقة لكل موضوع). '
                  'أعد إنشاءها لتصبح ورقة لكل حصة وفق خطط دليل المدرس.',
                ),
                actions: <Widget>[
                  TextButton(
                    onPressed: _regenerateDaily,
                    child: const Text('إعادة الإنشاء وفق الدليل'),
                  ),
                ],
              ),
            if (_mode == StudyPlanMode.daily &&
                _plans.dailyExerciseSolutionsOfferAvailable)
              MaterialBanner(
                key: const ValueKey<String>('daily-solutions-offer'),
                leading: const Icon(Icons.fact_check_outlined),
                content: const Text(
                  'في الخطة اليومية المحفوظة تمارين بلا حلول مثبتة. ثبّت حلول دليل '
                  'المدرس الرسمي ليظهر جواب كل تمرين بعد التمرين نفسه في الورقة، '
                  'وفي المعاينة وملفات PDF وWord. الأوراق المعدَّلة يدوياً تحفظ تعديلاتها.',
                ),
                actions: <Widget>[
                  TextButton(
                    onPressed: _installDailySolutions,
                    child: const Text('تثبيت الحلول في الأوراق'),
                  ),
                ],
              ),
            if (_mode == StudyPlanMode.daily && _plans.hasSheetsOutsideGuide)
              MaterialBanner(
                key: const ValueKey<String>('daily-sheets-outside-guide'),
                leading: const Icon(Icons.auto_fix_high_outlined),
                content: const Text(
                  'في الخطة اليومية المحفوظة أوراق لمقدمة المنهج ومرجع الإملاء والتعبير، '
                  'وهي ليست في الخطة الفصلية لدليل المدرس.',
                ),
                actions: <Widget>[
                  TextButton(
                    onPressed: _removeSheetsOutsideGuide,
                    child: const Text('حذف الأوراق التي ليست في الدليل'),
                  ),
                ],
              ),
            if (_mode == StudyPlanMode.annual && _plans.annualLayoutOutdated)
              MaterialBanner(
                key: const ValueKey<String>('annual-layout-outdated'),
                leading: const Icon(Icons.auto_fix_high_outlined),
                content: const Text(
                  'الخطة السنوية المحفوظة مبنية على التقسيم السابق (أيام وأسابيع محسوبة وأسطر خارج الدليل). '
                  'أعد إنشاءها لتطابق جدول الخطة الفصلية في دليل المدرس.',
                ),
                actions: <Widget>[
                  TextButton(
                    onPressed: _regenerateAnnual,
                    child: const Text('إعادة الإنشاء وفق الدليل'),
                  ),
                ],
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
                          child: _AnnualPages(
                            plans: _plans,
                            teacherName: state.teacherProfile.teacherName,
                            schoolName: state.teacherProfile.schoolName,
                            controller: _annualViewer,
                            onEditRow: (String rowId) {
                              for (final row in _plans.annualRows) {
                                if (row.id == rowId) {
                                  _openAnnualEditor(row);
                                  return;
                                }
                              }
                            },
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

/// The annual plan as live A4 pages — the exact composition of the PDF —
/// with free zoom and pan. Tapping a unit row opens its editor.
class _AnnualPages extends StatelessWidget {
  const _AnnualPages({
    required this.plans,
    required this.teacherName,
    required this.schoolName,
    required this.controller,
    required this.onEditRow,
  });

  final StudyPlans plans;
  final String teacherName;
  final String schoolName;
  final PlanViewerController controller;
  final ValueChanged<String> onEditRow;

  @override
  Widget build(BuildContext context) {
    final settings = plans.settings;
    final typeface = PlanTypeface.bundled(settings.font);
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.md),
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Stack(children: <Widget>[
          Positioned.fill(
            child: PlanSheetPages(
              // The row list is replaced on every edit, so identity suffices;
              // the image-cache version recomposes once a picked picture
              // finishes decoding.
              inputs: (plans.annualRows, settings, typeface, teacherName,
                  schoolName, SheetInsertImageCache.version),
              compose: () => PlanSheetComposer.annual(
                plans: plans, typeface: typeface,
                teacherName: teacherName, schoolName: schoolName,
              ),
              builder: (BuildContext context, List<PlanSheetPage> pages) => PlanPageViewer(
                pages: pages,
                controller: controller,
                onRegionTap: (PlanSheetRegion region) {
                  final rowId = region.annualRowId;
                  if (rowId != null) onEditRow(rowId);
                },
                // Free drag/resize of inserts: each gesture step updates
                // the model, the release commits it once.
                onInsertChanged: (String id, int i, Rect rect) =>
                    AppScope.of(context).updatePlanInsert(id, i, rect),
                onInsertDragEnd: () =>
                    AppScope.of(context).commitPlanSettings(),
                // Selection toolbar: delete / change-shape / smooth
                // resize right on the sheet, persisted immediately.
                inserts: settings.inserts,
                onInsertDelete: (id) =>
                    AppScope.of(context).removePlanInsert(id),
                onInsertShapeChanged: (id, shape) =>
                    AppScope.of(context).changePlanInsertShape(id, shape),
              ),
            ),
          ),
          PositionedDirectional(
            top: AppSpacing.sm,
            end: AppSpacing.sm,
            child: PlanZoomBar(controller: controller),
          ),
        ]),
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

    // The sheet uses the print font and line spacing, so the editor reads
    // like the printed plan.
    return DefaultTextStyle.merge(
      style: TextStyle(
        fontFamily: settings.font.family,
        height: 1.2 + settings.lineSpacing / bodySize,
      ),
      child: Container(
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
                      headingSize: headingSize,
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
      ),
    );
  }

  List<Widget> _annualChildren({
    required StudyPlans plans,
    required Color teal,
    required Color border,
    required double bodySize,
    required double headingSize,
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
        children.add(_sectionDivider(currentSection, teal, headingSize));
      }
      children.add(
        _AnnualUnitCard(
          row: row,
          visible: visible,
          teal: teal,
          border: border,
          bodySize: bodySize,
          headingSize: headingSize,
          rowSpacing: plans.settings.rowSpacing,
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
            '${arabicCount(plans.totalLessons, 'درس واحد', 'درسان', 'دروس', 'درساً')}',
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

  Widget _sectionDivider(String label, Color teal, double headingSize) {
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
          fontSize: headingSize,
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

/// Read-only, print-like card for one annual unit inside the sheet: the unit
/// header with its chips, then one line per lesson of the guide's semester
/// table (الدرس، الموضوع، عدد الدروس، الأسبوع) for every visible column.
class _AnnualUnitCard extends StatelessWidget {
  const _AnnualUnitCard({
    required this.row,
    required this.visible,
    required this.teal,
    required this.border,
    required this.bodySize,
    required this.headingSize,
    required this.rowSpacing,
    required this.onEdit,
  });

  final AnnualPlanRow row;
  final Set<String> visible;
  final Color teal;
  final Color border;
  final double bodySize;
  final double headingSize;

  /// Row spacing from the sheet settings, in points.
  final double rowSpacing;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink =
        theme.brightness == Brightness.dark ? AppColors.nightInk : AppColors.ink;
    final muted =
        theme.brightness == Brightness.dark ? AppColors.nightMuted : AppColors.inkMuted;
    final unitLabel = row.unitLabel.isEmpty ? 'الوحدة' : row.unitLabel;
    final showLessons = visible.contains('lesson') ||
        visible.contains('topic') ||
        visible.contains('count') ||
        visible.contains('week');

    return Container(
      margin: EdgeInsets.only(bottom: AppSpacing.xs + rowSpacing),
      padding: EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs + rowSpacing * 1.5,
      ),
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
                        fontSize: headingSize,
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
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: <Widget>[
              if (visible.contains('pages'))
                _chip('الصفحات', row.pages.isEmpty ? '—' : row.pages, teal, border),
              _chip('عدد الدروس', toArabicDigits(row.totalLessons), teal, border),
            ],
          ),
          if (showLessons)
            for (final lesson in row.lessons) ...[
              SizedBox(height: AppSpacing.xs + rowSpacing),
              _labeledCell(
                <String>[
                  if (visible.contains('lesson'))
                    lesson.lesson.isEmpty ? 'الدرس' : lesson.lesson,
                  if (visible.contains('count') && lesson.count > 0)
                    lessonCountLabel(lesson.count),
                  if (visible.contains('week'))
                    'الأسبوع: ${lesson.week.isEmpty ? '……' : lesson.week}',
                ].join('  •  '),
                visible.contains('topic') ? lesson.topic : '',
                border: border,
                muted: muted,
                bodySize: bodySize,
              ),
            ],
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

/// Text controllers of one lesson line of the editor.
class _LessonControllers {
  _LessonControllers(AnnualPlanLesson lesson)
      : lesson = TextEditingController(text: lesson.lesson),
        topic = TextEditingController(text: lesson.topic),
        count = TextEditingController(text: toArabicDigits(lesson.count)),
        week = TextEditingController(text: lesson.week);

  final TextEditingController lesson;
  final TextEditingController topic;
  final TextEditingController count;
  final TextEditingController week;

  void dispose() {
    lesson.dispose();
    topic.dispose();
    count.dispose();
    week.dispose();
  }
}

class _AnnualRowCardState extends State<_AnnualRowCard> {
  /// The row as edited so far; every change builds on it.
  late AnnualPlanRow _row;
  late final TextEditingController _unitLabel;
  late final TextEditingController _unitTitle;
  late final TextEditingController _pages;
  final List<_LessonControllers> _lessons = <_LessonControllers>[];

  @override
  void initState() {
    super.initState();
    _row = widget.row;
    _unitLabel = TextEditingController(text: _row.unitLabel);
    _unitTitle = TextEditingController(text: _row.unitTitle);
    _pages = TextEditingController(text: _row.pages);
    _lessons.addAll(_row.lessons.map(_LessonControllers.new));
  }

  @override
  void dispose() {
    _unitLabel.dispose();
    _unitTitle.dispose();
    _pages.dispose();
    for (final lesson in _lessons) {
      lesson.dispose();
    }
    super.dispose();
  }

  void _commit(AnnualPlanRow next) {
    _row = next;
    widget.onChange(next);
  }

  void _commitLessons(List<AnnualPlanLesson> lessons) =>
      _commit(_row.copyWith(lessons: List<AnnualPlanLesson>.unmodifiable(lessons)));

  void _updateLesson(int index, AnnualPlanLesson Function(AnnualPlanLesson) change) {
    final lessons = List<AnnualPlanLesson>.of(_row.lessons);
    lessons[index] = change(lessons[index]);
    _commitLessons(lessons);
  }

  void _addLesson() {
    const lesson = AnnualPlanLesson(lesson: '', topic: '', count: 1);
    setState(() {
      _lessons.add(_LessonControllers(lesson));
      _commitLessons(<AnnualPlanLesson>[..._row.lessons, lesson]);
    });
  }

  void _removeLesson(int index) {
    setState(() {
      _lessons.removeAt(index).dispose();
      _commitLessons(List<AnnualPlanLesson>.of(_row.lessons)..removeAt(index));
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
                    _row.unitLabel.isEmpty ? 'سطر' : _row.unitLabel,
                    style: theme.textTheme.titleMedium,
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
            _field('الوحدة', _unitLabel,
                (String v) => _commit(_row.copyWith(unitLabel: v))),
            const SizedBox(height: AppSpacing.sm),
            _field('عنوان الوحدة', _unitTitle,
                (String v) => _commit(_row.copyWith(unitTitle: v))),
            const SizedBox(height: AppSpacing.sm),
            _field('الصفحات', _pages,
                (String v) => _commit(_row.copyWith(pages: v))),
            const SizedBox(height: AppSpacing.md),
            Text('دروس الوحدة (الخطة الفصلية)', style: theme.textTheme.titleSmall),
            for (var k = 0; k < _lessons.length; k++) ...[
              const SizedBox(height: AppSpacing.sm),
              _lessonEditor(k),
            ],
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _addLesson,
                icon: const Icon(Icons.add),
                label: const Text('إضافة درس'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _lessonEditor(int index) {
    final controllers = _lessons[index];
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        border: Border.all(color: Theme.of(context).dividerColor, width: 0.5),
        borderRadius: BorderRadius.circular(AppRadii.sm),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: _field('الدرس', controllers.lesson, (String v) =>
                    _updateLesson(index, (l) => l.copyWith(lesson: v))),
              ),
              IconButton(
                tooltip: 'حذف الدرس',
                icon: const Icon(Icons.remove_circle_outline, size: 18),
                onPressed: () => _removeLesson(index),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          _field('الموضوع', controllers.topic, (String v) =>
              _updateLesson(index, (l) => l.copyWith(topic: v))),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: <Widget>[
              Expanded(
                child: _field('عدد الدروس', controllers.count, (String v) {
                  final count = parseIntegerDigits(v);
                  if (count != null && count >= 0 && count <= AnnualPlanLesson.maxCount) {
                    _updateLesson(index, (l) => l.copyWith(count: count));
                  }
                }, number: true),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _field('الأسبوع', controllers.week, (String v) =>
                    _updateLesson(index, (l) => l.copyWith(week: v))),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller,
    ValueChanged<String> onChanged, {
    bool number = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(height: 3),
        TextField(
          textDirection: TextDirection.rtl,
          keyboardType: number ? TextInputType.number : null,
          controller: controller,
          onChanged: onChanged,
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
