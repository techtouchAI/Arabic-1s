import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Inspired by UI Moments Radial Menu (Copyright 2026 guanmo-ai, MIT).
/// See demo/radial-menu/LICENSE. The actions stay out of focus when closed.
class RadialActions extends StatefulWidget {
  const RadialActions({super.key, required this.actions});
  final List<RadialAction> actions;

  @override
  State<RadialActions> createState() => _RadialActionsState();
}

class RadialAction {
  const RadialAction({required this.label, required this.icon, required this.onPressed});
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
}

class _RadialActionsState extends State<RadialActions> {
  bool open = false;
  final _mainFocus = FocusNode();

  @override
  void dispose() {
    _mainFocus.dispose();
    super.dispose();
  }

  /// Spread of the arc above the button, in degrees (centred on "up").
  static const double _sweep = 150;
  static const double _buttonSize = 48;

  /// Minimum centre-to-centre distance between neighbouring actions.
  static const double _spacing = 60;
  static const double _minRadius = 78;

  /// Bottom offset of the action centres when collapsed (the FAB centre).
  static const double _baseline = 25;

  double get _radius {
    final count = widget.actions.length;
    if (count < 2) return _minRadius;
    final step = _sweep / (count - 1) * math.pi / 180;
    // Chord length between neighbours: 2r·sin(step/2) >= _spacing.
    return math.max(_minRadius, _spacing / (2 * math.sin(step / 2)));
  }

  /// Angle of action [index] in degrees: evenly spaced along the upper arc,
  /// starting at the reading-start side.
  double _angle(int index) {
    final count = widget.actions.length;
    const start = 270 - _sweep / 2;
    return count < 2 ? 270 : start + index * _sweep / (count - 1);
  }

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 300);
    final radius = _radius;
    final width = 2 * radius + _buttonSize + 16;
    final height = radius + _buttonSize + _baseline + 24;
    final centerLeft = width / 2 - _buttonSize / 2;
    return Shortcuts(
      shortcuts: const <ShortcutActivator, Intent>{SingleActivator(LogicalKeyboardKey.escape): DismissIntent()},
      child: Actions(
        actions: <Type, Action<Intent>>{
          DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) {
            if (open) setState(() => open = false);
            _mainFocus.requestFocus();
            return null;
          }),
        },
        child: SizedBox(
          width: width, height: height,
          child: Stack(alignment: Alignment.bottomCenter, clipBehavior: Clip.none, children: [
            for (var i = 0; i < widget.actions.length; i++)
              AnimatedPositioned(
                duration: duration, curve: Curves.easeOutBack,
                bottom: open ? _baseline - math.sin(_angle(i) * math.pi / 180) * radius : _baseline,
                left: open ? centerLeft + math.cos(_angle(i) * math.pi / 180) * radius : centerLeft,
                child: ExcludeFocus(
                  excluding: !open,
                  child: IgnorePointer(
                    ignoring: !open,
                    child: AnimatedOpacity(
                      duration: duration, opacity: open ? 1 : 0,
                      child: Material(
                        elevation: 4, shape: const CircleBorder(),
                        color: Theme.of(context).colorScheme.surface,
                        child: IconButton(
                          constraints: const BoxConstraints.tightFor(width: _buttonSize, height: _buttonSize),
                          tooltip: widget.actions[i].label,
                          icon: Icon(widget.actions[i].icon),
                          onPressed: widget.actions[i].onPressed == null ? null : () {
                            setState(() => open = false);
                            _mainFocus.requestFocus();
                            widget.actions[i].onPressed!();
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: FloatingActionButton(
                focusNode: _mainFocus,
                // All sheet screens share the same bottom-center spot, so a
                // hero flight adds nothing — and it hides the destination
                // button while a pushed route is still settling.
                heroTag: null,
                tooltip: open ? 'إغلاق خيارات الورقة' : 'خيارات الورقة',
                onPressed: () {
                  setState(() => open = !open);
                  _mainFocus.requestFocus();
                },
                child: AnimatedRotation(
                  turns: open ? 0.125 : 0,
                  duration: duration,
                  child: const Icon(Icons.add),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
