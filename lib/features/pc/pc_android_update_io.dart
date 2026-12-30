import 'dart:async';
import 'dart:convert';
import 'dart:io' show HandshakeException, HttpClient, HttpException, Platform, SocketException;

import 'package:flutter/services.dart' show MethodChannel;

import 'pc_android_update_models.dart';

const MethodChannel _updaterChannel = MethodChannel('zora/updater');

/// True only in the Android build of Zora Studio. On Windows the desktop
/// Electron updater (`pc_updates.dart`) stays in charge.
bool pcAndroidUpdaterSupported() => Platform.isAndroid;

/// Asks the public GitHub Releases API for the newest release and picks its
/// Android APK asset. Throws [PcAndroidUpdateException] with a short code.
Future<PcAndroidRelease> pcAndroidFetchLatestRelease() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final req = await client.getUrl(
      Uri.parse('https://api.github.com/repos/Noxii01/Zora-Studio/releases/latest'),
    );
    req.headers.set('Accept', 'application/vnd.github+json');
    req.headers.set('User-Agent', 'Zora-Studio-Android');
    final res = await req.close().timeout(const Duration(seconds: 20));
    final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 20));
    if (res.statusCode == 404) throw const PcAndroidUpdateException('not-found');
    if (res.statusCode != 200) throw const PcAndroidUpdateException('network');
    final json = jsonDecode(body);
    if (json is! Map<String, dynamic>) throw const PcAndroidUpdateException('unknown');
    final tag = (json['tag_name'] ?? '').toString().trim();
    if (tag.isEmpty) throw const PcAndroidUpdateException('not-found');
    final version = tag.replaceFirst(RegExp(r'^[vV]'), '');
    final pageUrl = (json['html_url'] ?? 'https://github.com/Noxii01/Zora-Studio/releases/latest').toString();
    final notes = (json['body'] ?? '').toString();

    // Prefer the APK named after this release, otherwise the first .apk asset.
    final wanted = 'zora-studio-android-$version.apk'.toLowerCase();
    String? apkUrl;
    final assets = json['assets'];
    if (assets is List) {
      for (final a in assets) {
        if (a is! Map) continue;
        final name = (a['name'] ?? '').toString();
        final url = (a['browser_download_url'] ?? '').toString();
        if (url.isEmpty) continue;
        if (name.toLowerCase() == wanted) {
          apkUrl = url;
          break;
        }
        if (apkUrl == null && name.toLowerCase().endsWith('.apk')) apkUrl = url;
      }
    }
    return PcAndroidRelease(
      version: version,
      notes: notes,
      downloadUrl: apkUrl ?? pageUrl,
      pageUrl: pageUrl,
    );
  } on PcAndroidUpdateException {
    rethrow;
  } on SocketException {
    throw const PcAndroidUpdateException('network');
  } on TimeoutException {
    throw const PcAndroidUpdateException('network');
  } on HandshakeException {
    throw const PcAndroidUpdateException('network');
  } on HttpException {
    throw const PcAndroidUpdateException('network');
  } catch (_) {
    throw const PcAndroidUpdateException('unknown');
  } finally {
    client.close(force: true);
  }
}

/// Opens [url] in the device browser through the `zora/updater` channel
/// implemented in `MainActivity.kt`. Returns false if no browser could handle it.
Future<bool> pcAndroidOpenUrl(String url) async {
  if (url.isEmpty) return false;
  try {
    final ok = await _updaterChannel.invokeMethod<bool>('openUrl', url);
    return ok == true;
  } catch (_) {
    return false;
  }
}
