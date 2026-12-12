/// Installs a downloaded update on Android and hands downloaded desktop
/// packages to the file manager / default application.
///
/// Android only shows the system installer dialog when the app holds the
/// «تثبيت تطبيقات غير معروفة» permission for this app — and that switch is
/// greyed out unless the manifest declares `REQUEST_INSTALL_PACKAGES`. When the
/// permission is missing the system settings screen for this app is opened so
/// the teacher can grant it, and the same button then retries the install
/// without downloading again.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The platform operations an update needs after the package is on disk.
abstract class UpdateInstaller {
  /// True on Android, where an in-app APK install is possible.
  bool get supportsInAppInstall;

  /// True when this app may start the system installer (Android 8+ permission
  /// granted). Always true elsewhere.
  Future<bool> canInstallPackages();

  /// Opens the system screen that grants this app the install permission.
  /// Resolves false when no such screen exists on this build.
  Future<bool> openInstallPermissionSettings();

  /// Starts the system installer for [package]; resolves false when the
  /// system refused (e.g. the permission was revoked after the check).
  Future<bool> installPackage(File package);

  /// Opens [file] with the platform's default handler (Windows/macOS/Linux).
  Future<bool> openPackage(File package);
}

/// Android implementation on the `com.techtouchai.bayan/updater` channel; the
/// native side lives in `MainActivity.kt`.
class PlatformUpdateInstaller implements UpdateInstaller {
  const PlatformUpdateInstaller();

  static const MethodChannel channel =
      MethodChannel('com.techtouchai.bayan/updater');

  @override
  bool get supportsInAppInstall => !kIsWeb && Platform.isAndroid;

  @override
  Future<bool> canInstallPackages() async {
    if (!supportsInAppInstall) return true;
    try {
      return await channel.invokeMethod<bool>('canInstallPackages') ?? false;
    } on PlatformException catch (error) {
      debugPrint('[update] canInstallPackages failed: ${error.message}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> openInstallPermissionSettings() async {
    if (!supportsInAppInstall) return false;
    try {
      final bool? opened = await channel.invokeMethod<bool>(
        'openInstallPermissionSettings',
      );
      return opened ?? false;
    } on PlatformException catch (error) {
      debugPrint('[update] openInstallPermissionSettings failed: '
          '${error.message}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> installPackage(File package) async {
    if (!supportsInAppInstall) return false;
    try {
      return await channel.invokeMethod<bool>(
            'installPackage',
            <String, Object?>{'path': package.path},
          ) ??
          false;
    } on PlatformException catch (error) {
      debugPrint('[update] installPackage failed: ${error.message}');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> openPackage(File package) async {
    if (kIsWeb || Platform.isAndroid) return false;
    try {
      final ProcessResult result = Platform.isWindows
          ? await Process.run('cmd', <String>['/c', 'start', '', package.path])
          : await Process.run('xdg-open', <String>[package.path]);
      return result.exitCode == 0;
    } on ProcessException catch (error) {
      debugPrint('[update] openPackage failed: ${error.message}');
      return false;
    }
  }
}

/// Installer that records requests instead of touching the platform; used by
/// the widget tests of the update dialog and controller.
class RecordingUpdateInstaller implements UpdateInstaller {
  RecordingUpdateInstaller({
    this.supportsInAppInstall = true,
    this.permissionGranted = true,
  });

  @override
  final bool supportsInAppInstall;

  /// What [canInstallPackages] answers; flip it to simulate the teacher
  /// granting the permission in the system settings.
  bool permissionGranted;

  /// Whether the platform could open a settings page; set it to false to
  /// simulate a device without the per-app page.
  bool permissionSettingsAvailable = true;

  final List<File> installed = <File>[];
  final List<File> opened = <File>[];
  int permissionSettingsOpened = 0;

  @override
  Future<bool> canInstallPackages() async => permissionGranted;

  @override
  Future<bool> openInstallPermissionSettings() async {
    permissionSettingsOpened++;
    return permissionSettingsAvailable;
  }

  @override
  Future<bool> installPackage(File package) async {
    installed.add(package);
    return permissionGranted;
  }

  @override
  Future<bool> openPackage(File package) async {
    opened.add(package);
    return true;
  }
}
