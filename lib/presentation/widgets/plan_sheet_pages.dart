import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../data/plan_sheet_composer.dart';

/// Composes plan pages and owns their pictures.
///
/// [compose] runs again only when [inputs] changes (compared with `==`;
/// immutable models compare by identity), so unrelated rebuilds never
/// re-layout the sheet. Replaced pages are released after the next frame.
class PlanSheetPages extends StatefulWidget {
  const PlanSheetPages({
    super.key,
    required this.inputs,
    required this.compose,
    required this.builder,
  });

  final Object inputs;
  final List<PlanSheetPage> Function() compose;
  final Widget Function(BuildContext context, List<PlanSheetPage> pages) builder;

  @override
  State<PlanSheetPages> createState() => _PlanSheetPagesState();
}

class _PlanSheetPagesState extends State<PlanSheetPages> {
  List<PlanSheetPage> _pages = const <PlanSheetPage>[];
  Object? _inputs;
  Object? _error;
  bool _composed = false;

  void _composeIfNeeded() {
    if (_composed && _inputs == widget.inputs) return;
    final previous = _pages;
    try {
      _pages = widget.compose();
      _error = null;
    } catch (error) {
      _pages = const <PlanSheetPage>[];
      _error = error;
    }
    _inputs = widget.inputs;
    _composed = true;
    if (previous.isNotEmpty) {
      SchedulerBinding.instance.addPostFrameCallback((_) => disposePlanPages(previous));
    }
  }

  @override
  void dispose() {
    disposePlanPages(_pages);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _composeIfNeeded();
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('تعذّر تنسيق صفحات الورقة: $error', textAlign: TextAlign.center),
        ),
      );
    }
    return widget.builder(context, _pages);
  }
}
