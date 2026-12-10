/// The application identity shown to the user: version number, build number
/// and the public page where a newer release can be downloaded.
///
/// **The single source of truth is `pubspec.yaml`.** The defaults below are
/// only a fallback for `flutter run`; the release workflow injects the real
/// values from `pubspec.yaml` with `--dart-define=APP_VERSION=…` and
/// `--dart-define=APP_BUILD=…` (see `.github/workflows/release.yml`), and
/// `python3 tools/bump_version.py` updates both files in one step so they can
/// never drift apart (guarded by `test/app_version_test.dart`).
library;

abstract final class AppInfo {
  /// Marketing version, e.g. `1.0.1` — the part before `+` in `pubspec.yaml`.
  static const String version =
      String.fromEnvironment('APP_VERSION', defaultValue: '1.0.1');

  /// Android `versionCode`, incremented on every release.
  static const int buildNumber =
      int.fromEnvironment('APP_BUILD', defaultValue: 2);

  /// Release tag of this build, e.g. `bayan-v1.0.1`.
  static const String tag =
      String.fromEnvironment('APP_VERSION_TAG', defaultValue: 'bayan-v1.0.1');

  /// Public page that always lists the newest release and its downloads.
  static const String releasesUrl =
      'https://github.com/techtouchAI/Arabic-1s/releases/latest';

  /// All published releases, for someone who wants an older build.
  static const String allReleasesUrl =
      'https://github.com/techtouchAI/Arabic-1s/releases';

  /// `1.0.1+2` — the same notation Flutter prints for the running build.
  static String get fullVersion => '$version+$buildNumber';

  /// Human line for the UI, in Arabic-Indic digits.
  static String get arabicLabel => _arabicDigits(version);
}

String _arabicDigits(String input) {
  const List<String> digits = <String>[
    '٠',
    '١',
    '٢',
    '٣',
    '٤',
    '٥',
    '٦',
    '٧',
    '٨',
    '٩',
  ];
  final StringBuffer buffer = StringBuffer();
  for (final int unit in input.codeUnits) {
    if (unit >= 0x30 && unit <= 0x39) {
      buffer.write(digits[unit - 0x30]);
    } else {
      buffer.writeCharCode(unit);
    }
  }
  return buffer.toString();
}
