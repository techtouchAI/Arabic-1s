/// The version of the installed application, shown to the user.
///
/// `pubspec.yaml` is the single source of truth. The release workflow stamps
/// the values into the binary at build time:
///
/// ```
/// flutter build apk --release \
///   --dart-define=APP_VERSION=1.0.1 \
///   --dart-define=APP_BUILD=2 \
///   --dart-define=APP_VERSION_TAG=bayan-v1.0.1
/// ```
///
/// The in-code defaults below are only a fallback for `flutter run` before
/// the first stamped build; `tools/bump_version.py` keeps them equal to
/// `pubspec.yaml`, and `test/app_version_test.dart` fails if they drift.
///
/// The app is self-contained: nothing here names the distribution source and
/// no download page is exposed to the user. Updates arrive through the in-app
/// updater, which talks to the release service privately (see
/// `data/local/release_update_service.dart`). A regression test fails if a
/// repository URL ever reaches the interface again.
library;

abstract final class AppInfo {
  /// Marketing version, e.g. `1.0.0` — the part before `+` in `pubspec.yaml`.
  static const String version =
      String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0');

  /// Android `versionCode` (the part after `+`). It must grow on every
  /// published build, otherwise Android refuses to install the new APK over
  /// the old one.
  static const int buildNumber =
      int.fromEnvironment('APP_BUILD', defaultValue: 1);

  /// Release tag of this build, e.g. `bayan-v1.0.0`.
  static const String tag =
      String.fromEnvironment('APP_VERSION_TAG', defaultValue: 'bayan-v1.0.0');

  /// `1.0.0+1` — the same notation `flutter build` prints for the build.
  static String get fullVersion => '$version+$buildNumber';
}
