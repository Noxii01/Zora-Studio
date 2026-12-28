import 'dart:typed_data';

import 'raw_decoder.dart';

/// A photo loaded either from the bundled samples, picked from the device,
/// restored from the in-app library, or captured as a Live Photo.
class PhotoData {
  final Uint8List bytes;
  final String name;
  final bool isSample;

  /// Motion frames of a Live Photo (stills taken in quick succession).
  /// Empty for ordinary still photos; the first still lives in [bytes].
  final List<Uint8List> motion;

  /// Shooting data when this photo came from a camera RAW file. [bytes] then
  /// holds the JPEG preview extracted from the RAW container.
  final RawInfo? raw;

  const PhotoData({
    required this.bytes,
    required this.name,
    this.isSample = false,
    this.motion = const [],
    this.raw,
  });

  bool get isLive => motion.length > 1;
  bool get isRaw => raw != null;
}
