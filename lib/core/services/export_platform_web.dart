import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

/// Web implementation: triggers a direct browser file download so exported
/// JPEGs / PNGs save cleanly in mobile Safari.
void _download(Uint8List bytes, String filename, String mime) {
  final blob = web.Blob(
    <JSAny>[bytes.toJS].toJS,
    web.BlobPropertyBag(type: mime),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.HTMLAnchorElement()
    ..href = url
    ..download = filename
    ..style.display = 'none';
  web.document.body?.appendChild(anchor);
  anchor.click();
  anchor.remove();
  // Revoke on the next tick so Safari has time to start the download.
  Future<void>.delayed(const Duration(seconds: 4), () => web.URL.revokeObjectURL(url));
}

Future<String> platformSaveBytes(
    Uint8List bytes, String filename, String mime, bool toGallery) async {
  _download(bytes, filename, mime);
  return 'Downloaded: $filename';
}

Future<String> platformShareBytes(
    Uint8List bytes, String filename, String mime, String? text) async {
  _download(bytes, filename, mime);
  return 'Downloaded: $filename';
}
