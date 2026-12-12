import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `tools/configure_release_signing.sh` decides whether a release build may be
/// signed. It must refuse anything but the permanent keystore, and it must
/// survive the characters that a paste into GitHub leaves behind.
///
/// The suite builds a throwaway keystore with `keytool` (that is all this test
/// needs from a JDK) and runs the real script against it, so the branches are
/// exercised rather than described.
void main() {
  const String script = 'tools/configure_release_signing.sh';

  /// A `keytool`/`java` pair, or null when this machine has no JDK.
  String? javaBin;

  setUpAll(() {
    for (final String candidate in <String>[
      Platform.environment['JAVA_HOME'] ?? '',
      ...Platform.environment['PATH']!.split(':'),
    ]) {
      if (candidate.isEmpty) continue;
      if (File('$candidate/keytool').existsSync()) {
        javaBin = candidate;
        return;
      }
    }
  });

  /// Runs the signing script in a fresh directory with [env] supplied.
  ({int code, String out, bool configured, String outDir}) run(
    Map<String, String> env,
  ) {
    final Directory dir = Directory.systemTemp.createTempSync('bayan_sign');
    addTearDown(() => dir.deleteSync(recursive: true));
    final ProcessResult result = Process.runSync(
      'bash',
      <String>[File(script).absolute.path, 'out'],
      workingDirectory: dir.path,
      environment: <String, String>{
        ...Platform.environment,
        if (javaBin != null) 'JAVA_HOME': javaBin!,
        if (javaBin != null)
          'PATH': '${javaBin!}:${Platform.environment['PATH']}',
        ...env,
      },
    );
    final String out = '${result.stdout}${result.stderr}';
    return (
      code: result.exitCode,
      out: out,
      configured: File('${dir.path}/out/key.properties').existsSync(),
      outDir: '${dir.path}/out',
    );
  }

  group('release signing script', () {
    /// A keystore whose password, key password and alias are all
    /// `Arabic-1s-id88` — the values the repository secrets must hold.
    late String base64;
    late String certSha256;
    late String keystoreSha256;

    setUpAll(() {
      if (javaBin == null) return;
      final Directory dir = Directory.systemTemp.createTempSync('bayan_ks');
      addTearDown(() => dir.deleteSync(recursive: true));
      final String ks = '${dir.path}/release.jks';
      final ProcessResult created = Process.runSync('keytool', <String>[
        '-genkeypair',
        '-keystore', ks,
        '-storetype', 'JKS',
        '-storepass', 'Arabic-1s-id88',
        '-keypass', 'Arabic-1s-id88',
        '-alias', 'Arabic-1s-id88',
        '-keyalg', 'RSA',
        '-keysize', '2048',
        '-validity', '30',
        '-dname', 'CN=Bayan Test, OU=Arabic-1s, O=TechTouchAI, C=IQ',
      ], environment: <String, String>{
        ...Platform.environment,
        'JAVA_HOME': javaBin!,
        'PATH': '${javaBin!}:${Platform.environment['PATH']}',
      });
      expect(created.exitCode, 0, reason: 'keytool must build the fixture');

      base64 = base64Encode(File(ks).readAsBytesSync());
      certSha256 = _fingerprint(javaBin!, ks);
      keystoreSha256 =
          _sha256Hex(File(ks).readAsBytesSync());
    });

    Map<String, String> secrets({
      String? base64Value,
      String storePassword = 'Arabic-1s-id88',
      String keyPassword = 'Arabic-1s-id88',
      String alias = 'Arabic-1s-id88',
    }) =>
        <String, String>{
          'KEYSTORE_BASE64_RAW': base64Value ?? base64,
          'KEYSTORE_STORE_PASSWORD_RAW': storePassword,
          'KEYSTORE_KEY_PASSWORD_RAW': keyPassword,
          'KEYSTORE_KEY_ALIAS_RAW': alias,
          'EXPECTED_CERT_SHA256': certSha256,
          'EXPECTED_KEYSTORE_SHA256': keystoreSha256,
        };

    test('signs when all four secrets are correct', () {
      final result = run(secrets());
      expect(result.code, 0, reason: result.out);
      expect(result.configured, isTrue);
      expect(result.out, contains('release signing configured'));
      expect(result.out, contains(certSha256));
      // The certificate fingerprint, never the passwords, may be printed.
      expect(result.out, isNot(contains('storePassword=Arabic')));
    });

    test('writes an absolute storeFile that points at the real keystore', () {
      final result = run(secrets());
      expect(result.code, 0, reason: result.out);
      final String properties =
          File('${result.outDir}/key.properties').readAsStringSync();
      final String storeFile = RegExp(r'^storeFile=(.*)$', multiLine: true)
          .firstMatch(properties)!
          .group(1)!
          .trim();
      // Gradle resolves a bare `release.jks` against the app project, which is
      // not where the file is written, so the path must be absolute.
      expect(File(storeFile).isAbsolute, isTrue);
      expect(File(storeFile).existsSync(), isTrue);
      expect(File(storeFile).lengthSync(), greaterThan(512));
      expect(properties, contains('keyAlias=Arabic-1s-id88'));
    });

    test('a missing secret stops instead of building an unsigned package', () {
      final result = run(<String, String>{
        ...secrets(),
        'KEYSTORE_STORE_PASSWORD_RAW': '',
      });
      expect(result.code, 1);
      expect(result.out, contains('KEYSTORE_STORE_PASSWORD is empty'));
      expect(result.configured, isFalse);
    });

    test('invalid base64 stops before touching Gradle', () {
      final result = run(secrets(base64Value: 'not-base64!!'));
      expect(result.code, 1);
      expect(result.out, contains('not valid base64'));
      expect(result.configured, isFalse);
    });

    test('a different keystore is rejected by its pinned digest', () {
      final result = run(<String, String>{
        ...secrets(),
        'EXPECTED_KEYSTORE_SHA256': 'f' * 64,
      });
      expect(result.code, 1);
      expect(result.out, contains('not the permanent keystore'));
      expect(result.configured, isFalse);
    });

    test('a wrong store password names itself and its shape', () {
      final result = run(secrets(storePassword: 'Arabic-1s-id89'));
      expect(result.code, 1);
      expect(result.out, contains('KEYSTORE_STORE_PASSWORD does not open'));
      // The shape shows a 14-character ASCII value without revealing it.
      expect(result.out, contains('aaaaaaaaaaaaaaaa'));
      expect(result.configured, isFalse);
    });

    test('a wrong alias lists the aliases that do exist', () {
      final result = run(secrets(alias: 'Arabic-1s-id99'));
      expect(result.code, 1);
      expect(result.out, contains('KEYSTORE_KEY_ALIAS has no entry'));
      expect(result.out, contains('Arabic-1s-id88'),
          reason: 'alias names are not secret, so they are listed');
      expect(result.configured, isFalse);
    });

    test('a wrong key password still fails after normalisation', () {
      final result = run(secrets(keyPassword: 'nope'));
      expect(result.code, 1);
      expect(result.out, contains('KEYSTORE_KEY_PASSWORD does not unlock'));
      expect(result.configured, isFalse);
    });

    test('a password pasted with a newline, NBSP or escape is recovered', () {
      // These are the four ways the value actually arrives from a browser on
      // an Arabic system: a line break, a non-breaking space, a right-to-left
      // mark, and the six literal characters `\u00a0`.
      for (final String suffix in <String>[
        '\n',
        '\u00a0',
        '\u200f',
        r'\u00a0',
      ]) {
        final result = run(secrets(storePassword: 'Arabic-1s-id88$suffix'));
        expect(result.code, 0,
            reason: 'suffix ${suffix.runes.toList()}: ${result.out}');
        expect(result.out, contains('was normalised'));
        expect(result.configured, isTrue);
      }
    });

    test('the script and both workflows use it', () {
      expect(File(script).existsSync(), isTrue);
      expect(File('tools/configure_release_signing.sh').readAsStringSync(),
          isNot(contains('debug')));
      for (final String workflow in <String>[
        '.github/workflows/ci.yml',
        '.github/workflows/release.yml',
      ]) {
        expect(File(workflow).readAsStringSync(),
            contains('tools/configure_release_signing.sh'),
            reason: '$workflow must sign through the shared script');
      }
    });
  }, skip: javaBin == null ? 'no JDK on this machine' : false);
}

String _fingerprint(String bin, String keystore) {
  final ProcessResult result = Process.runSync('keytool', <String>[
    '-list', '-v',
    '-keystore', keystore,
    '-storepass', 'Arabic-1s-id88',
    '-alias', 'Arabic-1s-id88',
  ], environment: <String, String>{
    ...Platform.environment,
    'JAVA_HOME': bin,
    'PATH': '$bin:${Platform.environment['PATH']}',
  });
  final RegExpMatch? match =
      RegExp(r'SHA256:\s*([0-9A-F:]+)').firstMatch('${result.stdout}');
  return match!
      .group(1)!
      .replaceAll(':', '')
      .toUpperCase();
}

/// Minimal SHA-256 so the test does not depend on a process for one hash.
String _sha256Hex(List<int> bytes) {
  const List<int> k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1,
    0x923f82a4, 0xab1c5ed5, 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3,
    0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174, 0xe49b69c1, 0xefbe4786,
    0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147,
    0x06ca6351, 0x14292967, 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13,
    0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85, 0xa2bfe8a1, 0xa81a664b,
    0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a,
    0x5b9cca4f, 0x682e6ff3, 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208,
    0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];
  final List<int> h = <int>[
    0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
    0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
  ];
  final List<int> message = List<int>.from(bytes)..add(0x80);
  while (message.length % 64 != 56) {
    message.add(0);
  }
  final int bits = bytes.length * 8;
  for (int shift = 56; shift >= 0; shift -= 8) {
    message.add((bits >> shift) & 0xff);
  }
  int rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & 0xffffffff;
  for (int chunk = 0; chunk < message.length; chunk += 64) {
    final List<int> w = List<int>.filled(64, 0);
    for (int i = 0; i < 16; i++) {
      w[i] = (message[chunk + i * 4] << 24) |
          (message[chunk + i * 4 + 1] << 16) |
          (message[chunk + i * 4 + 2] << 8) |
          message[chunk + i * 4 + 3];
    }
    for (int i = 16; i < 64; i++) {
      final int s0 =
          rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
      final int s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }
    int a = h[0], b = h[1], c = h[2], d = h[3];
    int e = h[4], f = h[5], g = h[6], hh = h[7];
    for (int i = 0; i < 64; i++) {
      final int s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final int ch = (e & f) ^ (~e & g);
      final int t1 = (hh + s1 + ch + k[i] + w[i]) & 0xffffffff;
      final int s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final int maj = (a & b) ^ (a & c) ^ (b & c);
      final int t2 = (s0 + maj) & 0xffffffff;
      hh = g;
      g = f;
      f = e;
      e = (d + t1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) & 0xffffffff;
    }
    h[0] = (h[0] + a) & 0xffffffff;
    h[1] = (h[1] + b) & 0xffffffff;
    h[2] = (h[2] + c) & 0xffffffff;
    h[3] = (h[3] + d) & 0xffffffff;
    h[4] = (h[4] + e) & 0xffffffff;
    h[5] = (h[5] + f) & 0xffffffff;
    h[6] = (h[6] + g) & 0xffffffff;
    h[7] = (h[7] + hh) & 0xffffffff;
  }
  return h.map((int v) => v.toRadixString(16).padLeft(8, '0')).join();
}
