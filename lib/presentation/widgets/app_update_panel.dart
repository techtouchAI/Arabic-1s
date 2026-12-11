/// The in-app version display: answers «كيف أتحقق من التحديث؟» with the
/// version installed on this device, the result of the live check, and a
/// button that checks on demand and opens the update dialog.
///
/// The check itself (and the optional download) lives in
/// [UpdateController] so this card, the start-up dialog and the dialog's own
/// buttons always show one consistent result. Nothing is downloaded without a
/// tap, and the two release-page links still work offline.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_info.dart';
import '../../core/theme/dimens.dart';
import '../../core/utils/arabic_text.dart';
import '../state/app_state.dart';
import '../state/update_controller.dart';
import 'update_dialog.dart';

/// Opens [url] in the external browser (Android DownloadManager, Windows
/// default browser). Returns `false` when the platform refuses the URL.
Future<bool> openExternalUrl(String url) async {
  try {
    return await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    return false;
  }
}

/// Card showing the installed build, the update-check result, and the two
/// links to the release page.
///
/// [update] is normally omitted: the card then reads the shared controller
/// from the [AppState] above it. A test (or a preview) can pass one directly.
class AppUpdatePanel extends StatelessWidget {
  const AppUpdatePanel({super.key, this.update});

  /// The shared check state; resolved from [AppScope] when null.
  final UpdateController? update;


  /// Holds the version string (`1.0.0+1`, then `١.٠.٠+١`).
  static const String versionKey = 'app-update-version';

  /// The primary action that opens the update dialog.
  static const String openReleasesKey = 'app-update-open-releases';

  /// Key of the line that reports the check result.
  static const String statusKey = 'app-update-status';

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppState? state = AppScope.maybeOf(context);

    Future<void> open(String url, String failureMessage) async {
      final bool opened = await openExternalUrl(url);
      if (!opened && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(failureMessage)),
        );
      }
    }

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
          _statusLine(theme, scheme, state?.updater ?? update),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'إذا نزّلت نسخة أحدث من صفحة التحديث وثبّتّها فوق هذه النسخة '
            'تبقى بياناتك محفوظة: بيانات المدرس، الخطط الدراسية، أسئلتي '
            'المحفوظة، والنسخ الاحتياطية.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.md),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              // A narrow phone stacks the two actions instead of squeezing
              // their Arabic labels side by side.
              final bool stack = constraints.maxWidth < 380;
              final List<Widget> actions = <Widget>[
                FilledButton.icon(
                  key: const ValueKey<String>(openReleasesKey),
                  onPressed: () {
                    final AppState? scope = state;
                    if (scope == null) {
                      // No AppScope (a preview or an isolated test): the only
                      // safe action is the public page.
                      open(AppInfo.releasesUrl,
                          'تعذّر فتح صفحة التحديث على هذا الجهاز.');
                      return;
                    }
                    // One tap both checks (when no check ran yet) and opens
                    // the dialog: «التحقق من التحديث من الإعدادات».
                    if (scope.updater.status == UpdateStatus.idle) {
                      unawaited(scope.updater.check());
                    }
                    showUpdateDialog(context, scope);
                  },
                  icon: const Icon(Icons.download_outlined, size: 18),
                  label: const Text('فتح صفحة تحديث التطبيق'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('app-update-all-releases'),
                  onPressed: () => open(
                    AppInfo.allReleasesUrl,
                    'تعذّر فتح صفحة الإصدارات السابقة.',
                  ),
                  icon: const Icon(Icons.history, size: 18),
                  label: const Text('الإصدارات السابقة'),
                ),
              ];
              if (stack) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    actions[0],
                    const SizedBox(height: AppSpacing.sm),
                    actions[1],
                  ],
                );
              }
              return Row(
                children: <Widget>[
                  Expanded(child: actions[0]),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(child: actions[1]),
                ],
              );
            },
          ),
        ],
      ),
    );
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
        'افتح الصفحة للتحقق من أحدث نسخة منشورة.',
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
        return 'تعذّر التحقق التلقائي؛ يمكنك فتح صفحة الإصدار.';
      case UpdateStatus.downloading:
        return 'جارٍ تنزيل التحديث…';
      case UpdateStatus.readyToInstall:
        return 'التحديث جاهز للتثبيت.';
      case UpdateStatus.downloadFailed:
        return 'تعذّر تنزيل التحديث؛ جرّب صفحة الإصدار.';
    }
  }
}
