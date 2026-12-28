import 'dart:typed_data';

import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';

/// IO implementation: saves images to the device Photos / Gallery via `gal`
/// and falls back to the native share sheet via `share_plus`.
Future<String> platformSaveBytes(
    Uint8List bytes, String filename, String mime, bool toGallery) async {
  if (toGallery && mime.startsWith('image/')) {
    try {
      final name = filename.replaceAll(RegExp(r'\.[a-zA-Z0-9]+$'), '');
      await Gal.putImageBytes(bytes, name: name, album: 'Zora');
      return 'Saved to Photos: $filename';
    } catch (_) {
      // Fall through to share sheet when gallery permission is unavailable.
    }
  }
  return platformShareBytes(bytes, filename, mime, null);
}

Future<String> platformShareBytes(
    Uint8List bytes, String filename, String mime, String? text) async {
  try {
    await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(bytes, name: filename, mimeType: mime)],
      text: text,
    ));
    return 'Shared: $filename';
  } catch (e) {
    return 'Export failed: $e';
  }
}
