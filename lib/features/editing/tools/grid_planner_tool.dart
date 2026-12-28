import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../../../core/services/export_service.dart';
import '../../../core/services/image_utils.dart';
import '../../../core/services/sample_photos.dart';
import '../../../core/storage/local_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';

const int _kCols = 3;
final Map<String, Uint8List> _thumbCache = {};

Future<Uint8List?> _sampleThumb(int index) async {
  final s = SamplePhotos.at(index);
  if (s.bytes.isEmpty) return null;
  final key = '${s.name}_${s.bytes.length}';
  final hit = _thumbCache[key];
  if (hit != null) return hit;
  final t = await makeThumbJpeg(s.bytes, maxDim: 480, quality: 78);
  if (t != null) _thumbCache[key] = t;
  return t;
}

class GridPlannerTool extends StatefulWidget {
  const GridPlannerTool({super.key});
  @override
  State<GridPlannerTool> createState() => _GridPlannerToolState();
}

class _GridPlannerToolState extends State<GridPlannerTool> {
  final GlobalKey _captureKey = GlobalKey();

  int _rows = 2;
  List<Uint8List?> _tiles = List<Uint8List?>.filled(_kCols * 2, null);
  int? _sel;
  bool _loading = true;
  bool _busy = false;
  int _cursor = 0;

  int get _count => _kCols * _rows;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final saved = LocalStore.getJsonMap(LocalStore.kGridPlanner);
    if (saved != null && saved['rows'] is num && saved['tiles'] is List) {
      final rows = (saved['rows'] as num).toInt().clamp(1, 4);
      final raw = saved['tiles'] as List;
      final tiles = <Uint8List?>[];
      for (var i = 0; i < _kCols * rows; i++) {
        if (i < raw.length && raw[i] is String && (raw[i] as String).isNotEmpty) {
          try {
            tiles.add(base64Decode(raw[i] as String));
          } catch (_) {
            tiles.add(null);
          }
        } else {
          tiles.add(null);
        }
      }
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _tiles = tiles;
        _loading = false;
      });
      return;
    }
    // First run: seed with bundled sample photos.
    await _seedSamples();
  }

  Future<void> _seedSamples() async {
    setState(() => _loading = true);
    final tiles = List<Uint8List?>.filled(_count, null);
    for (var i = 0; i < _count; i++) {
      tiles[i] = await _sampleThumb(_cursor + i);
    }
    _cursor = (_cursor + _count) % (SamplePhotos.samples.isEmpty ? 1 : SamplePhotos.samples.length);
    if (!mounted) return;
    setState(() {
      _tiles = tiles;
      _loading = false;
      _sel = null;
    });
    await _persist();
  }

  Future<void> _persist() async {
    final map = <String, dynamic>{
      'rows': _rows,
      'tiles': [for (final t in _tiles) t == null ? '' : base64Encode(t)],
      'ts': DateTime.now().millisecondsSinceEpoch,
    };
    await LocalStore.setJsonMap(LocalStore.kGridPlanner, map);
  }

  void _setRows(int r) {
    setState(() {
      _rows = r;
      final n = _kCols * r;
      final next = List<Uint8List?>.filled(n, null);
      for (var i = 0; i < n && i < _tiles.length; i++) {
        next[i] = _tiles[i];
      }
      _tiles = next;
      _sel = null;
    });
    _fillEmptyWithSamples();
  }

  Future<void> _fillEmptyWithSamples() async {
    var changed = false;
    for (var i = 0; i < _tiles.length; i++) {
      if (_tiles[i] == null) {
        final t = await _sampleThumb(_cursor);
        _cursor = (_cursor + 1) % (SamplePhotos.samples.isEmpty ? 1 : SamplePhotos.samples.length);
        if (t != null) {
          _tiles[i] = t;
          changed = true;
        }
      }
    }
    if (!changed || !mounted) return;
    setState(() {});
    await _persist();
  }

  Future<void> _assignSample() async {
    final i = _sel;
    if (i == null) return;
    final t = await _sampleThumb(_cursor);
    _cursor = (_cursor + 1) % (SamplePhotos.samples.isEmpty ? 1 : SamplePhotos.samples.length);
    if (t == null || !mounted) return;
    setState(() => _tiles[i] = t);
    await _persist();
  }

  Future<void> _pickInto() async {
    final i = _sel;
    if (i == null) return;
    final p = await showPhotoLibraryPicker(context, title: 'Photo for this grid cell', importLabel: 'Import from device');
    if (p == null || !mounted) return;
    final t = await makeThumbJpeg(p.bytes, maxDim: 480, quality: 78);
    if (t == null || !mounted) return;
    setState(() => _tiles[i] = t);
    await _persist();
  }

  void _clearSelected() {
    final i = _sel;
    if (i == null) return;
    setState(() {
      _tiles[i] = null;
      _sel = null;
    });
    _persist();
  }

  void _moveSelected(int dir) {
    final i = _sel;
    if (i == null) return;
    int j = i;
    final r = i ~/ _kCols, c = i % _kCols;
    switch (dir) {
      case 0: // left
        if (c == 0) return;
        j = i - 1;
      case 1: // right
        if (c == _kCols - 1) return;
        j = i + 1;
      case 2: // up
        if (r == 0) return;
        j = i - _kCols;
      case 3: // down
        if (r == _rows - 1) return;
        j = i + _kCols;
    }
    setState(() {
      final tmp = _tiles[j];
      _tiles[j] = _tiles[i];
      _tiles[i] = tmp;
      _sel = j;
    });
    _persist();
  }

  void _tapTile(int i) {
    setState(() {
      if (_sel == null) {
        _sel = i;
      } else if (_sel == i) {
        _sel = null;
      } else {
        final a = _sel!;
        final tmp = _tiles[a];
        _tiles[a] = _tiles[i];
        _tiles[i] = tmp;
        _sel = null;
      }
    });
    if (_sel == null) _persist();
  }

  Future<void> _autoSlice() async {
    if (_busy) return;
    final p = await showPhotoLibraryPicker(context, title: 'Slice a photo into a grid', importLabel: 'Import from device');
    if (p == null || !mounted) return;
    setState(() => _busy = true);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    try {
      final tiles = await compute(_sliceProfileGrid, <String, dynamic>{'bytes': p.bytes, 'cols': _kCols, 'rows': _rows});
      if (tiles.isEmpty) {
        if (mounted) showToast(context, 'Could not slice that image');
      } else {
        setState(() {
          for (var i = 0; i < _tiles.length && i < tiles.length; i++) {
            _tiles[i] = tiles[i];
          }
          _sel = null;
        });
        await _persist();
        if (mounted) showToast(context, 'Sliced ${tiles.length} tiles from screenshot');
      }
    } catch (_) {
      if (mounted) showToast(context, 'Could not slice that image');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportTiles() async {
    if (_busy) return;
    var n = 0;
    for (var i = 0; i < _tiles.length; i++) {
      final t = _tiles[i];
      if (t == null) continue;
      final name = 'zora_grid_tile_${(i + 1).toString().padLeft(2, '0')}.jpg';
      await ExportService.saveBytes(t, filename: name, mime: 'image/jpeg');
      n++;
    }
    if (mounted) showToast(context, n == 0 ? 'No tiles to export yet' : '$n tiles exported');
  }

  @override
  Widget build(BuildContext context) {
    final sel = _sel;
    return ToolScaffold(
      title: 'Grid Planner',
      subtitle: 'Plan your profile grid · persisted on device · auto-slice screenshots',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                child: Column(
                  children: [
                    CircularProgressIndicator(color: AppColors.amber),
                    SizedBox(height: 12),
                    Text('Preparing preview tiles from bundled samples…', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
                  ],
                ),
              ),
            )
          else ...[
            _preview(),
            const SizedBox(height: 6),
            Text(
              sel == null
                  ? 'Tap a tile to select it · tap a second tile to swap their positions. Changes save automatically.'
                  : 'Tile ${sel + 1} selected — choose a new photo, nudge it, or tap another tile to swap.',
              style: const TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.35),
            ),
            const SizedBox(height: 8),
            if (sel != null) _selectionBar(sel),
            const SizedBox(height: 8),
            AppCard(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('GRID HEIGHT · 3 COLUMNS',
                      style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  SegPills<int>(
                    options: const [1, 2, 3, 4],
                    selected: _rows,
                    labelOf: (r) => '$r row${r == 1 ? '' : 's'} · ${3 * r} tiles',
                    accent: AppColors.amber,
                    onSelected: _setRows,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: GhostButton(
                          label: _busy ? 'Slicing…' : 'Auto-slice screenshot',
                          icon: Icons.content_cut_rounded,
                          small: true,
                          color: AppColors.cyan,
                          onPressed: _busy ? null : _autoSlice,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: GhostButton(
                          label: 'Reset samples',
                          icon: Icons.auto_awesome_rounded,
                          small: true,
                          color: AppColors.amber,
                          onPressed: _busy ? null : _seedSamples,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Pick a screenshot of any 3-column grid (for example an old profile feed). Grid Planner centre-crops it to the current rows and slices it into tiles automatically.',
                    style: TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.4),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            SectionCard(
              title: 'Export',
              subtitle: 'Everything stays on this device — no account, no cloud',
              icon: Icons.download_rounded,
              accent: AppColors.green,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExportBar(
                    captureKey: _captureKey,
                    baseName: 'zora_grid_planner',
                    saveLabel: 'Export Grid Sheet (PNG)',
                    defaultLongEdge: 2048,
                  ),
                  const SizedBox(height: 6),
                  GhostButton(
                    label: 'Export tiles as separate JPGs',
                    icon: Icons.grid_view_rounded,
                    small: true,
                    color: AppColors.cyan,
                    onPressed: _busy ? null : _exportTiles,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            const InfoBanner(
              'Grid Planner keeps your layout in local storage on this device, so you can close the app and keep planning. Reorder tiles by swapping, or fill the grid from a screenshot of an existing feed.',
              color: AppColors.amber,
              icon: Icons.save_outlined,
            ),
          ],
        ],
      ),
    );
  }

  Widget _selectionBar(int sel) {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TinyTag('TILE ${sel + 1}', color: AppColors.amber),
              const SizedBox(width: 8),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      GhostButton(label: 'Sample', icon: Icons.auto_awesome_rounded, small: true, color: AppColors.cyan, onPressed: _assignSample),
                      const SizedBox(width: 6),
                      GhostButton(label: 'Pick Photo', icon: Icons.add_photo_alternate_outlined, small: true, onPressed: _pickInto),
                      const SizedBox(width: 6),
                      GhostButton(label: 'Clear', icon: Icons.close_rounded, small: true, color: AppColors.red, onPressed: _clearSelected),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Expanded(
                child: Text('Move tile', style: TextStyle(fontSize: 11, color: AppColors.muted, fontWeight: FontWeight.w600)),
              ),
              _nudge(Icons.arrow_back_rounded, 'Left', () => _moveSelected(0)),
              const SizedBox(width: 6),
              _nudge(Icons.arrow_forward_rounded, 'Right', () => _moveSelected(1)),
              const SizedBox(width: 6),
              _nudge(Icons.arrow_upward_rounded, 'Up', () => _moveSelected(2)),
              const SizedBox(width: 6),
              _nudge(Icons.arrow_downward_rounded, 'Down', () => _moveSelected(3)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _nudge(IconData icon, String tip, VoidCallback onTap) {
    return Tooltip(
      message: tip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 32,
          height: 30,
          decoration: BoxDecoration(color: AppColors.cardAlt, borderRadius: BorderRadius.circular(9), border: Border.all(color: AppColors.border)),
          child: Icon(icon, size: 15, color: AppColors.text),
        ),
      ),
    );
  }

  Widget _preview() {
    return PreviewFrame(
      child: LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        final gridH = w * _rows / _kCols;
        final sel = _sel;
        return SizedBox(
          width: w,
          height: gridH,
          child: Stack(
            children: [
              RepaintBoundary(
                key: _captureKey,
                child: SizedBox(
                  width: w,
                  height: gridH,
                  child: ColoredBox(
                    color: const Color(0xFF0B0D11),
                    child: Column(
                      children: [
                        for (var r = 0; r < _rows; r++)
                          Expanded(
                            child: Row(
                              children: [
                                for (var col = 0; col < _kCols; col++)
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.all(1.5),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(3),
                                        child: _cell(r * _kCols + col),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              // selection ring + hit targets live outside the capture boundary
              for (var r = 0; r < _rows; r++)
                for (var col = 0; col < _kCols; col++)
                  Positioned(
                    left: col * w / _kCols,
                    top: r * gridH / _rows,
                    width: w / _kCols,
                    height: gridH / _rows,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _tapTile(r * _kCols + col),
                      child: sel == r * _kCols + col
                          ? IgnorePointer(
                              child: Container(
                                margin: const EdgeInsets.all(1.5),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: AppColors.amber, width: 2.4),
                                ),
                              ),
                            )
                          : const SizedBox.expand(),
                    ),
                  ),
            ],
          ),
        );
      }),
    );
  }

  Widget _cell(int i) {
    final t = i < _tiles.length ? _tiles[i] : null;
    if (t == null) {
      return const ColoredBox(
        color: AppColors.cardAlt,
        child: Center(child: Icon(Icons.add_photo_alternate_outlined, size: 18, color: AppColors.muted)),
      );
    }
    return Image.memory(t, fit: BoxFit.cover, gaplessPlayback: true);
  }
}

/// Slices a screenshot of a [cols]×[rows] grid into square preview tiles.
List<Uint8List> _sliceProfileGrid(Map<String, dynamic> args) {
  try {
    final bytes = args['bytes'] as Uint8List;
    final cols = args['cols'] as int;
    final rows = args['rows'] as int;
    final im = img.decodeImage(bytes);
    if (im == null) return const [];
    final aspect = cols / rows;
    final srcAspect = im.width / im.height;
    int cw, ch, x0, y0;
    if (srcAspect > aspect) {
      ch = im.height;
      cw = (im.height * aspect).round().clamp(1, im.width);
      x0 = (im.width - cw) ~/ 2;
      y0 = 0;
    } else {
      cw = im.width;
      ch = (im.width / aspect).round().clamp(1, im.height);
      x0 = 0;
      y0 = (im.height - ch) ~/ 2;
    }
    final cellW = cw ~/ cols, cellH = ch ~/ rows;
    const outSize = 420;
    final out = <Uint8List>[];
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final crop = img.copyCrop(im, x: x0 + c * cellW, y: y0 + r * cellH, width: cellW, height: cellH);
        final small = img.copyResize(crop, width: outSize, height: outSize, interpolation: img.Interpolation.average);
        out.add(img.encodeJpg(small, quality: 78));
      }
    }
    return out;
  } catch (_) {
    return const [];
  }
}
