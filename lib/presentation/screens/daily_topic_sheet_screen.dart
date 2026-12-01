import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../data/study_plan_pdf.dart';
import '../../data/local/print_document_exporter.dart';
import '../../data/local/exam_document_exporter.dart';
import '../../domain/models/study_plan.dart';
import '../../domain/models/question_print_settings.dart';
import '../state/app_state.dart';

/// A4 PDF preview of one daily topic. The preview and printing both use the
/// exact same PDF builder; edits and shared font settings are read live.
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

class _DailyTopicSheetScreenState extends State<DailyTopicSheetScreen> {
  bool _printing = false;
  StudyPlans? _previewSource;
  DailyPlanEntry? _previewEntry;
  QuestionPrintFont? _previewFont;
  Future<Uint8List> Function(PdfPageFormat)? _previewBuilder;

  Future<void> _export(DailyPlanEntry entry) async {
    if (_printing) {
      return;
    }
    setState(() => _printing = true);
    try {
      final state = AppScope.of(context);
      await Printing.layoutPdf(
        name: 'خطة_يومية_${entry.id}.pdf',
        format: PdfPageFormat.a4,
        onLayout: (_) => StudyPlanPdf.buildTopicPdfBytes(
          entry: entry,
          plans: state.effectiveStudyPlans,
          bundle: rootBundle,
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذّرت طباعة الموضوع: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _printing = false);
      }
    }
  }

  Future<void> _exportWord(DailyPlanEntry entry) async {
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

    final source = state.studyPlans.plans;
    if (!identical(_previewSource, source) || !identical(_previewEntry, entry) ||
        _previewFont != state.appFont) {
      final plans = state.effectiveStudyPlans;
      _previewSource = source;
      _previewEntry = entry;
      _previewFont = state.appFont;
      _previewBuilder = (_) => StudyPlanPdf.buildTopicPdfBytes(
        entry: entry, plans: plans, bundle: rootBundle,
      );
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
            tooltip: 'تعديل',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => widget.onEdit(entry.id),
          ),
          IconButton(
            tooltip: 'طباعة الموضوع',
            icon: _printing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.print),
            onPressed: _printing ? null : () => _export(entry),
          ),
        ],
      ),
      body: SafeArea(
        child: KeyedSubtree(
          key: const ValueKey<String>('a4-topic-sheet'),
          child: PdfPreview(
            // Discard in-flight preview state when the document changes so a
            // delayed raster cannot leave an old snapshot on screen.
            key: ObjectKey(_previewBuilder),
            initialPageFormat: PdfPageFormat.a4,
            canChangePageFormat: false,
            canChangeOrientation: false,
            canDebug: false,
            useActions: false,
            maxPageWidth: 860,
            build: _previewBuilder!,
          ),
        ),
      ),
    );
  }
}
