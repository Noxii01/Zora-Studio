import 'dart:io';

import 'package:flutter/services.dart';

import 'picked_file_ref.dart';

const MethodChannel _channel = MethodChannel('zora/files');

/// True on Android, where Zora uses the system document picker (SAF) so camera
/// RAW files such as DNG can always be selected from any folder. The gallery
/// photo picker can hide RAW files or rename them to `.jpg`, which made phone
/// DNG photos impossible to open.
bool get useSystemFilePicker => Platform.isAndroid;

/// Opens the Android document picker and returns the selected files lazily.
/// Returns null on other platforms (and when the native channel is missing)
/// so callers fall back to `image_picker`.
Future<List<PickedFileRef>?> pickPhotoFiles({required int limit}) async {
  if (!Platform.isAndroid) return null;
  try {
    final raw = await _channel.invokeMethod<List<dynamic>>('pickFiles', {
      'limit': limit,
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
