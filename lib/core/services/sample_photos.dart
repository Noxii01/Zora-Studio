import 'package:flutter/services.dart';

import 'photo_data.dart';

/// Bundled high-resolution sample photographs, preloaded once at startup so
/// every tool opens with a real image ready to edit.
class SamplePhotos {
  SamplePhotos._();
  static final List<PhotoData> samples = [];

  static bool get isLoaded => samples.isNotEmpty;

  static Future<void> preload() async {
    if (samples.isNotEmpty) return;
    const files = [
      ['assets/samples/sunset.jpg', 'Golden Hour Lake'],
      ['assets/samples/astro.jpg', 'Milky Way Night'],
      ['assets/samples/alpine.jpg', 'Alpine Lake'],
      ['assets/samples/pano.jpg', 'Coastal Ridge Pano'],
    ];
    for (final f in files) {
      try {
        final data = await rootBundle.load(f[0]);
        samples.add(PhotoData(
          bytes: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          name: f[1],
          isSample: true,
        ));
      } catch (_) {}
    }
  }

  static PhotoData get primary =>
      samples.isNotEmpty ? samples[0] : PhotoData(bytes: Uint8List(0), name: 'Empty');

  static PhotoData byName(String partial) {
    for (final s in samples) {
      if (s.name.toLowerCase().contains(partial.toLowerCase())) return s;
    }
    return primary;
  }

  /// Index-based safe getter cycling through the bundled samples.
  static PhotoData at(int i) {
    if (samples.isEmpty) return primary;
    return samples[i % samples.length];
  }

  static PhotoData get pano => byName('Pano');
  static PhotoData get night => byName('Night');
  static PhotoData get alpine => byName('Alpine');
}
