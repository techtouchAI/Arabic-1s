import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/theme/app_theme.dart';
import 'presentation/screens/landing_shell.dart';
import 'presentation/screens/onboarding_screen.dart';
import 'presentation/state/app_state.dart';
import 'presentation/widgets/developer_info.dart';
import 'presentation/widgets/update_dialog.dart';

class BayanApp extends StatelessWidget {
  const BayanApp({super.key, required this.state});

  final AppState state;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: AnimatedBuilder(
        animation: state,
        builder: (BuildContext context, _) {
          return MaterialApp(
            title: 'بَيَان — اللغة العربية للأول المتوسط',
            debugShowCheckedModeBanner: false,
            locale: const Locale('ar'),
            supportedLocales: const <Locale>[Locale('ar')],
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: AppTheme.light(fontFamily: state.appFont.family),
            darkTheme: AppTheme.dark(fontFamily: state.appFont.family),
            themeMode: state.themeMode,
            builder: (BuildContext context, Widget? child) {
              final media = MediaQuery.of(context);
              return Directionality(
                textDirection: TextDirection.rtl,
                child: MediaQuery(
                  data: media.copyWith(
                    textScaler: TextScaler.linear(state.textScale),
                  ),
                  child: child ?? const SizedBox.shrink(),
                ),
              );
            },
            home: state.needsOnboarding
                ? const OnboardingScreen()
                : _DeveloperInfoGate(
                    state: state,
                    child: const UpdateStartupGate(child: LandingShell()),
                  ),
          );
        },
      ),
    );
  }
}

/// Shows the one-time developer-info dialog on the first run after
/// onboarding; the seen flag lives in the persisted [StudyProgress] so it
/// never appears again (and survives «إعادة ضبط المحفوظات»).
class _DeveloperInfoGate extends StatefulWidget {
  const _DeveloperInfoGate({required this.child, required this.state});

  final Widget child;

  /// Used instead of `AppScope.of(context)` on purpose: the dialog that opens
  /// must not subscribe this ancestor to every state notification.
  final AppState state;

  @override
  State<_DeveloperInfoGate> createState() => _DeveloperInfoGateState();
}

class _DeveloperInfoGateState extends State<_DeveloperInfoGate> {
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _showOnce());
  }

  Future<void> _showOnce() async {
    if (_checked || !mounted) return;
    _checked = true;
    if (widget.state.progress.developerInfoSeen) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (BuildContext context) => const DeveloperInfoDialog(),
    );
    if (mounted) {
      widget.state.markDeveloperInfoSeen();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
