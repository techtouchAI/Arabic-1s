/// The update dialog shared by the start-up check and the button in
/// «الإعدادات ← تحديث التطبيق».
///
/// It reads the single [UpdateController] on the [AppState], so both entry
/// points show and change the same result: «جارٍ التحقق» while the request is
/// in flight, «نسخة أحدث متاحة» with the download button, the download
/// progress bar, then the install hand-off. Closing it never cancels a
/// download — the settings card keeps showing the same progress.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/app_info.dart';
import '../../core/theme/dimens.dart';
import '../../core/utils/arabic_text.dart';
import '../../core/utils/downloads_folder.dart';
import '../../domain/models/app_release.dart';
import '../state/app_state.dart';
import '../state/update_controller.dart';

/// Opens the update dialog. [state] is required so the dialog keeps working
/// when it is pushed from a screen that notifies its own listeners.
Future<void> showUpdateDialog(BuildContext context, AppState state) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (BuildContext dialogContext) => UpdateDialog(state: state),
  );
}

/// The check runs once per app start: this gate opens the dialog when the
/// shared check found a newer release, and stays silent otherwise — offline,
/// up to date, or already answered in this session.
class UpdateStartupGate extends StatefulWidget {
  const UpdateStartupGate({super.key, required this.child});

  final Widget child;

  /// The status of a finished check that should open the dialog at start-up.
  static const Set<UpdateStatus> promptOn = <UpdateStatus>{
    UpdateStatus.updateAvailable,
  };

  @override
  State<UpdateStartupGate> createState() => _UpdateStartupGateState();
}

class _UpdateStartupGateState extends State<UpdateStartupGate> {
  bool _shown = false;
  UpdateController? _updater;
  /// The state this gate drives. Stored while mounted because the app-lifetime
  /// controller outlives this widget and its dispose() has no context.
  AppState? _state;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _onPostFrame());
  }

  Future<void> _onPostFrame() async {
    if (!mounted) return;
    final AppState state = AppScope.of(context);
    final UpdateController updater = state.updater;
    _state = state;
    _updater = updater;
    updater.addListener(_onStatusChanged);
    // One check per app start, shared with the settings card.
    if (updater.status == UpdateStatus.idle) {
      unawaited(updater.check());
    }
    _onStatusChanged();
  }

  void _onStatusChanged() {
    if (!mounted) return;
    final UpdateController? updater = _updater;
    if (_shown || updater == null) return;
    if (!UpdateStartupGate.promptOn.contains(updater.status)) return;
    _shown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final AppState? state = _state;
      if (!mounted || state == null) return;
      unawaited(showUpdateDialog(context, state));
    });
  }

  @override
  void dispose() {
    // The listener is on the app-lifetime controller; detaching it keeps a
    // replaced gate from prompting twice.
    _updater?.removeListener(_onStatusChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class UpdateDialog extends StatelessWidget {
  const UpdateDialog({super.key, required this.state});

  final AppState state;

  /// Key of the dialog surface (the widget tests find it by this).
  static const String dialogKey = 'update-dialog';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      key: const ValueKey<String>(dialogKey),
      titlePadding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.lg,
        AppSpacing.xl,
        0,
      ),
      contentPadding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.md,
        AppSpacing.xl,
        AppSpacing.sm,
      ),
      actionsPadding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        0,
        AppSpacing.xl,
        AppSpacing.lg,
      ),
      title: Row(
        children: <Widget>[
          Icon(Icons.rocket_launch_outlined,
              color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: AppSpacing.sm),
          const Expanded(child: Text('تحديث التطبيق')),
        ],
      ),
      content: AnimatedBuilder(
        animation: state.updater,
        builder: (BuildContext context, _) =>
            UpdateDialogBody(update: state.updater),
      ),
      actions: <Widget>[
        AnimatedBuilder(
          animation: state.updater,
          // One row, so each action stays a direct child of AlertDialog.
          builder: (BuildContext context, _) => Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            alignment: WrapAlignment.end,
            children: _dialogActions(context),
          ),
        ),
      ],
    );
  }

  List<Widget> _dialogActions(BuildContext context) {
    final UpdateController updater = state.updater;
    return <Widget>[
      // Always enabled: a slow or failed check must never trap the teacher in
      // the dialog. A running download keeps going in the shared controller,
      // and «الإعدادات ← تحديث التطبيق» shows its progress afterwards.
      TextButton(
        key: const ValueKey<String>('update-dialog-later'),
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('لاحقاً'),
      ),
      if (updater.hasUpdate && updater.status != UpdateStatus.downloading)
        FilledButton.icon(
          key: const ValueKey<String>('update-dialog-action'),
          onPressed: () => _primaryAction(context, updater),
          icon: Icon(
            updater.status == UpdateStatus.readyToInstall ||
                    updater.status == UpdateStatus.installPermissionRequired
                ? Icons.install_mobile
                : Icons.download_outlined,
            size: 18,
          ),
          label: Text(
            updater.status == UpdateStatus.readyToInstall ||
                    updater.status == UpdateStatus.installPermissionRequired
                ? (updater.isAndroid ? 'تثبيت الآن' : 'فتح الحزمة')
                : 'تنزيل التحديث',
          ),
        ),
    ];
  }

  Future<void> _primaryAction(
    BuildContext context,
    UpdateController updater,
  ) async {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    // «تثبيت الآن» after granting the permission must reuse the package that
    // is already on disk instead of downloading it a second time.
    final bool packageReady = updater.status == UpdateStatus.readyToInstall ||
        (updater.status == UpdateStatus.installPermissionRequired &&
            updater.package != null);
    if (!packageReady) {
      final bool ready = await updater.download();
      if (!ready || !context.mounted) return;
      if (!updater.isAndroid) {
        await _openDesktopPackage(messenger, updater);
        return;
      }
    }
    final InstallOutcome outcome = await updater.install();
    if (!context.mounted) return;
    switch (outcome) {
      case InstallOutcome.installerOpened:
        Navigator.of(context).pop();
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'أكمل التثبيت من نافذة النظام. بياناتك ومحفوظاتك تبقى كما هي.',
            ),
          ),
        );
      case InstallOutcome.permissionRequired:
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'اسمح لبيان بتثبيت التطبيقات من الإعدادات التي فُتحت، ثم اضغط '
              '«تثبيت الآن» مرة أخرى.',
            ),
          ),
        );
      case InstallOutcome.openedWithSystem:
        Navigator.of(context).pop();
      case InstallOutcome.failed:
        // No external fallback: the APK stays on the device and the teacher
        // can retry once the system allows the install.
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
              'تعذّر بدء التثبيت. تأكد من تفعيل «تثبيت تطبيقات غير معروفة» '
              'لبيان ثم اضغط «تثبيت الآن» مرة أخرى.',
            ),
            duration: Duration(seconds: 7),
          ),
        );
    }
  }

  Future<void> _openDesktopPackage(
    ScaffoldMessengerState messenger,
    UpdateController updater,
  ) async {
    final File? package = updater.package;
    if (package == null) return;
    final File saved = await saveToDownloadsFolder(
          package,
          package.uri.pathSegments.last,
        ) ??
        package;
    final InstallOutcome outcome = await updater.install();
    if (outcome == InstallOutcome.openedWithSystem) {
      messenger.showSnackBar(
        SnackBar(
          content: Text('فُتحت الحزمة من: ${saved.path}'),
          duration: const Duration(seconds: 6),
        ),
      );
    }
  }
}

/// The dialog's content, separated so widget tests can pump it directly with
/// a controller in any state and at any width.
class UpdateDialogBody extends StatelessWidget {
  const UpdateDialogBody({super.key, required this.update});

  final UpdateController update;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final AppRelease? release = update.latest;

    final bool showNotes = release != null &&
        release.notes.trim().isNotEmpty &&
        update.hasUpdate;

    return SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _installedRow(theme, scheme),
            const SizedBox(height: AppSpacing.md),
            ..._statusBlock(theme, scheme, release),
            if (showNotes) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              Container(
                constraints: const BoxConstraints(maxHeight: 140),
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(AppRadii.md),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    release.notes.trim(),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ),
            ],
            if (update.message != null) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              Text(
                update.message!,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _installedRow(ThemeData theme, ColorScheme scheme) {
    return Row(
      children: <Widget>[
        Icon(Icons.phone_android, size: 18, color: scheme.primary),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            'النسخة المثبَّتة على هذا الجهاز',
            style: theme.textTheme.bodyMedium,
          ),
        ),
        Text(
          toArabicDigits(AppInfo.fullVersion),
          textDirection: TextDirection.ltr,
          style: theme.textTheme.labelLarge
              ?.copyWith(color: scheme.primary, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }

  List<Widget> _statusBlock(
    ThemeData theme,
    ColorScheme scheme,
    AppRelease? release,
  ) {
    switch (update.status) {
      case UpdateStatus.idle:
      case UpdateStatus.checking:
        return <Widget>[
          const LinearProgressIndicator(minHeight: 4),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'جارٍ التحقق من أحدث نسخة منشورة…',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ];
      case UpdateStatus.upToDate:
        return <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.verified_outlined, size: 20, color: scheme.primary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'لديك أحدث نسخة من بَيَان.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ];
      case UpdateStatus.failed:
        return <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.cloud_off_outlined, size: 20, color: scheme.error),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'تعذّر التحقق من التحديث. التطبيق يعمل كالمعتاد دون '
                  'إنترنت، ويمكنك إعادة المحاولة من زر «إعادة التحقق».',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ];
      case UpdateStatus.updateAvailable:
      case UpdateStatus.downloading:
      case UpdateStatus.readyToInstall:
      case UpdateStatus.downloadFailed:
      case UpdateStatus.installPermissionRequired:
        return <Widget>[
          if (release != null) _releaseRow(theme, scheme, release),
          if (update.status == UpdateStatus.downloading) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            LinearProgressIndicator(
              value: update.progress,
              minHeight: 6,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              _progressLabel(),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          if (update.status == UpdateStatus.readyToInstall) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            Text(
              update.isAndroid
                  ? 'نُزّلت الحزمة. اضغط «تثبيت الآن»؛ تُثبَّت فوق النسخة '
                      'الحالية وتبقى بياناتك محفوظة.'
                  : 'نُزّلت حزمة ويندوز. اضغط «فتح الحزمة» ثم استبدل مجلد '
                      'التطبيق القديم.',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
          if (update.status == UpdateStatus.installPermissionRequired)
            ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            _permissionNotice(theme, scheme),
          ],
        ];
    }
  }

  /// Explains the one system switch the teacher must turn on.
  ///
  /// Android 8+ only lets an app start the package installer after the user
  /// grants «تثبيت تطبيقات غير معروفة» to that app; the screen the app opens
  /// shows the switch at the top. The package stays downloaded, so the same
  /// button installs as soon as the switch is on.
  Widget _permissionNotice(ThemeData theme, ColorScheme scheme) {
    return Container(
      key: const ValueKey<String>('update-permission-notice'),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(AppRadii.md),
        border: Border.all(color: scheme.error.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.gpp_maybe_outlined, size: 20, color: scheme.error),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'يلزم السماح بالتثبيت من داخل التطبيق',
                  style: theme.textTheme.titleSmall
                      ?.copyWith(color: scheme.onErrorContainer),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'فُتحت الآن شاشة النظام الخاصة ببيان. فعّل مفتاح «السماح من هذا '
            'المصدر» (أو «تثبيت تطبيقات غير معروفة») ثم ارجع إلى هنا واضغط '
            '«تثبيت الآن» مرة أخرى. الحزمة محفوظة، ولن تحتاج إلى تنزيلها '
            'مجدداً.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onErrorContainer),
          ),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              key: const ValueKey<String>('update-open-permission-settings'),
              onPressed: () => update.openInstallPermissionSettings(),
              icon: const Icon(Icons.settings_outlined, size: 18),
              label: const Text('فتح إعداد الصلاحية'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _releaseRow(ThemeData theme, ColorScheme scheme, AppRelease release) {
    return Row(
      children: <Widget>[
        Icon(Icons.system_update_alt, size: 20, color: scheme.tertiary),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            'نسخة أحدث متاحة: ${release.title}',
            style: theme.textTheme.bodyMedium,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: 2,
          ),
          decoration: BoxDecoration(
            color: scheme.tertiaryContainer,
            borderRadius: BorderRadius.circular(AppRadii.sm),
          ),
          child: Text(
            toArabicDigits(release.fullVersion),
            textDirection: TextDirection.ltr,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onTertiaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    );
  }

  String _progressLabel() {
    if (update.totalBytes <= 0) {
      final String mb = (update.receivedBytes / (1024 * 1024)).toStringAsFixed(1);
      return 'جارٍ التنزيل… ${toArabicDigits(mb)} م.ب';
    }
    final int percent =
        ((update.receivedBytes / update.totalBytes) * 100).round();
    return 'جارٍ التنزيل… ${toArabicDigits(percent)}٪ من '
        '${toArabicDigits((update.totalBytes / (1024 * 1024)).toStringAsFixed(1))} م.ب';
  }
}
