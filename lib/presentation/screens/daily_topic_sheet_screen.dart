import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import '../../core/theme/app_colors.dart';
import '../../core/theme/dimens.dart';
import '../../data/study_plan_pdf.dart';
import '../../domain/models/study_plan.dart';
import '../state/app_state.dart';
import '../widgets/daily_topic_page.dart';

/// Full-screen A4-style sheet for a single daily-plan topic, opened by
/// tapping a topic in the daily plan list. It is arranged exactly like one
/// page of the sample خطة يومية file, the entry is re-read from [AppScope]
/// on every build (edits made in the popup editor show up live), and the
/// topic can be exported as its own PDF.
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

    final settings = state.effectiveStudyPlans.settings;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final paper = isDark ? AppColors.nightElevated : AppColors.paperElevated;
    final border = isDark ? AppColors.nightBorder : AppColors.border;

    return Scaffold(
      appBar: AppBar(
        title: Text(entry.dayLabel.isEmpty ? 'الموضوع' : entry.dayLabel),
        actions: <Widget>[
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
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 860),
              child: LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  return Container(
                    key: const ValueKey<String>('a4-topic-sheet'),
                    constraints: BoxConstraints(
                      minHeight: constraints.maxWidth * 297 / 210,
                    ),
                    padding: const EdgeInsets.all(AppSpacing.md),
                    decoration: BoxDecoration(
                      color: paper,
                      borderRadius: BorderRadius.circular(AppRadii.lg),
                      border: Border.all(color: border),
                    ),
                    child: DailyTopicPage(
                      entry: entry,
                      visible: settings.visibleDailyColumns,
                      headingSize: settings.headingFontSize.toDouble(),
                      bodySize: settings.bodyFontSize.toDouble(),
                      lineSpacing: settings.lineSpacing,
                      paper: paper,
                      border: border,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
