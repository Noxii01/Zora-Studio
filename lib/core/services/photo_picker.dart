import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import 'photo_data.dart';
import 'photo_library.dart';
import 'picked_file_ref.dart';
import 'raw_decoder.dart';
import 'raw_file_picker_io.dart' if (dart.library.js_interop) 'raw_file_picker_web.dart' as raw_pick;

/// Photos picked for the desktop workspace / "New project" dialog, plus the
/// names of any camera RAW files that carried no embedded preview.
class PickedPhotos {
  final List<PhotoData> photos;
  final List<String> failedRaw;
  const PickedPhotos({this.photos = const [], this.failedRaw = const []});
}

/// True on Android where Zora shows a separate "RAW / DNG…" file-browser
/// action next to the normal gallery picker.
bool get canBrowseRawFiles => raw_pick.canBrowseRawFiles;

/// Gives a RAW file picked under a wrong extension (gallery pickers sometimes
/// rename DNGs to `.jpg`) its real RAW extension for display in My Photos.
String _rawNameFor(String name, String format) {
  final dot = name.lastIndexOf('.');
  final base = dot > 0 ? name.substring(0, dot) : name;
  return '$base.${format.toLowerCase()}';
}

/// Pick one photo from the device gallery / camera roll (works on Web too).
/// Every imported photo is automatically saved to the in-app library so it
/// can be reused in any other tool without uploading it again.
Future<PhotoData?> pickSinglePhoto({bool camera = false, bool saveToLibrary = true}) async {
  try {
    final picker = ImagePicker();
    // No maxWidth / imageQuality here: native resizing cannot decode a RAW
    // file and would fail or drop DNG photos coming from the gallery.
    final x = await picker.pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
    );
    if (x == null) return null;
    var bytes = await x.readAsBytes();
    if (bytes.isEmpty) return null;
    var name = x.name.isEmpty ? 'Photo.jpg' : x.name;
    RawInfo? raw;
    final rawByName = isRawFileName(name);
    if (rawByName || looksLikeRawBytes(bytes)) {
      try {
        final preview = extractRawPreview(bytes, name: name);
        bytes = preview.jpeg;
        raw = preview.info;
        if (!rawByName) name = _rawNameFor(name, preview.info.format);
      } catch (_) {
        if (rawByName) return null;
      }
    }
    if (saveToLibrary) {
      try {
        await PhotoLibrary.instance.addBytes(bytes, name: name, kind: 'import', raw: raw);
      } catch (_) {}
    }
    return PhotoData(bytes: bytes, name: name, raw: raw);
  } catch (_) {
    return null;
  }
}

/// Pick full-resolution originals (no downscaling or recompression) for the
/// desktop workspace. JPEG/PNG/WebP load directly; camera RAW files (CR2, CR3,
/// NEF, ARW, DNG, RAF, ORF, RW2, PEF, …) are opened from their embedded
/// camera preview (JPEG, or the uncompressed RGB preview of phone DNGs).
/// Each file is filed in My Photos automatically.
Future<List<PhotoData>> pickOriginalPhotos({int limit = 30}) async {
  final picked = await pickOriginalPhotosDetailed(limit: limit);
  return picked.photos;
}

/// Same as [pickOriginalPhotos] but also reports RAW files that could not be
/// opened (no embedded preview), so the UI can tell the user which ones.
Future<PickedPhotos> pickOriginalPhotosDetailed({int limit = 30}) async {
  // Web / Electron: the browser file dialog accepts RAW extensions too.
  if (raw_pick.useFileDialogForAllImports) {
    List<PickedFileRef>? refs;
    try {
      refs = await raw_pick.pickPhotoFiles(limit: limit);
    } catch (_) {
      refs = null;
    }
    if (refs == null) return const PickedPhotos();
    return _ingestFiles(refs, limit: limit);
  }
  // Android, iOS and desktop: the normal device gallery / photo picker. No
  // maxWidth / imageQuality here, so RAW/DNG files are not recompressed or
  // rejected by a native resize step.
  try {
    final files = await ImagePicker().pickMultiImage();
    final wrapped = <PickedFileRef>[
      for (final f in files.take(limit))
        PickedFileRef(
          name: f.name.isEmpty ? 'Photo.jpg' : f.name,
          readBytes: f.readAsBytes,
        ),
    ];
    return await _ingestFiles(wrapped, limit: limit);
  } catch (_) {
    return const PickedPhotos();
  }
}

/// Opens the explicit Android RAW / DNG file browser (not the gallery) and
/// imports the selected RAW files. Used by the "RAW / DNG…" action so phone RAW
/// photos can always be selected even when a gallery picker would hide them.
Future<PickedPhotos> pickRawPhotosDetailed({int limit = 24}) async {
  List<PickedFileRef>? refs;
  try {
    refs = await raw_pick.pickRawPhotoFiles(limit: limit);
  } catch (_) {
    refs = null;
  }
  if (refs == null) return const PickedPhotos();
  return _ingestFiles(refs, limit: limit);
}

/// Picks one RAW / DNG file through the Android file browser.
Future<PhotoData?> pickSingleRawPhoto({bool saveToLibrary = true}) async {
  List<PickedFileRef>? refs;
  try {
    refs = await raw_pick.pickRawPhotoFiles(limit: 1);
  } catch (_) {
    refs = null;
  }
  if (refs == null || refs.isEmpty) return null;
  final picked = await _ingestFiles(refs, limit: 1, saveToLibrary: saveToLibrary);
  return picked.photos.isEmpty ? null : picked.photos.first;
}

Future<PickedPhotos> _ingestFiles(
  List<PickedFileRef> refs, {
  required int limit,
  bool saveToLibrary = true,
}) async {
  final photos = <PhotoData>[];
  final failedRaw = <String>[];
  for (final ref in refs.take(limit)) {
    Uint8List bytes;
    try {
      bytes = await ref.readBytes();
    } catch (_) {
      continue;
    }
    if (bytes.isEmpty) continue;
    final originalName = ref.name.isEmpty ? 'Photo.jpg' : ref.name;
    var name = originalName;
    var outBytes = bytes;
    RawInfo? raw;
    final rawByName = isRawFileName(name);
    if (rawByName || looksLikeRawBytes(bytes)) {
      try {
        final preview = extractRawPreview(bytes, name: name);
        outBytes = preview.jpeg;
        raw = preview.info;
        if (!rawByName) name = _rawNameFor(name, preview.info.format);
      } catch (_) {
        if (rawByName) {
          failedRaw.add(originalName);
          continue;
        }
        // Not actually a RAW container: fall through and treat as a normal image.
      }
    }
    if (saveToLibrary) {
      try {
        await PhotoLibrary.instance.addBytes(outBytes, name: name, kind: 'import', raw: raw);
      } catch (_) {}
    }
    photos.add(PhotoData(bytes: outBytes, name: name, raw: raw));
  }
  return PickedPhotos(photos: photos, failedRaw: failedRaw);
}

/// Pick multiple photos (up to [limit]); each one is saved to the library.
Future<List<PhotoData>> pickMultiplePhotos({int limit = 20}) async {
  try {
    final picker = ImagePicker();
    // Keep the full quality original (no native resizing, which fails on RAW).
    final files = await picker.pickMultiImage();
    final out = <PhotoData>[];
    for (final f in files.take(limit)) {
      var bytes = await f.readAsBytes();
      if (bytes.isEmpty) continue;
      var name = f.name.isEmpty ? 'Photo.jpg' : f.name;
      RawInfo? raw;
      final rawByName = isRawFileName(name);
      if (rawByName || looksLikeRawBytes(bytes)) {
        try {
          final preview = extractRawPreview(bytes, name: name);
          bytes = preview.jpeg;
          raw = preview.info;
          if (!rawByName) name = _rawNameFor(name, preview.info.format);
        } catch (_) {
          if (rawByName) continue;
        }
      }
      try {
        await PhotoLibrary.instance.addBytes(bytes, name: name, kind: 'import', raw: raw);
      } catch (_) {}
      out.add(PhotoData(bytes: bytes, name: name, raw: raw));
    }
    return out;
  } catch (_) {
    return const [];
  }
}
