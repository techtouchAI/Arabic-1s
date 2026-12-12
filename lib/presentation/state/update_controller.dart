/// The single owner of «هل توجد نسخة أحدث؟»: one check per app start, the
/// download of the package this platform installs, and the install hand-off.
///
/// Owned by [AppState] so the start-up view, the settings card and the update
/// dialog all read the same result instead of each hitting the network. All
/// failures are kept as a message the UI shows; the app keeps working offline.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/app_info.dart';
import '../../data/local/release_update_service.dart';
import '../../data/local/update_installer.dart';
import '../../domain/models/app_release.dart';

/// Which stage a check or a download reached.
enum UpdateStatus {
  /// Never checked in this session.
  idle,

  /// A check is in flight.
  checking,

  /// Checked: no newer release (or nothing published yet).
  upToDate,

  /// Checked: a newer release exists.
  updateAvailable,

  /// The check failed (offline, release service unreachable, malformed
  /// answer).
  failed,

  /// The package is being downloaded; see [UpdateController.progress].
  downloading,

  /// The package is on disk and the system installer was opened.
  readyToInstall,

  /// The download or the install hand-off failed; see
  /// [UpdateController.message].
  downloadFailed,

  /// Android has not yet granted this app «تثبيت تطبيقات غير معروفة»; the
  /// package is on disk and the install retries once it is granted.
  installPermissionRequired,
}

/// Result of asking the system to install the downloaded package.
enum InstallOutcome {
  /// The system installer was opened with the APK.
  installerOpened,

  /// The desktop package was handed to the file manager.
  openedWithSystem,

  /// Android withheld the «تثبيت تطبيقات غير معروفة» permission; the
  /// settings screen for this app was opened instead.
  permissionRequired,

  /// The platform refused to start the installer; the package stays on disk
  /// so the same button can retry.
  failed,
}

class UpdateController extends ChangeNotifier {
  UpdateController({
    required ReleaseUpdateService service,
    required UpdateInstaller installer,
  })  : _service = service,
        _installer = installer;

  /// Builds the production controller from the constants compiled into the
  /// binary, so the installed build is the real one from `--dart-define`.
  factory UpdateController.production({UpdateInstaller? installer}) {
    final AppReleaseVersion? installed =
        AppReleaseVersion.tryParse(AppInfo.fullVersion);
    return UpdateController.forBuild(
      installed:
          installed ?? const AppReleaseVersion(major: 0, minor: 0, patch: 0),
      source: HttpReleaseSource(),
      installer: installer ?? const PlatformUpdateInstaller(),
    );
  }

  /// Controller for an arbitrary installed build and source, used by tests and
  /// by [production].
  ///
  /// [android] defaults to the real platform; tests state it explicitly so a
  /// desktop `flutter test` can exercise both the APK and the ZIP paths.
  factory UpdateController.forBuild({
    required AppReleaseVersion installed,
    required ReleaseSource source,
    required UpdateInstaller installer,
    bool? android,
  }) =>
      UpdateController(
        service: ReleaseUpdateService(
          source: source,
          installed: InstalledBuild(
            version: installed,
            isAndroid: android ?? (!kIsWeb && Platform.isAndroid),
          ),
        ),
        installer: installer,
      );

  final ReleaseUpdateService _service;
  final UpdateInstaller _installer;

  UpdateStatus _status = UpdateStatus.idle;
  AppRelease? _latest;
  String? _message;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  File? _package;
  Future<void>? _inFlight;
  bool _disposed = false;

  UpdateStatus get status => _status;

  /// The newest release, once a check succeeded.
  AppRelease? get latest => _latest;

  /// A user-facing Arabic explanation for [UpdateStatus.failed] and
  /// [UpdateStatus.downloadFailed].
  String? get message => _message;

  /// Bytes downloaded of the current package (0 before/without a download).
  int get receivedBytes => _receivedBytes;

  /// Total size when the server sent `Content-Length`, else 0.
  int get totalBytes => _totalBytes;

  /// 0..1 when the size is known, otherwise null (indeterminate bar).
  double? get progress => _totalBytes > 0
      ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0).toDouble()
      : null;

  /// The downloaded package, once [UpdateStatus.readyToInstall] or an install
  /// attempted in this session.
  File? get package => _package;

  bool get isAndroid => _service.installed.isAndroid;

  bool get isBusy =>
      _status == UpdateStatus.checking || _status == UpdateStatus.downloading;

  bool get hasUpdate => _status == UpdateStatus.updateAvailable ||
      _status == UpdateStatus.downloading ||
      _status == UpdateStatus.readyToInstall ||
      _status == UpdateStatus.downloadFailed ||
      _status == UpdateStatus.installPermissionRequired;

  /// True while the app is waiting for the teacher to allow installs.
  bool get awaitingInstallPermission =>
      _status == UpdateStatus.installPermissionRequired;

  /// Opens the Android page that grants this app «تثبيت تطبيقات غير معروفة».
  ///
  /// Exposed for the dialog's «فتح إعداد الصلاحية» so a teacher who dismissed
  /// the system screen can reach it again without restarting.
  Future<bool> openInstallPermissionSettings() async {
    if (!isAndroid) return false;
    final bool opened = await _installer.openInstallPermissionSettings();
    if (!opened && !_disposed) {
      _setStatus(
        UpdateStatus.installPermissionRequired,
        message: 'لم يُعثر على شاشة الصلاحية على هذا الجهاز. افتحها من '
            'إعدادات الجهاز ← التطبيقات ← بيان ← تثبيت تطبيقات غير معروفة.',
      );
    }
    return opened;
  }

  /// Runs one check; concurrent callers share the in-flight request, so the
  /// start-up dialog and the settings card never race for the network.
  ///
  /// The result is reused until [force] asks for a fresh one — the start-up
  /// gate does not check when a build already checked in this session.
  Future<void> check({bool force = false}) {
    if (_inFlight != null) return _inFlight!;
    if (!force && _status != UpdateStatus.idle) {
      return Future<void>.value();
    }
    final Future<void> run = _check();
    _inFlight = run;
    return run.whenComplete(() => _inFlight = null);
  }

  Future<void> _check() async {
    _setStatus(UpdateStatus.checking, message: null);
    try {
      final AppRelease? release = await _service.latestRelease();
      if (_disposed) return;
      _latest = release;
      if (release == null || !_service.isNewer(release)) {
        _setStatus(UpdateStatus.upToDate);
        return;
      }
      _package = null;
      _receivedBytes = 0;
      _totalBytes = 0;
      _setStatus(UpdateStatus.updateAvailable);
    } on UpdateException catch (error) {
      if (_disposed) return;
      // No silent background retries: the result stays «تعذّر التحقق» until
      // the next launch or an explicit «إعادة التحقق» from the dialog, so the
      // app never keeps a timer or a request alive on its own.
      _setStatus(UpdateStatus.failed, message: error.message);
    } catch (error) {
      if (_disposed) return;
      debugPrint('[update] unexpected check failure: $error');
      _setStatus(
        UpdateStatus.failed,
        message: 'تعذّر التحقق من التحديث على هذا الجهاز.',
      );
    }
  }

  /// Downloads the package of [latest] for this platform.
  ///
  /// Returns true when the file is ready. Android proceeds to the installer
  /// only through [install], never from here, so the teacher stays in control.
  Future<bool> download() async {
    final AppRelease? release = _latest;
    if (_status == UpdateStatus.downloading) return false;
    if (release == null) {
      _setStatus(UpdateStatus.failed, message: 'لا توجد نسخة محدّثة معروفة.');
      return false;
    }
    final String? url = _service.downloadUrlFor(release);
    if (url == null || url.isEmpty) {
      _setStatus(
        UpdateStatus.downloadFailed,
        message: 'هذه النسخة لا تتضمن حزمة لهذا الجهاز. '
            'أعد المحاولة لاحقاً أو تواصل مع المطوّر من «معلومات المطوّر».',
      );
      return false;
    }

    _receivedBytes = 0;
    _totalBytes = 0;
    _setStatus(UpdateStatus.downloading, message: null);
    try {
      final File file = await _service.source.download(
        url,
        fileName: _service.packageFileName(release),
        onProgress: (int received, int total) {
          if (_disposed) return;
          _receivedBytes = received;
          _totalBytes = total;
          notifyListeners();
        },
      );
      if (_disposed) return false;
      _package = file;
      _setStatus(UpdateStatus.readyToInstall);
      return true;
    } on UpdateException catch (error) {
      if (_disposed) return false;
      _setStatus(UpdateStatus.downloadFailed, message: error.message);
      return false;
    } catch (error) {
      if (_disposed) return false;
      debugPrint('[update] unexpected download failure: $error');
      _setStatus(
        UpdateStatus.downloadFailed,
        message: 'تعذّر تنزيل الحزمة على هذا الجهاز.',
      );
      return false;
    }
  }

  /// Hands the downloaded package to the system.
  ///
  /// On Android the system installer is opened; when the install permission is
  /// missing its settings screen opens instead and [InstallOutcome.permissionRequired]
  /// is returned so the UI can tell the teacher to tap install again.
  Future<InstallOutcome> install() async {
    final File? file = _package;
    if (file == null || !await file.exists()) {
      _setStatus(UpdateStatus.downloadFailed, message: 'الحزمة غير موجودة.');
      return InstallOutcome.failed;
    }
    if (!isAndroid) {
      final bool opened = await _installer.openPackage(file);
      _setStatus(
        UpdateStatus.readyToInstall,
        message: opened ? 'فُتحت الحزمة ببرنامج النظام.' : null,
      );
      return opened ? InstallOutcome.openedWithSystem : InstallOutcome.failed;
    }
    if (!await _installer.canInstallPackages()) {
      // Keep the downloaded package and tell the UI exactly what to do: the
      // teacher flips «السماح من هذا المصدر» / «تثبيت تطبيقات غير معروفة»
      // in the system screen, comes back, and the same button installs.
      _setStatus(
        UpdateStatus.installPermissionRequired,
        message: 'لم يُمنح بيان صلاحية «تثبيت تطبيقات غير معروفة» بعد.',
      );
      await _installer.openInstallPermissionSettings();
      return InstallOutcome.permissionRequired;
    }
    final bool started = await _installer.installPackage(file);
    _setStatus(
      UpdateStatus.readyToInstall,
      message: started
          ? null
          : 'لم يفتح النظام نافذة التثبيت. تأكد من السماح بالصلاحية ثم أعد '
              'المحاولة.',
    );
    return started ? InstallOutcome.installerOpened : InstallOutcome.failed;
  }

  void _setStatus(UpdateStatus status, {String? message}) {
    _status = status;
    _message = message;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
