import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/study_plan_pdf.dart';
import '../../data/daily_plan_shaped_pdf.dart';
import '../../data/local/print_document_exporter.dart';
import '../../data/local/exam_document_exporter.dart';
import '../../data/local/pdf_file_exporter.dart';
import '../../domain/models/study_plan.dart';
import '../../domain/services/study_plan_service.dart';
import '../state/app_state.dart';
import '../widgets/radial_actions.dart';
import '../widgets/editable_daily_topic_page.dart';

/// Editable topic sheet. PDF and image export use the production page writer.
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
  final TransformationController _zoom = TransformationController();
  Size _viewport = Size.zero;
  Timer? _saveTimer;
  StudyPlanService? _pendingService;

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

  void _fitPage() {
    if (_viewport.isEmpty) return;
    final pageHeight = math.max(1.0, _viewport.width - 24) * 297 / 210;
    final fit = math.min(1.0, (_viewport.height - 24) / pageHeight).clamp(0.25, 1.0);
    final x = (_viewport.width * (1 - fit)) / 2;
    _zoom.value = Matrix4.diagonal3Values(fit, fit, 1)..setTranslationRaw(x, 0, 0);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flushPending();
    _zoom.dispose();
    super.dispose();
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
      await DailyPlanShapedPdf.previewPages(plans: plans, bundle: rootBundle,
        cover: false, entry: entry, onPage: (page) {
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
    final plans = AppScope.of(context).effectiveStudyPlans;
    setState(() => _printing = true);
    try {
      final bytes = await PrintDocumentExporter.plan(plans, StudyPlanMode.daily, topic: entry);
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
      floatingActionButton: RadialActions(actions: [
        RadialAction(label: 'تنزيل صورة', icon: Icons.image_outlined,
          onPressed: _printing ? null : () => _saveImage(entry, state.effectiveStudyPlans)),
        RadialAction(label: 'تكبير وتصغير', icon: Icons.zoom_in,
          onPressed: () => _zoom.value = _zoom.value.getMaxScaleOnAxis() > 1.1
              ? Matrix4.identity() : Matrix4.diagonal3Values(2, 2, 1)),
        RadialAction(label: 'توسيط الورقة', icon: Icons.fit_screen,
          onPressed: _fitPage),
        RadialAction(label: 'تعديل', icon: Icons.edit_outlined,
          onPressed: () {
            _flushPending();
            widget.onEdit(entry.id);
          }),
      ]),
      body: SafeArea(
        child: KeyedSubtree(
          key: const ValueKey<String>('a4-topic-sheet'),
          child: LayoutBuilder(builder: (context, constraints) {
            _viewport = constraints.biggest;
            return InteractiveViewer(
              transformationController: _zoom,
              minScale: 0.25, maxScale: 4,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 160),
                child: EditableDailyTopicPage(
                  entry: entry,
                  settings: state.effectiveStudyPlans.settings,
                  onFieldChanged: (field, value) => _updateField(state, field, value),
                  onLabelChanged: (label, value) => _updateLabel(state, label, value),
                ),
              ),
            );
          }),
        ),
      ),
    );
  }
}
