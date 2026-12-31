import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Pure-Dart RAW helper for Zora Studio.
///
/// Zora is a fully offline, pure-Dart app (no native RAW libraries, no
/// LibRaw, no server), so a RAW file is developed from the largest preview
/// embedded in the RAW container: a JPEG preview for CR2/CR3, NEF, ARW, DNG,
/// RAF, ORF, RW2, PEF, … or the uncompressed RGB preview that Android phones
/// write into their DNG files. This file finds that preview, copies or decodes
/// it and reads the basic shooting data (camera, ISO, shutter, aperture, lens)
/// from its TIFF / EXIF block so the workspace can show a RAW badge and a
/// camera-info chip.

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

/// Human format label for a RAW file (e.g. `CR3`, `NEF`, `ARW`, `DNG`, `RAF`).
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
    if (leTiff || beTiff) {
      // Canon CR2 keeps the TIFF header and writes "CR" at byte 8.
      if (bytes.length > 12 && bytes[8] == 0x43 && bytes[9] == 0x52) return 'CR2';
      // DNG files are TIFF containers carrying a DNGVersion tag (0xC612).
      final tiff = _parseTiff(bytes);
      if (tiff != null && tiff.ifds.first.entries.containsKey(0xC612)) return 'DNG';
      return 'RAW';
    }
  }
  return 'RAW';
}

/// True when [bytes] look like a camera RAW container based on their content
/// (not their file name). Used when a gallery picker hands over a RAW file
/// under a generic or wrong extension (for example `image_picker.jpg`).
bool looksLikeRawBytes(Uint8List bytes) {
  if (bytes.length < 16) return false;
  if (_ascii(bytes, 0, 8) == 'FUJIFILM') return true;
  if (_ascii(bytes, 4, 4) == 'ftyp' && _ascii(bytes, 8, 3).toLowerCase() == 'crx') return true;
  // Olympus ORF ("IIRO" / "MMOR") and Panasonic RW2 ("IIU\0").
  if (bytes[0] == 0x49 && bytes[1] == 0x49 && bytes[2] == 0x52 && bytes[3] == 0x4F) return true;
  if (bytes[0] == 0x4D && bytes[1] == 0x4D && bytes[2] == 0x4F && bytes[3] == 0x52) return true;
  if (bytes[0] == 0x49 && bytes[1] == 0x49 && bytes[2] == 0x55 && bytes[3] == 0x00) return true;
  final tiff = _parseTiff(bytes);
  if (tiff == null) return false;
  if (bytes.length > 12 && bytes[8] == 0x43 && bytes[9] == 0x52) return true; // CR2
  final ifd0 = tiff.ifds.first;
  // DNGVersion tag, CFA pattern or SubIFDs (NEF / ARW / DNG previews).
  if (ifd0.entries.containsKey(0xC612) || ifd0.entries.containsKey(0x828E)) {
    return true;
  }
  for (final ifd in tiff.ifds) {
    final photo = tiff.firstInt(ifd, 0x0106);
    if (photo == 32803 || photo == 34892) return true;
  }
  return false;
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

/// The extracted preview (JPEG bytes; uncompressed phone-DNG previews are
/// encoded to JPEG) plus its RAW metadata.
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

class _PreviewCandidate {
  final Uint8List bytes;
  final int pixels;
  final int width;
  final int height;
  final _JpegMeta? meta;
  const _PreviewCandidate({
    required this.bytes,
    required this.pixels,
    required this.width,
    required this.height,
    this.meta,
  });
}

bool _candidateBetter(_PreviewCandidate c, _PreviewCandidate? best) {
  if (best == null) return true;
  if (c.pixels != best.pixels) return c.pixels > best.pixels;
  return c.bytes.length > best.bytes.length;
}

/// Finds the largest usable preview inside [bytes] (the camera's embedded
/// JPEG or the uncompressed RGB preview of a phone DNG), returns it as JPEG
/// bytes and reads its shooting data.
///
/// Throws [RawDecodeException] when the file carries no usable preview.
RawPreview extractRawPreview(Uint8List bytes, {String name = ''}) {
  final format = rawFormatOf(name, bytes);
  _PreviewCandidate? best;

  // 1) Whole-container JPEG scan: most RAW formats (CR2, NEF, ARW, many DNGs)
  //    embed the camera preview as a plain JPEG blob.
  final span = _findLargestJpeg(bytes);
  if (span != null) {
    final jpeg = Uint8List.fromList(Uint8List.sublistView(bytes, span.start, span.end));
    final meta = _readJpegMeta(jpeg);
    final w = meta.width ?? 0;
    final h = meta.height ?? 0;
    best = _PreviewCandidate(
      bytes: jpeg,
      pixels: w > 0 && h > 0 ? w * h : span.length,
      width: w,
      height: h,
      meta: meta,
    );
  }

  // 2) Parse TIFF / DNG image file directories. Android phone DNGs often keep
  //    their preview as uncompressed RGB (Compression=1) or as a Compression=7
  //    JPEG strip instead of a free JPEG blob.
  final tiff = _parseTiff(bytes);
  if (tiff != null) {
    for (final ifd in tiff.ifds) {
      final candidate = _previewFromIfd(bytes, tiff, ifd);
      if (candidate == null) continue;
      if (_candidateBetter(candidate, best)) best = candidate;
    }
  }

  if (best == null) {
    throw const RawDecodeException('No embedded JPEG preview found');
  }

  final meta = best.meta ?? _readJpegMeta(best.bytes);
  if (best.width > 0) meta.width ??= best.width;
  if (best.height > 0) meta.height ??= best.height;
  if (tiff != null) {
    // Fill camera / exposure data from the RAW container's own EXIF when the
    // preview JPEG does not carry it (typical for phone DNGs).
    final tiffMeta = _JpegMeta();
    _readTiffExif(bytes, 0, bytes.length, tiffMeta);
    meta.fillMissing(tiffMeta);
  }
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
  return RawPreview(jpeg: best.bytes, info: info);
}

// ---------------------------------------------------------------------------
// TIFF / DNG image directory parsing
// ---------------------------------------------------------------------------

class _TiffEntry {
  final int type;
  final int count;
  final int valuePos; // absolute offset of the 4-byte value/offset field
  const _TiffEntry(this.type, this.count, this.valuePos);
}

class _TiffIfd {
  final Map<int, _TiffEntry> entries;
  final int next;
  const _TiffIfd(this.entries, this.next);
}

class _TiffReader {
  final Uint8List b;
  final bool le;
  const _TiffReader(this.b, this.le);

  int u16(int o) => le ? b[o] | (b[o + 1] << 8) : (b[o] << 8) | b[o + 1];

  int u32(int o) => le
      ? b[o] + (b[o + 1] << 8) + (b[o + 2] << 16) + (b[o + 3] << 24)
      : (b[o] << 24) + (b[o + 1] << 16) + (b[o + 2] << 8) + b[o + 3];

  int i16(int o) {
    final v = u16(o);
    return v >= 0x8000 ? v - 0x10000 : v;
  }

  int i32(int o) {
    final v = u32(o);
    return v >= 0x80000000 ? v - 0x100000000 : v;
  }

  _TiffIfd? readIfd(int offset) {
    if (offset <= 0 || offset + 2 > b.length) return null;
    final count = u16(offset);
    if (count <= 0 || count > 1024) return null;
    final end = offset + 2 + count * 12;
    if (end + 4 > b.length) return null;
    final entries = <int, _TiffEntry>{};
    for (var i = 0; i < count; i++) {
      final e = offset + 2 + i * 12;
      final tag = u16(e);
      final type = u16(e + 2);
      final n = u32(e + 4);
      entries[tag] = _TiffEntry(type, n, e + 8);
    }
    return _TiffIfd(entries, u32(end));
  }

  List<int>? entryValues(_TiffEntry e) {
    final size = _typeSize(e.type);
    if (size == 0 || e.count <= 0 || e.count > 0x400000) return null;
    final total = size * e.count;
    if (total > b.length) return null;
    final at = total <= 4 ? e.valuePos : u32(e.valuePos);
    if (at < 0 || at + total > b.length) return null;
    final out = List<int>.filled(e.count, 0);
    switch (e.type) {
      case 1:
      case 7:
        for (var i = 0; i < e.count; i++) {
          out[i] = b[at + i];
        }
      case 3:
        for (var i = 0; i < e.count; i++) {
          out[i] = u16(at + i * 2);
        }
      case 4:
      case 13:
        for (var i = 0; i < e.count; i++) {
          out[i] = u32(at + i * 4);
        }
      case 6:
        for (var i = 0; i < e.count; i++) {
          final v = b[at + i];
          out[i] = v >= 0x80 ? v - 0x100 : v;
        }
      case 8:
        for (var i = 0; i < e.count; i++) {
          out[i] = i16(at + i * 2);
        }
      case 9:
        for (var i = 0; i < e.count; i++) {
          out[i] = i32(at + i * 4);
        }
      default:
        return null;
    }
    return out;
  }

  String? entryAscii(_TiffEntry e) {
    if (e.type != 2 || e.count <= 0 || e.count > 0x10000) return null;
    final at = e.count <= 4 ? e.valuePos : u32(e.valuePos);
    if (at < 0 || at + e.count > b.length) return null;
    return _ascii(b, at, e.count);
  }
}

class _TiffFile {
  final _TiffReader r;
  final List<_TiffIfd> ifds;
  const _TiffFile(this.r, this.ifds);

  List<int>? ints(_TiffIfd ifd, int tag) {
    final e = ifd.entries[tag];
    return e == null ? null : r.entryValues(e);
  }

  int? firstInt(_TiffIfd ifd, int tag) {
    final v = ints(ifd, tag);
    return (v == null || v.isEmpty) ? null : v.first;
  }
}

_TiffFile? _parseTiff(Uint8List bytes) {
  if (bytes.length < 16) return null;
  final bool le;
  if (bytes[0] == 0x49 && bytes[1] == 0x49) {
    le = true;
  } else if (bytes[0] == 0x4D && bytes[1] == 0x4D) {
    le = false;
  } else {
    return null;
  }
  final r = _TiffReader(bytes, le);
  if (r.u16(2) != 42) return null;
  final ifds = <_TiffIfd>[];
  final visited = <int>{};
  void visit(int off, int depth) {
    if (off <= 0 || depth > 4 || visited.contains(off) || off + 2 > bytes.length) return;
    final ifd = r.readIfd(off);
    if (ifd == null) return;
    visited.add(off);
    ifds.add(ifd);
    final sub = ifd.entries[0x014A];
    if (sub != null) {
      for (final s in r.entryValues(sub) ?? const <int>[]) {
        visit(s, depth + 1);
      }
    }
    if (ifd.next != 0) visit(ifd.next, depth + 1);
  }

  visit(r.u32(4), 0);
  if (ifds.isEmpty) return null;
  return _TiffFile(r, ifds);
}

Uint8List? _largestJpegIn(Uint8List bytes) {
  final span = _findLargestJpeg(bytes);
  if (span == null) return null;
  return Uint8List.fromList(Uint8List.sublistView(bytes, span.start, span.end));
}

_PreviewCandidate? _previewFromIfd(Uint8List file, _TiffFile t, _TiffIfd ifd) {
  final w = t.firstInt(ifd, 0x0100) ?? 0;
  final h = t.firstInt(ifd, 0x0101) ?? 0;
  if (w <= 0 || h <= 0 || w > 20000 || h > 20000) return null;
  final pixels = w * h;
  if (pixels > 60000000) return null;
  final comp = t.firstInt(ifd, 0x0103) ?? 1;
  final photo = t.firstInt(ifd, 0x0106) ?? -1;
  final spp = t.firstInt(ifd, 0x0115) ?? (photo == 2 ? 3 : 1);
  var bits = t.ints(ifd, 0x0102) ?? const <int>[];
  if (bits.isEmpty) bits = List<int>.filled(spp, 8);
  final planar = t.firstInt(ifd, 0x011C) ?? 1;
  final subfile = t.firstInt(ifd, 0x00FE) ?? 0;
  if ((subfile & 4) != 0) return null; // transparency mask, not a preview

  // JPEG preview: Compression 6/7, JPEGInterchangeFormat, or any standard
  // JPEG stream inside the strip / tile data. The JPEG walker rejects lossless
  // JPEG (SOF3), which is how DNG stores its raw CFA plane, so a raw plane is
  // never mistaken for a preview.
  if (comp == 6 ||
      comp == 7 ||
      ifd.entries.containsKey(0x0201) ||
      ifd.entries.containsKey(0x0144)) {
    Uint8List? jpeg;
    final jOff = t.firstInt(ifd, 0x0201);
    final jLen = t.firstInt(ifd, 0x0202);
    if (jOff != null && jLen != null && jOff >= 0 && jLen > 0 && jOff + jLen <= file.length) {
      jpeg = _largestJpegIn(Uint8List.sublistView(file, jOff, jOff + jLen));
    }
    if (jpeg == null) {
      final offs = t.ints(ifd, 0x0111);
      if (offs != null && offs.isNotEmpty) {
        final counts = _resolveStripCounts(
          t,
          ifd,
          offs,
          t.ints(ifd, 0x0117),
          w,
          h,
          spp,
          bits.first == 16 ? 2 : 1,
          planar,
        );
        final builder = BytesBuilder(copy: false);
        for (var i = 0; i < offs.length; i++) {
          final start = offs[i];
          final len = i < counts.length ? counts[i] : 0;
          if (start < 0 || len <= 0 || start >= file.length) continue;
          final end = math.min(file.length, start + len);
          final chunk = Uint8List.sublistView(file, start, end);
          builder.add(chunk);
          // Some writers put a complete JPEG in every strip / tile.
          final single = _largestJpegIn(chunk);
          if (single != null && _jpegBetter(single, jpeg)) jpeg = single;
          if (builder.length > 96 * 1024 * 1024) break;
        }
        if (builder.isNotEmpty) {
          final joined = _largestJpegIn(builder.toBytes());
          if (joined != null && _jpegBetter(joined, jpeg)) jpeg = joined;
        }
      }
    }
    if (jpeg == null) {
      final tileOffs = t.ints(ifd, 0x0144);
      final tileCounts = t.ints(ifd, 0x0145);
      if (tileOffs != null && tileOffs.isNotEmpty) {
        for (var i = 0; i < tileOffs.length; i++) {
          final start = tileOffs[i];
          final len = (tileCounts != null && i < tileCounts.length) ? tileCounts[i] : 0;
          if (start < 0 || len <= 0 || start >= file.length) continue;
          final chunk = Uint8List.sublistView(file, start, math.min(file.length, start + len));
          final single = _largestJpegIn(chunk);
          if (single != null && _jpegBetter(single, jpeg)) jpeg = single;
        }
      }
    }
    if (jpeg != null) {
      final meta = _readJpegMeta(jpeg);
      final jw = meta.width ?? w;
      final jh = meta.height ?? h;
      return _PreviewCandidate(
        bytes: jpeg,
        pixels: jw * jh > 0 ? jw * jh : pixels,
        width: jw,
        height: jh,
        meta: meta,
      );
    }
  }

  // Raw sensor planes (Bayer CFA / LinearRaw) need real RAW development; the
  // display-ready preview is stored in a separate IFD.
  if (photo == 32803 || photo == 34892) return null;

  // Uncompressed RGB / grayscale preview (common in Android phone DNGs).
  if (comp == 1 && (photo == 2 || photo == 1)) {
    if (bits.isEmpty || !bits.every((b) => b == bits.first)) return null;
    final bps = bits.first == 8 ? 1 : (bits.first == 16 ? 2 : 0);
    if (bps == 0) return null;
    final validSpp = photo == 2 ? (spp >= 3 && spp <= 4) : (spp == 1 || spp == 2);
    if (!validSpp || (planar != 1 && planar != 2)) return null;
    final rgb = _decodeUncompressedRgb(file, t, ifd, w, h, spp, bps, planar, photo);
    if (rgb == null) return null;
    final oriented = _orientRgb(rgb, w, h, _orientationFor(t, ifd));
    var ow = oriented.width;
    var oh = oriented.height;
    var image = img.Image.fromBytes(
      width: ow,
      height: oh,
      bytes: oriented.bytes.buffer,
      order: img.ChannelOrder.rgb,
      numChannels: 3,
    );
    final longEdge = math.max(ow, oh);
    if (longEdge > 4096) {
      final scale = 4096 / longEdge;
      ow = math.max(1, (ow * scale).round());
      oh = math.max(1, (oh * scale).round());
      image = img.copyResize(image, width: ow, height: oh);
    }
    final jpeg = Uint8List.fromList(img.encodeJpg(image, quality: 92));
    return _PreviewCandidate(
      bytes: jpeg,
      pixels: image.width * image.height,
      width: image.width,
      height: image.height,
    );
  }
  return null;
}

bool _jpegBetter(Uint8List candidate, Uint8List? current) {
  if (current == null) return true;
  final cm = _readJpegMeta(candidate);
  final om = _readJpegMeta(current);
  final cp = (cm.width ?? 0) * (cm.height ?? 0);
  final op = (om.width ?? 0) * (om.height ?? 0);
  if (cp != op) return cp > op;
  return candidate.length > current.length;
}

int _orientationFor(_TiffFile t, _TiffIfd ifd) {
  final own = t.firstInt(ifd, 0x0112);
  if (own != null && own >= 1 && own <= 8) return own;
  final first = t.firstInt(t.ifds.first, 0x0112); // IFD0 orientation
  return (first != null && first >= 1 && first <= 8) ? first : 1;
}

/// Applies the TIFF orientation tag (1-8) to packed RGB pixels.
({Uint8List bytes, int width, int height}) _orientRgb(Uint8List rgb, int w, int h, int orientation) {
  if (orientation <= 1 || orientation > 8) return (bytes: rgb, width: w, height: h);
  final swap = orientation >= 5;
  final ow = swap ? h : w;
  final oh = swap ? w : h;
  final out = Uint8List(ow * oh * 3);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final int dx;
      final int dy;
      switch (orientation) {
        case 2:
          dx = w - 1 - x;
          dy = y;
        case 3:
          dx = w - 1 - x;
          dy = h - 1 - y;
        case 4:
          dx = x;
          dy = h - 1 - y;
        case 5:
          dx = y;
          dy = x;
        case 6:
          dx = h - 1 - y;
          dy = x;
        case 7:
          dx = h - 1 - y;
          dy = w - 1 - x;
        case 8:
          dx = y;
          dy = w - 1 - x;
        default:
          dx = x;
          dy = y;
      }
      final s = (y * w + x) * 3;
      final d = (dy * ow + dx) * 3;
      out[d] = rgb[s];
      out[d + 1] = rgb[s + 1];
      out[d + 2] = rgb[s + 2];
    }
  }
  return (bytes: out, width: ow, height: oh);
}

List<int> _resolveStripCounts(
  _TiffFile t,
  _TiffIfd ifd,
  List<int> offsets,
  List<int>? counts,
  int w,
  int h,
  int spp,
  int bps,
  int planar,
) {
  final rowsPerStripRaw = t.firstInt(ifd, 0x0116) ?? h;
  final rowsPerStrip = rowsPerStripRaw <= 0 ? h : rowsPerStripRaw;
  final rowBytes = planar == 2 ? w * bps : w * spp * bps;
  final stripsPerPlane = (h + rowsPerStrip - 1) ~/ rowsPerStrip;
  final out = List<int>.filled(offsets.length, 0);
  for (var i = 0; i < offsets.length; i++) {
    var c = (counts != null && i < counts.length) ? counts[i] : 0;
    if (c <= 0) {
      int rows;
      if (planar == 2 && stripsPerPlane > 0) {
        rows = math.min(rowsPerStrip, h - (i % stripsPerPlane) * rowsPerStrip);
      } else {
        rows = math.min(rowsPerStrip, h - i * rowsPerStrip);
      }
      if (rows <= 0) rows = rowsPerStrip;
      c = rows * rowBytes;
    }
    out[i] = c;
  }
  return out;
}

Uint8List? _decodeUncompressedRgb(
  Uint8List file,
  _TiffFile t,
  _TiffIfd ifd,
  int w,
  int h,
  int spp,
  int bps,
  int planar,
  int photo,
) {
  final r = t.r;
  final total = w * h * spp * bps;
  if (total <= 0 || total > 200 * 1024 * 1024) return null;
  final buf = Uint8List(total);

  void copyStrip(Uint8List data, int rowStart, int rows, int plane, int dataRowSamples) {
    final srcRowBytes = dataRowSamples * bps;
    final dstRowBytes = w * spp * bps;
    for (var rr = 0; rr < rows; rr++) {
      final row = rowStart + rr;
      if (row < 0 || row >= h) break;
      final so = rr * srcRowBytes;
      if (so + srcRowBytes > data.length) break;
      if (plane < 0) {
        buf.setRange(row * dstRowBytes, row * dstRowBytes + dstRowBytes, data, so);
      } else {
        final dstBase = row * dstRowBytes + plane * bps;
        for (var x = 0; x < w; x++) {
          final d = dstBase + x * spp * bps;
          final s = so + x * bps;
          for (var b = 0; b < bps; b++) {
            buf[d + b] = data[s + b];
          }
        }
      }
    }
  }

  Uint8List? dataAt(int start, int len) {
    if (start < 0 || len <= 0 || start >= file.length) return null;
    return Uint8List.sublistView(file, start, math.min(file.length, start + len));
  }

  final offsets = t.ints(ifd, 0x0111);
  if (offsets != null && offsets.isNotEmpty) {
    final counts = _resolveStripCounts(t, ifd, offsets, t.ints(ifd, 0x0117), w, h, spp, bps, planar);
    final rowsPerStripRaw = t.firstInt(ifd, 0x0116) ?? h;
    final rowsPerStrip = rowsPerStripRaw <= 0 ? h : rowsPerStripRaw;
    if (planar == 1) {
      var row = 0;
      for (var i = 0; i < offsets.length && row < h; i++) {
        final data = dataAt(offsets[i], counts[i]);
        if (data == null) continue;
        final rows = math.min(rowsPerStrip, h - row);
        copyStrip(data, row, rows, -1, w * spp);
        row += rows;
      }
    } else {
      final stripsPerPlane = (h + rowsPerStrip - 1) ~/ rowsPerStrip;
      if (stripsPerPlane <= 0) return null;
      for (var s = 0; s < offsets.length; s++) {
        final plane = s ~/ stripsPerPlane;
        if (plane >= spp) break;
        final rowStart = (s % stripsPerPlane) * rowsPerStrip;
        final data = dataAt(offsets[s], counts[s]);
        if (data == null) continue;
        final rows = math.min(rowsPerStrip, h - rowStart);
        if (rows > 0) copyStrip(data, rowStart, rows, plane, w);
      }
    }
  } else {
    // Tiled preview (chunky or planar).
    final tileOffsets = t.ints(ifd, 0x0144);
    final tileCounts = t.ints(ifd, 0x0145);
    final tw = t.firstInt(ifd, 0x0142) ?? 0;
    final th = t.firstInt(ifd, 0x0143) ?? 0;
    if (tileOffsets == null || tileOffsets.isEmpty || tw <= 0 || th <= 0) return null;
    final across = (w + tw - 1) ~/ tw;
    final down = (h + th - 1) ~/ th;
    final totalTiles = across * down;
    final tileRowBytes = planar == 2 ? tw * bps : tw * spp * bps;
    final dstRowBytes = w * spp * bps;
    final n = math.min(totalTiles * (planar == 2 ? spp : 1), tileOffsets.length);
    for (var ti = 0; ti < n; ti++) {
      final plane = planar == 2 ? ti ~/ totalTiles : -1;
      final idx = planar == 2 ? ti % totalTiles : ti;
      final len = (tileCounts != null && ti < tileCounts.length) ? tileCounts[ti] : 0;
      final data = dataAt(tileOffsets[ti], len);
      if (data == null) continue;
      final tx = (idx % across) * tw;
      final ty = (idx ~/ across) * th;
      final cw = math.min(tw, w - tx);
      final ch = math.min(th, h - ty);
      if (cw <= 0 || ch <= 0) continue;
      for (var rr = 0; rr < ch; rr++) {
        final so = rr * tileRowBytes;
        if (so >= data.length) break;
        final rowBase = (ty + rr) * dstRowBytes;
        if (plane < 0) {
          final copyBytes = cw * spp * bps;
          if (so + copyBytes > data.length) break;
          final d = rowBase + tx * spp * bps;
          buf.setRange(d, d + copyBytes, data, so);
        } else {
          for (var x = 0; x < cw; x++) {
            final d = rowBase + (tx + x) * spp * bps + plane * bps;
            final s = so + x * bps;
            if (s + bps > data.length) break;
            for (var b = 0; b < bps; b++) {
              buf[d + b] = data[s + b];
            }
          }
        }
      }
    }
  }

  final out = Uint8List(w * h * 3);
  final n = w * h;
  final le = r.le;
  for (var i = 0; i < n; i++) {
    final base = i * spp * bps;
    int sample(int s) {
      final o = base + s * bps;
      if (bps == 1) return buf[o];
      return le ? buf[o + 1] : buf[o];
    }

    if (photo == 1) {
      final g = sample(0);
      out[i * 3] = g;
      out[i * 3 + 1] = g;
      out[i * 3 + 2] = g;
    } else {
      if (spp < 3) return null;
      out[i * 3] = sample(0);
      out[i * 3 + 1] = sample(1);
      out[i * 3 + 2] = sample(2);
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// Embedded JPEG discovery
// ---------------------------------------------------------------------------

class _JpegSpan {
  final int start;
  final int end;
  const _JpegSpan(this.start, this.end);
  int get length => end - start;
}

_JpegSpan? _findLargestJpeg(Uint8List b) {
  final n = b.length;
  _JpegSpan? best;
  var bestArea = 0;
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
        final area = _jpegArea(b, p, end);
        if (best == null ||
            area > bestArea ||
            (area == bestArea && span.length > best.length)) {
          best = span;
          bestArea = area;
        }
        i = end;
        continue;
      }
    }
    i = p + 1;
  }
  return best;
}

/// True for JPEG SOF markers that a normal image decoder (Flutter, package
/// image) can decode. Lossless JPEG (SOF3, used by DNG raw CFA planes) and the
/// arithmetic / hierarchical variants are deliberately excluded.
bool _isPreviewSof(int marker) => marker == 0xC0 || marker == 0xC1 || marker == 0xC2;

int _jpegArea(Uint8List b, int start, int end) {
  var i = start + 2;
  while (i + 4 <= end) {
    if (b[i] != 0xFF) return 0;
    while (i < end && b[i] == 0xFF) {
      i++;
    }
    if (i >= end) return 0;
    final marker = b[i];
    i++;
    if (marker == 0xD9 || marker == 0xDA) return 0;
    if (marker == 0x00) return 0;
    if (marker == 0xD8 || marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7)) continue;
    if (i + 2 > end) return 0;
    final len = (b[i] << 8) | b[i + 1];
    if (len < 2 || i + len > end) return 0;
    if (_isPreviewSof(marker) && len >= 7) {
      final h = (b[i + 3] << 8) | b[i + 4];
      final w = (b[i + 5] << 8) | b[i + 6];
      return w * h;
    }
    i += len;
  }
  return 0;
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
      if (!_isPreviewSof(marker)) return null;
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

  void fillMissing(_JpegMeta o) {
    camera ??= o.camera;
    lens ??= o.lens;
    iso ??= o.iso;
    shutter ??= o.shutter;
    aperture ??= o.aperture;
    focalLength ??= o.focalLength;
    width ??= o.width;
    height ??= o.height;
  }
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
      } else if (_isPreviewSof(marker) && len >= 7) {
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
    case 13:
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
  final uniqueModel = readAscii(ifd0[0xC614]); // DNG UniqueCameraModel
  if (model != null && model.isNotEmpty) {
    if (make != null && make.isNotEmpty) {
      final head = make.split(RegExp(r'\s+')).first.toLowerCase();
      m.camera = model.toLowerCase().startsWith(head) ? model : '$make $model';
    } else {
      m.camera = model;
    }
  } else if (uniqueModel != null && uniqueModel.isNotEmpty) {
    m.camera = uniqueModel;
  } else if (make != null && make.isNotEmpty) {
    m.camera = make;
  }

  Map<int, _IfdEntry> exif = const {};
  final exifPtr = readInt(ifd0[0x8769]);
  if (exifPtr != null && exifPtr > 0) exif = readIfd(exifPtr);
  // Some phone DNG writers leave the Exif IFD out and put exposure tags in
  // IFD0; fall back to IFD0 for every missing value.
  _IfdEntry? pick(int tag) => exif[tag] ?? ifd0[tag];

  final exp = readRational(pick(0x829A));
  if (exp != null) m.shutter = _formatShutter(exp.num, exp.den);
  final fnum = readNumber(pick(0x829D));
  if (fnum != null && fnum > 0) m.aperture = 'f/${_trimNumber(fnum)}';
  int? iso;
  for (final tag in [0x8827, 0x8833, 0x8832]) {
    final v = readInt(pick(tag));
    if (v != null && v > 0) {
      iso = v;
      break;
    }
  }
  m.iso = iso;
  final lens = readAscii(pick(0xA434));
  if (lens != null && lens.isNotEmpty) m.lens = lens;
  final focal = readNumber(pick(0x920A));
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
