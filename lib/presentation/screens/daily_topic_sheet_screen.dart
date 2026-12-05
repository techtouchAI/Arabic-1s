import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dimens.dart';
import '../../data/study_plan_pdf.dart';
import '../../data/daily_plan_shaped_pdf.dart';
import '../../data/plan_sheet_composer.dart';
import '../../data/sheet_insert_image_cache.dart';
import '../../data/local/print_document_exporter.dart';
import '../../data/local/exam_document_exporter.dart';
import '../../data/local/pdf_file_exporter.dart';
import '../../domain/models/study_plan.dart';
import '../../domain/services/study_plan_service.dart';
import '../state/app_state.dart';
import '../widgets/editable_daily_topic_page.dart';
import '../widgets/plan_page_viewer.dart';
import '../widgets/plan_sheet_pages.dart';
import '../widgets/plan_sheet_settings_panel.dart';
import '../widgets/radial_actions.dart';
import '../widgets/sheet_quick_actions.dart';

/// One daily topic shown as real A4 pages.
///
/// The pages are the exact composition the PDF prints — same pagination,
/// font, sizes, line and row spacing — painted live and updated as the
/// teacher types. Tapping any part of a page opens the sheet editor on that
/// field; the "+" menu offers fit, settings and editing; pinch, drag, the
/// zoom bar, Ctrl + wheel and keyboard shortcuts zoom and pan freely.
class DailyTopicSheetScreen extends StatefulWidget {
  const DailyTopicSheetScreen({
    super.key,
    required this.entryId,
    required this.onEdit,
  });

  final String entryId;

  /// Opens the shared day editor for this entry; implemented by the study
  /// plan screen so both entry points reuse the same popup.
  final void Function(String entryId) onEdit;

  @override
  State<DailyTopicSheetScreen> createState() => _DailyTopicSheetScreenState();
}

class _DailyTopicSheetScreenState extends State<DailyTopicSheetScreen> with WidgetsBindingObserver {
  bool _printing = false;
  final PlanViewerController _viewer = PlanViewerController();
  final GlobalKey _pagesKey = GlobalKey(debugLabel: 'topic-pages');
  Timer? _saveTimer;
  StudyPlanService? _pendingService;

  /// Whether the sheet editor panel is open.
  bool _editing = false;
  EditableFieldFocusRequest? _focusRequest;

  /// The sheet area being edited, outlined on the pages.
  String? _highlight;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _flushPending() {
    _saveTimer?.cancel();
    _saveTimer = null;
    final service = _pendingService;
    _pendingService = null;
    if (service != null) unawaited(service.persist(service.plans));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _flushPending();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flushPending();
    _viewer.dispose();
    super.dispose();
  }

  /// Opens the editor panel, focusing the field of [target] when given.
  void _openEditor([String? target]) {
    setState(() {
      _editing = true;
      _focusRequest = target == null ? null : EditableFieldFocusRequest(target);
      _highlight = target;
    });
    if (target != null) {
      // Reveal after the panel has taken its space from the viewport.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _viewer.reveal(target);
      });
    }
  }

  void _closeEditor() {
    FocusManager.instance.primaryFocus?.unfocus();
    _flushPending();
    setState(() {
      _editing = false;
      _focusRequest = null;
      _highlight = null;
    });
  }

  void _onFocusTarget(String? target) {
    if (!mounted || target == _highlight) return;
    setState(() => _highlight = target);
    if (target != null) _viewer.reveal(target);
  }

  void _updateField(AppState state, String field, String value) {
    final matches = state.studyPlans.plans.dailyEntries.where((item) => item.id == widget.entryId);
    if (matches.isEmpty) return;
    final entry = matches.first;
    final updated = switch (field) {
      'sheetTitle' => entry.copyWith(sheetTitle: value),
      'dayLabel' => entry.copyWith(dayLabel: value),
      'dateText' => entry.copyWith(dateText: value),
      'subject' => entry.copyWith(subject: value),
      'topicTitle' => entry.copyWith(topicTitle: value),
      'grade' => entry.copyWith(grade: value),
      'focus' => entry.copyWith(focus: value),
      'generalGoals' => entry.copyWith(generalGoals: value),
      'specificGoal' => entry.copyWith(specificGoal: value),
      'warmup' => entry.copyWith(warmup: value),
      'content' => entry.copyWith(content: value),
      'aids' => entry.copyWith(aids: value),
      'homework' => entry.copyWith(homework: value),
      'notes' => entry.copyWith(notes: value),
      _ => throw ArgumentError.value(field, 'field'),
    };
    state.updateDailyEntry(updated, persistChange: false);
    _pendingService = state.studyPlans;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), _flushPending);
  }

  void _updateLabel(AppState state, String key, String value) {
    final entries = state.studyPlans.plans.dailyEntries.where((item) => item.id == widget.entryId);
    if (entries.isEmpty) return;
    final entry = entries.first;
    final labels = Map<String, String>.unmodifiable({...entry.sheetLabels, key: value});
    state.updateDailyEntry(entry.copyWith(sheetLabels: labels), persistChange: false);
    _pendingService = state.studyPlans;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 500), _flushPending);
  }

  Future<void> _saveImage(DailyPlanEntry entry, StudyPlans plans) async {
    _flushPending();
    if (_printing) return;
    setState(() => _printing = true);
    try {
      final pages = <Uint8List>[];
      final profile = AppScope.of(context).teacherProfile;
      await DailyPlanShapedPdf.previewPages(plans: plans, bundle: rootBundle,
        cover: false, entry: entry,
        teacherName: profile.teacherName, schoolName: profile.schoolName,
        onPage: (page) {
          if (!mounted) return false;
          pages.add(page);
          return true;
        });
      if (!mounted || pages.isEmpty) return;
      var index = 0;
      if (pages.length > 1) {
        final selected = await showDialog<int>(context: context, builder: (context) => SimpleDialog(
          title: const Text('اختر صفحة لحفظها صورة'),
          children: [for (var i = 0; i < pages.length; i++)
            SimpleDialogOption(onPressed: () => Navigator.pop(context, i), child: Text('الصفحة ${i + 1}'))],
        ));
        if (selected == null || !mounted) return;
        index = selected;
      }
      final result = await const ExamDocumentExporter().exportPngBytes(pages[index],
          suggestedName: 'daily_topic_page_${index + 1}.png', subject: 'صورة الخطة اليومية');
      if (mounted && result.kind != ExportOutcomeKind.cancelled) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
            result.kind == ExportOutcomeKind.shared ? 'اختر مكان حفظ الصورة' : 'تم حفظ الصورة')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر حفظ الصورة: $error')));
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Future<void> _export(DailyPlanEntry entry) async {
    _flushPending();
    if (_printing) {
      return;
    }
    setState(() => _printing = true);
    try {
      final state = AppScope.of(context);
      final bytes = await StudyPlanPdf.buildTopicPdfBytes(
        entry: entry, plans: state.effectiveStudyPlans, bundle: rootBundle,
        teacherName: state.teacherProfile.teacherName,
        schoolName: state.teacherProfile.schoolName,
      );
      final result = await PdfFileExporter.save(bytes, 'daily_topic.pdf');
      if (mounted && result.kind != ExportOutcomeKind.cancelled) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(
          result.kind == ExportOutcomeKind.shared ? 'اختر مكان حفظ PDF' : 'تم حفظ ملف PDF',
        )));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذّر حفظ الموضوع: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _printing = false);
      }
    }
  }

  Future<void> _exportWord(DailyPlanEntry entry) async {
    _flushPending();
    if (_printing) return;
    final state = AppScope.of(context);
    final plans = state.effectiveStudyPlans;
    setState(() => _printing = true);
    try {
      final bytes = await PrintDocumentExporter.plan(
        plans,
        StudyPlanMode.daily,
        teacherName: state.teacherProfile.teacherName,
        schoolName: state.teacherProfile.schoolName,
        topic: entry,
      );
      // Do not use the user-provided id as a filesystem path.
      final result = await PrintDocumentExporter.share(bytes, 'خطة_الموضوع.docx', 'خطة يومية');
      if (mounted && result.kind != ExportOutcomeKind.cancelled) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تجهيز ملف Word')));
      }
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تعذّر تصدير Word: $error')));
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    DailyPlanEntry? found;
    for (final candidate in state.studyPlans.plans.dailyEntries) {
      if (candidate.id == widget.entryId) {
        found = candidate;
        break;
      }
    }
    final entry = found;
    if (entry == null) {
      // The entry was deleted while this sheet was open — close it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
      return const Scaffold(body: SizedBox.shrink());
    }
    final plans = state.effectiveStudyPlans;
    final settings = plans.settings;

    return Scaffold(
      appBar: AppBar(
        title: Text(entry.dayLabel.isEmpty ? 'الموضوع' : entry.dayLabel),
        actions: <Widget>[
          IconButton(
            tooltip: 'تصدير الموضوع إلى Word',
            icon: const Icon(Icons.description_outlined),
            onPressed: _printing ? null : () => _exportWord(entry),
          ),
          IconButton(
            tooltip: 'تنزيل الموضوع PDF',
            icon: _printing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download),
            onPressed: _printing ? null : () => _export(entry),
          ),
        ],
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _editing && !_isWide(context) ? null : RadialActions(actions: [
        RadialAction(label: 'تنزيل صورة', icon: Icons.image_outlined,
          onPressed: _printing ? null : () => _saveImage(entry, plans)),
        RadialAction(label: 'توسيط الورقة', icon: Icons.fit_screen_outlined,
          onPressed: _viewer.fitWidth),
        RadialAction(label: 'صفحة كاملة', icon: Icons.crop_portrait,
          onPressed: _viewer.fitPage),
        RadialAction(label: 'إطارات وإدراج', icon: Icons.add_to_photos_outlined,
          onPressed: () => showSheetQuickActions(
            context,
            frameStyle: settings.frameStyle,
            onFrameStyle: (style) => state.updatePlanSettings(
                settings.copyWith(frameStyle: style)),
            inserts: settings.inserts,
            // Slider ticks and add/remove stay in memory; the sheet's
            // close commits them once (see onClosed below).
            onInserts: (next) => state.updatePlanSettings(
                settings.copyWith(inserts: next),
                persistChange: false),
            showWatermark: settings.showWatermark,
            onShowWatermark: (value) => state.updatePlanSettings(
                settings.copyWith(showWatermark: value)),
            insertHint:
                'اسحب أي عنصر على الورقة لتحريكه، واسحب المربّع في زاويته لتغيير حجمه بحرية.',
            onClosed: state.commitPlanSettings,
          )),
        RadialAction(label: 'إعدادات الورقة', icon: Icons.tune,
          onPressed: () => PlanSheetSettingsPanel.show(context, mode: StudyPlanMode.daily)),
        RadialAction(label: 'تعديل', icon: Icons.edit_outlined,
          onPressed: _editing ? _closeEditor : _openEditor),
      ]),
      body: SafeArea(
        child: KeyedSubtree(
          key: const ValueKey<String>('a4-topic-sheet'),
          child: LayoutBuilder(builder: (BuildContext context, BoxConstraints constraints) {
            // A global key keeps the composed pages and the zoom/pan state
            // when the editor docks beside or below them.
            final pages = KeyedSubtree(key: _pagesKey, child: _pages(context, entry, settings));
            if (!_editing) return pages;
            final editor = _EditorPanel(
              onClose: _closeEditor,
              onEditDay: () {
                _flushPending();
                widget.onEdit(entry.id);
              },
              child: EditableDailyTopicPage(
                entry: entry,
                settings: settings,
                paper: false,
                focusRequest: _focusRequest,
                onFocusTarget: _onFocusTarget,
                onFieldChanged: (field, value) => _updateField(state, field, value),
                onLabelChanged: (label, value) => _updateLabel(state, label, value),
              ),
            );
            if (constraints.maxWidth >= AppLayout.railBreakpoint) {
              return Row(children: <Widget>[
                Expanded(child: pages),
                const VerticalDivider(width: 1),
                SizedBox(width: math.min(480.0, constraints.maxWidth * 0.42), child: editor),
              ]);
            }
            return Column(children: <Widget>[
              Expanded(child: pages),
              const Divider(height: 1),
              Expanded(child: editor),
            ]);
          }),
        ),
      ),
    );
  }

  bool _isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= AppLayout.railBreakpoint;

  /// The live A4 pages of the topic with the zoom bar.
  Widget _pages(BuildContext context, DailyPlanEntry entry, StudyPlanSettings settings) {
    final typeface = PlanTypeface.bundled(settings.font);
    final profile = AppScope.of(context).teacherProfile;
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Stack(children: <Widget>[
        Positioned.fill(
          child: PlanSheetPages(
            inputs: (entry, settings, typeface, profile.teacherName,
                profile.schoolName, SheetInsertImageCache.version),
            compose: () => PlanSheetComposer.dailyTopic(
              entry: entry, settings: settings, typeface: typeface,
              teacherName: profile.teacherName, schoolName: profile.schoolName,
            ),
            builder: (BuildContext context, List<PlanSheetPage> pages) => PlanPageViewer(
              pages: pages,
              controller: _viewer,
              highlightTarget: _highlight,
              onRegionTap: (PlanSheetRegion region) => _openEditor(region.target),
              // Free drag/resize of inserts: each gesture step updates the
              // model, the release commits it once (see updatePlanInsert).
              onInsertChanged: (String id, int i, Rect rect) =>
                  AppScope.of(context).updatePlanInsert(id, i, rect),
              onInsertDragEnd: () => AppScope.of(context).commitPlanSettings(),
              // Selection toolbar: delete / change-shape / smooth resize
              // right on the sheet, persisted immediately.
              inserts: settings.inserts,
              onInsertDelete: (id) => AppScope.of(context).removePlanInsert(id),
              onInsertShapeChanged: (id, shape) =>
                  AppScope.of(context).changePlanInsertShape(id, shape),
            ),
          ),
        ),
        PositionedDirectional(
          top: AppSpacing.sm,
          end: AppSpacing.sm,
          child: PlanZoomBar(controller: _viewer),
        ),
      ]),
    );
  }
}

/// The sheet editor: every value and label of the topic as text fields,
/// docked beside (wide) or below (narrow) the live A4 pages.
class _EditorPanel extends StatelessWidget {
  const _EditorPanel({required this.child, required this.onClose, required this.onEditDay});

  final Widget child;
  final VoidCallback onClose;
  final VoidCallback onEditDay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      key: const ValueKey<String>('topic-sheet-editor'),
      color: theme.colorScheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(AppSpacing.lg, AppSpacing.xs, AppSpacing.xs, 0),
            child: Row(children: <Widget>[
              Icon(Icons.edit_note, color: theme.colorScheme.primary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text('تحرير الورقة', style: theme.textTheme.titleMedium)),
              IconButton(
                tooltip: 'بيانات اليوم',
                icon: const Icon(Icons.event_note_outlined),
                onPressed: onEditDay,
              ),
              IconButton(
                tooltip: 'إغلاق المحرر',
                icon: const Icon(Icons.close),
                onPressed: onClose,
              ),
            ]),
          ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
              padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.lg, AppSpacing.xxl),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}
