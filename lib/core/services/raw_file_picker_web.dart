import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'picked_file_ref.dart';
import 'raw_decoder.dart';

/// Web / Electron already opens the browser file dialog with a RAW-aware
/// accept list for multi-select imports, so no separate RAW button is needed.
const bool canBrowseRawFiles = false;

/// The Web / Electron build uses the browser file dialog for multi-select
/// imports; single-photo buttons keep using `image_picker`.
const bool useFileDialogForAllImports = true;

/// No separate RAW picker on Web: [pickPhotoFiles] already accepts RAW.
Future<List<PickedFileRef>?> pickRawPhotoFiles({required int limit}) async => null;

/// Opens the native file dialog on Web / Electron desktop with an `accept`
/// list that also includes camera RAW extensions (CR2, CR3, NEF, ARW, DNG,
/// RAF, ORF, RW2, PEF, …). `image_picker` on Web only offers `image/*`, so
/// RAW files would be greyed out there.
///
/// Returns null when the dialog was cancelled or closed without a selection.
Future<List<PickedFileRef>?> pickPhotoFiles({required int limit}) {
  final completer = Completer<List<PickedFileRef>?>();
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..accept = kPhotoImportAccept
    ..multiple = true
    ..style.display = 'none';

  void finish(List<PickedFileRef>? result) {
    if (completer.isCompleted) return;
    try {
      input.remove();
    } catch (_) {}
    completer.complete(result);
  }

  input.onchange = ((web.Event _) {
    final files = input.files;
    if (files == null || files.length == 0) {
      finish(null);
      return;
    }
    final out = <PickedFileRef>[];
    for (var i = 0; i < files.length && out.length < limit; i++) {
      final f = files.item(i);
      if (f == null) continue;
      final name = f.name;
      out.add(PickedFileRef(name: name, readBytes: () => _readBytes(f)));
    }
    finish(out);
  }).toJS;
  input.oncancel = ((web.Event _) => finish(null)).toJS;

  try {
    web.document.body?.appendChild(input);
    input.click();
  } catch (_) {
    finish(null);
  }
  return completer.future;
}

Future<Uint8List> _readBytes(web.File file) async {
  final buffer = await file.arrayBuffer().toDart;
  return buffer.toDart.asUint8List();
}
