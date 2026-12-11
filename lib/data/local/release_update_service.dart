/// Answers «هل توجد نسخة أحدث من التطبيق؟» against the repository's published
/// GitHub releases, and downloads the package the device needs.
///
/// The app stays fully usable offline: every call here is best-effort, has a
/// short timeout, and a failure is reported as "could not check" — never as
/// "up to date". Nothing is downloaded or installed without the teacher
/// tapping the download button.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../domain/models/app_release.dart';

/// Raised for any failed update operation; [message] is user-facing Arabic.
class UpdateException implements Exception {
  const UpdateException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => 'UpdateException($message)';
}

/// Where the update check and the download get their bytes.
///
/// Split from the HTTP details so tests replace it with a fake and no test
/// ever touches the network.
abstract class ReleaseSource {
  /// The raw `GET /releases/latest` payload, or null when the repository has
  /// no published release yet.
  Future<Map<String, dynamic>?> fetchLatestRelease();

  /// Streams [url] into a new file inside `getTemporaryDirectory()` and
  /// returns it. [onProgress] receives `(received, total)` where [total] is
  /// the `Content-Length`, or `0` when the server does not send one.
  Future<File> download(
    String url, {
    required String fileName,
    required void Function(int received, int total) onProgress,
  });
}

/// The production [ReleaseSource]: GitHub over HTTPS.
class HttpReleaseSource implements ReleaseSource {
  HttpReleaseSource({
    this.timeout = const Duration(seconds: 15),
    this.clientFactory,
  });

  /// Applies to the check and to each download connection.
  final Duration timeout;

  /// Overridable for tests; defaults to a fresh [HttpClient].
  final HttpClient Function()? clientFactory;

  static const Map<String, String> _headers = <String, String>{
    'Accept': 'application/vnd.github+json',
    'User-Agent': 'bayan-app-updater',
  };

  HttpClient _client() {
    final HttpClient client = clientFactory?.call() ?? HttpClient();
    client.connectionTimeout = timeout;
    return client;
  }

  @override
  Future<Map<String, dynamic>?> fetchLatestRelease() async {
    final HttpClient client = _client();
    try {
      final HttpClientRequest request =
          await client.getUrl(Uri.parse(UpdateEndpoints.latestReleaseUrl));
      _headers.forEach(request.headers.set);
      final HttpClientResponse response =
          await request.close().timeout(timeout);
      if (response.statusCode == HttpStatus.notFound) {
        // The repository exists but nothing has been published yet.
        return null;
      }
      if (response.statusCode != HttpStatus.ok) {
        throw UpdateException(
          'خدمة التحديث ردّت بحالة ${response.statusCode}.',
          statusCode: response.statusCode,
        );
      }
      final String body =
          await response.transform(utf8.decoder).join().timeout(timeout);
      final Object? decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const UpdateException('صيغة ردّ خدمة التحديث غير معروفة.');
      }
      return decoded;
    } on UpdateException {
      rethrow;
    } on TimeoutException {
      throw const UpdateException('انتهت مهلة الاتصال بخدمة التحديث.');
    } on SocketException {
      throw const UpdateException(
        'لا يوجد اتصال بالإنترنت، أو تعذّر الوصول إلى خدمة التحديث.',
      );
    } on FormatException {
      throw const UpdateException('تعذّر قراءة ردّ خدمة التحديث.');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<File> download(
    String url, {
    required String fileName,
    required void Function(int received, int total) onProgress,
  }) async {
    final HttpClient client = _client();
    try {
      final HttpClientRequest request =
          await client.getUrl(Uri.parse(url)).timeout(timeout);
      for (final MapEntry<String, String> entry in _headers.entries) {
        // GitHub redirects an asset link to storage; keep the Accept small.
        if (entry.key == 'Accept') continue;
        request.headers.set(entry.key, entry.value);
      }
      request.followRedirects = true;
      final HttpClientResponse response =
          await request.close().timeout(timeout);
      if (response.statusCode != HttpStatus.ok) {
        throw UpdateException(
          'تعذّر تنزيل الحزمة (حالة ${response.statusCode}).',
          statusCode: response.statusCode,
        );
      }

      final Directory directory = await getTemporaryDirectory();
      final File target = File('${directory.path}/$fileName');
      if (await target.exists()) {
        await target.delete();
      }

      final int total = response.contentLength;
      int received = 0;
      final IOSink sink = target.openWrite();
      try {
        await for (final List<int> chunk
            in response.timeout(timeout)) {
          sink.add(chunk);
          received += chunk.length;
          onProgress(received, total);
        }
        await sink.flush();
        await sink.close();
      } catch (_) {
        // Never leave a partial package behind: the next attempt would
        // otherwise hand a truncated APK to the installer.
        await _deleteQuietly(target);
        rethrow;
      }
      if (received == 0) {
        await _deleteQuietly(target);
        throw const UpdateException('نُزّلت حزمة فارغة.');
      }
      return target;
    } on UpdateException {
      rethrow;
    } on TimeoutException {
      throw const UpdateException('انتهى وقت تنزيل الحزمة.');
    } on SocketException {
      throw const UpdateException('انقطع الاتصال أثناء تنزيل الحزمة.');
    } on FileSystemException catch (error) {
      throw UpdateException('تعذّر حفظ الحزمة: ${error.message}');
    } finally {
      client.close(force: true);
    }
  }
}

/// Deletes [file] without letting a race (it is already gone) mask the error
/// that caused the deletion.
Future<void> _deleteQuietly(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } on FileSystemException catch (error) {
    debugPrint('[update] could not remove ${file.path}: ${error.message}');
  }
}

/// The fixed public endpoints the update layer talks to.
abstract final class UpdateEndpoints {
  /// The newest published release (GitHub omits drafts and prereleases).
  static const String latestReleaseUrl =
      'https://api.github.com/repos/techtouchAI/Arabic-1s/releases/latest';
}

/// The installed version and platform, as the release source sees them.
///
/// Kept next to the source so a test can describe "a Windows build at
/// 1.0.1+2" without depending on the constants compiled into `AppInfo`.
class InstalledBuild {
  const InstalledBuild({
    required this.version,
    required this.isAndroid,
  });

  /// The installed `X.Y.Z+N`.
  final AppReleaseVersion version;

  /// Android (APK in-app update) or a desktop package (the release page).
  final bool isAndroid;
}

/// Reads the newest release and decides whether it is newer than the
/// installed build.
class ReleaseUpdateService {
  ReleaseUpdateService({
    required this.source,
    required this.installed,
    @visibleForTesting void Function(String message)? log,
  })  : _log = log ?? _defaultLog;

  final ReleaseSource source;
  final InstalledBuild installed;

  /// Diagnostic sink; `debugPrint` in the app, a list in tests.
  final void Function(String message) _log;

  static void _defaultLog(String message) => debugPrint('[update] $message');

  /// The newest release, or null when the repository has published none.
  ///
  /// Throws [UpdateException] when the release cannot be read; the caller
  /// shows «تعذّر التحقق» rather than claiming the app is up to date.
  Future<AppRelease?> latestRelease() async {
    final Map<String, dynamic>? json = await source.fetchLatestRelease();
    if (json == null) return null;
    final AppRelease? release = AppRelease.fromGitHubJson(json);
    if (release == null) {
      // A release whose tag is not X.Y.Z (e.g. a docs tag) cannot be compared.
      _log('ignoring a release without a comparable version');
    }
    return release;
  }

  /// True when [release] is strictly newer than the installed build.
  ///
  /// The build number is the last key: Android only accepts a package whose
  /// `versionCode` is greater, so the same `X.Y.Z` with a bigger `+N` is a
  /// real update.
  bool isNewer(AppRelease release) => release.version > installed.version;

  /// The asset this platform installs, or null when the release has none.
  String? downloadUrlFor(AppRelease release) =>
      release.downloadUrl(android: installed.isAndroid);

  /// The candidate file name of [release] on this platform.
  String packageFileName(AppRelease release) => installed.isAndroid
      ? 'bayan-android-${release.version.version}.apk'
      : 'bayan-windows-${release.version.version}-x64.zip';
}
