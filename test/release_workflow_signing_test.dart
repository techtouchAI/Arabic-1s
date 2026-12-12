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

    test('CI fails without the keystore instead of building a throwaway APK',
        () {
      expect(ci, contains('secrets.KEYSTORE_BASE64'));
      expect(ci, contains('name: Configure release signing'));
      // No debug-key fallback may survive in CI: the old warning is gone and
      // the step now stops with an error.
      expect(ci, isNot(contains('building with the debug key')));
      expect(ci, contains('tools/configure_release_signing.sh'));
    });

    test('the signing script names which credential is wrong', () {
      final String script =
          File('tools/configure_release_signing.sh').readAsStringSync();
      // A keystore that cannot be opened must say why, without printing
      // anything secret and without dying silently under `set -e`.
      expect(script, contains('KEYSTORE_STORE_PASSWORD does not open'));
      expect(script, contains('KEYSTORE_KEY_ALIAS has no entry named'));
      expect(script, contains('KEYSTORE_KEY_PASSWORD does not unlock'));
      expect(script, contains('is empty or missing'));
      // Pasted secrets often carry blank lines or invisible characters
      // (NBSP/RLM from an Arabic clipboard); they are normalised, not fatal.
      expect(script, contains('carried whitespace, an escape or an invisible'));
      // The shape of a bad value is printed, never the value itself.
      expect(script, contains('U+%04X'));
      // And the run says whether the secret is even the permanent keystore,
      // which separates a wrong file from a wrong password.
      expect(script, contains('is not the permanent keystore'));
    });

    test('the CI APK is built with requireReleaseSigning and checked', () {
      expect(ci, contains('-PrequireReleaseSigning=true'));
      // The switch also travels as an environment variable, so dropping the
      // flag from a command line can never yield a debug-signed package.
      expect(ci, contains('ORG_GRADLE_PROJECT_requireReleaseSigning'));
      expect(release, contains('ORG_GRADLE_PROJECT_requireReleaseSigning'));
      expect(gradle, contains('System.getenv("ORG_GRADLE_PROJECT_requireReleaseSigning")'));
      // The packaged APK's certificate is compared with the permanent one.
      expect(ci, contains('apksigner'));
      expect(ci, contains('RELEASE_CERT_SHA256'));
      expect(ci, contains('CN=Android Debug'));
      // apksigner prints lower-case digests while the pinned value is upper
      // case, so the comparison must normalise before comparing.
      expect(ci, contains("awk '{print \$NF}' | tr -d ':' | tr 'a-f' 'A-F'"));
      expect(release, contains("awk '{print \$NF}' | tr -d ':' | tr 'a-f' 'A-F'"));
    });

    test('both workflows pin the same permanent certificate fingerprint', () {
      // The value is the SHA-256 of the keystore whose passphrase/alias are
      // Arabic-1s-id88; a different key would break every installed copy.
      const String fingerprint =
          '1D26A2BCF164786FDA53B515BEAF589F935365BA026AC0670FAEE1643D77B107';
      expect(ci, contains(fingerprint));
      expect(release, contains(fingerprint));
      // Comparison is case-insensitive so a lowercase secret still matches;
      // the normalisation lives in the shared script now.
      final String script =
          File('tools/configure_release_signing.sh').readAsStringSync();
      expect(script, contains("tr 'a-f' 'A-F'"));
      expect(ci, contains('RELEASE_CERT_SHA256:'));
      expect(release, contains('RELEASE_CERT_SHA256:'));
    });

    test('Gradle only falls back to the debug key for local builds', () {
      expect(gradle, contains('keystoreUsable'));
      expect(gradle, contains('GradleException'));
      // A half-filled key.properties is not enough: all four fields are read.
      for (final String field in <String>[
        'storePassword',
        'keyPassword',
        'keyAlias',
        'storeFile',
      ]) {
        expect(gradle, contains('"$field"'));
      }
      expect(gradle, contains('keystoreComplete'));
      // Gradle must find key.properties wherever the signing script wrote it,
      // and resolve storeFile to the file that actually exists.
      expect(gradle, contains('keystoreCandidateFiles'));
      expect(gradle, contains('rootProject.projectDir, "app/key.properties"'));
      expect(gradle, contains('File(rootProject.projectDir, declared)'));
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
