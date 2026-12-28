import 'package:flutter/material.dart';

import '../../core/services/live_photo_capture.dart';
import '../../core/services/photo_data.dart';
import '../../core/services/photo_library.dart';
import '../../core/theme/app_theme.dart';
import 'photo_input.dart';
import 'ui.dart';

/// Bottom sheet listing every photo saved in the in-app library. Returns the
/// chosen photo's still (or a freshly imported / Live-captured one) so any
/// tool can load it without re-uploading from the device.
Future<PhotoData?> showPhotoLibraryPicker(
  BuildContext context, {
  String title = 'My Photos',
  String importLabel = 'Import from device',
  bool allowImport = true,
}) {
  return showModalBottomSheet<PhotoData>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => _PhotoLibrarySheet(title: title, importLabel: importLabel, allowImport: allowImport),
  );
}

class _PhotoLibrarySheet extends StatefulWidget {
  final String title;
  final String importLabel;
  final bool allowImport;
  const _PhotoLibrarySheet({required this.title, required this.importLabel, required this.allowImport});

  @override
  State<_PhotoLibrarySheet> createState() => _PhotoLibrarySheetState();
}

class _PhotoLibrarySheetState extends State<_PhotoLibrarySheet> {
  bool _busy = false;
  String _busyLabel = '';

  @override
  void initState() {
    super.initState();
    PhotoLibrary.instance.ensureLoaded();
  }

  Future<void> _import() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyLabel = 'Opening gallery…';
    });
    final p = await pickSinglePhoto();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busyLabel = '';
    });
    if (p != null) Navigator.of(context).pop(p);
  }

  Future<void> _captureLive() async {
    if (_busy || !liveCaptureSupported) return;
    setState(() {
      _busy = true;
      _busyLabel = 'Recording Live Photo…';
    });
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        backgroundColor: AppColors.card,
        content: Row(
          children: [
            SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.cyan)),
            SizedBox(width: 14),
            Expanded(
              child: Text(
                'Recording Live Photo…\nHold steady for a moment',
                style: TextStyle(fontSize: 12.5, height: 1.4),
              ),
            ),
          ],
        ),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 120));
    PhotoData? captured;
    try {
      captured = await captureLivePhoto();
    } catch (_) {
      captured = null;
    }
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop(); // close progress dialog
    LibraryPhoto? item;
    if (captured != null) {
      item = await PhotoLibrary.instance.addPhoto(captured, kind: 'live');
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busyLabel = '';
    });
    if (item != null) {
      Navigator.of(context).pop(item.asPhoto);
    } else {
      showToast(context, 'Live Photo capture is not available right now');
    }
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final maxH = mq.size.height * 0.86;
    final gridH = (mq.size.height * 0.42).clamp(150.0, 380.0).toDouble();
    final canLive = liveCaptureSupported;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 14 + mq.viewInsets.bottom),
          child: ListenableBuilder(
            listenable: PhotoLibrary.instance,
            builder: (context, _) {
              final lib = PhotoLibrary.instance;
              final items = lib.items;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: AppColors.amber.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.photo_library_rounded, color: AppColors.amber, size: 18),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(widget.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                            const Text(
                              'Saved automatically on this device · reuse without re-uploading',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10.5, color: AppColors.muted),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: _busy ? null : () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, color: AppColors.muted, size: 20),
                      ),
                    ],
                  ),
                  if (widget.allowImport || canLive) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (widget.allowImport)
                          Expanded(
                            child: GhostButton(
                              label: _busy && _busyLabel.isNotEmpty ? _busyLabel : widget.importLabel,
                              icon: Icons.add_photo_alternate_outlined,
                              small: true,
                              color: AppColors.text,
                              onPressed: _busy ? null : _import,
                            ),
                          ),
                        if (widget.allowImport && canLive) const SizedBox(width: 8),
                        if (canLive)
                          Expanded(
                            child: GhostButton(
                              label: 'Capture Live',
                              icon: Icons.motion_photos_on_rounded,
                              small: true,
                              color: AppColors.cyan,
                              onPressed: _busy ? null : _captureLive,
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  if (!lib.loaded)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Center(child: CircularProgressIndicator(strokeWidth: 2.4, color: AppColors.amber)),
                    )
                  else if (items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(6, 22, 6, 26),
                      child: Column(
                        children: [
                          Icon(Icons.photo_library_outlined, size: 34, color: AppColors.muted),
                          SizedBox(height: 10),
                          Text('No photos saved yet', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                          SizedBox(height: 4),
                          Text(
                            'Photos you import, capture as Live Photos or export from any tool are saved here automatically — pick one to use it again.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 11.5, color: AppColors.muted, height: 1.4),
                          ),
                        ],
                      ),
                    )
                  else
                    SizedBox(
                      height: gridH,
                      child: GridView.builder(
                        padding: EdgeInsets.zero,
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio: 0.8,
                        ),
                        itemCount: items.length,
                        itemBuilder: (context, i) => _tile(items[i]),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _tile(LibraryPhoto p) {
    final chipColor = p.isLive ? AppColors.cyan : (p.isEdited ? AppColors.amber : AppColors.green);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => Navigator.of(context).pop(p.asPhoto),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(borderRadius: BorderRadius.circular(12), child: PhotoView(bytes: p.bytes, fit: BoxFit.cover)),
                Positioned(
                  left: 5,
                  top: 5,
                  child: TinyTag(
                    p.kindLabel,
                    color: chipColor,
                    icon: p.isLive ? Icons.motion_photos_on_rounded : null,
                  ),
                ),
                if (p.isLive)
                  Center(
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(color: const Color(0x9905070A), shape: BoxShape.circle, border: Border.all(color: Colors.white38)),
                      child: const Icon(Icons.play_arrow_rounded, size: 18, color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            p.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
