/// The shape of a published GitHub release as the in-app update check needs
/// it: the version it carries, its release notes, and the download links of
/// the Android/Windows packages.
///
/// Pure data plus the version comparison — no networking lives here, so the
/// rules are testable without a store or a socket. The release is fetched by
/// `data/local/release_update_service.dart` and evaluated by
/// `presentation/state/update_controller.dart`.
library;

/// A dotted version (`X.Y.Z`) with the Android build number (`+N`).
///
/// Android refuses an APK whose `versionCode` is not greater than the
/// installed one, so the build number participates in the comparison and a
/// re-published release with the same `X.Y.Z` still counts as an update.
class AppReleaseVersion implements Comparable<AppReleaseVersion> {
  const AppReleaseVersion({
    required this.major,
    required this.minor,
    required this.patch,
    this.build = 0,
  });

  final int major;
  final int minor;
  final int patch;
  final int build;

  /// `X.Y.Z` — the human-facing part.
  String get version => '$major.$minor.$patch';

  /// `X.Y.Z+N` — the same notation `flutter build` prints.
  String get fullVersion => build > 0 ? '$version+$build' : version;

  static final RegExp _pattern =
      RegExp(r'(\d+)\.(\d+)\.(\d+)(?:\+(\d+))?');

  /// Parses `1.0.1`, `1.0.1+2`, `v1.0.1`, or `bayan-v1.0.1+7`.
  ///
  /// Returns null for anything without a `X.Y.Z` core (a tag such as
  /// `nightly` is not a release version and must be ignored rather than
  /// compared as zero).
  static AppReleaseVersion? tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final RegExpMatch? match = _pattern.firstMatch(raw);
    if (match == null) return null;
    return AppReleaseVersion(
      major: int.parse(match.group(1)!),
      minor: int.parse(match.group(2)!),
      patch: int.parse(match.group(3)!),
      build: int.tryParse(match.group(4) ?? '') ?? 0,
    );
  }

  @override
  int compareTo(AppReleaseVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    return build.compareTo(other.build);
  }

  bool operator >(AppReleaseVersion other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) =>
      other is AppReleaseVersion &&
      other.major == major &&
      other.minor == minor &&
      other.patch == patch &&
      other.build == build;

  @override
  int get hashCode => Object.hash(major, minor, patch, build);

  @override
  String toString() => fullVersion;
}

/// One entry of the GitHub releases API, reduced to what the app uses.
class AppRelease {
  const AppRelease({
    required this.tag,
    required this.version,
    required this.title,
    required this.notes,
    required this.pageUrl,
    this.androidUrl,
    this.windowsUrl,
    this.publishedAt,
  });

  /// Release tag, e.g. `bayan-v1.0.2`.
  final String tag;

  final AppReleaseVersion version;

  /// Release title as published; falls back to [tag] when GitHub has none.
  final String title;

  /// Release notes (markdown), shown as plain text in the dialog.
  final String notes;

  /// The release page the API reports. It is parsed and kept for diagnostics
  /// only: no screen ever shows or opens it, so the app never redirects the
  /// user to the project's source or downloads page.
  final String pageUrl;

  /// Direct APK asset link, when the release carries one.
  final String? androidUrl;

  /// Direct Windows `.zip` asset link, when the release carries one.
  final String? windowsUrl;

  /// ISO-8601 publication timestamp, when GitHub reports one.
  final String? publishedAt;

  /// `X.Y.Z+N` of this release.
  String get fullVersion => version.fullVersion;

  /// The download link for [android] builds, or null when the release has no
  /// APK. When null the app tells the user to retry later instead of sending
  /// them to an external page.
  String? downloadUrl({required bool android}) =>
      android ? androidUrl : windowsUrl;

  static final RegExp _buildInNotes =
      RegExp(r'versionCode\D{0,16}?(\d+)', caseSensitive: false);

  /// Parses one object of `GET /repos/{owner}/{repo}/releases/latest`.
  ///
  /// Returns null when the payload is not a release the app can compare —
  /// e.g. a tag that is not a `X.Y.Z` version. Assets that are not an APK
  /// (Android) or a `.zip` (Windows) are ignored.
  static AppRelease? fromGitHubJson(Map<String, dynamic> json) {
    final Object? rawTag = json['tag_name'];
    if (rawTag is! String) return null;
    final AppReleaseVersion? version = AppReleaseVersion.tryParse(rawTag);
    if (version == null) return null;

    final String tag = rawTag;
    final Object? rawBody = json['body'];
    final String notes = rawBody is String ? rawBody : '';
    final Object? rawName = json['name'];
    final String title =
        rawName is String && rawName.trim().isNotEmpty ? rawName.trim() : tag;

    // The published release body states its `versionCode`; it is the number
    // Android compares, so prefer it over the (build-less) tag.
    final int build = _buildFromNotes(notes) ?? version.build;

    String? androidUrl;
    String? windowsUrl;
    final Object? rawAssets = json['assets'];
    if (rawAssets is List) {
      for (final Object? entry in rawAssets) {
        if (entry is! Map<String, dynamic>) continue;
        final Object? name = entry['name'];
        final Object? url = entry['browser_download_url'];
        if (name is! String || url is! String || url.isEmpty) continue;
        final String lower = name.toLowerCase();
        if (lower.endsWith('.apk')) {
          // Prefer the versioned package over the rolling `bayan-android.apk`.
          if (androidUrl == null || lower.contains(version.version)) {
            androidUrl = url;
          }
        } else if (lower.endsWith('.zip') && lower.contains('windows')) {
          windowsUrl ??= url;
        }
      }
    }

    final Object? rawPage = json['html_url'];
    return AppRelease(
      tag: tag,
      version: AppReleaseVersion(
        major: version.major,
        minor: version.minor,
        patch: version.patch,
        // Keep the tag's own build unless the notes state one.
        build: build,
      ),
      title: title,
      notes: notes,
      pageUrl: rawPage is String ? rawPage : '',
      androidUrl: androidUrl,
      windowsUrl: windowsUrl,
      publishedAt: json['published_at'] is String
          ? json['published_at'] as String
          : null,
    );
  }

  static int? _buildFromNotes(String notes) {
    final RegExpMatch? match = _buildInNotes.firstMatch(notes);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  @override
  String toString() => 'AppRelease($tag, $fullVersion)';
}
