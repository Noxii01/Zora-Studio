import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'export_platform_io.dart' if (dart.library.js_interop) 'export_platform_web.dart'
    as platform;
import 'photo_library.dart';

/// Unified export API. On Web every export becomes a browser download; on
/// iOS/Android images are written to Photos with a native share fallback.
/// Every exported image is also auto-saved into the in-app library so it can
/// be reused in other tools without exporting or uploading it again.
class ExportService {
  ExportService._();

  static Future<void> _remember(Uint8List bytes, String filename) async {
    try {
      await PhotoLibrary.instance.addBytes(bytes, name: filename, kind: 'export');
    } catch (_) {}
  }

  static Future<String> saveBytes(
    Uint8List bytes, {
    required String filename,
    String mime = 'image/png',
    bool toGallery = true,
  }) async {
    await _remember(bytes, filename);
    return platform.platformSaveBytes(bytes, filename, mime, toGallery);
  }

  static Future<String> shareBytes(
    Uint8List bytes, {
    required String filename,
    String mime = 'image/png',
    String? text,
  }) async {
    await _remember(bytes, filename);
    return platform.platformShareBytes(bytes, filename, mime, text);
  }

  /// Capture the widget under [key] as PNG bytes at a pixel ratio that yields
  /// roughly [targetLongEdge] pixels on the longest side (up to 4K = 3840).
  static Future<Uint8List?> capture(
    GlobalKey key, {
    int targetLongEdge = 2560,
    double minRatio = 1.0,
    double maxRatio = 10.0,
  }) async {
    final ctx = key.currentContext;
    if (ctx == null) return null;
    final ro = ctx.findRenderObject();
    if (ro is! RenderRepaintBoundary) return null;
    try {
      final logicalLong = ro.size.longestSide;
      final ratio =
          (targetLongEdge / (logicalLong <= 0 ? 1 : logicalLong)).clamp(minRatio, maxRatio).toDouble();
      final image = await ro.toImage(pixelRatio: ratio);
      final bd = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return bd?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  /// Capture and immediately save/share. Returns a user-facing status message.
  static Future<String> captureAndSave(
    GlobalKey key, {
    required String filename,
    int targetLongEdge = 2560,
    String mime = 'image/png',
    bool toGallery = true,
    bool share = false,
  }) async {
    final bytes = await capture(key, targetLongEdge: targetLongEdge);
    if (bytes == null) return 'Nothing to capture yet';
    if (share) {
      return shareBytes(bytes, filename: filename, mime: mime);
    }
    return saveBytes(bytes, filename: filename, mime: mime, toGallery: toGallery);
  }

  /// Export pre-rendered bytes (e.g. tiles produced with package:image).
  static Future<String> saveEncoded(
    Uint8List bytes, {
    required String filename,
    String mime = 'image/png',
  }) {
    return saveBytes(bytes, filename: filename, mime: mime, toGallery: true);
  }
}
