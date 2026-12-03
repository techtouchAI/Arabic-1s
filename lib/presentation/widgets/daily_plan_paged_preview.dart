import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/daily_plan_shaped_pdf.dart';
import '../../data/sheet_insert_image_cache.dart';
import '../../domain/models/study_plan.dart';

/// A preview job produces one cover, one topic (which may span many pages),
/// or the empty-plan page. The callback returns false when the job is obsolete.
typedef DailyPreviewRenderer = Future<void> Function({
  required StudyPlans plans,
  required AssetBundle bundle,
  required bool cover,
  DailyPlanEntry? entry,
  String? teacherName,
  String? schoolName,
  required bool Function(Uint8List) onPage,
});

/// Serializes preview work even across replaced views. Native page rendering
/// cannot be interrupted within one page, but stale jobs stop at its boundary.
class _PreviewQueue {
  static Future<void> _tail = Future<void>.value();

  static void enqueue(Future<void> Function() job) {
    _tail = _tail.then((_) => job()).catchError((Object error, StackTrace stack) {
      FlutterError.reportError(FlutterErrorDetails(exception: error, stack: stack,
          library: 'daily plan preview'));
    });
  }
}

/// Lazily renders only visible topics, not the entire plan PDF on opening.
/// The same production writer determines each sheet's layout and content.
class DailyPlanPagedPreview extends StatelessWidget {
  const DailyPlanPagedPreview({
    super.key,
    required this.plans,
    required this.bundle,
    required this.teacherName,
    this.schoolName,
    this.renderer = DailyPlanShapedPdf.previewPages,
  });

  final StudyPlans plans;
  final AssetBundle bundle;
  final String? teacherName;
  final String? schoolName;
  final DailyPreviewRenderer renderer;

  @override
  Widget build(BuildContext context) {
    final entries = plans.dailyEntries;
    return ListView.builder(
      key: const ValueKey<String>('daily-lazy-pages'),
      cacheExtent: 0,
      addAutomaticKeepAlives: false,
      itemCount: 2 + (entries.isEmpty ? 1 : entries.length),
      itemBuilder: (context, index) {
        if (index == 0) {
          return const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text('المعاينة تعرض الصفحات تباعاً؛ يبدأ الترقيم لكل موضوع، '
                'أما ترقيم ملف الخطة الكاملة فمتسلسل.'),
          );
        }
        final cover = index == 1;
        final entry = cover || entries.isEmpty ? null : entries[index - 2];
        return _DailyPreviewItem(
          key: ValueKey<String>(cover ? 'cover' : entry == null ? 'empty' : 'topic-${entry.id}'),
          plans: plans,
          bundle: bundle,
          teacherName: teacherName,
          schoolName: schoolName,
          cover: cover,
          entry: entry,
          renderer: renderer,
        );
      },
    );
  }
}

class _DailyPreviewItem extends StatefulWidget {
  const _DailyPreviewItem({super.key, required this.plans, required this.bundle,
      required this.teacherName, this.schoolName, required this.cover,
      required this.entry, required this.renderer});

  final StudyPlans plans;
  final AssetBundle bundle;
  final String? teacherName;
  final String? schoolName;
  final bool cover;
  final DailyPlanEntry? entry;
  final DailyPreviewRenderer renderer;

  @override
  State<_DailyPreviewItem> createState() => _DailyPreviewItemState();
}

class _DailyPreviewItemState extends State<_DailyPreviewItem> {
  final List<MemoryImage> _pages = <MemoryImage>[];
  int _version = 0;
  bool _loading = true;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  /// Cache token of the insert pictures at render time, so a freshly
  /// decoded picture triggers a recomposition.
  int _insertImageVersion = SheetInsertImageCache.version;

  @override
  void didUpdateWidget(covariant _DailyPreviewItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.plans, widget.plans) || oldWidget.entry != widget.entry ||
        oldWidget.teacherName != widget.teacherName ||
        oldWidget.schoolName != widget.schoolName || oldWidget.renderer != widget.renderer ||
        SheetInsertImageCache.version != _insertImageVersion) {
      _clear();
      _loading = true;
      _error = null;
      _start();
    }
  }

  void _clear() {
    for (final page in _pages) { unawaited(page.evict()); }
    _pages.clear();
  }

  void _start() {
    final version = ++_version;
    // Capture the snapshot now: queued jobs must never read a later widget.
    final snapshot = widget;
    _PreviewQueue.enqueue(() async {
      if (!mounted || version != _version) return;
      try {
        await snapshot.renderer(plans: snapshot.plans, bundle: snapshot.bundle,
          cover: snapshot.cover, entry: snapshot.entry,
          teacherName: snapshot.teacherName, schoolName: snapshot.schoolName,
          onPage: (bytes) {
            if (!mounted || version != _version) return false;
            setState(() => _pages.add(MemoryImage(bytes)));
            return true;
          },
        );
        _insertImageVersion = SheetInsertImageCache.version;
        if (mounted && version == _version) setState(() => _loading = false);
      } catch (error) {
        if (mounted && version == _version) {
          setState(() { _loading = false; _error = error; });
        }
      }
    });
  }

  @override
  void dispose() {
    _version++;
    _clear();
    super.dispose();
  }

  Widget _sheet(Widget child) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 860),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: AspectRatio(
          aspectRatio: 210 / 297,
          child: DecoratedBox(
            decoration: BoxDecoration(color: Colors.white, boxShadow: <BoxShadow>[
              BoxShadow(color: Colors.black.withValues(alpha: 0.16), blurRadius: 5, offset: const Offset(0, 3)),
            ]),
            child: child,
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    children: <Widget>[
      for (final page in _pages) _sheet(Image(image: page, fit: BoxFit.fill)),
      if (_loading && _pages.isEmpty) _sheet(const Center(child: CircularProgressIndicator())),
      if (_error != null) _sheet(Center(child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Text('تعذّر عرض هذه الصفحة'),
          TextButton(onPressed: () => setState(() { _clear(); _error = null; _loading = true; _start(); }),
              child: const Text('إعادة المحاولة')),
        ],
      ))),
    ],
  );
}
