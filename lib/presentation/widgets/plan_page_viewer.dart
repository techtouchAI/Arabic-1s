import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../core/theme/dimens.dart';
import '../../core/utils/arabic_text.dart';
import '../../data/plan_sheet_composer.dart';
import '../../domain/models/sheet_insert.dart';

/// Screen-pixel size of an inserted element's corner resize handle.
const double _insertHandleSize = 10;

/// Extra screen-pixel tolerance around the handle so it is easy to grab.
const double _insertHandleHit = 14;

/// Smallest size an insert may be resized to, in page points.
const double _minInsertSize = 20;

/// Width range of the selection toolbar's smooth resize slider.
const double _toolbarMinWidth = 40;
const double _toolbarMaxWidth = 480;

/// Drives a [PlanPageViewer]: zoom buttons, fit and reveal requests, and the
/// current zoom level for labels. A controller serves one viewer at a time.
class PlanViewerController extends ChangeNotifier {
  _PlanPageViewerState? _viewer;

  /// The scale at which one PDF point covers 96/72 logical pixels — the
  /// physical size of the printed A4 sheet on a standard-density screen.
  static const double actualSizeScale = 96 / 72;

  /// Zoom relative to the printed size (1.0 = 100 %).
  double get zoom => (_viewer?._scale ?? actualSizeScale) / actualSizeScale;

  /// Localized zoom label, e.g. «٨٥٪».
  String get zoomLabel => '${toArabicDigits((zoom * 100).round())}٪';

  bool get canZoomIn => _viewer?._canZoomIn ?? false;
  bool get canZoomOut => _viewer?._canZoomOut ?? false;

  void zoomIn() => _viewer?._zoomBy(_PlanPageViewerState._buttonStep);
  void zoomOut() => _viewer?._zoomBy(1 / _PlanPageViewerState._buttonStep);

  /// Fits the page width to the viewport.
  void fitWidth() => _viewer?._fitWidth(animate: true);

  /// Fits a whole page inside the viewport.
  void fitPage() => _viewer?._fitPage();

  /// Shows the sheet at its printed physical size.
  void actualSize() => _viewer?._zoomTo(actualSizeScale);

  /// Scrolls the first region with [target] into view.
  void reveal(String target) => _viewer?._reveal(target);

  void _attach(_PlanPageViewerState viewer) => _viewer = viewer;

  void _detach(_PlanPageViewerState viewer) {
    if (identical(_viewer, viewer)) _viewer = null;
  }

  void _changed() => notifyListeners();
}

/// Pan-and-zoom viewer for a vertical stack of composed A4 pages.
///
/// Pages are painted from their resolution-independent pictures in PDF
/// points, so text stays sharp at every zoom level and shows exactly the
/// printed font sizes and spacing. Only visible pages are painted.
///
/// Interaction:
/// - touch: drag to pan with inertia, pinch to zoom around the fingers,
///   double-tap to toggle between fit-width and 2.5×;
/// - trackpad: two-finger pan and pinch;
/// - mouse: wheel scrolls (Shift for horizontal), Ctrl/⌘ + wheel zooms
///   around the pointer;
/// - keyboard: Ctrl + `=`/`-`/`0`, arrow keys and Page Up/Down.
class PlanPageViewer extends StatefulWidget {
  const PlanPageViewer({
    super.key,
    required this.pages,
    this.controller,
    this.onRegionTap,
    this.highlightTarget,
    this.semanticLabel,
    this.onInsertChanged,
    this.onInsertDragEnd,
    this.inserts = const <SheetInsert>[],
    this.onInsertDelete,
    this.onInsertShapeChanged,
  });

  final List<PlanSheetPage> pages;
  final PlanViewerController? controller;

  /// Called when an editable area of a page is tapped.
  final ValueChanged<PlanSheetRegion>? onRegionTap;

  /// Regions with this target are outlined (the field being edited).
  final String? highlightTarget;
  final String? semanticLabel;

  /// Enables dragging and resizing the inserted elements. Called on every
  /// gesture step with the element's id, its zero-based page index and the
  /// new geometry in page points; null keeps the viewer read-only.
  final void Function(String id, int pageIndex, Rect rect)? onInsertChanged;

  /// Called once when a drag/resize gesture finishes, so the caller can
  /// persist the new geometry in a single write.
  final VoidCallback? onInsertDragEnd;

  /// The insert catalogue (id → kind) backing the selection toolbar, so it
  /// can offer «تغيير الشكل» for shapes only. Geometry always comes from
  /// the composed pages.
  final List<SheetInsert> inserts;

  /// Deletes the insert chosen by a tap (wired to the toolbar's remove
  /// button); null hides the whole selection toolbar.
  final ValueChanged<String>? onInsertDelete;

  /// Swaps the drawing of the selected shape (wired to the toolbar's
  /// «تغيير الشكل» menu, which sits on the right in Arabic layout).
  final void Function(String id, SheetShape shape)? onInsertShapeChanged;

  /// Space around and between pages, in page points.
  static const double padding = 16;
  static const double gap = 16;

  @override
  State<PlanPageViewer> createState() => _PlanPageViewerState();
}

@immutable
class _View {
  const _View(this.scale, this.offset);
  final double scale;
  final Offset offset;

  Offset toScene(Offset local) => (local - offset) / scale;
}

/// A live drag or resize of one inserted element, anchored at the geometry
/// the gesture started from so recomposition mid-drag cannot drift it.
class _InsertGesture {
  const _InsertGesture({
    required this.id,
    required this.pageIndex,
    required this.startRect,
    required this.startScene,
    required this.resize,
  });

  final String id;
  final int pageIndex;
  final Rect startRect;
  final Offset startScene;

  /// True when the gesture began in the corner handle (resize), otherwise
  /// it moves the element.
  final bool resize;
}

class _PlanPageViewerState extends State<PlanPageViewer> with TickerProviderStateMixin {
  static const double _minScale = 0.2;
  static const double _maxScale = 8;
  static const double _buttonStep = 1.25;
  static const double _doubleTapScale = 2.5;
  static const double _wheelScaleFactor = 200;
  static const Duration _zoomDuration = Duration(milliseconds: 240);

  /// Friction coefficient of the pan inertia (matches InteractiveViewer).
  static const double _drag = 0.0000135;

  final ValueNotifier<_View> _view = ValueNotifier<_View>(const _View(1, Offset.zero));
  final FocusNode _focusNode = FocusNode(debugLabel: 'PlanPageViewer');
  late final AnimationController _zoomAnimation;
  Ticker? _inertia;

  Size _viewport = Size.zero;
  bool _fitted = true;
  bool _hasInitialView = false;

  // Gesture state.
  double _gestureStartScale = 1;
  Offset _gestureFocalScene = Offset.zero;
  bool _gestureScaled = false;
  Offset? _doubleTapPosition;

  // Insert drag/resize state (see [PlanPageViewer.onInsertChanged]).
  _InsertGesture? _insertGesture;
  bool _insertReported = false;
  String? _activeInsertId;

  /// The insert chosen by a tap: its contextual toolbar stays open until
  /// the teacher taps elsewhere.
  String? _selectedInsertId;

  // Animated zoom endpoints.
  _View? _zoomFrom;
  _View? _zoomTarget;

  MouseCursor _cursor = SystemMouseCursors.basic;

  double get _scale => _view.value.scale;
  bool get _canZoomIn => _scale < _maxScale - 1e-6;
  bool get _canZoomOut => _scale > _effectiveMinScale + 1e-6;

  Size get _contentSize {
    final count = math.max(1, widget.pages.length);
    return Size(
      PlanSheetPage.width + 2 * PlanPageViewer.padding,
      count * PlanSheetPage.height + (count - 1) * PlanPageViewer.gap + 2 * PlanPageViewer.padding,
    );
  }

  /// Never allow zooming out below a whole page fitting the viewport.
  double get _effectiveMinScale => math.min(_minScale, _fitPageScale);

  double get _fitWidthScale => _viewport.isEmpty
      ? 1
      : (_viewport.width / _contentSize.width).clamp(_minScale, _maxScale).toDouble();

  double get _fitPageScale {
    if (_viewport.isEmpty) return 1;
    final page = Size(
      PlanSheetPage.width + 2 * PlanPageViewer.padding,
      PlanSheetPage.height + 2 * PlanPageViewer.padding,
    );
    return math.min(_viewport.width / page.width, _viewport.height / page.height)
        .clamp(0.05, _maxScale)
        .toDouble();
  }

  static Rect _pageRect(int index) => Rect.fromLTWH(
        PlanPageViewer.padding,
        PlanPageViewer.padding + index * (PlanSheetPage.height + PlanPageViewer.gap),
        PlanSheetPage.width,
        PlanSheetPage.height,
      );

  @override
  void initState() {
    super.initState();
    // Created eagerly: a ticker must never be created during dispose.
    _zoomAnimation = AnimationController(vsync: this, duration: _zoomDuration)
      ..addListener(_onZoomTick);
    widget.controller?._attach(this);
  }

  @override
  void didUpdateWidget(PlanPageViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller?._detach(this);
      widget.controller?._attach(this);
    }
    if (oldWidget.pages.length != widget.pages.length && _hasInitialView) {
      // Content height changed (text flowed onto another page): keep the
      // current scale and position, only re-clamping to the new bounds.
      _setView(_clamp(_view.value));
    }
  }

  @override
  void dispose() {
    widget.controller?._detach(this);
    _inertia?.dispose();
    _zoomAnimation.dispose();
    _focusNode.dispose();
    _view.dispose();
    super.dispose();
  }

  // ---- Transform ----------------------------------------------------------

  /// Centers content smaller than the viewport and keeps larger content
  /// inside it on each axis.
  _View _clamp(_View view) {
    final scale = view.scale.clamp(_effectiveMinScale, _maxScale).toDouble();
    final content = _contentSize * scale;
    double axis(double offset, double contentExtent, double viewportExtent) {
      if (contentExtent <= viewportExtent) return (viewportExtent - contentExtent) / 2;
      return offset.clamp(viewportExtent - contentExtent, 0.0).toDouble();
    }

    return _View(
      scale,
      Offset(
        axis(view.offset.dx, content.width, _viewport.width),
        axis(view.offset.dy, content.height, _viewport.height),
      ),
    );
  }

  void _setView(_View view) {
    final previousScale = _view.value.scale;
    _view.value = view;
    if (previousScale != view.scale) _notifyZoom();
  }

  bool _zoomNotificationScheduled = false;

  /// Tells controller listeners (zoom labels) about a new scale. Changes made
  /// while the tree is building or laying out are reported after the frame,
  /// so listeners may safely call setState.
  void _notifyZoom() {
    final controller = widget.controller;
    if (controller == null) return;
    if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.persistentCallbacks) {
      controller._changed();
      return;
    }
    if (_zoomNotificationScheduled) return;
    _zoomNotificationScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _zoomNotificationScheduled = false;
      if (mounted) widget.controller?._changed();
    });
  }

  /// The view with [scale], keeping the scene point under [focal] fixed.
  _View _scaledAround(double scale, Offset focal, {_View? from}) {
    final base = from ?? _view.value;
    final target = scale.clamp(_effectiveMinScale, _maxScale).toDouble();
    final scene = base.toScene(focal);
    return _clamp(_View(target, focal - scene * target));
  }

  void _stopMotion() {
    _inertia?.stop();
    if (_zoomAnimation.isAnimating) _zoomAnimation.stop();
  }

  void _animateTo(_View target) {
    _stopMotion();
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduceMotion) {
      _setView(target);
      return;
    }
    _zoomFrom = _view.value;
    _zoomTarget = target;
    _zoomAnimation.forward(from: 0);
  }

  void _onZoomTick() {
    final from = _zoomFrom;
    final to = _zoomTarget;
    if (from == null || to == null) return;
    final t = Curves.easeOutCubic.transform(_zoomAnimation.value);
    // Interpolate the scale geometrically so each frame zooms by the same
    // ratio, which reads as uniform motion.
    final scale = from.scale * math.pow(to.scale / from.scale, t);
    final offset = Offset.lerp(from.offset, to.offset, t)!;
    _setView(_View(scale.toDouble(), offset));
  }

  void _zoomBy(double factor, {Offset? focal}) {
    _fitted = false;
    final base = _zoomAnimation.isAnimating ? (_zoomTarget ?? _view.value) : _view.value;
    final center = focal ?? _viewport.center(Offset.zero);
    _animateTo(_scaledAround(base.scale * factor, center, from: base));
  }

  void _zoomTo(double scale) {
    _fitted = false;
    _animateTo(_scaledAround(scale, _viewport.center(Offset.zero)));
  }

  /// Fits the page width, keeping the vertical reading position.
  void _fitWidth({required bool animate}) {
    _fitted = true;
    final scale = _fitWidthScale;
    final current = _view.value;
    final anchorY = _hasInitialView ? current.toScene(Offset(0, _viewport.height / 2)).dy : 0.0;
    final target = _clamp(_View(scale, Offset(0, _viewport.height / 2 - anchorY * scale)));
    if (animate) {
      _animateTo(target);
    } else {
      _setView(target);
    }
  }

  /// Fits the page currently in the viewport centre completely.
  void _fitPage() {
    _fitted = false;
    final scale = _fitPageScale;
    final centerY = _view.value.toScene(_viewport.center(Offset.zero)).dy;
    var index = 0;
    for (var i = 0; i < widget.pages.length; i++) {
      if (_pageRect(i).bottom + PlanPageViewer.gap / 2 >= centerY) {
        index = i;
        break;
      }
      index = i;
    }
    final page = _pageRect(index);
    final offset = _viewport.center(Offset.zero) - page.center * scale;
    _animateTo(_clamp(_View(scale, offset)));
  }

  void _reveal(String target) {
    for (var i = 0; i < widget.pages.length; i++) {
      for (final region in widget.pages[i].regions) {
        if (region.target != target) continue;
        final page = _pageRect(i);
        final scene = region.rect.shift(page.topLeft);
        final view = _view.value;
        final top = scene.top * view.scale + view.offset.dy;
        final bottom = scene.bottom * view.scale + view.offset.dy;
        const margin = 24.0;
        if (top >= margin && bottom <= _viewport.height - margin) return;
        final dy = top < margin || scene.height * view.scale > _viewport.height - 2 * margin
            ? margin - top
            : _viewport.height - margin - bottom;
        _animateTo(_clamp(_View(view.scale, view.offset.translate(0, dy))));
        return;
      }
    }
  }

  // ---- Gestures ------------------------------------------------------------

  /// The resize-handle corner of [rect]: bottom-start, mirrored by the
  /// sheet's text direction (bottom-left in Arabic).
  Offset _handleCorner(Rect rect) =>
      Directionality.of(context) == TextDirection.rtl
          ? rect.bottomLeft
          : rect.bottomRight;

  /// The insert under [scene]: its page index, id, drawn rect, and whether
  /// the point falls inside the corner handle. Later-drawn elements win.
  ({int pageIndex, String id, Rect rect, bool resize})? _insertAt(Offset scene) {
    if (widget.onInsertChanged == null) return null;
    // The handle sticks half outside its element (and possibly the page),
    // so pages are probed with the grab tolerance added.
    final tolerance = _insertHandleHit / _scale;
    for (var i = widget.pages.length - 1; i >= 0; i--) {
      final page = _pageRect(i);
      if (!page.inflate(tolerance).contains(scene)) continue;
      final point = scene - page.topLeft;
      final entries = widget.pages[i].inserts;
      for (var j = entries.length - 1; j >= 0; j--) {
        final (id, rect) = entries[j];
        if ((point - _handleCorner(rect)).distance <= tolerance) {
          return (pageIndex: i, id: id, rect: rect, resize: true);
        }
        if (rect.contains(point)) {
          return (pageIndex: i, id: id, rect: rect, resize: false);
        }
      }
    }
    return null;
  }

  /// Drawn geometry of the insert with [id] across the composed pages
  /// (null once the insert was removed elsewhere).
  ({int pageIndex, Rect rect})? _insertGeometry(String id) {
    for (var i = 0; i < widget.pages.length; i++) {
      for (final (entryId, rect) in widget.pages[i].inserts) {
        if (entryId == id) return (pageIndex: i, rect: rect);
      }
    }
    return null;
  }

  /// Starts an insert gesture when the pointer went down on one; otherwise
  /// the gesture stays a normal pan/zoom.
  void _beginInsertGesture(Offset local) {
    _insertGesture = null;
    _insertReported = false;
    if (widget.onInsertChanged == null) return;
    final scene = _view.value.toScene(local);
    final hit = _insertAt(scene);
    if (hit == null) return;
    _insertGesture = _InsertGesture(
      id: hit.id,
      pageIndex: hit.pageIndex,
      startRect: hit.rect,
      startScene: scene,
      resize: hit.resize,
    );
    if (_activeInsertId != hit.id || _selectedInsertId != hit.id) {
      setState(() {
        _activeInsertId = hit.id;
        _selectedInsertId = hit.id;
      });
    }
  }

  /// Reports the gesture's new geometry: a free drag inside the page for
  /// moves, an un-anchored-corner free scaling for the handle.
  void _updateInsertGesture(Offset local) {
    final gesture = _insertGesture!;
    final delta = _view.value.toScene(local) - gesture.startScene;
    final start = gesture.startRect;
    final minW = math.min(_minInsertSize, start.width);
    final minH = math.min(_minInsertSize, start.height);
    final Rect next;
    if (gesture.resize) {
      if (Directionality.of(context) == TextDirection.rtl) {
        // Anchored at the top-right corner: dragging left widens.
        final width = math.max(
            minW, math.min(start.width - delta.dx, start.right));
        next = Rect.fromLTWH(start.right - width, start.top, width,
            math.max(minH,
                math.min(start.height + delta.dy, PlanSheetPage.height - start.top)));
      } else {
        // Anchored at the top-left corner: dragging right widens.
        final width = math.max(
            minW,
            math.min(start.width + delta.dx, PlanSheetPage.width - start.left));
        next = Rect.fromLTWH(
            start.left,
            start.top,
            width,
            math.max(minH,
                math.min(start.height + delta.dy, PlanSheetPage.height - start.top)));
      }
    } else {
      final x = (start.left + delta.dx)
          .clamp(0.0, math.max(0.0, PlanSheetPage.width - start.width))
          .toDouble();
      final y = (start.top + delta.dy)
          .clamp(0.0, math.max(0.0, PlanSheetPage.height - start.height))
          .toDouble();
      next = Rect.fromLTWH(x, y, start.width, start.height);
    }
    _insertReported = true;
    widget.onInsertChanged!(gesture.id, gesture.pageIndex, next);
  }

  /// Ends the insert gesture, committing through [PlanPageViewer.onInsertDragEnd]
  /// only when the element actually changed.
  void _endInsertGesture() {
    final changed = _insertGesture != null && _insertReported;
    _insertGesture = null;
    _insertReported = false;
    if (_activeInsertId != null) setState(() => _activeInsertId = null);
    if (changed) widget.onInsertDragEnd?.call();
  }

  void _onScaleStart(ScaleStartDetails details) {
    _stopMotion();
    _focusNode.requestFocus();
    _gestureStartScale = _scale;
    _gestureFocalScene = _view.value.toScene(details.localFocalPoint);
    _gestureScaled = false;
    _beginInsertGesture(details.localFocalPoint);
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (_insertGesture != null) {
      if (details.pointerCount > 1) {
        // A second finger abandons the insert gesture: the page zooms.
        _endInsertGesture();
      } else {
        _updateInsertGesture(details.localFocalPoint);
        return;
      }
    }
    if ((details.scale - 1).abs() > 0.01) {
      _gestureScaled = true;
      _fitted = false;
    }
    final scale = (_gestureStartScale * details.scale).clamp(_effectiveMinScale, _maxScale).toDouble();
    // Anchoring the gesture's start point under the moving focal point
    // performs pan and pinch-zoom in one smooth transform.
    final view = _clamp(_View(scale, details.localFocalPoint - _gestureFocalScene * scale));
    _setView(view);
    // Re-anchor when clamping moved the content, so reversing direction
    // responds immediately instead of first "unwinding" the overscroll.
    _gestureFocalScene = view.toScene(details.localFocalPoint);
    _gestureStartScale = view.scale / details.scale;
  }

  void _onScaleEnd(ScaleEndDetails details) {
    if (_insertGesture != null) {
      // No page inertia after moving an element.
      _endInsertGesture();
      return;
    }
    if (_gestureScaled || details.pointerCount > 1) return;
    final velocity = details.velocity.pixelsPerSecond;
    if (velocity.distance < kMinFlingVelocity) return;
    final start = _view.value.offset;
    final simX = FrictionSimulation(_drag, start.dx, velocity.dx);
    final simY = FrictionSimulation(_drag, start.dy, velocity.dy);
    _inertia?.dispose();
    _inertia = createTicker((Duration elapsed) {
      final t = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
      final next = _clamp(_View(_scale, Offset(simX.x(t), simY.x(t))));
      final stalled = next.offset == _view.value.offset && t > 0.05;
      _setView(next);
      if ((simX.isDone(t) && simY.isDone(t)) || stalled) _inertia?.stop();
    })
      ..start();
  }

  void _onDoubleTap() {
    final position = _doubleTapPosition ?? _viewport.center(Offset.zero);
    if (_fitted || _scale < _fitWidthScale * 1.5) {
      _fitted = false;
      _animateTo(_scaledAround(_fitWidthScale * _doubleTapScale, position));
    } else {
      _fitWidth(animate: true);
    }
  }

  PlanSheetRegion? _regionAt(Offset local) {
    final scene = _view.value.toScene(local);
    for (var i = 0; i < widget.pages.length; i++) {
      final page = _pageRect(i);
      if (!page.contains(scene)) continue;
      final point = scene - page.topLeft;
      for (final region in widget.pages[i].regions) {
        if (region.rect.contains(point)) return region;
      }
      return null;
    }
    return null;
  }

  void _onTapUp(TapUpDetails details) {
    _focusNode.requestFocus();
    // An insert becomes the selection target: its contextual toolbar opens
    // immediately and the field beneath it never does. The element can then
    // be dragged from anywhere on its body.
    final hit = _insertAt(_view.value.toScene(details.localPosition));
    if (hit != null) {
      if (_selectedInsertId != hit.id) {
        setState(() => _selectedInsertId = hit.id);
      }
      return;
    }
    if (_selectedInsertId != null) {
      setState(() => _selectedInsertId = null);
    }
    final callback = widget.onRegionTap;
    if (callback == null) return;
    final region = _regionAt(details.localPosition);
    if (region != null) callback(region);
  }

  void _onPointerSignal(PointerSignalEvent event) {
    GestureBinding.instance.pointerSignalResolver.register(event, (PointerSignalEvent event) {
      _stopMotion();
      if (event is PointerScaleEvent) {
        _fitted = false;
        _setView(_scaledAround(_scale * event.scale, event.localPosition));
        return;
      }
      if (event is! PointerScrollEvent) return;
      final keyboard = HardwareKeyboard.instance;
      if (keyboard.isControlPressed || keyboard.isMetaPressed) {
        if (event.scrollDelta.dy == 0) return;
        _fitted = false;
        _setView(_scaledAround(
            _scale * math.exp(-event.scrollDelta.dy / _wheelScaleFactor), event.localPosition));
        return;
      }
      var delta = event.scrollDelta;
      if (keyboard.isShiftPressed && delta.dx == 0) delta = Offset(delta.dy, 0);
      _setView(_clamp(_View(_scale, _view.value.offset - delta)));
    });
  }

  void _onHover(PointerHoverEvent event) {
    var cursor = SystemMouseCursors.basic;
    final insert = _insertAt(_view.value.toScene(event.localPosition));
    if (insert != null) {
      cursor = insert.resize ? SystemMouseCursors.click : SystemMouseCursors.move;
    } else if (widget.onRegionTap != null &&
        _regionAt(event.localPosition) != null) {
      cursor = SystemMouseCursors.click;
    }
    if (cursor != _cursor) setState(() => _cursor = cursor);
  }

  void _panBy(Offset delta) {
    _stopMotion();
    _animateTo(_clamp(_View(_scale, _view.value.offset + delta)));
  }

  Map<ShortcutActivator, VoidCallback> get _shortcuts {
    final page = _viewport.height * 0.85;
    return <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.equal, control: true): () => _zoomBy(_buttonStep),
      const SingleActivator(LogicalKeyboardKey.add, control: true): () => _zoomBy(_buttonStep),
      const SingleActivator(LogicalKeyboardKey.numpadAdd, control: true): () => _zoomBy(_buttonStep),
      const SingleActivator(LogicalKeyboardKey.minus, control: true): () => _zoomBy(1 / _buttonStep),
      const SingleActivator(LogicalKeyboardKey.numpadSubtract, control: true): () => _zoomBy(1 / _buttonStep),
      const SingleActivator(LogicalKeyboardKey.digit0, control: true): () => _fitWidth(animate: true),
      const SingleActivator(LogicalKeyboardKey.numpad0, control: true): () => _fitWidth(animate: true),
      const SingleActivator(LogicalKeyboardKey.arrowUp): () => _panBy(const Offset(0, 60)),
      const SingleActivator(LogicalKeyboardKey.arrowDown): () => _panBy(const Offset(0, -60)),
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _panBy(const Offset(60, 0)),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () => _panBy(const Offset(-60, 0)),
      const SingleActivator(LogicalKeyboardKey.pageUp): () => _panBy(Offset(0, page)),
      const SingleActivator(LogicalKeyboardKey.pageDown): () => _panBy(Offset(0, -page)),
      const SingleActivator(LogicalKeyboardKey.home): () => _animateTo(_clamp(_View(_scale, Offset(_view.value.offset.dx, 0)))),
      const SingleActivator(LogicalKeyboardKey.end): () => _animateTo(
          _clamp(_View(_scale, Offset(_view.value.offset.dx, -double.maxFinite)))),
    };
  }

  // ---- Layout ----------------------------------------------------------------

  void _onViewport(Size size) {
    if (size == _viewport || size.isEmpty) return;
    final previous = _viewport;
    _viewport = size;
    if (!_hasInitialView) {
      // Open at fit-width, but never larger than the printed physical size
      // on wide screens.
      _hasInitialView = true;
      final scale = math.min(_fitWidthScale, PlanViewerController.actualSizeScale);
      _fitted = scale == _fitWidthScale;
      _setView(_clamp(_View(scale, Offset.zero)));
      return;
    }
    if (_fitted) {
      final anchorY = _view.value.toScene(Offset(0, previous.height / 2)).dy;
      final scale = _fitWidthScale;
      _setView(_clamp(_View(scale, Offset(0, size.height / 2 - anchorY * scale))));
    } else {
      // Keep the content under the old viewport centre in the new centre.
      final scene = _view.value.toScene(previous.center(Offset.zero));
      _setView(_clamp(_View(_scale, size.center(Offset.zero) - scene * _scale)));
    }
  }

  /// The contextual toolbar of the selected insert — «تغيير الشكل» on the
  /// right (the first child of the RTL row), remove next to it, and a
  /// smooth width slider. Anchored above the element (falling below when
  /// there is no room) and repositioned on pan/zoom through the same view
  /// listener as the pages.
  Widget? _insertToolbar(ThemeData theme, Size viewport) {
    final id = _selectedInsertId;
    if (id == null ||
        widget.onInsertChanged == null ||
        widget.onInsertDelete == null ||
        !viewport.isFinite) {
      return null;
    }
    final geometry = _insertGeometry(id);
    if (geometry == null) return null;
    SheetInsert? catalog;
    for (final insert in widget.inserts) {
      if (insert.id == id) {
        catalog = insert;
        break;
      }
    }
    final canChangeShape = catalog?.kind == SheetInsertKind.shape &&
        widget.onInsertShapeChanged != null;
    final rect = geometry.rect;
    final pageOrigin = _pageRect(geometry.pageIndex).topLeft;
    final sceneTop = pageOrigin.dy + rect.top;
    final sceneBottom = pageOrigin.dy + rect.bottom;
    final sceneCenterX = pageOrigin.dx + rect.center.dx;
    const barWidth = 232.0;
    const barHeight = 48.0;
    final maxLeft = math.max(8.0, viewport.width - barWidth - 8);
    return ValueListenableBuilder<_View>(
      valueListenable: _view,
      builder: (BuildContext context, _View view, Widget? _) {
        final top = view.offset.dy + sceneTop * view.scale;
        final bottom = view.offset.dy + sceneBottom * view.scale;
        final centerX = view.offset.dx + sceneCenterX * view.scale;
        final left = (centerX - barWidth / 2).clamp(8.0, maxLeft).toDouble();
        var barTop = top - barHeight - 10;
        if (barTop < 8) {
          barTop = math.min(
            bottom + 10,
            math.max(8.0, viewport.height - barHeight - 8),
          );
        }
        return Positioned(
          left: left,
          top: barTop,
          child: Material(
            color: theme.colorScheme.surfaceContainerHigh,
            elevation: 6,
            borderRadius: BorderRadius.circular(AppRadii.md),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: barWidth,
              height: barHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Row(
                  children: <Widget>[
                    if (canChangeShape)
                      PopupMenuButton<SheetShape>(
                        key: ValueKey<String>('sheet-insert-shape-$id'),
                        tooltip: 'تغيير الشكل',
                        padding: EdgeInsets.zero,
                        iconSize: 20,
                        icon: const Icon(Icons.category_outlined, size: 20),
                        onSelected: (SheetShape shape) =>
                            widget.onInsertShapeChanged!(id, shape),
                        itemBuilder: (BuildContext context) =>
                            <PopupMenuEntry<SheetShape>>[
                          for (final shape in SheetShape.values)
                            PopupMenuItem<SheetShape>(
                              value: shape,
                              child: Text(shape.label,
                                  style: theme.textTheme.bodySmall),
                            ),
                        ],
                      ),
                    IconButton(
                      key: ValueKey<String>('sheet-insert-delete-$id'),
                      tooltip: 'حذف العنصر',
                      iconSize: 20,
                      padding: EdgeInsets.zero,
                      onPressed: () {
                        setState(() => _selectedInsertId = null);
                        widget.onInsertDelete!(id);
                      },
                      icon: const Icon(Icons.delete_outline, size: 20),
                    ),
                    Expanded(
                      child: Slider(
                        key:
                            ValueKey<String>('sheet-insert-toolbar-scale-$id'),
                        value: rect.width
                            .clamp(_toolbarMinWidth, _toolbarMaxWidth)
                            .toDouble(),
                        min: _toolbarMinWidth,
                        max: _toolbarMaxWidth,
                        onChanged: (double width) {
                          final height = rect.width > 0
                              ? rect.height * (width / rect.width)
                              : rect.height;
                          widget.onInsertChanged!(
                            id,
                            geometry.pageIndex,
                            Rect.fromLTWH(rect.left, rect.top, width, height),
                          );
                        },
                        onChangeEnd: (_) => widget.onInsertDragEnd?.call(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = widget.pages.length;
    return LayoutBuilder(builder: (BuildContext context, BoxConstraints constraints) {
      final size = constraints.biggest;
      // Adjusting the transform repaints only the painter (zoom listeners
      // are notified after the frame), so this is safe during layout.
      if (size.isFinite) _onViewport(size);
      final content = CallbackShortcuts(
        bindings: _shortcuts,
        child: Focus(
          focusNode: _focusNode,
          child: Semantics(
            container: true,
            label: widget.semanticLabel ??
                'صفحات A4: ${toArabicDigits(count)} ${count == 1 ? 'صفحة' : 'صفحات'}',
            hint: widget.onRegionTap == null ? null : 'اضغط على أي جزء من الورقة لتعديله',
            child: Listener(
              onPointerSignal: _onPointerSignal,
              child: MouseRegion(
                cursor: _cursor,
                onHover: _onHover,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onScaleStart: _onScaleStart,
                  onScaleUpdate: _onScaleUpdate,
                  onScaleEnd: _onScaleEnd,
                  onTapUp: _onTapUp,
                  onDoubleTapDown: (TapDownDetails details) =>
                      _doubleTapPosition = details.localPosition,
                  onDoubleTap: _onDoubleTap,
                  child: ClipRect(
                    child: CustomPaint(
                      size: size,
                      painter: _PagesPainter(
                        pages: widget.pages,
                        view: _view,
                        highlightTarget: widget.highlightTarget,
                        highlightColor: theme.colorScheme.primary,
                        shadowColor: theme.shadowColor,
                        showInserts: widget.onInsertChanged != null,
                        activeInsertId:
                            _activeInsertId ?? _selectedInsertId,
                        handleRight:
                            Directionality.of(context) != TextDirection.rtl,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final toolbar = _insertToolbar(theme, size);
      if (toolbar == null) return content;
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[content, toolbar],
      );
    });
  }
}

class _PagesPainter extends CustomPainter {
  _PagesPainter({
    required this.pages,
    required this.view,
    required this.highlightTarget,
    required this.highlightColor,
    required this.shadowColor,
    this.showInserts = false,
    this.activeInsertId,
    this.handleRight = true,
  }) : super(repaint: view);

  final List<PlanSheetPage> pages;
  final ValueNotifier<_View> view;
  final String? highlightTarget;
  final Color highlightColor;
  final Color shadowColor;

  /// Outlines the drawn inserts and shows the handle of [activeInsertId].
  final bool showInserts;

  /// The insert currently under the pointer or mid-gesture (null: none).
  final String? activeInsertId;

  /// Which side of the element the handle sits on: bottom-right in LTR
  /// sheets, bottom-left in Arabic ones.
  final bool handleRight;

  static const Color _insertColor = Color(0xFF1976D2);

  @override
  void paint(Canvas canvas, Size size) {
    final current = view.value;
    final visible = current.toScene(Offset.zero) & (size / current.scale);
    canvas.save();
    canvas.translate(current.offset.dx, current.offset.dy);
    canvas.scale(current.scale);
    for (var i = 0; i < pages.length; i++) {
      final page = pages[i];
      if (page.isDisposed) continue;
      final rect = _PlanPageViewerState._pageRect(i);
      if (!rect.inflate(PlanPageViewer.gap).overlaps(visible)) continue;
      canvas.drawShadow(Path()..addRect(rect), shadowColor, 3, false);
      canvas.save();
      canvas.translate(rect.left, rect.top);
      canvas.clipRect(Offset.zero & rect.size);
      canvas.drawPicture(page.picture);
      if (showInserts) {
        // Interaction chrome for the inserted elements: a light outline on
        // every one of them, brightened together with its corner handle
        // while it is the active one. Coordinates are scene points — the
        // canvas is already translated to this page's origin.
        final stroke = math.max(1.0, 1.4 / current.scale);
        for (final (id, insertRect) in page.inserts) {
          final active = id == activeInsertId;
          canvas.drawRect(
            insertRect.deflate(stroke / 2),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = stroke
              ..color = _insertColor.withValues(alpha: active ? 0.9 : 0.4),
          );
          if (!active) continue;
          final handleSize = math.max(6.0, _insertHandleSize / current.scale);
          final handleRect = Rect.fromCenter(
            center: Offset(
              handleRight ? insertRect.right : insertRect.left,
              insertRect.bottom,
            ),
            width: handleSize,
            height: handleSize,
          );
          canvas.drawRect(handleRect, Paint()..color = Colors.white);
          canvas.drawRect(
            handleRect,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = stroke
              ..color = _insertColor,
          );
        }
      }
      final target = highlightTarget;
      if (target != null) {
        final outline = Paint()
          ..color = highlightColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, 1.6 / current.scale);
        final fill = Paint()..color = highlightColor.withValues(alpha: 0.06);
        for (final region in page.regions) {
          if (region.target != target) continue;
          final box = RRect.fromRectAndRadius(region.rect.inflate(2), const Radius.circular(4));
          canvas.drawRRect(box, fill);
          canvas.drawRRect(box, outline);
        }
      }
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PagesPainter oldDelegate) =>
      !identical(oldDelegate.pages, pages) ||
      oldDelegate.highlightTarget != highlightTarget ||
      oldDelegate.highlightColor != highlightColor ||
      oldDelegate.shadowColor != shadowColor ||
      oldDelegate.showInserts != showInserts ||
      oldDelegate.activeInsertId != activeInsertId ||
      oldDelegate.handleRight != handleRight;
}

/// Compact floating zoom control: zoom out, current zoom (tap for the
/// printed physical size) and zoom in.
class PlanZoomBar extends StatelessWidget {
  const PlanZoomBar({super.key, required this.controller});

  final PlanViewerController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      elevation: 2,
      color: theme.colorScheme.surface.withValues(alpha: 0.94),
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: ListenableBuilder(
        listenable: controller,
        builder: (BuildContext context, Widget? _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            IconButton(
              tooltip: 'تصغير',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.zoom_out),
              onPressed: controller.canZoomOut ? controller.zoomOut : null,
            ),
            Tooltip(
              message: 'الحجم الفعلي للورقة',
              child: InkWell(
                key: const ValueKey<String>('plan-zoom-level'),
                customBorder: const StadiumBorder(),
                onTap: controller.actualSize,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 52, minHeight: 40),
                  child: Center(
                    child: Text(
                      controller.zoomLabel,
                      style: theme.textTheme.labelLarge,
                      textScaler: TextScaler.noScaling,
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'تكبير',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.zoom_in),
              onPressed: controller.canZoomIn ? controller.zoomIn : null,
            ),
          ],
        ),
      ),
    );
  }
}
