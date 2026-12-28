import 'dart:typed_data';

/// One file chosen in the import dialog. The bytes are read lazily so a batch
/// of large camera RAW files never sits in memory all at once.
class PickedFileRef {
  final String name;
  final Future<Uint8List> Function() readBytes;

  const PickedFileRef({required this.name, required this.readBytes});
}
