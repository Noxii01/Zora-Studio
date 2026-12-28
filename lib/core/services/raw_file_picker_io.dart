import 'picked_file_ref.dart';

/// Non-web platforms (Android / iOS) use `image_picker`, which already
/// supports multiple selection there. Returning null tells the picker to fall
/// back to it.
Future<List<PickedFileRef>?> pickPhotoFiles({required int limit}) async => null;
