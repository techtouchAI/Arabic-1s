/// The in-app «تحديث التطبيق» card: it shows the version actually installed
/// on this device and opens the public release page where the newest build
/// can be downloaded.
///
/// The app itself stays 100 % offline: nothing here performs a network
/// request. The card only hands a fixed `https://github.com/...` URL to the
/// platform's browser/DownloadManager, exactly like the Telegram tiles in
/// [DeveloperInfoPanel].
library;

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_info.dart';
import '../../core/theme/dimens.dart';

/// Opens [url] in the external browser (Android `DownloadManager`, Windows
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

/// Card that answers the user's question «كيف أدخل لصفحة تحديث التطبيق؟»:
/// current version + one button that lands on the release page.
class AppUpdatePanel extends StatelessWidget {
  const AppUpdatePanel({super.key});

  /// Copies the exact current version in `1.0.1+2` notation.
  static const String versionKey = 'app-update-version';

  /// The primary action that opens the release page.
  static const String openReleasesKey = 'app-update-open-releases';

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    Future<void> openReleases() async {
      final bool ok = await openExternalUrl(AppInfo.releasesUrl);
      if (!ok && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تعذّر فتح صفحة التحديث على هذا الجهاز. '
              'افتح الرابط من المتصفح: github.com/techtouchAI/Arabic-1s/releases',
            ),
          ),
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
                  AppInfo.fullVersion,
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
              // On a narrow phone the two actions stack instead of being
              // squeezed side by side.
              final bool stack = constraints.maxWidth < 380;
              final List<Widget> actions = <Widget>[
                FilledButton.icon(
                  key: const ValueKey<String>(openReleasesKey),
                  onPressed: openReleases,
                  icon: const Icon(Icons.download_outlined, size: 18),
                  label: const Text('فتح صفحة تحديث التطبيق'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey<String>('app-update-all-releases'),
                  onPressed: () async {
                    final bool ok = await openExternalUrl(
                      AppInfo.allReleasesUrl,
                    );
                    if (!ok && context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('تعذّر فتح صفحة الإصدارات السابقة.'),
                        ),
                      );
                    }
                  },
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
}
