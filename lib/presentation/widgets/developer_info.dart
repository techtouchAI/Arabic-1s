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

/// The two official Telegram links shown as icon tiles: the URL lives
/// inside the tappable icon and is never printed as text.
const List<({String handle, String title, String subtitle})>
    developerInfoTelegramLinks =
        <({String handle, String title, String subtitle})>[
  (handle: 'kinanmjeed', title: 'مراسلة المطور', subtitle: 'محادثة مباشرة'),
  (handle: 'techtouch7', title: 'Telegram', subtitle: 'قناة تيليجرام'),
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
      // Every content line sits in its own FittedBox: it lays out at
      // natural width (so a line can never wrap or drop down) and scales
      // down as a whole only when the dialog is too narrow for it.
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              developerInfoSectionTitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              developerInfoSectionSubtitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(developerInfoNameArabic,
                      style: theme.textTheme.titleMedium),
                  Text(
                    developerInfoNameLatin,
                    textDirection: TextDirection.ltr,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
                const SizedBox(width: AppSpacing.sm),
                CircleAvatar(
                  backgroundColor: scheme.primaryContainer,
                  foregroundColor: scheme.onPrimaryContainer,
                  child: const Icon(Icons.person_outline, size: 22),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Icon(Icons.verified, size: 18, color: scheme.tertiary),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  developerInfoStatus,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              developerInfoContactIntro,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          // The two links always sit side by side on the same line; the
          // row scales down as one piece instead of wrapping to a second.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                for (final link in developerInfoTelegramLinks) ...<Widget>[
                  if (link != developerInfoTelegramLinks.first)
                    const SizedBox(width: AppSpacing.lg),
                  _LinkTile(link: link),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One tappable icon tile: the official glyph in a circle with the title
/// and subtitle underneath; the URL stays hidden inside the icon.
class _LinkTile extends StatelessWidget {
  const _LinkTile({required this.link});

  final ({String handle, String title, String subtitle}) link;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      key: ValueKey<String>('developer-info-telegram-${link.handle}'),
      borderRadius: BorderRadius.circular(AppRadii.md),
      onTap: () async {
        final ok = await openTelegramLink(link.handle);
        if (!ok && context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content:
                  Text('تعذّر فتح رابط t.me/${link.handle} على هذا الجهاز.'),
            ),
          );
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: SvgPicture.asset(
                'assets/branding/telegram.svg',
                width: 24,
                height: 24,
                colorFilter:
                    ColorFilter.mode(scheme.primary, BlendMode.srcIn),
                semanticsLabel: 'تيليجرام',
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(link.title,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleSmall),
            Text(
              link.subtitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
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
