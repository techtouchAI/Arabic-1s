/// Developer credits: shown once in a dialog after the first frame and
/// duplicated as an elegant card at the end of the settings screen.
///
/// The two Telegram links open with `url_launcher`; the official Telegram
/// glyph comes from `assets/branding/telegram.svg`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/dimens.dart';

/// The developer of the application.
const String developerInfoNameArabic = 'كنان الصائغ';
const String developerInfoNameLatin = 'Kinan Al-Sayegh';

/// Status line shown under the developer's name, verbatim as requested.
const String developerInfoStatus = 'التطبيق مدفوع . نسخة مستقرة';

/// Heading of the personal-data block in the dialog and the settings card.
const String developerInfoSectionTitle = 'البيانات الشخصية للمطور';

/// One-line introduction under the heading.
const String developerInfoSectionSubtitle = 'من يقف خلف التطبيق، وكيف تصل إليه.';

/// Intro line above the two contact links.
const String developerInfoContactIntro = 'للتواصل لتقديم اي ملاحظة';

/// The two official Telegram links with their labels as specified.
const List<({String handle, String label})> developerInfoTelegramLinks =
    <({String handle, String label})>[
  (handle: 'kinanmjeed', label: 'مراسلة المطور'),
  (handle: 'techtouch7', label: 'قناة التيليكرام'),
];

/// Opens `https://t.me/[handle]` in the external browser/Telegram app.
Future<bool> openTelegramLink(String handle) async {
  try {
    return await launchUrl(
      Uri.parse('https://t.me/$handle'),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    return false;
  }
}

/// The shared credits content: identity, status line and the link rows.
class DeveloperInfoPanel extends StatelessWidget {
  const DeveloperInfoPanel({super.key, this.dense = false});

  /// Compact layout for the dialog; the settings card uses the roomy one.
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      key: const ValueKey<String>('developer-info-panel'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.lg),
        border: Border.all(color: scheme.outlineVariant),
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: <Color>[scheme.primaryContainer, scheme.surface],
        ),
      ),
      padding: EdgeInsets.all(dense ? AppSpacing.md : AppSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              CircleAvatar(
                backgroundColor: scheme.primary,
                foregroundColor: scheme.onPrimary,
                child: const Icon(Icons.code, size: 20),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      developerInfoSectionTitle,
                      style: theme.textTheme.labelLarge
                          ?.copyWith(color: scheme.primary),
                    ),
                    Text(
                      developerInfoNameArabic,
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      developerInfoNameLatin,
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.left,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            developerInfoSectionSubtitle,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: 6,
            ),
            decoration: BoxDecoration(
              color: scheme.tertiaryContainer,
              borderRadius: BorderRadius.circular(AppRadii.sm),
            ),
            child: Text(
              developerInfoStatus,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: scheme.onTertiaryContainer),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Divider(height: 1, color: scheme.outlineVariant),
          const SizedBox(height: AppSpacing.xs),
          Text(
            developerInfoContactIntro,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final link in developerInfoTelegramLinks) ...<Widget>[
            ListTile(
              key: ValueKey<String>('developer-info-telegram-${link.handle}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: SvgPicture.asset(
                'assets/branding/telegram.svg',
                width: 22,
                height: 22,
                colorFilter: ColorFilter.mode(scheme.primary, BlendMode.srcIn),
                semanticsLabel: 'تيليجرام',
              ),
              title: Text(link.label, style: theme.textTheme.titleSmall),
              subtitle: Text(
                'https://t.me/${link.handle}',
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.left,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: scheme.primary),
              ),
              trailing: Icon(Icons.open_in_new, size: 18, color: scheme.primary),
              onTap: () async {
                final ok = await openTelegramLink(link.handle);
                if (!ok && context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                          'تعذّر فتح رابط t.me/${link.handle} على هذا الجهاز.'),
                    ),
                  );
                }
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// The one-time startup dialog wrapping [DeveloperInfoPanel].
class DeveloperInfoDialog extends StatelessWidget {
  const DeveloperInfoDialog({super.key});

  static const String routeKey = 'developer-info-dialog';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const ValueKey<String>(routeKey),
      title: Text(
        'معلومات المطوّر',
        style: Theme.of(context).textTheme.titleLarge,
      ),
      content: const SizedBox(width: 420, child: DeveloperInfoPanel(dense: true)),
      actions: <Widget>[
        TextButton(
          key: const ValueKey<String>('developer-info-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('حسناً'),
        ),
      ],
    );
  }
}
