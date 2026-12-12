import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The published packages are only installable over an older copy when the
/// release workflow signs them with the permanent keystore from the repository
/// secrets. These checks read the actual workflow and Gradle files so a rename
/// or a silent fall-back to the debug key fails CI instead of shipping.
void main() {
  final String release = File('.github/workflows/release.yml').readAsStringSync();
  final String ci = File('.github/workflows/ci.yml').readAsStringSync();
  final String gradle =
      File('android/app/build.gradle.kts').readAsStringSync();
  final String manifest =
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

  group('no distribution links in the interface', () {
    /// Every Dart file that can reach the user's screen.
    final List<File> uiFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((File file) => file.path.endsWith('.dart'))
        .toList(growable: false);

    test('no UI file opens the project source or its downloads page', () {
      // The only outside links the app may offer are the developer's own
      // Telegram contacts; anything else (repository, releases page, mirror)
      // is a regression.
      // Any URL literal, with a trailing quote/Dart escape trimmed below.
      final RegExp url = RegExp(r'https?://[^\s]+');
      for (final File file in uiFiles) {
        if (!file.path.contains('/presentation/')) continue;
        final String text = file.readAsStringSync();
        expect(
          text.toLowerCase(),
          isNot(contains('github')),
          reason: '${file.path} mentions the distribution host',
        );
        for (final RegExpMatch match in url.allMatches(text)) {
          final String link =
              match.group(0)!.replaceAll(RegExp(r'[\W_]+$'), '');
          expect(
            link,
            startsWith('https://t.me/'),
            reason: '${file.path} opens a non-contact link: $link',
          );
        }
      }
    });

    test('the settings card and dialog have no url_launcher import', () {
      for (final String path in <String>[
        'lib/presentation/widgets/app_update_panel.dart',
        'lib/presentation/widgets/update_dialog.dart',
      ]) {
        expect(
          File(path).readAsStringSync(),
          isNot(contains('url_launcher')),
          reason: '$path must not open external links',
        );
      }
    });
  });

  group('release signing', () {
    test('the release job reads the permanent keystore secrets', () {
      for (final String name in <String>[
        'KEYSTORE_BASE64',
        'KEYSTORE_STORE_PASSWORD',
        'KEYSTORE_KEY_ALIAS',
        'KEYSTORE_KEY_PASSWORD',
      ]) {
        expect(release, contains('secrets.$name'),
            reason: 'release.yml must read secrets.$name');
      }
    });

    test('a release without the keystore fails instead of using the debug key',
        () {
      expect(release, contains('name: Configure release signing'));
      // The old soft warning is gone: the job now stops.
      expect(release, isNot(contains('no ANDROID_KEYSTORE_BASE64 secret')));
      // The Gradle switch that turns a missing key into a build failure.
      expect(release, contains('-PrequireReleaseSigning=true'));
      expect(gradle, contains('requireReleaseSigning'));
    });

    test('the APK signature is verified against the keystore certificate', () {
      expect(release, contains('name: Record the signing certificate'));
      expect(release, contains('name: Verify the APK signature'));
      expect(release, contains('apksigner'));
      expect(release, contains('RELEASE_CERT_SHA256'));
    });

    test('CI signs its evaluation APK with the same key when available', () {
      expect(ci, contains('secrets.KEYSTORE_BASE64'));
      expect(ci, contains('name: Configure release signing'));
    });

    test('Gradle only falls back to the debug key for local builds', () {
      expect(gradle, contains('keystoreUsable'));
      expect(gradle, contains('GradleException'));
    });
  });

  group('Android update plumbing', () {
    test('the manifest declares the network permission the check needs', () {
      expect(manifest, contains('android.permission.INTERNET'));
    });

    test('the manifest declares REQUEST_INSTALL_PACKAGES', () {
      // Without it the system greys out «تثبيت تطبيقات غير معروفة» for this
      // app, so the switch cannot be turned on and the in-app install can
      // never start on Android 8+.
      expect(
        manifest,
        contains('android.permission.REQUEST_INSTALL_PACKAGES'),
      );
      // The permission is a normal install-time one: no runtime request code
      // is needed, only the manifest entry.
      final String native = File(
        'android/app/src/main/kotlin/com/techtouchai/bayan/MainActivity.kt',
      ).readAsStringSync();
      expect(native, contains('canRequestPackageInstalls'));
      expect(native, contains('ACTION_MANAGE_UNKNOWN_APP_SOURCES'));
    });

    test('the installer receives the APK through a FileProvider', () {
      expect(manifest, contains('androidx.core.content.FileProvider'));
      expect(manifest, contains(r'${applicationId}.update_files'));
      expect(
        File('android/app/src/main/res/xml/update_file_paths.xml').existsSync(),
        isTrue,
      );
      expect(
        File('android/app/src/main/kotlin/com/techtouchai/bayan/MainActivity.kt')
            .readAsStringSync(),
        contains('com.techtouchai.bayan/updater'),
      );
    });
  });
}
