/// The in-app version display: answers «كيف أتحقق من التحديث؟» with the
/// version installed on this device, the result of the live check, and one
/// button that checks on demand and opens the update dialog.
///
/// The card is self-contained on purpose: it never names the distribution
/// source and never opens an external page. Updates are delivered by the
/// in-app updater only ([UpdateController]), so this card, the start-up dialog
/// and the dialog's buttons always show one consistent result.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_info.dart';
import '../../core/theme/dimens.dart';
import '../../core/utils/arabic_text.dart';
import '../state/app_state.dart';
import '../state/update_controller.dart';
import 'update_dialog.dart';

/// Card showing the installed build, the update-check result, and the single
/// update action.
///
/// [update] is normally omitted: the card then reads the shared controller
/// from the [AppState] above it. A test (or a preview) can pass one directly.
class AppUpdatePanel extends StatelessWidget {
  const AppUpdatePanel({super.key, this.update});

  /// The shared check state; resolved from [AppScope] when null.
  final UpdateController? update;

  /// Holds the version string (`1.0.0+1`, then `١.٠.٠+١`).
  static const String versionKey = 'app-update-version';

  /// The single action: check now and open the update dialog.
  static const String updateActionKey = 'app-update-action';

  /// Key of the line that reports the check result.
  static const String statusKey = 'app-update-status';

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppState? state = AppScope.maybeOf(context);
    final UpdateController? controller = state?.updater ?? update;

    return Container(
      key: const ValueKey<String>('app-update-panel'),
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.system_update_alt, size: 20, color: scheme.primary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'الإصدار المثبَّت على هذا الجهاز',
                  style: theme.textTheme.titleSmall,
                ),
              ),
              Container(
                key: const ValueKey<String>(versionKey),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadii.sm),
                ),
                child: Text(
                  toArabicDigits(AppInfo.fullVersion),
                  textDirection: TextDirection.ltr,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          _statusLine(theme, scheme, controller),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'عند تثبيت النسخة الأحدث فوق هذه النسخة تبقى بياناتك محفوظة: '
            'بيانات المدرس، الخطط الدراسية، أسئلتي المحفوظة، والنسخ '
            'الاحتياطية.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.md),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              // A narrow phone stacks the status and the action instead of
              // squeezing the Arabic label beside it.
              final bool stack = constraints.maxWidth < 380;
              final Widget action = FilledButton.icon(
                key: const ValueKey<String>(updateActionKey),
                // Without an AppScope there is nothing to check against and,
                // by design, no external page to fall back to.
                onPressed: state == null
                    ? null
                    : () => _openUpdate(context, state),
                icon: const Icon(Icons.system_update_alt, size: 18),
                label: const Text('التحقق من التحديث الآن'),
              );
              if (stack) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[action],
                );
              }
              return Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'التحديث يُنزَّل داخل التطبيق ويُثبَّت فوق النسخة '
                      'الحالية دون فقدان البيانات.',
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  action,
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  /// Checks when no check ran yet, then opens the update dialog.
  ///
  /// Without an [AppState] (an isolated preview) the action is inert: there is
  /// no external page to fall back to by design.
  void _openUpdate(BuildContext context, AppState state) {
    if (state.updater.status == UpdateStatus.idle) {
      unawaited(state.updater.check());
    }
    showUpdateDialog(context, state);
  }

  /// The one-line result under the installed version, rebuilt on every change
  /// of the shared controller.
  Widget _statusLine(
    ThemeData theme,
    ColorScheme scheme,
    UpdateController? controller,
  ) {
    if (controller == null) {
      return Text(
        'اضغط «التحقق من التحديث الآن» لمعرفة إن كانت هناك نسخة أحدث.',
        key: const ValueKey<String>(statusKey),
        style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary),
      );
    }
    return AnimatedBuilder(
      animation: controller,
      builder: (BuildContext context, _) => Text(
        updateCheckLabel(controller),
        key: const ValueKey<String>(statusKey),
        style: theme.textTheme.labelLarge?.copyWith(
          color: controller.hasUpdate ? scheme.tertiary : scheme.primary,
        ),
      ),
    );
  }

  /// The one-line result under the installed version.
  static String updateCheckLabel(UpdateController update) {
    switch (update.status) {
      case UpdateStatus.idle:
      case UpdateStatus.checking:
        return 'جارٍ التحقق من أحدث نسخة…';
      case UpdateStatus.upToDate:
        return 'لديك أحدث نسخة منشورة.';
      case UpdateStatus.updateAvailable:
        return 'نسخة أحدث متاحة: ${update.latest?.fullVersion ?? ''}';
      case UpdateStatus.failed:
        return 'تعذّر التحقق التلقائي؛ يمكنك المحاولة مرة أخرى.';
      case UpdateStatus.downloading:
        return 'جارٍ تنزيل التحديث…';
      case UpdateStatus.readyToInstall:
        return 'التحديث جاهز للتثبيت.';
      case UpdateStatus.downloadFailed:
        return 'تعذّر تنزيل التحديث؛ يمكنك المحاولة مرة أخرى.';
      case UpdateStatus.installPermissionRequired:
        return 'التحديث جاهز؛ اسمح بالتثبيت لبيان لإكمال التثبيت.';
    }
  }
}
