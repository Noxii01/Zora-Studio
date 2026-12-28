import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/services/photo_data.dart';
import '../../../core/services/sample_photos.dart';
import '../../../core/storage/local_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';

class _FrameOpt {
  final String name;
  final Color color;
  final Color edge;
  final double width;
  const _FrameOpt(this.name, this.color, this.edge, this.width);
}

class _MatOpt {
  final String name;
  final Color color;
  const _MatOpt(this.name, this.color);
}

class _RoomOpt {
  final String name;
  final Color wall, wallLow, floor, skirting, accent, glow;
  final String furnishing;
  final bool bright;
  const _RoomOpt(this.name, this.wall, this.wallLow, this.floor, this.skirting, this.accent, this.glow, this.furnishing,
      {this.bright = false});
}

const List<_FrameOpt> _frames = [
  _FrameOpt('Gallery Black', Color(0xFF16171B), Color(0xFF33363E), 18),
  _FrameOpt('Thin Black', Color(0xFF0E0F12), Color(0xFF292B31), 10),
  _FrameOpt('Gallery White', Color(0xFFF1EEE8), Color(0xFFCFC9BD), 18),
  _FrameOpt('Natural Oak', Color(0xFFC4955F), Color(0xFF8D683E), 18),
  _FrameOpt('Walnut', Color(0xFF5B3B27), Color(0xFF362217), 18),
  _FrameOpt('Gold Leaf', Color(0xFFD4AF37), Color(0xFF997B1D), 15),
];

const List<_MatOpt> _mats = [
  _MatOpt('None', Color(0x00000000)),
  _MatOpt('White', Color(0xFFF8F6F1)),
  _MatOpt('Ivory', Color(0xFFF2E9D8)),
  _MatOpt('Sand', Color(0xFFD9C9AF)),
  _MatOpt('Sage', Color(0xFF9EAD9A)),
  _MatOpt('Charcoal', Color(0xFF262A30)),
  _MatOpt('Ink', Color(0xFF0E1116)),
];

const List<_RoomOpt> _rooms = [
  _RoomOpt('Warm Lounge', Color(0xFF4A4038), Color(0xFF2E2722), Color(0xFF241A13), Color(0xFF2A211B), Color(0xFFE0A458), Color(0xFFFFC46B), 'console'),
  _RoomOpt('Gallery White', Color(0xFFEEEAE3), Color(0xFFDCD8CF), Color(0xFFC4B9A6), Color(0xFFF7F4EE), Color(0xFF2C2C2C), Color(0xFFFFFFFF), 'none', bright: true),
  _RoomOpt('Sage Study', Color(0xFF859484), Color(0xFF677665), Color(0xFF4B3929), Color(0xFFDAD1BC), Color(0xFFD9C7A3), Color(0xFFFFE9B8), 'plant'),
  _RoomOpt('Midnight Den', Color(0xFF1C2533), Color(0xFF131A25), Color(0xFF0F1319), Color(0xFF0A0E14), Color(0xFFF59E0B), Color(0xFFF59E0B), 'lamp'),
  _RoomOpt('Terracotta', Color(0xFFB76B4F), Color(0xFF8E4E37), Color(0xFF4D3324), Color(0xFFE8D2B5), Color(0xFFF3D9B1), Color(0xFFFFD3A1), 'plant'),
  _RoomOpt('Scandi', Color(0xFFEFEBE3), Color(0xFFDCD6CB), Color(0xFFCDA97E), Color(0xFFFFFFFF), Color(0xFF4C6B5C), Color(0xFFFFFFFF), 'lamp', bright: true),
  _RoomOpt('Slate Blue', Color(0xFF47596C), Color(0xFF33424F), Color(0xFF2A2520), Color(0xFF26313C), Color(0xFFE7D7B8), Color(0xFFBFD9F2), 'console'),
  _RoomOpt('Blush Studio', Color(0xFFD9B8B0), Color(0xFFC39B92), Color(0xFF8E7468), Color(0xFFF6E9E4), Color(0xFF7A4E48), Color(0xFFFFE6DF), 'lamp', bright: true),
];

const List<String> _sizes = ['20×25 cm', '30×40 cm', '50×70 cm', '70×100 cm'];

class WallArtTool extends StatefulWidget {
  const WallArtTool({super.key});
  @override
  State<WallArtTool> createState() => _WallArtToolState();
}

class _WallArtToolState extends State<WallArtTool> {
  final GlobalKey _captureKey = GlobalKey();
  final TextEditingController _captionCtl = TextEditingController(text: 'Dolomites');

  PhotoData _photo = SamplePhotos.primary;
  int _frameIdx = 0;
  int _matIdx = 1;
  double _matWidth = 14;
  int _roomIdx = 0;
  int _sizeIdx = 1;
  bool _showCaption = true;

  @override
  void dispose() {
    _captionCtl.dispose();
    super.dispose();
  }

  Future<void> _favourite() async {
    final room = _rooms[_roomIdx];
    final frame = _frames[_frameIdx];
    final mat = _mats[_matIdx];
    await LocalStore.addToList(LocalStore.kWallFavorites, {
      'name': '${room.name} · ${frame.name}',
      'sub': '${_sizes[_sizeIdx]} · ${mat.name == 'None' ? 'no mat' : '${mat.name} mat'} · ${_photo.name}',
    });
    if (!mounted) return;
    setState(() {});
    showToast(context, 'Saved to Wall Art Favourites');
  }

  @override
  Widget build(BuildContext context) {
    final favCount = LocalStore.getJsonList(LocalStore.kWallFavorites).length;
    return ToolScaffold(
      title: 'Wall Art & Frames',
      subtitle: 'Preview prints in real rooms · frames, mats & finishes',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PreviewFrame(
            child: RepaintBoundary(
              key: _captureKey,
              child: _RoomScene(
                room: _rooms[_roomIdx],
                frame: _frames[_frameIdx],
                mat: _mats[_matIdx],
                matWidth: _matIdx == 0 ? 0 : _matWidth,
                bytes: _photo.bytes,
                sizeLabel: _sizes[_sizeIdx],
                caption: _showCaption ? _captionCtl.text.trim() : '',
              ),
            ),
          ),
          const SizedBox(height: 8),
          PhotoInputBar(photo: _photo, onChanged: (p) => setState(() => _photo = p)),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: GhostButton(
                  label: favCount == 0 ? 'Save to favourites' : 'Save to favourites ($favCount)',
                  icon: Icons.favorite_border_rounded,
                  small: true,
                  color: AppColors.pink,
                  onPressed: _favourite,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GhostButton(
                  label: 'Next room',
                  icon: Icons.meeting_room_outlined,
                  small: true,
                  color: AppColors.cyan,
                  onPressed: () => setState(() => _roomIdx = (_roomIdx + 1) % _rooms.length),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _sectionTitle('Room template', Icons.chair_outlined, AppColors.cyan),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < _rooms.length; i++) _swatchTile(_rooms[i].name, _rooms[i].wall, i == _roomIdx, () => setState(() => _roomIdx = i)),
            ],
          ),
          const SizedBox(height: 12),
          _sectionTitle('Frame finish', Icons.crop_free_rounded, AppColors.amber),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < _frames.length; i++) _swatchTile(_frames[i].name, _frames[i].color, i == _frameIdx, () => setState(() => _frameIdx = i), border: _frames[i].edge),
            ],
          ),
          const SizedBox(height: 12),
          _sectionTitle('Matboard', Icons.layers_outlined, AppColors.violet),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < _mats.length; i++)
                _swatchTile(_mats[i].name, i == 0 ? AppColors.cardAlt : _mats[i].color, i == _matIdx, () => setState(() => _matIdx = i),
                    border: AppColors.border, darkText: i == 1 || i == 2 || i == 3 || i == 4),
            ],
          ),
          const SizedBox(height: 8),
          if (_matIdx != 0)
            AppCard(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
              child: ParamSlider(
                label: 'Mat width',
                value: _matWidth,
                min: 4,
                max: 28,
                divisions: 12,
                valueText: '${_matWidth.round()}',
                icon: Icons.border_outer_rounded,
                accent: AppColors.violet,
                onChanged: (v) => setState(() => _matWidth = v),
              ),
            ),
          const SizedBox(height: 10),
          _sectionTitle('Print size', Icons.straighten_rounded, AppColors.green),
          SegPills<String>(
            options: _sizes,
            selected: _sizes[_sizeIdx],
            accent: AppColors.green,
            onSelected: (s) => setState(() => _sizeIdx = _sizes.indexOf(s)),
          ),
          const SizedBox(height: 6),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text('Engraved caption plate', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ),
                    Switch(
                      value: _showCaption,
                      activeTrackColor: AppColors.amber,
                      onChanged: (v) => setState(() => _showCaption = v),
                    ),
                  ],
                ),
                if (_showCaption)
                  AppField(
                    hint: 'Dolomites',
                    controller: _captionCtl,
                    onChanged: (_) => setState(() {}),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SectionCard(
            title: 'Export mockup',
            subtitle: 'Send the room preview to a client or print shop',
            icon: Icons.download_rounded,
            accent: AppColors.green,
            child: ExportBar(
              captureKey: _captureKey,
              baseName: 'zora_wall_${_rooms[_roomIdx].name.toLowerCase().replaceAll(' ', '_')}',
              saveLabel: 'Export Room Mockup',
            ),
          ),
          const SizedBox(height: 10),
          const InfoBanner(
            'Eight room templates, six frame finishes, seven matboard colours and four print sizes — previewed in a proportionally accurate 4:5 mockup. Heart your favourite combinations and find them again in Saved & Presets.',
            color: AppColors.pink,
            icon: Icons.favorite_outline_rounded,
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text, IconData icon, Color color) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 6),
      child: Row(
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Text(text.toUpperCase(),
              style: const TextStyle(fontSize: 10, letterSpacing: 0.9, color: AppColors.muted, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  Widget _swatchTile(String label, Color color, bool selected, VoidCallback onTap, {Color? border, bool darkText = false}) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 130),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppColors.amber.withValues(alpha: 0.12) : AppColors.card,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: selected ? AppColors.amber : AppColors.border, width: selected ? 1.5 : 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: border ?? Colors.white24, width: 1.2),
              ),
            ),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                    color: selected ? AppColors.amber : AppColors.text)),
          ],
        ),
      ),
    );
  }
}

class _RoomScene extends StatelessWidget {
  final _RoomOpt room;
  final _FrameOpt frame;
  final _MatOpt mat;
  final double matWidth;
  final Uint8List bytes;
  final String sizeLabel;
  final String caption;
  const _RoomScene({
    required this.room,
    required this.frame,
    required this.mat,
    required this.matWidth,
    required this.bytes,
    required this.sizeLabel,
    required this.caption,
  });

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 4 / 5,
      child: LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth, h = c.maxHeight;
        final floorH = h * 0.21;
        final frameW = w * 0.56;
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            // wall
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [room.wall, room.wallLow],
                  ),
                ),
              ),
            ),
            // soft light glow behind the frame
            Positioned(
              left: w * 0.08,
              top: h * 0.05,
              width: w * 0.84,
              height: h * 0.68,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [room.glow.withValues(alpha: room.bright ? 0.35 : 0.22), room.glow.withValues(alpha: 0)],
                    stops: const [0.0, 1.0],
                  ),
                ),
              ),
            ),
            // floor
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: floorH,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color.lerp(room.floor, Colors.white, 0.08)!,
                      room.floor,
                    ],
                  ),
                ),
              ),
            ),
            // skirting board
            Positioned(
              left: 0,
              right: 0,
              bottom: floorH,
              height: 6,
              child: ColoredBox(color: room.skirting.withValues(alpha: 0.85)),
            ),
            // furniture
            if (room.furnishing == 'plant') _plant(w, floorH),
            if (room.furnishing == 'lamp') _lamp(w, floorH),
            if (room.furnishing == 'console') _console(w, floorH),
            // window light streak
            Positioned(
              left: -w * 0.1,
              top: h * 0.1,
              width: w * 0.32,
              height: h * 0.72,
              child: Transform.rotate(
                angle: 0.22,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.white.withValues(alpha: room.bright ? 0.16 : 0.08), Colors.white.withValues(alpha: 0)],
                    ),
                  ),
                ),
              ),
            ),
            // framed print
            Positioned(
              left: (w - frameW) / 2,
              top: h * 0.13,
              width: frameW,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: room.bright ? 0.25 : 0.5),
                          blurRadius: 22,
                          offset: const Offset(4, 12),
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                    child: Container(
                      padding: EdgeInsets.all(frame.width * 0.55),
                      decoration: BoxDecoration(
                        color: frame.color,
                        border: Border.all(color: frame.edge, width: 1.2),
                      ),
                      child: Container(
                        padding: EdgeInsets.all(matWidth),
                        color: mat.color,
                        child: AspectRatio(
                          aspectRatio: 4 / 5,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(1),
                            child: PhotoView(bytes: bytes, fit: BoxFit.cover),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (caption.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xE6F7F4EE),
                        borderRadius: BorderRadius.circular(2),
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 5, offset: const Offset(0, 2))],
                      ),
                      child: Text(
                        caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 8, color: Color(0xFF34302B), fontWeight: FontWeight.w700, letterSpacing: 0.6),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            // size + room label
            Positioned(
              left: 10,
              top: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: const Color(0x9905070A), borderRadius: BorderRadius.circular(7)),
                child: Text('${room.name} · $sizeLabel',
                    style: const TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Colors.white70)),
              ),
            ),
            Positioned(
              right: 10,
              bottom: 8,
              child: Text('${frame.name.toUpperCase()} · ${mat.name.toUpperCase()}',
                  style: TextStyle(fontSize: 8.5, letterSpacing: 1.0, fontWeight: FontWeight.w800, color: Colors.white.withValues(alpha: 0.55))),
            ),
          ],
        );
      }),
    );
  }

  Widget _plant(double w, double floorH) {
    final pot = Color.lerp(room.floor, Colors.white, 0.28)!;
    final leaf = const Color(0xFF3F6B4A);
    final leaf2 = const Color(0xFF54875C);
    return Positioned(
      right: w * 0.05,
      bottom: floorH - 6,
      child: SizedBox(
        width: 84,
        height: 150,
        child: Stack(
          alignment: Alignment.bottomCenter,
          children: [
            Positioned(left: 8, bottom: 38, child: Transform.rotate(angle: -0.5, child: _leaf(leaf, 16, 62))),
            Positioned(right: 8, bottom: 42, child: Transform.rotate(angle: 0.5, child: _leaf(leaf2, 16, 66))),
            Positioned(left: 26, bottom: 48, child: Transform.rotate(angle: -0.2, child: _leaf(leaf2, 15, 74))),
            Positioned(right: 24, bottom: 52, child: Transform.rotate(angle: 0.18, child: _leaf(leaf, 15, 70))),
            Positioned(left: 39, bottom: 36, child: _leaf(leaf, 12, 88)),
            Container(
              width: 34,
              height: 40,
              decoration: BoxDecoration(
                color: pot,
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8), top: Radius.circular(3)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _leaf(Color c, double w, double h) {
    return Container(width: w, height: h, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(w)));
  }

  Widget _lamp(double w, double floorH) {
    final shade = room.accent;
    return Positioned(
      left: w * 0.08,
      bottom: floorH - 8,
      child: SizedBox(
        width: 64,
        height: 190,
        child: Stack(
          alignment: Alignment.bottomCenter,
          children: [
            Container(
              width: 3,
              height: 138,
              decoration: BoxDecoration(color: const Color(0xFF23272E), borderRadius: BorderRadius.circular(2)),
            ),
            Positioned(
              bottom: 0,
              child: Container(width: 46, height: 8, decoration: BoxDecoration(color: const Color(0xFF1E2228), borderRadius: BorderRadius.circular(4))),
            ),
            Positioned(
              top: 0,
              child: Container(
                width: 56,
                height: 46,
                decoration: BoxDecoration(
                  color: shade,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(10), bottom: Radius.circular(18)),
                  boxShadow: [BoxShadow(color: shade.withValues(alpha: 0.45), blurRadius: 26, spreadRadius: 4)],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _console(double w, double floorH) {
    final wood = Color.lerp(room.floor, Colors.black, 0.25)!;
    return Positioned(
      left: w * 0.03,
      bottom: floorH - 4,
      child: SizedBox(
        width: 96,
        height: 96,
        child: Stack(
          alignment: Alignment.bottomLeft,
          children: [
            Container(
              width: 96,
              height: 58,
              decoration: BoxDecoration(
                color: wood,
                borderRadius: BorderRadius.circular(3),
                border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
              ),
              child: Center(
                child: Container(width: 32, height: 2, color: Colors.white.withValues(alpha: 0.18)),
              ),
            ),
            Positioned(left: 8, bottom: 0, child: Container(width: 3, height: 16, color: wood)),
            Positioned(right: 8, bottom: 0, child: Container(width: 3, height: 16, color: wood)),
            Positioned(
              left: 56,
              bottom: 58,
              child: Container(
                width: 22,
                height: 30,
                decoration: BoxDecoration(
                  color: room.accent.withValues(alpha: 0.9),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(11), bottom: Radius.circular(4)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
