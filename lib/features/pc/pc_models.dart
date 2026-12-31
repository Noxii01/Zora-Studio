import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

import '../../../core/editing/presets.dart';
import '../../../core/editing/tone_adjustments.dart';
import '../../../core/editing/tone_processor.dart';
import '../../../core/services/photo_library.dart';
import '../../../core/services/raw_decoder.dart';
import '../../../core/services/sample_photos.dart';
import 'pc_settings.dart';

/// One entry of the desktop filmstrip: a bundled sample, an imported file or
/// an edited export auto-saved in My Photos.
class PcPhoto {
  final String id;
  final String name;
  final Uint8List bytes;
  final bool isSample;
  final String kind; // 'sample' | 'import' | 'export' | 'edit' | 'live'
  final String? libraryId;

  /// Motion frames of a Live Photo (stills captured in quick succession).
  /// Empty for ordinary stills; a photo is live when it has more than one.
  final List<Uint8List> motion;

  /// RAW shooting data when this photo was opened from a camera RAW file
  /// ([bytes] is then the JPEG preview extracted from the RAW container).
  final RawInfo? raw;

  const PcPhoto({
    required this.id,
    required this.name,
    required this.bytes,
    this.isSample = false,
    this.kind = 'import',
    this.libraryId,
    this.motion = const [],
    this.raw,
  });

  bool get isLive => motion.length > 1;
  bool get isRaw => raw != null;

  String get badge {
    if (isLive) return 'LIVE';
    if (isRaw) return 'RAW';
    switch (kind) {
      case 'sample':
        return 'SAMPLE';
      case 'export':
        return 'EDITED';
      case 'edit':
        return 'EDITED';
      case 'exported':
        return 'EDITED';
      default:
        return kind == 'library' ? 'LIBRARY' : 'IMPORT';
    }
  }
}

/// A preset chosen for a photo, kept so the Amount slider can re-apply it.
class PcAppliedPreset {
  final String name;
  final ToneAdjustments base; // preset at 100%
  final double amount; // 10..100
  final bool custom;
  const PcAppliedPreset({required this.name, required this.base, this.amount = 100, this.custom = false});

  ToneAdjustments get effective => ToneAdjustments.lerp(ToneAdjustments.identity, base, amount / 100);

  PcAppliedPreset copyWith({double? amount}) => PcAppliedPreset(name: name, base: base, amount: amount ?? this.amount, custom: custom);
}

/// Catalog = My Photos newest first (imports, Live stills and exports), then
/// the bundled sample set. New photos therefore always land at the top of the
/// list where they are immediately visible.
List<PcPhoto> buildPcCatalog() {
  final list = <PcPhoto>[];
  for (final it in PhotoLibrary.instance.items) {
    list.add(PcPhoto(
      id: 'lib-${it.id}',
      name: it.name,
      bytes: it.bytes,
      motion: it.motion,
      kind: it.kind,
      libraryId: it.id,
      raw: it.raw,
    ));
  }
  final hidden = PcSettings.instance.hiddenSamples;
  for (var i = 0; i < SamplePhotos.samples.length; i++) {
    final id = 'sample-$i';
    if (hidden.contains(id)) continue;
    final s = SamplePhotos.samples[i];
    if (s.bytes.isEmpty) continue;
    final n = s.name.toLowerCase().contains('.jpg') ? s.name : '${s.name}.jpg';
    list.add(PcPhoto(id: id, name: n, bytes: s.bytes, isSample: true, kind: 'sample'));
  }
  return list;
}

/// Printable, cross-platform file name (no Windows-forbidden characters).
String sanitizeExportName(String raw, {String fallback = 'Zora_Export'}) {
  var s = raw.trim();
  s = s.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ');
  s = s.replaceAll(RegExp(r'\s+'), ' ');
  s = s.replaceAll(RegExp(r'[. ]+$'), '');
  if (s.length > 90) s = s.substring(0, 90).trim();
  return s.isEmpty ? fallback : s;
}

/// Base file name for "photo.jpg" -> "photo"; samples keep readable names.
String exportBaseName(PcPhoto p, {String suffix = '_edit'}) {
  var n = p.name;
  final dot = n.lastIndexOf('.');
  if (dot > 0) n = n.substring(0, dot);
  if (!p.isSample && (n.startsWith('zora_') || n.startsWith('fotografia_'))) {
    return sanitizeExportName(n);
  }
  if (!p.isSample && n.toLowerCase().endsWith(suffix)) return sanitizeExportName(n);
  return sanitizeExportName('$n$suffix');
}

String formatBytes(int bytes) {
  if (bytes >= 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '$bytes B';
}

String signedInt(double v) {
  final i = v.round();
  return i > 0 ? '+$i' : '$i';
}

String signedEv(double v) {
  final s = v.toStringAsFixed(2);
  return v > 0 ? '+$s' : s;
}

/// At most two decimals with trailing zeros trimmed ("12.5", "-0.89", "100").
String decimalText(double v) {
  if (v.abs() < 0.005) return '0';
  var s = v.abs().toStringAsFixed(2);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  }
  return v < 0 ? '-$s' : s;
}

/// Same as [decimalText] with an explicit + sign for positive values.
String signedDecimal(double v) => v > 0.005 ? '+${decimalText(v)}' : decimalText(v);

/// One-line description of what is currently dialled in (for the left footer).
String describeAdjustments(ToneAdjustments a) {
  if (a.isIdentity) return 'Original · no adjustments';
  final parts = <String>[];
  void add(String name, double v) {
    if (v.abs() > 0.001) parts.add(name);
  }

  add('Exposure', a.exposure);
  add('Contrast', a.contrast);
  add('Highlights', a.highlights);
  add('Shadows', a.shadows);
  add('Whites', a.whites);
  add('Blacks', a.blacks);
  add('Temperature', a.temp);
  add('Tint', a.tint);
  add('Vibrance', a.vibrance);
  add('Saturation', a.saturation);
  add('Clarity', a.clarity);
  add('Texture', a.texture);
  add('Dehaze', a.dehaze);
  add('Sharpening', a.sharpness);
  add('Noise Reduction', a.noiseReduction);
  add('Color Noise Reduction', a.colorNoiseReduction);
  add('Vignette', a.vignette);
  add('Grain', a.grain);
  if (a.hasGeometry) parts.add('Crop & Straighten');
  if (a.hasGrading) parts.add('Color Grading');
  if (a.hasCustomCurve) parts.add('Tone Curve');
  if (a.hasHsl) parts.add('Color Mixer');
  if (a.activeMaskCount > 0) parts.add(a.activeMaskCount == 1 ? 'Mask' : '${a.activeMaskCount} Masks');
  if (parts.isEmpty) return 'Custom';
  if (parts.length <= 3) return '${parts.join(', ')} · non-destructive';
  return '${parts.take(3).join(', ')} +${parts.length - 3} more';
}

/// Number of active parameter groups (shown next to the preset name).
int editCount(ToneAdjustments a) {
  var n = 0;
  for (final v in [a.exposure, a.contrast, a.highlights, a.shadows, a.whites, a.blacks, a.temp, a.tint, a.vibrance, a.saturation, a.clarity, a.texture, a.dehaze, a.sharpness, a.noiseReduction, a.colorNoiseReduction, a.vignette, a.grain]) {
    if (v.abs() > 0.001) n++;
  }
  if (a.hasGeometry) n++;
  if (a.hasGrading) n++;
  if (a.hasCustomCurve) n++;
  if (a.hasHsl) n++;
  n += a.activeMaskCount;
  return n;
}

/// Colour accent used for a preset group in the left panel.
Color presetCategoryColor(String category) {
  switch (category) {
    case 'Golden Hour':
      return const Color(0xFFE0913F);
    case 'Blue Hour':
      return const Color(0xFF5F87C9);
    case 'Autumn':
      return const Color(0xFFC26A3D);
    case 'Alpine':
      return const Color(0xFF5FA58E);
    case 'Coastal':
      return const Color(0xFF4FA8B8);
    case 'Film Emulation':
      return const Color(0xFFB49A72);
    case 'Monochrome':
      return const Color(0xFF9AA0A8);
    default:
      return PcPresetColors.fallback;
  }
}

class PcPresetColors {
  static const Color fallback = Color(0xFFC9A15E);
}

/// All presets for the desktop list: custom "My Presets" first, then the
/// built-in groups in their registry order.
class PcPresetEntry {
  final String name;
  final String category;
  final ToneAdjustments adj;
  final bool custom;
  const PcPresetEntry({required this.name, required this.category, required this.adj, this.custom = false});
}

List<PcPresetEntry> buildPcPresetEntries() {
  final out = <PcPresetEntry>[];
  for (final p in builtInPresets) {
    out.add(PcPresetEntry(name: p.name, category: p.category, adj: p.adj));
  }
  return out;
}

// ------------------------------------------------------------------ export

/// Decode (honouring EXIF orientation), resize, grade and encode one photo.
/// Top-level so it can run inside [compute] on native builds; on Web it runs
/// inline. Returns null when the source cannot be decoded.
Uint8List? _pcRenderJob(Map<String, dynamic> args) {
  final src = args['bytes'] as Uint8List;
  img.Image? decoded;
  try {
    decoded = img.decodeImage(src);
  } catch (_) {
    decoded = null;
  }
  if (decoded == null) return null;
  img.Image im = decoded;
  try {
    im = img.bakeOrientation(im);
  } catch (_) {}
  final adj = ToneAdjustments.fromJson(Map<String, dynamic>.from(args['adj'] as Map));
  final longEdge = args['longEdge'] as int?;
  // The long-edge limit applies to the finished crop/turn, not the raw source:
  // pre-scale the source so the CPU tone pass runs near the target size.
  final srcSize = Size(im.width.toDouble(), im.height.toDouble());
  final adjusted = adjustedPhotoSize(srcSize, adj);
  final adjustedLong = math.max(adjusted.width, adjusted.height);
  img.Image resizeToLongEdge(img.Image image, int target) {
    final cur = math.max(image.width, image.height);
    if (cur <= 0 || cur == target) return image;
    final scale = target / cur;
    final tw = (image.width * scale).round().clamp(1, 16384);
    final th = (image.height * scale).round().clamp(1, 16384);
    final exif = image.exif;
    final icc = image.iccProfile;
    final resized = img.copyResize(image, width: tw, height: th, interpolation: img.Interpolation.cubic);
    resized.exif = exif;
    if (icc != null) resized.iccProfile = icc;
    return resized;
  }

  if (longEdge != null && longEdge > 0 && adjustedLong > 0) {
    final srcLong = math.max(im.width, im.height);
    final targetSrc = (srcLong * longEdge / adjustedLong).round();
    if (targetSrc > 0 && targetSrc < srcLong) im = resizeToLongEdge(im, targetSrc);
  }
  var out = renderToneImage(im, adj);
  if (longEdge != null && longEdge > 0) out = resizeToLongEdge(out, longEdge);
  final format = args['format'] as String? ?? 'jpeg';
  final quality = (args['quality'] as int? ?? 90).clamp(60, 100);
  try {
    if (format == 'png') return img.encodePng(out, level: 6);
    return img.encodeJpg(out, quality: quality);
  } catch (_) {
    return null;
  }
}

/// Full-resolution, offline export used by the desktop Export dialog.
Future<Uint8List?> renderPcExport({
  required PcPhoto photo,
  required ToneAdjustments adj,
  int? longEdge,
  String format = 'jpeg',
  int quality = 90,
}) {
  return compute(_pcRenderJob, <String, dynamic>{
    'bytes': photo.bytes,
    'adj': adj.toJson(),
    'longEdge': longEdge,
    'format': format,
    'quality': quality,
  });
}
