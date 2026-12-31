import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fotografia/core/services/raw_decoder.dart';
import 'package:image/image.dart' as img;

void main() {
  group('phone DNG previews', () {
    test('reads an Android DNG whose preview is uncompressed RGB', () {
      final w = _Tiff(le: true);
      const pw = 40;
      const ph = 30;
      final ifd0 = _writeIfd(w, [
        _TiffTag.short(0x00FE, [0]),
        _TiffTag.long(0x0100, [64]),
        _TiffTag.long(0x0101, [48]),
        _TiffTag.short(0x0103, [1]),
        _TiffTag.short(0x0106, [32803]), // Bayer CFA raw plane
        _TiffTag.ascii(0x010F, 'Google'),
        _TiffTag.ascii(0x0110, 'Pixel 9 Pro'),
        _TiffTag.short(0x0115, [1]),
        _TiffTag.short(0x0116, [48]),
        _TiffTag.short(0x0102, [16]),
        _TiffTag.long(0x0111, [0]),
        _TiffTag.byte(0xC612, [1, 4, 0, 0]), // DNGVersion
        _TiffTag.long(0x014A, [0]), // SubIFDs
        _TiffTag.long(0x8769, [0]), // Exif IFD
      ]);

      final exif = _writeIfd(w, [
        _TiffTag.rational(0x829A, [1, 120]),
        _TiffTag.rational(0x829D, [16, 10]),
        _TiffTag.short(0x8827, [100]),
        _TiffTag.rational(0x920A, [68, 10]),
        _TiffTag.ascii(0xA434, 'Pixel 9 Pro back camera'),
      ]);
      w.patchU32(ifd0.field(0x8769), exif.start);

      final preview = _writeIfd(w, [
        _TiffTag.long(0x00FE, [1]), // reduced-resolution preview
        _TiffTag.long(0x0100, [pw]),
        _TiffTag.long(0x0101, [ph]),
        _TiffTag.short(0x0103, [1]), // uncompressed
        _TiffTag.short(0x0106, [2]), // RGB
        _TiffTag.short(0x0102, [8, 8, 8]),
        _TiffTag.short(0x0115, [3]),
        _TiffTag.short(0x0116, [ph]),
        _TiffTag.long(0x0111, [0]),
        _TiffTag.long(0x0117, [pw * ph * 3]),
        _TiffTag.short(0x011C, [1]),
      ]);
      w.patchU32(ifd0.field(0x014A), preview.start);

      w.align2();
      final pixelOffset = w.pos;
      w.patchU32(preview.field(0x0111), pixelOffset);
      for (var y = 0; y < ph; y++) {
        for (var x = 0; x < pw; x++) {
          w.raw([x * 255 ~/ (pw - 1), y * 255 ~/ (ph - 1), 120]);
        }
      }
      final dng = w.toBytes();

      expect(looksLikeRawBytes(dng), isTrue);
      final result = extractRawPreview(dng, name: 'PXL_20261231_120000.dng');
      expect(result.info.format, 'DNG');
      expect(result.info.camera, 'Google Pixel 9 Pro');
      expect(result.info.iso, 'ISO 100');
      expect(result.info.shutter, '1/120 s');
      expect(result.info.aperture, 'f/1.6');
      expect(result.info.focalLength, '6.8 mm');
      expect(result.info.lens, 'Pixel 9 Pro back camera');
      expect(result.info.width, pw);
      expect(result.info.height, ph);

      final decoded = img.decodeJpg(result.jpeg);
      expect(decoded, isNotNull);
      expect(decoded!.width, pw);
      expect(decoded.height, ph);
      final left = decoded.getPixel(0, 0);
      final right = decoded.getPixel(pw - 1, 0);
      final bottom = decoded.getPixel(0, ph - 1);
      expect(right.r, greaterThan(left.r + 80));
      expect(bottom.g, greaterThan(left.g + 80));
    });

    test('recognises a DNG renamed to .jpg by sniffing its content', () {
      final w = _Tiff(le: true);
      final ifd0 = _writeIfd(w, [
        _TiffTag.ascii(0x010F, 'Samsung'),
        _TiffTag.ascii(0x0110, 'Galaxy S26 Ultra'),
        _TiffTag.byte(0xC612, [1, 6, 0, 0]),
        _TiffTag.long(0x014A, [0]),
      ]);
      const pw = 24;
      const ph = 16;
      final preview = _writeIfd(w, [
        _TiffTag.long(0x00FE, [1]),
        _TiffTag.long(0x0100, [pw]),
        _TiffTag.long(0x0101, [ph]),
        _TiffTag.short(0x0103, [1]),
        _TiffTag.short(0x0106, [2]),
        _TiffTag.short(0x0102, [8, 8, 8]),
        _TiffTag.short(0x0115, [3]),
        _TiffTag.short(0x0116, [ph]),
        _TiffTag.long(0x0111, [0]),
        _TiffTag.long(0x0117, [pw * ph * 3]),
      ]);
      w.patchU32(ifd0.field(0x014A), preview.start);
      w.align2();
      w.patchU32(preview.field(0x0111), w.pos);
      for (var i = 0; i < pw * ph; i++) {
        w.raw([200, 60, 40]);
      }
      final dng = w.toBytes();
      // A gallery picker handed the DNG over under a generic JPEG name.
      expect(isRawFileName('image_picker.jpg'), isFalse);
      expect(looksLikeRawBytes(dng), isTrue);
      expect(rawFormatOf('image_picker.jpg', dng), 'DNG');

      final result = extractRawPreview(dng, name: 'image_picker.jpg');
      expect(result.info.format, 'DNG');
      expect(result.info.camera, 'Samsung Galaxy S26 Ultra');
      final decoded = img.decodeJpg(result.jpeg)!;
      expect(decoded.width, pw);
      expect(decoded.height, ph);
      final px = decoded.getPixel(10, 8);
      expect(px.r, greaterThan(px.b + 80));
    });

    test('decodes big-endian 16-bit uncompressed RGB previews', () {
      final w = _Tiff(le: false);
      const pw = 20;
      const ph = 12;
      final ifd0 = _writeIfd(w, [
        _TiffTag.long(0x0100, [pw]),
        _TiffTag.long(0x0101, [ph]),
        _TiffTag.short(0x0103, [1]),
        _TiffTag.short(0x0106, [2]),
        _TiffTag.short(0x0102, [16, 16, 16]),
        _TiffTag.short(0x0115, [3]),
        _TiffTag.short(0x0116, [ph]),
        _TiffTag.long(0x0111, [0]),
        _TiffTag.long(0x0117, [pw * ph * 6]),
        _TiffTag.byte(0xC612, [1, 4, 0, 0]),
      ]);
      w.align2();
      w.patchU32(ifd0.field(0x0111), w.pos);
      for (var i = 0; i < pw * ph; i++) {
        // Big-endian 16-bit samples: 0x8000 red, 0x4000 green, 0x2000 blue.
        w.raw([0x80, 0x00, 0x40, 0x00, 0x20, 0x00]);
      }
      final dng = w.toBytes();
      final result = extractRawPreview(dng, name: 'BE.DNG');
      expect(result.info.format, 'DNG');
      final decoded = img.decodeJpg(result.jpeg)!;
      expect(decoded.width, pw);
      expect(decoded.height, ph);
      final px = decoded.getPixel(5, 5);
      expect((px.r - 128).abs(), lessThan(15));
      expect((px.g - 64).abs(), lessThan(15));
      expect((px.b - 32).abs(), lessThan(15));
    });

    test('a DNG with only raw sensor data and no preview fails clearly', () {
      final w = _Tiff(le: true);
      _writeIfd(w, [
        _TiffTag.long(0x00FE, [0]),
        _TiffTag.long(0x0100, [64]),
        _TiffTag.long(0x0101, [48]),
        _TiffTag.short(0x0103, [1]),
        _TiffTag.short(0x0106, [32803]), // CFA raw plane only
        _TiffTag.short(0x0102, [16]),
        _TiffTag.short(0x0115, [1]),
        _TiffTag.short(0x0116, [48]),
        _TiffTag.long(0x0111, [0]),
        _TiffTag.long(0x0117, [64 * 48 * 2]),
        _TiffTag.byte(0xC612, [1, 4, 0, 0]),
      ]);
      w.align2();
      for (var i = 0; i < 64 * 48 * 2; i++) {
        w.u8(0x33);
      }
      final dng = w.toBytes();
      expect(looksLikeRawBytes(dng), isTrue);
      // No preview IFD, only the Bayer plane: must not decode garbage as image.
      expect(
        () => extractRawPreview(dng, name: 'RAW_ONLY.DNG'),
        throwsA(isA<RawDecodeException>()),
      );
      // Regular JPEG / PNG data is never mistaken for RAW.
      final jpeg = Uint8List.fromList(img.encodeJpg(img.Image(width: 8, height: 8)));
      expect(looksLikeRawBytes(jpeg), isFalse);
    });

    test('skips lossless JPEG (SOF3) raw CFA planes and picks the JPEG preview', () {
      final w = _Tiff(le: true);
      final lossless = _losslessJpeg();
      final preview = Uint8List.fromList(img.encodeJpg(
        _solidImage(24, 16, 210, 40, 30),
        quality: 88,
      ));
      final ifd0 = _writeIfd(w, [
        _TiffTag.long(0x00FE, [0]),
        _TiffTag.long(0x0100, [4096]),
        _TiffTag.long(0x0101, [4096]),
        _TiffTag.short(0x0103, [7]), // DNG lossless JPEG raw data
        _TiffTag.short(0x0106, [32803]), // CFA
        _TiffTag.short(0x0115, [1]),
        _TiffTag.short(0x0102, [16]),
        _TiffTag.long(0x0111, [0]),
        _TiffTag.long(0x0117, [lossless.length]),
        _TiffTag.byte(0xC612, [1, 4, 0, 0]),
        _TiffTag.long(0x014A, [0]),
      ]);
      final sub = _writeIfd(w, [
        _TiffTag.long(0x00FE, [1]),
        _TiffTag.long(0x0100, [24]),
        _TiffTag.long(0x0101, [16]),
        _TiffTag.short(0x0103, [7]),
        _TiffTag.short(0x0106, [2]),
        _TiffTag.long(0x0111, [0]),
      ]);
      w.patchU32(ifd0.field(0x014A), sub.start);
      w.align2();
      w.patchU32(ifd0.field(0x0111), w.pos);
      w.raw(lossless);
      w.align2();
      w.patchU32(sub.field(0x0111), w.pos);
      w.raw(preview);
      final dng = w.toBytes();

      final result = extractRawPreview(dng, name: 'IMG_0001.DNG');
      expect(result.jpeg, preview);
      expect(result.info.format, 'DNG');
      expect(result.info.width, 24);
      expect(result.info.height, 16);
    });

    test('reads IFD0 EXIF, UniqueCameraModel and orientation without StripByteCounts', () {
      final w = _Tiff(le: true);
      const pw = 30;
      const ph = 20;
      final ifd0 = _writeIfd(w, [
        _TiffTag.long(0x00FE, [0]),
        _TiffTag.long(0x0100, [pw]),
        _TiffTag.long(0x0101, [ph]),
        _TiffTag.short(0x0102, [8, 8, 8]),
        _TiffTag.short(0x0103, [1]), // uncompressed RGB
        _TiffTag.short(0x0106, [2]),
        _TiffTag.short(0x0112, [6]), // rotate 90° CW
        _TiffTag.ascii(0x010F, 'Xiaomi'),
        _TiffTag.ascii(0x0110, ''),
        _TiffTag.ascii(0xC614, 'Xiaomi 15 Ultra'), // DNG UniqueCameraModel
        _TiffTag.short(0x0115, [3]),
        _TiffTag.short(0x0116, [ph]),
        _TiffTag.long(0x0111, [0]),
        _TiffTag.rational(0x829A, [1, 60]), // ExposureTime in IFD0
        _TiffTag.rational(0x829D, [28, 10]), // FNumber in IFD0
        _TiffTag.short(0x8827, [200]), // ISO in IFD0
        _TiffTag.byte(0xC612, [1, 6, 0, 0]),
      ]);
      w.align2();
      w.patchU32(ifd0.field(0x0111), w.pos);
      for (var y = 0; y < ph; y++) {
        for (var x = 0; x < pw; x++) {
          final red = x < pw ~/ 2;
          w.raw(red ? [220, 30, 30] : [30, 30, 220]);
        }
      }
      final dng = w.toBytes();

      final result = extractRawPreview(dng, name: 'PXL_20261231.dng');
      expect(result.info.camera, 'Xiaomi 15 Ultra');
      expect(result.info.iso, 'ISO 200');
      expect(result.info.shutter, '1/60 s');
      expect(result.info.aperture, 'f/2.8');
      expect(result.info.width, ph);
      expect(result.info.height, pw);
      final decoded = img.decodeJpg(result.jpeg)!;
      expect(decoded.width, ph);
      expect(decoded.height, pw);
      // Orientation 6 puts the left red half at the top.
      expect(decoded.getPixel(10, 2).r, greaterThan(decoded.getPixel(10, 2).b + 100));
      expect(decoded.getPixel(10, pw - 3).b, greaterThan(decoded.getPixel(10, pw - 3).r + 100));
    });

    test('decodes a JPEG strip with Compression=7 and no StripByteCounts', () {
      final w = _Tiff(le: true);
      const pw = 22;
      const ph = 14;
      final preview = Uint8List.fromList(img.encodeJpg(
        _solidImage(pw, ph, 40, 180, 90),
        quality: 85,
      ));
      final ifd0 = _writeIfd(w, [
        _TiffTag.long(0x0100, [pw]),
        _TiffTag.long(0x0101, [ph]),
        _TiffTag.short(0x0103, [7]),
        _TiffTag.short(0x0106, [2]),
        _TiffTag.long(0x0111, [0]),
        _TiffTag.byte(0xC612, [1, 4, 0, 0]),
      ]);
      w.align2();
      w.patchU32(ifd0.field(0x0111), w.pos);
      w.raw(preview);
      final result = extractRawPreview(w.toBytes(), name: 'strip.DNG');
      expect(result.jpeg, preview);
      expect(result.info.width, pw);
      expect(result.info.height, ph);
    });
  });
}

img.Image _solidImage(int w, int h, int r, int g, int b) {
  final im = img.Image(width: w, height: h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      im.setPixelRgb(x, y, r, g, b);
    }
  }
  return im;
}

/// Minimal lossless JPEG (SOF3) container as used by DNG for raw CFA planes.
Uint8List _losslessJpeg() {
  return Uint8List.fromList([
    0xFF, 0xD8,
    0xFF, 0xC3, 0x00, 0x0B, 0x08, 0x10, 0x00, 0x10, 0x00, 0x01, 0x01, 0x11, 0x00,
    0xFF, 0xDA, 0x00, 0x06, 0x01, 0x01, 0x00, 0x00, 0x3F, 0x00,
    ...List<int>.filled(256, 0x7F),
    0xFF, 0xD9,
  ]);
}

class _IfdResult {
  final int start;
  final Map<int, int> valueFields;
  final int nextField;
  _IfdResult(this.start, this.valueFields, this.nextField);
  int field(int tag) => valueFields[tag]!;
}

class _TiffTag {
  final int tag;
  final int type;
  final List<int> values;
  _TiffTag(this.tag, this.type, this.values);
  _TiffTag.short(int tag, List<int> v) : this(tag, 3, v);
  _TiffTag.long(int tag, List<int> v) : this(tag, 4, v);
  _TiffTag.byte(int tag, List<int> v) : this(tag, 1, v);
  _TiffTag.ascii(int tag, String s) : this(tag, 2, [...s.codeUnits, 0]);
  _TiffTag.rational(int tag, List<int> pairs) : this(tag, 5, pairs);

  int get count => (type == 5 || type == 10) ? values.length ~/ 2 : values.length;
  int get unitSize {
    switch (type) {
      case 1:
      case 2:
      case 6:
      case 7:
        return 1;
      case 3:
      case 8:
        return 2;
      case 5:
      case 10:
        return 8;
      case 4:
      case 9:
      case 13:
        return 4;
      default:
        return 1;
    }
  }

  List<int> encode(bool le) {
    final out = <int>[];
    void u16(int v) {
      if (le) {
        out.addAll([v & 0xFF, (v >> 8) & 0xFF]);
      } else {
        out.addAll([(v >> 8) & 0xFF, v & 0xFF]);
      }
    }

    void u32(int v) {
      if (le) {
        out.addAll([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
      } else {
        out.addAll([(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF]);
      }
    }

    switch (type) {
      case 1:
      case 2:
      case 7:
        out.addAll(values.map((v) => v & 0xFF));
      case 3:
        for (final v in values) {
          u16(v);
        }
      case 4:
      case 13:
        for (final v in values) {
          u32(v);
        }
      case 5:
      case 10:
        for (final v in values) {
          u32(v);
        }
      default:
        out.addAll(values);
    }
    return out;
  }
}

class _Tiff {
  _Tiff({required this.le}) {
    if (le) {
      _b.addAll([0x49, 0x49, 42, 0, 8, 0, 0, 0]);
    } else {
      _b.addAll([0x4D, 0x4D, 0, 42, 0, 0, 0, 8]);
    }
  }

  final bool le;
  final List<int> _b = [];

  int get pos => _b.length;
  void align2() {
    if (_b.length.isOdd) _b.add(0);
  }

  void u8(int v) => _b.add(v & 0xFF);
  void u16(int v) {
    if (le) {
      _b.addAll([v & 0xFF, (v >> 8) & 0xFF]);
    } else {
      _b.addAll([(v >> 8) & 0xFF, v & 0xFF]);
    }
  }

  void u32(int v) => patchU32(_b.length, v, grow: true);

  void raw(List<int> data) => _b.addAll(data);

  void patchU32(int at, int v, {bool grow = false}) {
    final bytes = le
        ? [v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]
        : [(v >> 24) & 0xFF, (v >> 16) & 0xFF, (v >> 8) & 0xFF, v & 0xFF];
    if (grow) {
      _b.addAll(bytes);
    } else {
      for (var i = 0; i < 4; i++) {
        _b[at + i] = bytes[i];
      }
    }
  }

  Uint8List toBytes() => Uint8List.fromList(_b);
}

_IfdResult _writeIfd(_Tiff w, List<_TiffTag> tags, {int next = 0}) {
  w.align2();
  final start = w.pos;
  w.u16(tags.length);
  final valueFields = <int, int>{};
  for (final t in tags) {
    w.u16(t.tag);
    w.u16(t.type);
    w.u32(t.count);
    valueFields[t.tag] = w.pos;
    w.u32(0);
  }
  final nextField = w.pos;
  w.u32(next);
  // Out-of-line values.
  for (final t in tags) {
    final size = t.unitSize * t.count;
    if (size <= 4) {
      final encoded = t.encode(w.le);
      final field = valueFields[t.tag]!;
      for (var i = 0; i < 4; i++) {
        w._b[field + i] = i < encoded.length ? encoded[i] : 0;
      }
    } else {
      w.align2();
      final at = w.pos;
      w.raw(t.encode(w.le));
      w.patchU32(valueFields[t.tag]!, at);
    }
  }
  return _IfdResult(start, valueFields, nextField);
}
