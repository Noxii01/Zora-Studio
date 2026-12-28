import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/services/photo_picker.dart';
import '../../core/services/photo_data.dart';
import '../../core/services/sample_photos.dart';
import '../../core/theme/app_theme.dart';
import 'photo_library_sheet.dart';
import 'ui.dart';

export '../../core/services/photo_picker.dart';
export 'photo_library_sheet.dart' show showPhotoLibraryPicker;

/// Row with "Sample" (cycles bundled high-res samples), "Pick Photo" (import
/// from the device) and "Library" (reuse any photo already saved inside the
/// app — imports, exports and Live Photos — without uploading it again).
class PhotoInputBar extends StatelessWidget {
  final PhotoData? photo;
  final ValueChanged<PhotoData> onChanged;
  final bool allowSample;
  final bool allowPick;
  final String pickLabel;
  final bool showName;

  const PhotoInputBar({
    super.key,
    required this.photo,
    required this.onChanged,
    this.allowSample = true,
    this.allowPick = true,
    this.pickLabel = 'Pick Photo',
    this.showName = true,
  });

  void _nextSample() {
    if (SamplePhotos.samples.isEmpty) return;
    var idx = SamplePhotos.samples.indexWhere((s) => s.name == photo?.name).clamp(-1, 99);
    final next = SamplePhotos.samples[(idx + 1) % SamplePhotos.samples.length];
    onChanged(next);
  }

  Future<void> _pick() async {
    final p = await pickSinglePhoto();
    if (p != null) onChanged(p);
  }

  Future<void> _openLibrary(BuildContext context) async {
    final p = await showPhotoLibraryPicker(context);
    if (p != null) onChanged(p);
  }

  @override
  Widget build(BuildContext context) {
    final hasActions = allowSample || allowPick;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (hasActions)
          Row(
            children: [
              if (allowSample)
                Expanded(
                  child: GhostButton(
                    label: 'Sample',
                    icon: Icons.auto_awesome_rounded,
                    small: true,
                    color: AppColors.cyan,
                    onPressed: _nextSample,
                  ),
                ),
              if (allowSample && allowPick) const SizedBox(width: 8),
              if (allowPick)
                Expanded(
                  child: GhostButton(
                    label: pickLabel,
                    icon: Icons.add_photo_alternate_outlined,
                    small: true,
                    onPressed: _pick,
                  ),
                ),
              if (allowPick) const SizedBox(width: 8),
              if (allowPick)
                Expanded(
                  child: GhostButton(
                    label: 'Library',
                    icon: Icons.photo_library_outlined,
                    small: true,
                    color: AppColors.amber,
                    onPressed: () => _openLibrary(context),
                  ),
                ),
            ],
          ),
        if (showName && photo != null)
          Padding(
            padding: EdgeInsets.only(top: hasActions ? 5 : 0, right: 2),
            child: Text(
              '${photo!.isLive ? '● LIVE  ·  ' : ''}${photo!.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 10.5,
                color: photo!.isLive ? AppColors.cyan : AppColors.muted,
                fontWeight: photo!.isLive ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
      ],
    );
  }
}

/// Memory image with consistent fit/filter quality and graceful fallback.
class PhotoView extends StatelessWidget {
  final Uint8List bytes;
  final BoxFit fit;
  final ColorFilter? colorFilter;
  const PhotoView({super.key, required this.bytes, this.fit = BoxFit.cover, this.colorFilter});

  @override
  Widget build(BuildContext context) {
    final image = Image.memory(
      bytes,
      fit: fit,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      errorBuilder: (context, error, stack) => const ColoredBox(
        color: AppColors.cardAlt,
        child: Center(child: Icon(Icons.broken_image_outlined, color: AppColors.muted)),
      ),
    );
    if (colorFilter == null) return image;
    return ColorFiltered(colorFilter: colorFilter!, child: image);
  }
}

/// Placeholder shown when no photo is available.
class NoPhotoHint extends StatelessWidget {
  const NoPhotoHint({super.key});
  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 180,
      child: Center(
        child: Text('Pick a photo to begin', style: TextStyle(color: AppColors.muted, fontSize: 12)),
      ),
    );
  }
}
