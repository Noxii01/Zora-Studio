import 'dart:io';

import 'package:flutter/services.dart';

import 'picked_file_ref.dart';

const MethodChannel _channel = MethodChannel('zora/files');

/// True on Android, where Zora offers a separate RAW / DNG file browser for
/// camera RAW files. The normal photo buttons keep opening the device gallery.
bool get canBrowseRawFiles => Platform.isAndroid;

/// True when the platform has no native gallery picker and every import goes
/// through the custom browser file input (Web / Electron desktop).
const bool useFileDialogForAllImports = false;

/// Opens the Android system file browser for RAW / DNG files. This is an
/// explicit extra action next to the normal gallery picker, so photos still
/// open in the familiar gallery while RAW files can always be selected from any
/// folder (including files the gallery picker hides).
///
/// Returns null on other platforms (and when the native channel is missing).
Future<List<PickedFileRef>?> pickRawPhotoFiles({required int limit}) async {
  if (!Platform.isAndroid) return null;
  try {
    final raw = await _channel.invokeMethod<List<dynamic>>('pickFiles', {
      'limit': limit,
      'rawOnly': true,
    });
    if (raw == null) return null;
    final out = <PickedFileRef>[];
    for (final item in raw.take(limit)) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final token = map['token'] as String?;
      final name = (map['name'] as String?)?.trim();
      if (token == null || name == null || name.isEmpty) continue;
      out.add(
        PickedFileRef(
          name: name,
          readBytes: () async {
            final path = await _channel.invokeMethod<String>('readFile', {
              'token': token,
            });
            if (path == null || path.isEmpty) return Uint8List(0);
            return File(path).readAsBytes();
          },
        ),
      );
    }
    return out;
  } on MissingPluginException {
    return null;
  } on PlatformException {
    return null;
  } catch (_) {
    return null;
  }
}

/// Kept for callers that need the generic file-browser entry point.
Future<List<PickedFileRef>?> pickPhotoFiles({required int limit}) =>
    pickRawPhotoFiles(limit: limit);
