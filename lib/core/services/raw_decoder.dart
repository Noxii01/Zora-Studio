import 'dart:typed_data';

/// Pure-Dart RAW helper for Zora Studio.
///
/// Zora is a fully offline, pure-Dart app (no native RAW libraries, no
/// LibRaw, no server), so a RAW file is developed from the large JPEG preview
/// that every camera writes inside its RAW container (CR2/CR3, NEF, ARW, DNG,
/// RAF, ORF, RW2, PEF, …). This file finds the largest valid embedded JPEG,
/// copies it out and reads the basic shooting data (camera, ISO, shutter,
/// aperture, lens) from its EXIF block so the workspace can show a RAW badge
/// and a camera-info chip.

/// Lower-case RAW extensions (without the dot) recognised by the picker.
const Set<String> kRawExtensions = {
  '3fr', 'arw', 'bay', 'cap', 'cr2', 'cr3', 'crw', 'dcr', 'dcs', 'dng', 'drf',
  'eip', 'erf', 'fff', 'iiq', 'kdc', 'mef', 'mos', 'mrw', 'nef', 'nrw', 'orf',
  'pef', 'raf', 'raw', 'rw2', 'rwl', 'rwz', 'sr2', 'srf', 'x3f',
};

/// File extensions offered in the import dialog's `accept` list, including RAW.
const String kPhotoImportAccept = 'image/*,'
    '.jpg,.jpeg,.png,.webp,.bmp,.gif,.tif,.tiff,.avif,.heic,.heif,'
    '.3fr,.arw,.cr2,.cr3,.crw,.dcr,.dng,.erf,.iiq,.kdc,.mef,.mos,.mrw,.nef,.nrw,'
    '.orf,.pef,.raf,.raw,.rw2,.rwl,.sr2,.srf,.x3f';

/// True when [name] has a camera-RAW file extension.
bool isRawFileName(String name) {
  final dot = name.lastIndexOf('.');
  if (dot < 0 || dot == name.length - 1) return false;
  return kRawExtensions.contains(name.substring(dot + 1).toLowerCase());
}

String _ascii(Uint8List b, int start, int length) {
  final end = start + length;
  if (start < 0 || end > b.length) return '';
  final codes = <int>[];
  for (var i = start; i < end; i++) {
    if (b[i] == 0) break;
    codes.add(b[i]);
  }
  return String.fromCharCodes(codes).trim();
}

/// Human format label for a RAW file (e.g. `CR3`, `NEF`, `ARW`, `RAF`).
String rawFormatOf(String name, Uint8List bytes) {
  final dot = name.lastIndexOf('.');
  if (dot >= 0 && dot < name.length - 1) {
    final ext = name.substring(dot + 1).toUpperCase();
    if (kRawExtensions.contains(ext.toLowerCase())) return ext;
  }
  if (bytes.length >= 16) {
    if (_ascii(bytes, 0, 8) == 'FUJIFILM') return 'RAF';
    if (_ascii(bytes, 4, 4) == 'ftyp' && _ascii(bytes, 8, 3).toLowerCase() == 'crx') return 'CR3';
    final head = _ascii(bytes, 0, 2);
    final leTiff = head == 'II' && bytes[2] == 0x2A && bytes[3] == 0x00;
    final beTiff = head == 'MM' && bytes[2] == 0x00 && bytes[3] == 0x2A;
    if (leTiff || beTiff) return 'RAW';
  }
  return 'RAW';
}

/// Basic shooting information read from a RAW preview's EXIF block.
class RawInfo {
  final String format;
  final String? camera;
  final String? lens;
  final String? iso;
  final String? shutter;
  final String? aperture;
  final String? focalLength;
  final int? width;
  final int? height;

  const RawInfo({
    required this.format,
    this.camera,
    this.lens,
    this.iso,
    this.shutter,
    this.aperture,
    this.focalLength,
    this.width,
    this.height,
  });

  /// Camera · ISO · shutter · aperture, skipping anything the file did not
  /// record.
  String get details => [camera, iso, shutter, aperture, focalLength]
      .where((s) => s != null && s.trim().isNotEmpty)
      .cast<String>()
      .join(' · ');

  /// Short one-line chip text, e.g. `RAW · Canon EOS R6 · ISO 400 · 1/250 s · f/4`.
  String get label => details.isEmpty ? 'RAW' : 'RAW · $details';

  Map<String, dynamic> toJson() => {
        'format': format,
        if (camera != null) 'camera': camera,
        if (lens != null) 'lens': lens,
        if (iso != null) 'iso': iso,
        if (shutter != null) 'shutter': shutter,
        if (aperture != null) 'aperture': aperture,
        if (focalLength != null) 'focalLength': focalLength,
        if (width != null) 'width': width,
        if (height != null) 'height': height,
      };

  static RawInfo? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    String? s(String key) {
      final v = raw[key];
      if (v == null) return null;
      final t = v.toString().trim();
      return t.isEmpty ? null : t;
    }

    int? n(String key) {
      final v = raw[key];
      if (v is num) return v.toInt();
      return int.tryParse(v?.toString() ?? '');
    }

    return RawInfo(
      format: (s('format') ?? 'RAW').toUpperCase(),
      camera: s('camera'),
      lens: s('lens'),
      iso: s('iso'),
      shutter: s('shutter'),
      aperture: s('aperture'),
      focalLength: s('focalLength'),
      width: n('width'),
      height: n('height'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RawInfo &&
      other.format == format &&
      other.camera == camera &&
      other.lens == lens &&
      other.iso == iso &&
      other.shutter == shutter &&
      other.aperture == aperture &&
      other.focalLength == focalLength &&
      other.width == width &&
      other.height == height;

  @override
  int get hashCode => Object.hash(format, camera, lens, iso, shutter, aperture, focalLength, width, height);
}

/// The extracted JPEG preview plus its RAW metadata.
class RawPreview {
  final Uint8List jpeg;
  final RawInfo info;
  const RawPreview({required this.jpeg, required this.info});
}

/// Thrown when a RAW file has no usable embedded preview.
class RawDecodeException implements Exception {
  final String message;
  const RawDecodeException(this.message);
  @override
  String toString() => 'RawDecodeException: $message';
}

/// Finds the largest structurally valid JPEG inside [bytes] (the camera's
/// embedded preview), copies it out and reads its EXIF shooting data.
///
/// Throws [RawDecodeException] when the file carries no JPEG preview.
RawPreview extractRawPreview(Uint8List bytes, {String name = ''}) {
  final format = rawFormatOf(name, bytes);
  final span = _findLargestJpeg(bytes);
  if (span == null) {
    throw const RawDecodeException('No embedded JPEG preview found');
  }
  final jpeg = Uint8List.fromList(Uint8List.sublistView(bytes, span.start, span.end));
  final meta = _readJpegMeta(jpeg);
  final iso = meta.iso == null ? null : 'ISO ${meta.iso}';
  final info = RawInfo(
    format: format,
    camera: meta.camera,
    lens: meta.lens,
    iso: iso,
    shutter: meta.shutter,
    aperture: meta.aperture,
    focalLength: meta.focalLength,
    width: meta.width,
    height: meta.height,
  );
  return RawPreview(jpeg: jpeg, info: info);
}

class _JpegSpan {
  final int start;
  final int end;
  const _JpegSpan(this.start, this.end);
  int get length => end - start;
}

_JpegSpan? _findLargestJpeg(Uint8List b) {
  final n = b.length;
  _JpegSpan? best;
  var i = 0;
  while (i + 3 < n) {
    // Jump straight to the next 0xFF byte; compressed RAW data is dense, but
    // only the handful of 0xFFD8FF sequences start a preview.
    final p = b.indexOf(0xFF, i);
    if (p < 0 || p + 3 >= n) break;
    if (b[p + 1] == 0xD8 && b[p + 2] == 0xFF) {
      final end = _jpegEndAt(b, p);
      if (end != null) {
        final span = _JpegSpan(p, end);
        if (best == null || span.length > best.length) best = span;
        i = end;
        continue;
      }
    }
    i = p + 1;
  }
  return best;
}

/// Walks the JPEG marker structure from [start] and returns the byte offset
/// just past the EOI marker, or null when the bytes are not a valid JPEG.
int? _jpegEndAt(Uint8List b, int start) {
  final n = b.length;
  if (start + 4 > n || b[start] != 0xFF || b[start + 1] != 0xD8) return null;
  var i = start + 2;
  var sawSof = false;
  var sawSos = false;
  while (i + 1 < n) {
    if (b[i] != 0xFF) return null;
    while (i < n && b[i] == 0xFF) {
      i++;
    }
    if (i >= n) return null;
    final marker = b[i];
    i++;
    if (marker == 0xD9) {
      if (!sawSof || !sawSos) return null;
      return i;
    }
    if (marker == 0x00) return null;
    if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) continue;
    if (i + 2 > n) return null;
    final len = (b[i] << 8) | b[i + 1];
    if (len < 2 || i + len > n) return null;
    if (marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC) {
      sawSof = true;
    }
    if (marker == 0xDA) {
      sawSos = true;
      i += len;
      // Entropy-coded scan: skip until the next real marker (not a stuffed
      // 0xFF00 byte and not a restart marker).
      while (i + 1 < n) {
        if (b[i] == 0xFF) {
          final next = b[i + 1];
          if (next == 0x00) {
            i += 2;
            continue;
          }
          if (next == 0xFF) {
            i++;
            continue;
          }
          if (next >= 0xD0 && next <= 0xD7) {
            i += 2;
            continue;
          }
          break;
        }
        i++;
      }
    } else {
      i += len;
    }
  }
  return null;
}

class _JpegMeta {
  String? camera;
  String? lens;
  int? iso;
  String? shutter;
  String? aperture;
  String? focalLength;
  int? width;
  int? height;
}

_JpegMeta _readJpegMeta(Uint8List j) {
  final m = _JpegMeta();
  try {
    final n = j.length;
    var i = 2;
    while (i + 4 <= n) {
      if (j[i] != 0xFF) break;
      final marker = j[i + 1];
      if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) {
        i += 2;
        continue;
      }
      if (marker == 0xD9 || marker == 0xDA) break;
      final len = (j[i + 2] << 8) | j[i + 3];
      if (len < 2 || i + 2 + len > n) break;
      final seg = i + 4;
      final segEnd = i + 2 + len;
      if (marker == 0xE1 &&
          len >= 8 &&
          j[seg] == 0x45 &&
          j[seg + 1] == 0x78 &&
          j[seg + 2] == 0x69 &&
          j[seg + 3] == 0x66 &&
          j[seg + 4] == 0 &&
          j[seg + 5] == 0) {
        _readTiffExif(j, seg + 6, segEnd, m);
      } else if (marker >= 0xC0 &&
          marker <= 0xCF &&
          marker != 0xC4 &&
          marker != 0xC8 &&
          marker != 0xCC &&
          len >= 7) {
        m.height ??= (j[seg + 1] << 8) | j[seg + 2];
        m.width ??= (j[seg + 3] << 8) | j[seg + 4];
      }
      i = segEnd;
    }
  } catch (_) {
    // Malformed metadata must never block the preview itself.
  }
  return m;
}

class _IfdEntry {
  final int type;
  final int count;
  final int fieldOffset; // absolute offset of the 4-byte value/offset field
  const _IfdEntry(this.type, this.count, this.fieldOffset);
}

int _typeSize(int type) {
  switch (type) {
    case 1:
    case 2:
    case 6:
    case 7:
      return 1;
    case 3:
    case 8:
      return 2;
    case 4:
    case 9:
    case 11:
      return 4;
    case 5:
    case 10:
    case 12:
      return 8;
    default:
      return 0;
  }
}

void _readTiffExif(Uint8List b, int start, int end, _JpegMeta m) {
  if (start + 8 > end || end > b.length) return;
  final bool le;
  if (b[start] == 0x49 && b[start + 1] == 0x49) {
    le = true;
  } else if (b[start] == 0x4D && b[start + 1] == 0x4D) {
    le = false;
  } else {
    return;
  }

  int u16(int o) => le ? b[o] | (b[o + 1] << 8) : (b[o] << 8) | b[o + 1];
  int u32(int o) => le
      ? b[o] + b[o + 1] * 0x100 + b[o + 2] * 0x10000 + b[o + 3] * 0x1000000
      : b[o] * 0x1000000 + b[o + 1] * 0x10000 + b[o + 2] * 0x100 + b[o + 3];

  if (u16(start + 2) != 42) return;

  Map<int, _IfdEntry> readIfd(int rel) {
    final out = <int, _IfdEntry>{};
    final p = start + rel;
    if (rel <= 0 || p + 2 > end) return out;
    final count = u16(p);
    if (count <= 0 || count > 512 || p + 2 + count * 12 > end) return out;
    for (var k = 0; k < count; k++) {
      final e = p + 2 + k * 12;
      final tag = u16(e);
      final type = u16(e + 2);
      final n = u32(e + 4);
      out[tag] = _IfdEntry(type, n, e + 8);
    }
    return out;
  }

  // Absolute offset + byte length of an entry's value, or null when invalid.
  ({int at, int length})? valueRange(_IfdEntry e) {
    final size = _typeSize(e.type);
    if (size == 0 || e.count <= 0 || e.count > 0x100000) return null;
    final total = size * e.count;
    if (total > 0x10000) return null;
    final at = total <= 4 ? e.fieldOffset : start + u32(e.fieldOffset);
    if (at < start || at + total > end || at + total > b.length) return null;
    return (at: at, length: total);
  }

  String? readAscii(_IfdEntry? e) {
    if (e == null || e.type != 2) return null;
    final r = valueRange(e);
    if (r == null) return null;
    final s = _ascii(b, r.at, r.length);
    return s.isEmpty ? null : s;
  }

  int? readInt(_IfdEntry? e) {
    if (e == null) return null;
    final r = valueRange(e);
    if (r == null) return null;
    final o = r.at;
    switch (e.type) {
      case 1:
      case 7:
        return b[o];
      case 3:
        return u16(o);
      case 8:
        final v = u16(o);
        return v >= 0x8000 ? v - 0x10000 : v;
      case 4:
        return u32(o);
      case 9:
        final v = u32(o);
        return v >= 0x80000000 ? v - 0x100000000 : v;
      default:
        return null;
    }
  }

  double? readNumber(_IfdEntry? e) {
    if (e == null) return null;
    final r = valueRange(e);
    if (r == null) return null;
    final o = r.at;
    switch (e.type) {
      case 1:
      case 3:
      case 4:
        final i = readInt(e);
        return i?.toDouble();
      case 5:
        final num = u32(o);
        final den = u32(o + 4);
        return den == 0 ? null : num / den;
      case 10:
        var num = u32(o);
        if (num >= 0x80000000) num -= 0x100000000;
        var den = u32(o + 4);
        if (den >= 0x80000000) den -= 0x100000000;
        return den == 0 ? null : num / den;
      default:
        return null;
    }
  }

  ({int num, int den})? readRational(_IfdEntry? e) {
    if (e == null) return null;
    final r = valueRange(e);
    if (r == null) return null;
    if (e.type != 5 && e.type != 10) {
      final n = readNumber(e);
      return n == null ? null : (num: (n * 1000).round(), den: 1000);
    }
    final den = u32(r.at + 4);
    if (den == 0) return null;
    return (num: u32(r.at), den: den);
  }

  final ifd0 = readIfd(u32(start + 4));
  if (ifd0.isEmpty) return;

  final make = readAscii(ifd0[0x010F]);
  final model = readAscii(ifd0[0x0110]);
  if (model != null && model.isNotEmpty) {
    if (make != null && make.isNotEmpty) {
      final head = make.split(RegExp(r'\s+')).first.toLowerCase();
      m.camera = model.toLowerCase().startsWith(head) ? model : '$make $model';
    } else {
      m.camera = model;
    }
  } else if (make != null && make.isNotEmpty) {
    m.camera = make;
  }

  Map<int, _IfdEntry> exif = const {};
  final exifPtr = readInt(ifd0[0x8769]);
  if (exifPtr != null && exifPtr > 0) exif = readIfd(exifPtr);

  final exp = readRational(exif[0x829A]);
  if (exp != null) m.shutter = _formatShutter(exp.num, exp.den);
  final fnum = readNumber(exif[0x829D]);
  if (fnum != null && fnum > 0) m.aperture = 'f/${_trimNumber(fnum)}';
  int? iso;
  for (final tag in [0x8827, 0x8833, 0x8832]) {
    final v = readInt(exif[tag]);
    if (v != null && v > 0) {
      iso = v;
      break;
    }
  }
  m.iso = iso;
  m.lens = readAscii(exif[0xA434]);
  final focal = readNumber(exif[0x920A]);
  if (focal != null && focal > 0) m.focalLength = '${_trimNumber(focal)} mm';
}

String _trimNumber(double v) {
  if ((v - v.round()).abs() < 0.05) return v.round().toString();
  var s = v.toStringAsFixed(1);
  if (s.endsWith('.0')) s = s.substring(0, s.length - 2);
  return s;
}

String? _formatShutter(int num, int den) {
  if (num <= 0 || den <= 0) return null;
  final secs = num / den;
  if (secs >= 1) {
    if (secs >= 10) return '${secs.round()} s';
    return '${_trimNumber(secs)} s';
  }
  final inv = den / num;
  if ((inv - inv.round()).abs() < inv * 0.02) return '1/${inv.round()} s';
  return '${_trimNumber(secs)} s';
}
