/// Data returned by the GitHub Releases API for the latest Android build.
class PcAndroidRelease {
  /// Release version without a leading `v`, e.g. `1.1.6`.
  final String version;

  /// Release body (Markdown), shown as plain text in the "What's new" dialogs.
  final String notes;

  /// Direct download URL of the Android APK asset (falls back to [pageUrl]).
  final String downloadUrl;

  /// HTML page of the GitHub release.
  final String pageUrl;

  const PcAndroidRelease({
    required this.version,
    required this.notes,
    required this.downloadUrl,
    required this.pageUrl,
  });
}

/// Thrown by the Android fetcher with a short code understood by
/// `pcUpdateErrorText`: `network` | `not-found` | `unknown`.
class PcAndroidUpdateException implements Exception {
  final String code;

  const PcAndroidUpdateException(this.code);

  @override
  String toString() => 'PcAndroidUpdateException($code)';
}
