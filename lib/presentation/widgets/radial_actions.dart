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

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 300);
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
          width: 240, height: 150,
          child: Stack(alignment: Alignment.bottomCenter, clipBehavior: Clip.none, children: [
            for (var i = 0; i < widget.actions.length; i++)
              AnimatedPositioned(
                duration: duration, curve: Curves.easeOutBack,
                bottom: open ? 25 - math.sin((200 + i * 46.7) * math.pi / 180) * 78 : 25,
                left: open ? 96 + math.cos((200 + i * 46.7) * math.pi / 180) * 78 : 96,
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
                          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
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
