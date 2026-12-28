import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/services/image_utils.dart';
import '../../../core/services/photo_data.dart';
import '../../../core/services/sample_photos.dart';
import '../../../core/storage/local_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';

const String _kStoryboardKey = 'fotografia.storyboard';
const int _kMaxShots = 8;
const int _kMinShots = 2;

const List<String> _shotTypes = [
  'Establishing',
  'Wide',
  'Medium',
  'Close-Up',
  'Detail',
  'Portrait',
  'Over-the-Shoulder',
];

const List<Color> _shotTypeColors = [
  AppColors.cyan,
  AppColors.blue,
  AppColors.amber,
  AppColors.orange,
  AppColors.pink,
  AppColors.violet,
  AppColors.green,
];

class _Shot {
  String title;
  String notes;
  String type;
  int seconds;
  Uint8List thumb;
  String photoName;

  _Shot({
    required this.title,
    required this.notes,
    required this.type,
    required this.seconds,
    required this.thumb,
    required this.photoName,
  });

  Map<String, dynamic> toJson() => {
        'title': title,
        'notes': notes,
        'type': type,
        'seconds': seconds,
        'thumb': base64Encode(thumb),
        'photoName': photoName,
      };

  static _Shot? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    try {
      final thumb = base64Decode((raw['thumb'] ?? '').toString());
      if (thumb.isEmpty) return null;
      final type = _shotTypes.contains(raw['type']) ? raw['type'] as String : 'Medium';
      return _Shot(
        title: (raw['title'] ?? 'Untitled shot').toString(),
        notes: (raw['notes'] ?? '').toString(),
        type: type,
        seconds: ((raw['seconds'] as num?)?.toInt() ?? 3).clamp(1, 12),
        thumb: thumb,
        photoName: (raw['photoName'] ?? 'Photo').toString(),
      );
    } catch (_) {
      return null;
    }
  }
}

final Map<String, Uint8List> _seedThumbCache = {};

Future<Uint8List?> _thumbFor(PhotoData p) async {
  final cached = _seedThumbCache[p.name];
  if (cached != null) return cached;
  final t = await makeThumbJpeg(p.bytes, maxDim: 720, quality: 80);
  if (t != null) _seedThumbCache[p.name] = t;
  return t;
}

class StoryboardTool extends StatefulWidget {
  const StoryboardTool({super.key});
  @override
  State<StoryboardTool> createState() => _StoryboardToolState();
}

class _StoryboardToolState extends State<StoryboardTool> {
  final GlobalKey _captureKey = GlobalKey();
  final TextEditingController _titleCtl = TextEditingController(text: 'Golden Hour Story');
  final TextEditingController _subCtl = TextEditingController(text: 'Dolomites · sunset shoot');

  List<_Shot> _shots = [];
  bool _loading = true;
  Timer? _persistTimer;
  int _sampleCursor = 0;

  int get _totalSeconds => _shots.fold(0, (s, e) => s + e.seconds);

  @override
  void initState() {
    super.initState();
    _restore();
  }

  @override
  void dispose() {
    _persistTimer?.cancel();
    _titleCtl.dispose();
    _subCtl.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    try {
      final raw = LocalStore.getString(_kStoryboardKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final shots = <_Shot>[];
          final list = decoded['shots'];
          if (list is List) {
            for (final item in list) {
              final s = _Shot.fromJson(item);
              if (s != null) shots.add(s);
            }
          }
          if (shots.length >= _kMinShots) {
            if (!mounted) return;
            setState(() {
              _shots = shots.take(_kMaxShots).toList();
              _titleCtl.text = (decoded['title'] ?? _titleCtl.text).toString();
              _subCtl.text = (decoded['sub'] ?? _subCtl.text).toString();
              _loading = false;
            });
            return;
          }
        }
      }
    } catch (_) {
      // Corrupt draft — fall through to fresh defaults.
    }
    await _seedDefaults();
  }

  Future<void> _seedDefaults() async {
    final seeds = <List<dynamic>>[
      ['Wide establishing', 'Alpenglow hits the ridge as the lake settles.', 'Establishing', 4, 0],
      ['The reveal', 'Track slowly toward the still water for a mirror frame.', 'Wide', 3, 2],
      ['Colour detail', 'Find warm and cool contrast in the reflections.', 'Medium', 3, 1],
      ['Closing frame', 'Hold on the last light and let the scene breathe.', 'Close-Up', 2, 3],
    ];
    final shots = <_Shot>[];
    for (final s in seeds) {
      final p = SamplePhotos.at(s[4] as int);
      final thumb = await _thumbFor(p);
      shots.add(_Shot(
        title: s[0] as String,
        notes: s[1] as String,
        type: s[2] as String,
        seconds: s[3] as int,
        thumb: thumb ?? Uint8List(0),
        photoName: p.name,
      ));
    }
    if (!mounted) return;
    setState(() {
      _shots = shots;
      _loading = false;
      _titleCtl.text = 'Golden Hour Story';
      _subCtl.text = 'Dolomites · sunset shoot';
    });
    await _persist();
  }

  Future<void> _persist() async {
    _persistTimer?.cancel();
    try {
      final doc = <String, dynamic>{
        'title': _titleCtl.text.trim(),
        'sub': _subCtl.text.trim(),
        'shots': [for (final s in _shots) s.toJson()],
        'ts': DateTime.now().millisecondsSinceEpoch,
      };
      await LocalStore.setString(_kStoryboardKey, jsonEncode(doc));
    } catch (_) {
      // Storage is best-effort.
    }
  }

  void _persistSoon() {
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 350), _persist);
  }

  Future<void> _resetAll() async {
    setState(() {
      _loading = true;
      _shots = [];
    });
    await _seedDefaults();
  }

  Future<void> _addShot() async {
    if (_shots.length >= _kMaxShots) return;
    final p = SamplePhotos.at(_sampleCursor);
    _sampleCursor = SamplePhotos.samples.isEmpty ? 0 : (_sampleCursor + 1) % SamplePhotos.samples.length;
    final thumb = await _thumbFor(p);
    if (!mounted) return;
    setState(() {
      _shots.add(_Shot(
        title: 'New shot',
        notes: '',
        type: 'Medium',
        seconds: 3,
        thumb: thumb ?? Uint8List(0),
        photoName: p.name,
      ));
    });
    _persist();
  }

  void _remove(int i) {
    if (_shots.length <= _kMinShots) {
      showToast(context, 'A storyboard needs at least $_kMinShots shots');
      return;
    }
    setState(() => _shots.removeAt(i));
    _persist();
  }

  void _move(int i, int dir) {
    final j = i + dir;
    if (j < 0 || j >= _shots.length) return;
    setState(() {
      final s = _shots.removeAt(i);
      _shots.insert(j, s);
    });
    _persist();
  }

  Color _typeColor(String type) {
    final idx = _shotTypes.indexOf(type);
    return _shotTypeColors[idx < 0 ? 2 : idx % _shotTypeColors.length];
  }

  Future<void> _editShot(int index) async {
    final shot = _shots[index];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (sheetCtx) => _ShotEditor(
        shot: shot,
        index: index,
        sampleCursor: () {
          final p = SamplePhotos.at(_sampleCursor);
          _sampleCursor = SamplePhotos.samples.isEmpty ? 0 : (_sampleCursor + 1) % SamplePhotos.samples.length;
          return p;
        },
        typeColor: _typeColor,
        onChanged: () {
          if (mounted) setState(() {});
          _persistSoon();
        },
      ),
    );
    if (mounted) {
      setState(() {});
      _persist();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const ToolScaffold(
        title: 'Storyboard',
        subtitle: 'Plan shots · auto-saved draft · export a full sheet',
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: 60),
          child: Center(
            child: Column(
              children: [
                CircularProgressIndicator(color: AppColors.amber),
                SizedBox(height: 14),
                Text('Preparing your storyboard…', style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
              ],
            ),
          ),
        ),
      );
    }
    return ToolScaffold(
      title: 'Storyboard',
      subtitle: 'Plan shots · auto-saved draft · export a full sheet',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PreviewFrame(
            child: AspectRatio(
              aspectRatio: 4 / 3,
              child: RepaintBoundary(
                key: _captureKey,
                // Fixed 480×360 logical sheet scaled to the preview, so the
                // layout is identical on every screen size and export scale.
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: SizedBox(
                    width: 480,
                    height: 360,
                    child: _sheet(),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(Icons.save_outlined, size: 13, color: AppColors.muted),
              const SizedBox(width: 5),
              const Expanded(
                child: Text('Draft saves automatically on this device.',
                    style: TextStyle(fontSize: 10.5, color: AppColors.muted)),
              ),
              TinyTag('${_shots.length} SHOTS · ${_totalSeconds}s', color: AppColors.amber),
            ],
          ),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppField(
                  label: 'Storyboard title',
                  hint: 'Golden Hour Story',
                  controller: _titleCtl,
                  onChanged: (_) {
                    setState(() {});
                    _persistSoon();
                  },
                ),
                const SizedBox(height: 8),
                AppField(
                  label: 'Location / shoot note',
                  hint: 'Dolomites · sunset shoot',
                  controller: _subCtl,
                  onChanged: (_) {
                    setState(() {});
                    _persistSoon();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: PrimaryButton(
                  label: _shots.length >= _kMaxShots ? 'Shot limit reached (8)' : 'Add shot (${_shots.length}/$_kMaxShots)',
                  icon: Icons.add_rounded,
                  color: AppColors.amber,
                  onPressed: _shots.length >= _kMaxShots ? null : _addShot,
                ),
              ),
              const SizedBox(width: 8),
              GhostButton(
                label: 'Reset',
                icon: Icons.restart_alt_rounded,
                color: AppColors.cyan,
                onPressed: _resetAll,
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Tap any shot to edit its title, notes, shot type, duration and thumbnail. Use the arrows to reorder — the sheet updates live and exports in reading order.',
            style: TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.4),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < _shots.length; i++) _shotRow(i),
          const SizedBox(height: 6),
          SectionCard(
            title: 'Export storyboard',
            subtitle: 'One print-ready planning sheet at 1080p, 2K or 4K',
            icon: Icons.download_rounded,
            accent: AppColors.green,
            child: ExportBar(
              captureKey: _captureKey,
              baseName: 'zora_storyboard',
              saveLabel: 'Export Storyboard Sheet',
              defaultLongEdge: 2560,
            ),
          ),
          const SizedBox(height: 10),
          const InfoBanner(
            'Storyboard is your pre-production scratchpad: sketch the narrative, assign a reference frame to each beat, and estimate shot lengths. It works fully offline, keeps your draft on this device, and exports a clean sheet you can print or share with a model or client.',
            color: AppColors.amber,
            icon: Icons.movie_filter_outlined,
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------- sheet
  Widget _sheet() {
    final title = _titleCtl.text.trim();
    final sub = _subCtl.text.trim();
    final n = _shots.length;
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF161C26), Color(0xFF0A0D12)],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 3,
                height: 28,
                margin: const EdgeInsets.only(top: 1),
                decoration: BoxDecoration(color: AppColors.amber, borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.isEmpty ? 'Untitled Storyboard' : title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.text, letterSpacing: -0.2, height: 1.2),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      sub.isEmpty ? 'Shot plan' : sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 8.5, color: AppColors.muted, fontWeight: FontWeight.w500, letterSpacing: 0.4, height: 1.2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text('STORYBOARD',
                      style: TextStyle(fontSize: 7.5, letterSpacing: 1.8, fontWeight: FontWeight.w800, color: AppColors.amber, height: 1.2)),
                  const SizedBox(height: 3),
                  Text('$n SHOTS · ${_totalSeconds}s RUNTIME',
                      style: const TextStyle(fontSize: 7.5, letterSpacing: 0.7, fontWeight: FontWeight.w700, color: AppColors.muted, height: 1.2)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          const SizedBox(height: 8),
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              const cols = 2;
              const gap = 7.0;
              final rows = (n / cols).ceil();
              final tw = (c.maxWidth - gap) / cols;
              final th = ((c.maxHeight - gap * (rows - 1)) / rows).clamp(24.0, 132.0);
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [for (var i = 0; i < n; i++) _sheetCard(i, tw, th)],
              );
            }),
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Text('ZORA · SHOT PLAN',
                  style: TextStyle(
                      fontSize: 6.5, letterSpacing: 1.5, fontWeight: FontWeight.w700, color: Colors.white.withValues(alpha: 0.3))),
              const Spacer(),
              Text('${n - 1} CUTS',
                  style: TextStyle(
                      fontSize: 6.5, letterSpacing: 1.5, fontWeight: FontWeight.w700, color: Colors.white.withValues(alpha: 0.3))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sheetCard(int i, double tw, double th) {
    final shot = _shots[i];
    final tc = _typeColor(shot.type);
    final thumbW = (th * 0.95).clamp(0.0, tw * 0.44);
    final pad = (th * 0.08).clamp(4.0, 10.0);
    final titleFs = (th * 0.15).clamp(7.0, 16.0);
    final notesFs = (th * 0.115).clamp(6.0, 10.5);
    final metaFs = (th * 0.105).clamp(5.5, 9.0);
    final badgeFs = (th * 0.105).clamp(5.5, 9.0);
    return Container(
      width: tw,
      height: th,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFF1A212C),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: thumbW,
            child: Stack(
              fit: StackFit.expand,
              children: [
                shot.thumb.isEmpty
                    ? const ColoredBox(
                        color: AppColors.cardAlt,
                        child: Center(child: Icon(Icons.photo_outlined, size: 14, color: AppColors.muted)),
                      )
                    : PhotoView(bytes: shot.thumb, fit: BoxFit.cover),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x55000000), Color(0x00000000)],
                    ),
                  ),
                ),
                Positioned(
                  left: 3,
                  top: 3,
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: (th * 0.045).clamp(2.5, 5.0), vertical: 1.2),
                    decoration: BoxDecoration(color: const Color(0xCC05070A), borderRadius: BorderRadius.circular(4)),
                    child: Text(
                      '${i + 1}'.padLeft(2, '0'),
                      style: TextStyle(fontSize: badgeFs, fontWeight: FontWeight.w800, color: AppColors.amber, letterSpacing: 0.4, height: 1.15),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(pad, pad, pad * 0.8, pad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          shot.title.isEmpty ? 'Untitled shot' : shot.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: titleFs, fontWeight: FontWeight.w800, color: AppColors.text, height: 1.2, letterSpacing: -0.1),
                        ),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '${shot.seconds}s',
                        style: TextStyle(
                          fontSize: metaFs,
                          fontWeight: FontWeight.w800,
                          color: AppColors.amber,
                          height: 1.2,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  Expanded(
                    child: shot.notes.trim().isNotEmpty
                        ? Padding(
                            padding: EdgeInsets.only(top: (th * 0.03).clamp(1.0, 3.0)),
                            child: Text(
                              shot.notes.trim(),
                              maxLines: th >= 92 ? 3 : (th >= 60 ? 2 : 1),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: notesFs, color: AppColors.muted, height: 1.3),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                  Container(
                    padding: EdgeInsets.symmetric(horizontal: (th * 0.05).clamp(3.0, 6.0), vertical: (th * 0.022).clamp(1.0, 2.4)),
                    decoration: BoxDecoration(color: tc.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(4)),
                    child: Text(
                      shot.type.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: metaFs, fontWeight: FontWeight.w800, color: tc, letterSpacing: 0.5, height: 1.15),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------------------- edit list
  Widget _shotRow(int i) {
    final shot = _shots[i];
    final tc = _typeColor(shot.type);
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(9, 8, 4, 8),
        onTap: () => _editShot(i),
        child: Row(
          children: [
            SizedBox(
              width: 22,
              child: Text(
                '${i + 1}'.padLeft(2, '0'),
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.amber, letterSpacing: 0.4),
              ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: SizedBox(
                width: 52,
                height: 38,
                child: shot.thumb.isEmpty
                    ? const ColoredBox(
                        color: AppColors.cardAlt,
                        child: Center(child: Icon(Icons.photo_outlined, size: 15, color: AppColors.muted)),
                      )
                    : PhotoView(bytes: shot.thumb, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    shot.title.isEmpty ? 'Untitled shot' : shot.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.text),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Container(width: 6, height: 6, decoration: BoxDecoration(color: tc, shape: BoxShape.circle)),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '${shot.type} · ${shot.seconds}s${shot.notes.trim().isEmpty ? '' : ' · ${shot.notes.trim()}'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10, color: AppColors.muted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            _miniBtn(Icons.arrow_upward_rounded, 'Move up', i == 0 ? null : () => _move(i, -1)),
            _miniBtn(Icons.arrow_downward_rounded, 'Move down', i == _shots.length - 1 ? null : () => _move(i, 1)),
            _miniBtn(Icons.delete_outline_rounded, 'Remove shot', _shots.length <= _kMinShots ? null : () => _remove(i)),
          ],
        ),
      ),
    );
  }

  Widget _miniBtn(IconData icon, String tip, VoidCallback? onPressed) {
    return IconButton(
      tooltip: tip,
      onPressed: onPressed,
      icon: Icon(icon, size: 17, color: onPressed == null ? AppColors.muted.withValues(alpha: 0.35) : AppColors.muted),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 30, height: 34),
      visualDensity: VisualDensity.compact,
    );
  }
}

/// Bottom-sheet editor for one storyboard shot.
class _ShotEditor extends StatefulWidget {
  final _Shot shot;
  final int index;
  final PhotoData Function() sampleCursor;
  final Color Function(String) typeColor;
  final VoidCallback onChanged;
  const _ShotEditor({
    required this.shot,
    required this.index,
    required this.sampleCursor,
    required this.typeColor,
    required this.onChanged,
  });

  @override
  State<_ShotEditor> createState() => _ShotEditorState();
}

class _ShotEditorState extends State<_ShotEditor> {
  late final TextEditingController _titleCtl;
  late final TextEditingController _notesCtl;
  bool _thumbBusy = false;

  @override
  void initState() {
    super.initState();
    _titleCtl = TextEditingController(text: widget.shot.title);
    _notesCtl = TextEditingController(text: widget.shot.notes);
  }

  @override
  void dispose() {
    _titleCtl.dispose();
    _notesCtl.dispose();
    super.dispose();
  }

  Future<void> _cycleSample() async {
    if (_thumbBusy) return;
    setState(() => _thumbBusy = true);
    final p = widget.sampleCursor();
    final t = await _thumbFor(p);
    if (!mounted) return;
    setState(() {
      _thumbBusy = false;
      if (t != null) {
        widget.shot.thumb = t;
        widget.shot.photoName = p.name;
      }
    });
    widget.onChanged();
  }

  Future<void> _pickPhoto() async {
    if (_thumbBusy) return;
    final p = await showPhotoLibraryPicker(context, title: 'Photo for this shot', importLabel: 'Import from device');
    if (p == null || !mounted) return;
    setState(() => _thumbBusy = true);
    final t = await makeThumbJpeg(p.bytes, maxDim: 720, quality: 80);
    if (!mounted) return;
    setState(() {
      _thumbBusy = false;
      if (t != null) {
        widget.shot.thumb = t;
        widget.shot.photoName = p.name;
      }
    });
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final shot = widget.shot;
    final tc = widget.typeColor(shot.type);
    final maxH = MediaQuery.of(context).size.height * 0.88;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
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
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: AppColors.amber.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(7)),
                    child: Text('SHOT ${widget.index + 1}',
                        style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: AppColors.amber, letterSpacing: 0.6)),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text('Edit shot card', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20, color: AppColors.muted),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              // Reference frame
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: AppColors.cardAlt, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.border)),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: SizedBox(
                        width: 108,
                        height: 72,
                        child: shot.thumb.isEmpty
                            ? const ColoredBox(
                                color: AppColors.card,
                                child: Center(child: Icon(Icons.photo_outlined, color: AppColors.muted)),
                              )
                            : PhotoView(bytes: shot.thumb, fit: BoxFit.cover),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Reference frame',
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(shot.photoName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: AppColors.muted)),
                          const SizedBox(height: 7),
                          Row(
                            children: [
                              Expanded(
                                child: GhostButton(
                                  label: 'Sample',
                                  icon: Icons.auto_awesome_rounded,
                                  small: true,
                                  color: AppColors.cyan,
                                  onPressed: _thumbBusy ? null : _cycleSample,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: GhostButton(
                                  label: 'Pick Photo',
                                  icon: Icons.add_photo_alternate_outlined,
                                  small: true,
                                  onPressed: _thumbBusy ? null : _pickPhoto,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              AppField(
                label: 'Shot title',
                hint: 'Wide establishing',
                controller: _titleCtl,
                onChanged: (v) {
                  setState(() => shot.title = v);
                  widget.onChanged();
                },
              ),
              const SizedBox(height: 10),
              AppField(
                label: 'Notes / direction',
                hint: 'Camera move, lighting, lens…',
                controller: _notesCtl,
                maxLines: 3,
                onChanged: (v) {
                  setState(() => shot.notes = v);
                  widget.onChanged();
                },
              ),
              const SizedBox(height: 12),
              const Padding(
                padding: EdgeInsets.only(left: 2, bottom: 6),
                child: Text('SHOT TYPE',
                    style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
              ),
              SegPills<String>(
                options: _shotTypes,
                selected: shot.type,
                accent: tc,
                onSelected: (t) {
                  setState(() => shot.type = t);
                  widget.onChanged();
                },
              ),
              const SizedBox(height: 4),
              ParamSlider(
                label: 'Shot duration',
                value: shot.seconds.toDouble(),
                min: 1,
                max: 12,
                divisions: 11,
                valueText: '${shot.seconds}s',
                icon: Icons.timer_outlined,
                accent: AppColors.amber,
                onReset: shot.seconds == 3 ? null : () {
                  setState(() => shot.seconds = 3);
                  widget.onChanged();
                },
                onChanged: (v) {
                  setState(() => shot.seconds = v.round());
                  widget.onChanged();
                },
              ),
              const SizedBox(height: 10),
              PrimaryButton(
                label: 'Done',
                icon: Icons.check_rounded,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
