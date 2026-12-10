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
/// The app never reaches over the network: [releasesUrl] and
/// [allReleasesUrl] are handed to the platform browser on a tap.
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

  /// The page that always lists the newest release and its downloads.
  static const String releasesUrl =
      'https://github.com/techtouchAI/Arabic-1s/releases/latest';

  /// Every published release, for someone who needs an older build.
  static const String allReleasesUrl =
      'https://github.com/techtouchAI/Arabic-1s/releases';

  /// `1.0.0+1` — the same notation `flutter build` prints for the build.
  static String get fullVersion => '$version+$buildNumber';
}
