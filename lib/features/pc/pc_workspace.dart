import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../core/editing/presets.dart';
import '../../core/editing/tone_adjustments.dart';
import '../../core/editing/tone_processor.dart';
import '../../core/services/image_utils.dart';
import '../../core/services/photo_library.dart';
import '../../core/services/photo_picker.dart';
import '../../core/services/raw_decoder.dart';
import '../../core/storage/local_storage.dart';
import '../../shared/widgets/camera_screen.dart';
import 'pc_batch_dialog.dart';
import 'pc_export_dialog.dart';
import 'pc_crop_overlay.dart';
import 'pc_desktop_bridge.dart';
import 'pc_layout.dart';
import 'pc_live_timeline.dart';
import 'pc_menu.dart';
import 'pc_mask_overlay.dart';
import 'pc_mixer_painter.dart';
import 'pc_models.dart';
import 'pc_projects.dart';
import 'pc_settings.dart';
import 'pc_theme.dart';
import 'pc_updates.dart';
import 'pc_widgets.dart';
import 'pc_color_wheel.dart';

/// Zora Studio — a Lightroom-style, keyboard-driven develop workspace.
///
/// Everything is local: the catalog is the bundled sample set plus the photos
/// auto-filed in My Photos, the preview is graded live with the same tone
/// matrix / curve / mixer used by the mobile tools, and exports are rendered
/// at full resolution on this machine with pure Dart.
class PcWorkspace extends StatefulWidget {
  final String? projectName;
  final PcPhoto? initialPhoto;

  /// A draft picked on the start screen ("Continue"): restores its per-photo
  /// edits, applied presets and active photo.
  final PcProjectDraft? initialDraft;

  /// Per-project visibility of bundled samples and built-in preset groups.
  /// Null falls back to the draft's flags, then to the saved PcSettings
  /// defaults. My Photos and My Presets are never hidden.
  final bool? showSamples;
  final bool? showBuiltInPresets;

  /// The New Project "Live Photo" switch. Null falls back to the draft flag,
  /// then to true. When false the motion timeline stays hidden; for ordinary
  /// still photos it is never shown anyway.
  final bool? livePhoto;
  final VoidCallback? onBackToStart;
  final VoidCallback? onNewProject;
  final VoidCallback? onAbout;
  final VoidCallback? onCheckUpdates;

  const PcWorkspace({
    super.key,
    this.projectName,
    this.initialPhoto,
    this.initialDraft,
    this.showSamples,
    this.showBuiltInPresets,
    this.livePhoto,
    this.onBackToStart,
    this.onNewProject,
    this.onAbout,
    this.onCheckUpdates,
  });

  @override
  State<PcWorkspace> createState() => _PcWorkspaceState();
}

class _PcWorkspaceState extends State<PcWorkspace> {
  // Catalog ---------------------------------------------------------------
  List<PcPhoto> _catalog = const [];
  int _index = 0;
  final Map<String, ToneAdjustments> _edits = {};
  final Map<String, PcAppliedPreset> _applied = {};
  final Map<String, Size> _dims = {};

  /// In-memory clipboard for Copy / Paste adjustments: only the global look
  /// (light, colour, curve, mixer, grading, effects, B&W) - never crop, local
  /// masks or spot-heal dabs, so it can be pasted safely onto any photo.
  ToneAdjustments? _copiedLook;

  // Undo / Redo history, one stack per photo (snapshot after every step).
  final Map<String, List<_EditSnapshot>> _history = {};
  final Map<String, int> _histIndex = {};

  // Interactive crop & straighten mode.
  bool _cropMode = false;
  String _cropAspect = 'Original';

  // Batch selection, star ratings and pick/reject flags. Ratings and flags are
  // metadata only — original files and pixels stay untouched.
  final Set<String> _selected = {};
  int _selectAnchor = 0;
  final Map<String, int> _ratings = {};
  final Map<String, String> _flags = {};

  // Before/after wipe (compare) and the spot-heal brush.
  bool _compare = false;
  double _compareSplit = 0.5;
  bool _healMode = false;
  double _healSize = 0.028;
  double _healStrength = 80;
  late final List<PcPresetEntry> _builtIn = buildPcPresetEntries();
  List<PcPresetEntry> _customPresets = const [];
  late bool _showSamples;
  late bool _showBuiltInPresets;
  late bool _livePhotoEnabled;

  // Live Photo timeline: per-photo non-destructive edit, the selected frame
  // and the frame currently previewed on the canvas (null = original still).
  final Map<String, PcLiveTimeline> _timelines = {};
  final Map<String, int> _liveSelected = {};
  final Map<String, int> _livePreview = {};
  bool _livePlaying = false;
  Timer? _liveTimer;

  /// Sample-only session (a bundled sample was opened from the start
  /// screen): the catalog lists only samples and every preset is shown.
  bool _sampleOnly = false;

  // Preview ---------------------------------------------------------------
  static const double _maxZoom = 8.0;
  final GlobalKey _previewKey = GlobalKey();
  final TransformationController _zoom = TransformationController();
  Size _fit = Size.zero;
  Size _viewport = Size.zero;
  String _lastZoomLabel = '';
  bool _showOriginal = false;
  // CPU deep-preview frame (used for masks or when the GPU shader is
  // unavailable). Kept as a single owned ui.Image so repeated slider/mask
  // moves never pile decoded frames into the global ImageCache.
  ui.Image? _deepImg;
  String? _deepImgId;
  ui.Image? _beforeImg;
  String? _beforeImgId;
  int _beforeToken = 0;
  bool _deepBusy = false;
  Timer? _deepTimer;
  Timer? _deepSettleTimer;
  int _deepToken = 0;
  int _openToken = 0;

  // GPU preview (tone curve + HSL mixer) -----------------------------------
  ui.FragmentProgram? _program;
  ui.FragmentShader? _mixerShader;
  ui.Image? _previewImg;
  String? _previewImgId;
  int _previewImgToken = 0;
  ui.Image? _lutImg;
  String? _lutKey;
  int _lutToken = 0;
  bool _shaderRequested = false;
  // Geometry-applied, tone-less preview texture for the GPU mixer: built once
  // per crop / rotate / straighten state so tone sliders stay on the GPU and
  // never fall back to CPU pixel passes on a cropped photo.
  ui.Image? _geoImg;
  String? _geoImgId;
  String _geoKey = '';
  int _geoToken = 0;
  Timer? _geoBuildTimer;
  String? _geoPendingId;
  String? _geoPendingKey;

  // Histogram -------------------------------------------------------------
  HistogramData _hist = HistogramData.empty;
  Timer? _histTimer;
  int _histToken = 0;
  int _histRetries = 0;
  bool _frameHook = false;

  // Panels / chrome -------------------------------------------------------
  final ScrollController _catScroll = ScrollController();
  final ScrollController _presetScroll = ScrollController();
  final ScrollController _rightScroll = ScrollController();
  final Map<String, bool> _open = {
    'light': true,
    'color': true,
    'curve': false,
    'mixer': false,
    'grading': false,
    'masking': false,
    'heal': false,
    'crop': false,
    'batch': false,
    'history': false,
    'effects': false,
    'live': true,
  };
  bool _presetsOpen = true;
  // Touch layout (Android phones): which panel is open above/beside the photo.
  // null = all panels hidden, 'photos' | 'presets' | 'adjust'.
  String? _mobilePanel;
  int _hslChannel = 0;
  int _curveHistMode = 0; // Tone Curve backdrop: 0 luma, 1 RGB channels
  int _gradingZone = 2; // Highlights
  final List<bool> _gradingOn = [true, true, true, true];
  final Map<int, List<double>> _gradingStash = {};

  // Masking (local adjustments) --------------------------------------------
  String? _maskId; // selected local mask of the current photo
  MaskKind? _maskDraw; // armed placement tool (linear / radial / brush)
  double _maskBrushSize = 0.06; // brush radius as a fraction of image height
  int _maskSeq = 0;
  bool _importing = false;
  String? _toastText;
  Timer? _toastTimer;

  // Projects (auto-save drafts on the start screen) -------------------------
  Timer? _autosaveTimer;
  String? _draftId;
  String? _draftName;
  bool _draftSaved = false;
  bool _closeDialogOpen = false;

  // Widget memoisation ------------------------------------------------------
  // Slider drags call setState() on every tick, which re-runs build() for the
  // whole workspace. Panels and sections whose inputs did not change return
  // the exact same Widget instance from build() so Flutter's element update
  // short-circuits and skips diffing/rebuilding their entire subtree. Only
  // the section being dragged, the look card, the preview and the small
  // footer labels are actually rebuilt.
  final Map<String, _MemoEntry> _memo = <String, _MemoEntry>{};
  final Expando<int> _objIds = Expando<int>('pcOid');
  int _objSeq = 0;

  int _oid(Object o) {
    final existing = _objIds[o];
    if (existing != null) return existing;
    final id = ++_objSeq;
    _objIds[o] = id;
    return id;
  }

  Widget _memoized(String key, String sig, Widget Function() build) {
    final prev = _memo[key];
    if (prev != null && prev.sig == sig) return prev.widget;
    final widget = build();
    _memo[key] = _MemoEntry(sig, widget);
    return widget;
  }

  static String _b(bool v) => v ? '1' : '0';

  static String _fkey(Iterable<double> values) => values.map((v) => v.toString()).join(',');

  void _onCloseRequested() => unawaited(_handleCloseRequest());

  @override
  void initState() {
    super.initState();
    final draft = widget.initialDraft;
    _sampleOnly = draft != null ? draft.sampleOnly : (widget.initialPhoto?.isSample ?? false);
    if (_sampleOnly) {
      // Editing a bundled sample always offers the sample catalog and all
      // presets, even if the last project hid them.
      _showSamples = true;
      _showBuiltInPresets = true;
    } else {
      _showSamples = widget.showSamples ?? draft?.showSamples ?? PcSettings.instance.showSamples;
      _showBuiltInPresets =
          widget.showBuiltInPresets ?? draft?.showBuiltInPresets ?? PcSettings.instance.showBuiltInPresets;
    }
    _livePhotoEnabled = widget.livePhoto ?? draft?.livePhoto ?? true;
    _catalog = _buildCatalog();
    final firstSample = _catalog.indexWhere((p) => p.id == 'sample-0');
    _index = firstSample >= 0 ? firstSample : 0;
    final ip = widget.initialPhoto;
    if (ip != null) {
      var idx = _catalog.indexWhere((c) => c.id == ip.id);
      if (idx < 0) {
        idx = _catalog.indexWhere((c) => c.name == ip.name && c.bytes.length == ip.bytes.length);
      }
      if (idx >= 0) {
        _index = idx;
      } else {
        // The picked photo may not have reached the catalog yet (e.g. direct
        // mount in tests); keep it selectable at the top of the filmstrip.
        _catalog = [ip, ..._catalog];
        _index = 0;
      }
    }
    if (draft != null) {
      _draftId = draft.id;
      _draftName = draft.name;
      _draftSaved = draft.saved;
      _restoreDraft(draft);
    }
    for (final id in {..._edits.keys, ..._applied.keys}) {
      _ensureHistory(id);
    }
    _loadCustomPresets();
    PcDesktopBridge.instance.onCloseRequested = _onCloseRequested;
    PcSettings.instance.addListener(_onSettingsChanged);
    PhotoLibrary.instance.addListener(_onLibraryChanged);
    _zoom.addListener(_onZoomChanged);
    unawaited(_initShaderPreview());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_openPhoto());
    });
  }

  void _restoreDraft(PcProjectDraft draft) {
    var activeIdx = -1;
    for (final item in draft.photos) {
      var idx = _catalog.indexWhere((c) => c.id == item.ref);
      if (idx < 0) idx = _catalog.indexWhere((c) => c.name == item.name);
      if (idx < 0) continue;
      final id = _catalog[idx].id;
      if (!item.adj.isIdentity) _edits[id] = item.adj;
      if (item.preset != null) _applied[id] = item.preset!;
      if (item.rating > 0) _ratings[id] = item.rating.clamp(0, 5);
      if (item.flag.isNotEmpty) _flags[id] = item.flag;
      final savedTl = item.timeline;
      if (savedTl != null && _catalog[idx].isLive) {
        _timelines[id] = PcLiveTimeline.fromJson(
          savedTl.toJson(),
          frameCount: _catalog[idx].motion.length,
        );
      }
      if (item.ref == draft.activeRef) activeIdx = idx;
    }
    if (activeIdx >= 0) _index = activeIdx;
  }

  void _onSettingsChanged() {
    if (!mounted) return;
    _refreshCatalog();
  }

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    _liveTimer?.cancel();
    if (PcDesktopBridge.instance.onCloseRequested == _onCloseRequested) {
      PcDesktopBridge.instance.onCloseRequested = null;
    }
    PcDesktopBridge.instance.setDirty(false);
    PcSettings.instance.removeListener(_onSettingsChanged);
    PhotoLibrary.instance.removeListener(_onLibraryChanged);
    _zoom.removeListener(_onZoomChanged);
    _zoom.dispose();
    _catScroll.dispose();
    _presetScroll.dispose();
    _rightScroll.dispose();
    _deepTimer?.cancel();
    _deepSettleTimer?.cancel();
    _histTimer?.cancel();
    _toastTimer?.cancel();
    _geoBuildTimer?.cancel();
    _deepImg?.dispose();
    _geoImg?.dispose();
    _beforeImg?.dispose();
    clearTonePreviewCache();
    _previewImg?.dispose();
    _lutImg?.dispose();
    _mixerShader?.dispose();
    _history.clear();
    _histIndex.clear();
    _memo.clear();
    super.dispose();
  }

  /// Loads the GPU preview shader once. If the platform cannot create runtime
  /// effects the workspace silently falls back to the CPU deep pipeline.
  Future<void> _initShaderPreview() async {
    if (_shaderRequested) return;
    _shaderRequested = true;
    try {
      final program = await ui.FragmentProgram.fromAsset('shaders/pc_mixer.frag');
      if (!mounted) {
        program.fragmentShader().dispose();
        return;
      }
      _program = program;
      _mixerShader = program.fragmentShader();
      _ensureLut(_current == null ? ToneAdjustments.identity : _adjOf(_current!));
      if (mounted) setState(() {});
      _scheduleDeep();
      _scheduleHist();
    } catch (_) {
      _program = null;
      _mixerShader = null;
    }
  }

  bool get _gpuMixer => _program != null && _mixerShader != null;

  /// Decodes a preview-sized copy (long side 1600 px) of [p.bytes] with the
  /// platform image codec, off the Dart pixel path.
  Future<void> _loadPreviewImage(PcPhoto p) async {
    if (_previewImgId == p.id && _previewImg != null) return;
    final token = ++_previewImgToken;
    int? tw;
    int? th;
    final dims = _dims[p.id];
    if (dims != null && dims.width > 0 && dims.height > 0) {
      const maxSide = 1600.0;
      final longSide = math.max(dims.width, dims.height);
      if (longSide > maxSide) {
        final s = maxSide / longSide;
        tw = (dims.width * s).round().clamp(1, 4096);
        th = (dims.height * s).round().clamp(1, 4096);
      }
    } else {
      tw = 1600;
    }
    try {
      final codec = await ui.instantiateImageCodec(p.bytes, targetWidth: tw, targetHeight: th);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      if (!mounted || token != _previewImgToken || _current?.id != p.id) {
        image.dispose();
        return;
      }
      final old = _previewImg;
      setState(() {
        _previewImg = image;
        _previewImgId = p.id;
      });
      if (old != null && !identical(old, image)) old.dispose();
      _scheduleDeep();
      _scheduleHist();
    } catch (_) {
      if (mounted && token == _previewImgToken) {
        setState(() {
          _previewImg = null;
          _previewImgId = null;
        });
        _scheduleDeep();
      }
    }
  }

  /// Rebuilds the 256-entry tone-curve LUT texture only when the curve changes.
  void _ensureLut(ToneAdjustments adj) {
    final custom = adj.hasCustomCurve;
    final key = custom
        ? adj.curve.map((p) => '${p.dx.toStringAsFixed(4)}:${p.dy.toStringAsFixed(4)}').join(',')
        : 'identity';
    if (key == _lutKey && _lutImg != null) return;
    _lutKey = key;
    final token = ++_lutToken;
    final bytes = buildCurveLutRgba(custom, (x) => evaluateCurve(adj.curve, x));
    ui.decodeImageFromPixels(bytes, 256, 1, ui.PixelFormat.rgba8888, (image) {
      if (!mounted || token != _lutToken) {
        image.dispose();
        return;
      }
      final old = _lutImg;
      setState(() => _lutImg = image);
      old?.dispose();
      _scheduleHist();
    });
  }

  PcPhoto? get _current =>
      _catalog.isEmpty ? null : _catalog[_index.clamp(0, _catalog.length - 1)];

  ToneAdjustments _adjOf(PcPhoto p) => _edits[p.id] ?? ToneAdjustments.identity;

  // ---------------------------------------------------------------- catalog

  void _loadCustomPresets() {
    final out = <PcPresetEntry>[];
    try {
      for (final m in LocalStore.getJsonList(LocalStore.kCustomPresets)) {
        final name = m['name']?.toString() ?? '';
        final raw = m['adj'];
        if (name.isEmpty || raw is! Map) continue;
        out.add(PcPresetEntry(
          name: name,
          category: 'My Presets',
          adj: ToneAdjustments.fromJson(Map<String, dynamic>.from(raw)),
          custom: true,
        ));
      }
    } catch (_) {}
    _customPresets = out;
  }

  /// Catalog for this project: My Photos newest first, then the bundled
  /// samples unless this project hides them (deleted samples are filtered in
  /// [buildPcCatalog]).
  List<PcPhoto> _buildCatalog() {
    final all = buildPcCatalog();
    if (_sampleOnly) return [for (final p in all) if (p.isSample) p];
    if (_showSamples) return all;
    return [for (final p in all) if (!p.isSample) p];
  }

  /// Built-in presets are always listed while a sample photo is being edited.
  bool get _builtInsVisible => _showBuiltInPresets || _sampleOnly;

  void _onLibraryChanged() {
    if (!mounted) return;
    // Importing a photo leaves the sample-only session so the new file shows.
    _sampleOnly = false;
    _refreshCatalog(autosave: true);
  }

  /// Rebuilds the catalog after a library or settings change while keeping
  /// the current photo selected when it still exists.
  void _refreshCatalog({bool autosave = false}) {
    final prev = _current?.id;
    final next = _buildCatalog();
    var idx = prev == null ? 0 : next.indexWhere((p) => p.id == prev);
    if (idx < 0) idx = _index.clamp(0, math.max(0, next.length - 1));
    final currentId = next.isEmpty ? null : next[idx].id;
    final changed = currentId != prev;
    final alive = {for (final p in next) p.id};
    setState(() {
      _catalog = next;
      _index = idx;
      _selected.removeWhere((id) => !alive.contains(id));
      if (changed) {
        _clearDeep();
        _hist = HistogramData.empty;
        _cropMode = false;
        _healMode = false;
        _compare = false;
        _clearBeforeImage();
        _resetGradingUi();
      }
    });
    if (autosave) _scheduleAutosave();
    if (changed) unawaited(_openPhoto());
  }

  void _selectIndex(int i) {
    if (i < 0 || i >= _catalog.length || i == _index) return;
    setState(() {
      _index = i;
      _selectAnchor = i;
      _cropMode = false;
      _healMode = false;
      _compare = false;
      _clearBeforeImage();
      _resetGradingUi();
    });
    _ensureHistory(_catalog[i].id);
    _scheduleAutosave();
    unawaited(_openPhoto());
  }

  Future<void> _showCatalogPhotoMenu(int i, PcPhoto p, Offset position) {
    return showPcContextMenu(
      context,
      globalPosition: position,
      entries: [
        PcMenuEntry(
          label: 'Open',
          icon: Icons.open_in_new_rounded,
          onTap: () => _selectIndex(i),
        ),
        PcMenuEntry(
          label: 'Copy adjustments',
          icon: Icons.copy_all_rounded,
          onTap: () => _copyAdjustments(p),
        ),
        PcMenuEntry(
          label: 'Paste adjustments',
          icon: Icons.content_paste_rounded,
          onTap: _copiedLook == null ? null : () => _pasteAdjustments(p),
        ),
        PcMenuEntry.sep,
        PcMenuEntry(
          label: _selected.contains(p.id) ? 'Remove from batch' : 'Select for batch',
          icon: _selected.contains(p.id) ? Icons.check_box_rounded : Icons.check_box_outlined,
          onTap: () => _toggleSelect(p, index: i),
        ),
        PcMenuEntry.sep,
        PcMenuEntry(
          label: p.isSample ? 'Hide sample…' : 'Delete photo…',
          icon: p.isSample ? Icons.hide_image_outlined : Icons.delete_outline_rounded,
          onTap: () => unawaited(_deletePhoto(p)),
        ),
      ],
    );
  }

  Future<void> _showStagePhotoMenu(PcPhoto p, Offset position) {
    final i = _catalog.indexWhere((e) => e.id == p.id);
    return showPcContextMenu(
      context,
      globalPosition: position,
      entries: [
        PcMenuEntry(
          label: 'Copy adjustments',
          icon: Icons.copy_all_rounded,
          onTap: () => _copyAdjustments(p),
        ),
        PcMenuEntry(
          label: 'Paste adjustments',
          icon: Icons.content_paste_rounded,
          onTap: _copiedLook == null ? null : () => _pasteAdjustments(p),
        ),
        PcMenuEntry.sep,
        PcMenuEntry(
          label: _selected.contains(p.id) ? 'Remove from batch' : 'Select for batch',
          icon: _selected.contains(p.id) ? Icons.check_box_rounded : Icons.check_box_outlined,
          onTap: i < 0 ? null : () => _toggleSelect(p, index: i),
        ),
      ],
    );
  }

  Future<void> _deletePhoto(PcPhoto p) async {
    if (p.isSample) {
      final ok = await pcShowConfirmDialog(
        context,
        title: pcT('Hide sample photo?'),
        message: pcT(
          'This bundled sample will be hidden from the start screen and catalog. You can restore hidden samples in Settings.',
        ),
        confirmLabel: pcT('Delete'),
        icon: Icons.hide_image_outlined,
        danger: true,
      );
      if (!ok || !mounted) return;
      await PcSettings.instance.hideSample(p.id);
      if (!mounted) return;
      _showToast('${pcT('Sample hidden')} · ${p.name}');
      return;
    }
    final libId = p.libraryId;
    if (libId == null) return;
    final ok = await pcShowConfirmDialog(
      context,
      title: pcT('Delete photo?'),
      message: pcT('This photo will be removed from My Photos on this PC. Original files are not affected.'),
      confirmLabel: pcT('Delete'),
      icon: Icons.delete_outline_rounded,
      danger: true,
    );
    if (!ok || !mounted) return;
    _edits.remove(p.id);
    _applied.remove(p.id);
    _dims.remove(p.id);
    _history.remove(p.id);
    _histIndex.remove(p.id);
    _ratings.remove(p.id);
    _flags.remove(p.id);
    _selected.remove(p.id);
    await PhotoLibrary.instance.remove(libId);
    if (!mounted) return;
    _showToast('${pcT('Photo deleted')} · ${p.name}');
  }

  /// Clears the per-photo zone visibility/stash state when another photo (or
  /// a freshly applied preset) becomes active, so a hidden zone never restores
  /// values that belonged to a different look.
  void _resetGradingUi() {
    _gradingStash.clear();
    for (var i = 0; i < 4; i++) {
      _gradingOn[i] = true;
    }
    _maskId = null;
    _maskDraw = null;
    _healMode = false;
  }

  // ---------------------------------------------------------------- masking

  MaskLayer? _maskOf(ToneAdjustments a, String? id) {
    if (id == null) return null;
    for (final m in a.masks) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// Arms (or disarms when tapped again) a placement tool. The next drag on
  /// the photo creates a mask of that kind.
  void _armMaskTool(MaskKind kind) {
    setState(() {
      _open['masking'] = true;
      _cropMode = false;
      if (_maskDraw == kind) {
        _maskDraw = null;
      } else {
        _maskDraw = kind;
        _maskId = null;
      }
    });
  }

  void _finishMaskEdit() {
    setState(() {
      _maskDraw = null;
      _maskId = null;
    });
  }

  void _createMaskOnCanvas(MaskKind kind, List<Offset> points) {
    final p = _current;
    if (p == null || points.isEmpty) return;
    final a = _adjOf(p);
    if (a.masks.length >= 16) {
      setState(() => _maskDraw = null);
      _showToast(pcT('Mask limit reached · 16 masks per photo'));
      return;
    }
    final n = a.masks.where((m) => m.kind == kind).length + 1;
    final layer = MaskLayer(
      id: 'm${DateTime.now().microsecondsSinceEpoch}_${_maskSeq++}',
      name: '${pcT(maskKindLabel(kind))} $n',
      kind: kind,
      points: List<Offset>.from(points),
      radius: _maskBrushSize,
      // A gentle +0.35 EV starting point makes the new mask immediately
      // visible on the photo, so it is obvious what the sliders control.
      adjust: const MaskAdjust(exposure: 0.35),
    );
    setState(() {
      _open['masking'] = true;
      _maskId = layer.id;
      // Gradients are placed in a single drag; the brush stays armed so
      // several strokes can be painted in a row (Done finishes).
      if (kind != MaskKind.brush) _maskDraw = null;
    });
    _applyAdj(p.id, a.copyWith(masks: [...a.masks, layer]));
  }

  void _updateMask(MaskLayer layer) {
    final p = _current;
    if (p == null) return;
    final a = _adjOf(p);
    if (!a.masks.any((m) => m.id == layer.id)) return;
    _applyAdj(p.id, a.copyWith(masks: [for (final m in a.masks) m.id == layer.id ? layer : m]));
  }

  void _updateMaskPoints(String id, List<Offset> points) {
    final p = _current;
    if (p == null) return;
    final a = _adjOf(p);
    if (!a.masks.any((m) => m.id == id)) return;
    _applyAdj(
      p.id,
      a.copyWith(masks: [
        for (final m in a.masks) m.id == id ? m.copyWith(points: List<Offset>.from(points)) : m,
      ]),
    );
  }

  void _deleteMask(String id) {
    final p = _current;
    if (p == null) return;
    final a = _adjOf(p);
    final next = [for (final m in a.masks) if (m.id != id) m];
    if (next.length == a.masks.length) return;
    setState(() {
      if (_maskId == id) _maskId = null;
    });
    _applyAdj(p.id, a.copyWith(masks: next));
  }

  void _clearMasks(PcPhoto p) {
    setState(() {
      _maskId = null;
      _maskDraw = null;
    });
    _applyAdj(p.id, _adjOf(p).copyWith(masks: const []));
  }

  Future<void> _openPhoto() async {
    _deepTimer?.cancel();
    _deepSettleTimer?.cancel();
    _histTimer?.cancel();
    _resetGeoPreview();
    _deepToken++;
    _histToken++;
    _openToken++;
    _histRetries = 0;
    final token = _openToken;
    final p = _current;
    _zoom.value = Matrix4.identity();
    _stopLivePlayback();
    setState(() {
      _showOriginal = false;
      _clearDeep();
      _hist = HistogramData.empty;
      if (p != null) {
        _livePreview.remove(p.id);
        _liveSelected.remove(p.id);
      }
      if (_mobilePanel == 'live' && !_liveActive(p)) _mobilePanel = null;
    });
    if (p == null) return;
    _ensureHistory(p.id);
    if (!_dims.containsKey(p.id)) {
      // Read dimensions from the file header first (no pixel decode); only
      // fall back to the platform decoder for formats without a fast path.
      final header = readPhotoDimensions(p.bytes);
      if (header != null) {
        _dims[p.id] = header;
        setState(() {});
      } else {
        try {
          final im = await decodeUiImage(p.bytes);
          final size = Size(im.width.toDouble(), im.height.toDouble());
          im.dispose();
          if (!mounted || token != _openToken) return;
          _dims[p.id] = size.width > 0 && size.height > 0 ? size : const Size(1500, 1000);
          setState(() {});
        } catch (_) {
          _dims[p.id] = const Size(1500, 1000);
        }
      }
    }
    if (!mounted || token != _openToken) return;
    unawaited(_loadPreviewImage(p));
    _scheduleDeep();
    _scheduleHist();
  }

  Future<void> _importPhotos() async {
    if (_importing || _dialogOpen) return;
    _importing = true;
    try {
      final picked = await pickOriginalPhotosDetailed(limit: 24);
      if (!mounted) return;
      _handlePickedPhotos(picked);
    } finally {
      _importing = false;
    }
  }

  /// Android file-browser action for RAW / DNG files that a gallery picker
  /// might hide; normal photo imports keep going through the device gallery.
  Future<void> _importRawPhotos() async {
    if (_importing || _dialogOpen || !canBrowseRawFiles) return;
    _importing = true;
    try {
      final picked = await pickRawPhotosDetailed(limit: 24);
      if (!mounted) return;
      _handlePickedPhotos(picked);
    } finally {
      _importing = false;
    }
  }

  void _handlePickedPhotos(PickedPhotos picked) {
    if (picked.photos.isEmpty) {
      if (picked.failedRaw.isNotEmpty) {
        final extra = picked.failedRaw.length > 1 ? ' +${picked.failedRaw.length - 1}' : '';
        _showToast('${pcT('This RAW has no embedded preview')}: ${picked.failedRaw.first}$extra');
      }
      return;
    }
    final first = picked.photos.first;
    var idx = _catalog.indexWhere(
        (c) => !c.isSample && c.name == first.name && c.bytes.length == first.bytes.length);
    if (idx < 0) idx = _catalog.indexWhere((c) => !c.isSample);
    if (idx >= 0) {
      if (idx == _index) {
        unawaited(_openPhoto());
      } else {
        setState(() => _index = idx);
        unawaited(_openPhoto());
      }
    }
    final lang = PcSettings.instance.language;
    var msg = lang == 'sk'
        ? 'Importované: ${picked.photos.length} · ${pcT('My Photos')}'
        : lang == 'cs'
            ? 'Importováno: ${picked.photos.length} · ${pcT('My Photos')}'
            : 'Imported ${picked.photos.length} ${picked.photos.length == 1 ? 'photo' : 'photos'} · filed in My Photos';
    if (picked.failedRaw.isNotEmpty) {
      final extra = picked.failedRaw.length > 1 ? ' +${picked.failedRaw.length - 1}' : '';
      msg = '$msg · ${pcT('RAW without preview skipped')}: ${picked.failedRaw.first}$extra';
    }
    _showToast(msg);
  }

  /// Opens the in-app camera viewfinder (phones only). The user can shoot a
  /// classic still or a Live Photo, review it, and the kept photo is filed in
  /// My Photos and opened in the workspace right away.
  Future<void> _captureWithCamera() async {
    if (_importing || _dialogOpen) return;
    _importing = true;
    try {
      final captured = await showInAppCamera(
        context,
        initialMode: _livePhotoEnabled ? CameraMode.live : CameraMode.photo,
        translate: pcT,
      );
      if (!mounted || captured == null) return;
      LibraryPhoto? item;
      try {
        item = await PhotoLibrary.instance.addPhoto(captured, kind: captured.isLive ? 'live' : 'import');
      } catch (_) {
        item = null;
      }
      if (!mounted) return;
      var idx = -1;
      if (item != null) {
        idx = _catalog.indexWhere((c) => c.id == 'lib-${item!.id}');
      }
      if (idx < 0) {
        idx = _catalog.indexWhere((c) =>
            !c.isSample &&
            c.name == captured.name &&
            c.bytes.length == captured.bytes.length &&
            c.motion.length == captured.motion.length);
      }
      if (idx >= 0) {
        if (idx == _index) {
          unawaited(_openPhoto());
        } else {
          _selectIndex(idx);
        }
      }
      _showToast(pcT(captured.isLive ? 'Live Photo saved to My Photos' : 'Photo saved to My Photos'));
    } finally {
      _importing = false;
    }
  }

  bool get _dialogOpen => !(ModalRoute.of(context)?.isCurrent ?? true);

  // ---------------------------------------------------------- history / undo

  List<_EditSnapshot> _historyList(String id) => _history[id] ?? const <_EditSnapshot>[];

  /// Frame-clock timestamp (ms) used for history coalescing. The scheduler
  /// clock follows real vsync timing in the app and the pumped fake clock in
  /// widget tests, so rapid control edits merge deterministically.
  int _historyNowMs() => SchedulerBinding.instance.currentSystemFrameTimeStamp.inMilliseconds;

  /// Seeds the photo's timeline with its current state so the first edit has
  /// an "Original" step to undo back to.
  void _ensureHistory(String id) {
    if (_history.containsKey(id)) return;
    final adj = _edits[id] ?? ToneAdjustments.identity;
    final applied = _applied[id];
    _history[id] = [
      _EditSnapshot(
        adj: adj,
        applied: applied,
        label: adj.isIdentity && applied == null ? 'Original' : 'Opened state',
        time: _historyNowMs(),
      ),
    ];
    _histIndex[id] = 0;
  }

  int _histPos(String id) {
    final list = _history[id];
    if (list == null || list.isEmpty) return 0;
    return (_histIndex[id] ?? list.length - 1).clamp(0, list.length - 1);
  }

  void _recordHistory(String id, ToneAdjustments adj, PcAppliedPreset? applied, String label,
      {bool coalesce = true}) {
    final list = _history.putIfAbsent(id, () => <_EditSnapshot>[]);
    var idx = _histIndex[id] ?? (list.length - 1);
    if (list.isEmpty) {
      _ensureHistory(id);
      return _recordHistory(id, adj, applied, label, coalesce: coalesce);
    }
    if (idx < list.length - 1) list.removeRange(idx + 1, list.length);
    final now = _historyNowMs();
    final last = list.isNotEmpty ? list.last : null;
    if (coalesce && last != null && last.label == label && now - last.time < 900) {
      // Slider scrubbing, typing and crop-frame dragging coalesce into one
      // undo step while the control is being used.
      list[list.length - 1] = _EditSnapshot(adj: adj, applied: applied, label: label, time: now);
    } else {
      list.add(_EditSnapshot(adj: adj, applied: applied, label: label, time: now));
      if (list.length > 60) list.removeAt(0);
    }
    _histIndex[id] = list.length - 1;
  }

  void _applySnapshot(PcPhoto p, int index, {String? toast}) {
    final list = _history[p.id];
    if (list == null || list.isEmpty) return;
    final i = index.clamp(0, list.length - 1);
    final snap = list[i];
    setState(() {
      if (snap.adj.isIdentity) {
        _edits.remove(p.id);
      } else {
        _edits[p.id] = snap.adj;
      }
      final snapApplied = snap.applied;
      if (snapApplied == null) {
        _applied.remove(p.id);
      } else {
        _applied[p.id] = snapApplied;
      }
      _histIndex[p.id] = i;
      _draftSaved = false;
      _showOriginal = false;
      _resetGradingUi();
    });
    _scheduleAutosave();
    _scheduleDeep();
    _scheduleHist();
    if (toast != null) _showToast(toast);
  }

  void _undo() {
    final p = _current;
    if (p == null) return;
    _ensureHistory(p.id);
    final pos = _histPos(p.id);
    if (pos <= 0) return;
    final undone = _historyList(p.id)[pos].label;
    _applySnapshot(p, pos - 1, toast: '${pcT('Undo')} · ${_historyLabelText(undone)}');
  }

  void _redo() {
    final p = _current;
    if (p == null) return;
    _ensureHistory(p.id);
    final list = _historyList(p.id);
    final pos = _histPos(p.id);
    if (pos >= list.length - 1) return;
    final redone = list[pos + 1].label;
    _applySnapshot(p, pos + 1, toast: '${pcT('Redo')} · ${_historyLabelText(redone)}');
  }

  void _jumpHistory(int index) {
    final p = _current;
    if (p == null) return;
    _ensureHistory(p.id);
    if (index == _histPos(p.id)) return;
    _applySnapshot(p, index);
  }

  String _historyLabelText(String label) {
    if (label.startsWith('Preset · ')) {
      return '${pcT('Preset')} · ${label.substring('Preset · '.length)}';
    }
    return pcT(label);
  }

  String _inferHistoryLabel(ToneAdjustments a, ToneAdjustments b) {
    if (!_sameMaskList(a.masks, b.masks)) return 'Masking';
    if (!_sameSpots(a.spots, b.spots)) return 'Spot Heal';
    if (!_sameGeometry(a, b)) return 'Crop & Straighten';
    if ((a.exposure - b.exposure).abs() > 1e-9) return 'Exposure';
    if ((a.contrast - b.contrast).abs() > 1e-9) return 'Contrast';
    if ((a.highlights - b.highlights).abs() > 1e-9) return 'Highlights';
    if ((a.shadows - b.shadows).abs() > 1e-9) return 'Shadows';
    if ((a.whites - b.whites).abs() > 1e-9) return 'Whites';
    if ((a.blacks - b.blacks).abs() > 1e-9) return 'Blacks';
    if ((a.temp - b.temp).abs() > 1e-9) return 'Temp';
    if ((a.tint - b.tint).abs() > 1e-9) return 'Tint';
    if ((a.vibrance - b.vibrance).abs() > 1e-9) return 'Vibrance';
    if ((a.saturation - b.saturation).abs() > 1e-9) return 'Saturation';
    if ((a.sharpness - b.sharpness).abs() > 1e-9) return 'Sharpening';
    if ((a.noiseReduction - b.noiseReduction).abs() > 1e-9) return 'Noise Reduction';
    if ((a.colorNoiseReduction - b.colorNoiseReduction).abs() > 1e-9) {
      return 'Color Noise Reduction';
    }
    if ((a.texture - b.texture).abs() > 1e-9) return 'Texture';
    if ((a.clarity - b.clarity).abs() > 1e-9) return 'Clarity';
    if ((a.dehaze - b.dehaze).abs() > 1e-9) return 'Dehaze';
    if ((a.vignette - b.vignette).abs() > 1e-9) return 'Vignette';
    if ((a.vignetteMidpoint - b.vignetteMidpoint).abs() > 1e-9) return 'Midpoint';
    if ((a.vignetteRoundness - b.vignetteRoundness).abs() > 1e-9) return 'Roundness';
    if ((a.vignetteFeather - b.vignetteFeather).abs() > 1e-9) return 'Feather';
    if ((a.vignetteHighlights - b.vignetteHighlights).abs() > 1e-9) return 'Highlights';
    if (a.vignetteStyle != b.vignetteStyle) return 'Vignette';
    if ((a.grain - b.grain).abs() > 1e-9) return 'Grain';
    if (a.gradingBw != b.gradingBw) return 'Color Grading';
    if (!_sameDoubleList(a.grading, b.grading)) return 'Color Grading';
    if (!_sameDoubleList(a.hsl, b.hsl)) return 'Color Mixer';
    if (!_sameCurve(a.curve, b.curve)) return 'Tone Curve';
    return 'Adjustments';
  }

  // ------------------------------------------------------ crop & straighten

  double? _cropLockAspect(PcPhoto? p) {
    if (_cropAspect == 'Free') return null;
    if (_cropAspect == 'Original') {
      final dims = p == null ? const Size(1500, 1000) : (_dims[p.id] ?? const Size(1500, 1000));
      final adj = p == null ? ToneAdjustments.identity : _adjOf(p);
      final ori = orientedPhotoSize(dims, adj.quarterTurns);
      return ori.width <= 0 || ori.height <= 0 ? null : ori.width / ori.height;
    }
    const ratios = <String, double>{
      '1:1': 1.0,
      '4:5': 4 / 5,
      '3:2': 3 / 2,
      '16:9': 16 / 9,
    };
    return ratios[_cropAspect];
  }

  void _toggleCropMode() {
    final p = _current;
    if (p == null) return;
    setState(() {
      _cropMode = !_cropMode;
      // Crop editing always starts from (and returns to) the fitted view so the
      // whole frame is reachable while the overlay is active.
      _zoom.value = Matrix4.identity();
      if (_cropMode) {
        _maskId = null;
        _maskDraw = null;
        _showOriginal = false;
        _healMode = false;
        _compare = false;
        _clearBeforeImage();
        _open['crop'] = true;
      }
    });
    _scheduleDeep();
    _scheduleHist();
  }

  void _setCropAspect(String key) {
    final p = _current;
    if (p == null) {
      setState(() => _cropAspect = key);
      return;
    }
    final cur = _adjOf(p);
    setState(() => _cropAspect = key);
    final lock = _cropLockAspect(p);
    if (lock == null) return;
    final dims = _dims[p.id] ?? const Size(1500, 1000);
    final ori = orientedPhotoSize(dims, cur.quarterTurns);
    if (ori.width <= 0 || ori.height <= 0) return;
    final k = lock / (ori.width / ori.height); // normalized w / h
    var w = cur.cropW, h = cur.cropH;
    if (key == 'Original' && cur.cropW >= 0.999 && cur.cropH >= 0.999) {
      w = 1;
      h = 1;
    } else if (w / h > k) {
      w = h * k;
    } else {
      h = w / k;
    }
    if (w > 1) {
      w = 1;
      h = w / k;
    }
    if (h > 1) {
      h = 1;
      w = h * k;
    }
    if ((w - cur.cropW).abs() < 1e-5 && (h - cur.cropH).abs() < 1e-5) {
      setState(() {});
      return;
    }
    final left = (cur.cropX + (cur.cropW - w) / 2).clamp(0.0, 1.0 - w).toDouble();
    final top = (cur.cropY + (cur.cropH - h) / 2).clamp(0.0, 1.0 - h).toDouble();
    _applyAdj(
      p.id,
      cur.copyWith(cropX: left, cropY: top, cropW: w, cropH: h),
      label: 'Crop & Straighten',
      redraw: !_cropMode,
    );
  }

  void _setCropRect(PcPhoto p, Rect r) {
    final cur = _adjOf(p);
    _applyAdj(
      p.id,
      cur.copyWith(cropX: r.left, cropY: r.top, cropW: r.width, cropH: r.height),
      label: 'Crop & Straighten',
      // While the crop editor is open the preview shows the whole oriented
      // frame, so moving the frame only needs the overlay to repaint.
      redraw: false,
    );
  }

  void _rotateQuarter({bool left = false}) {
    final p = _current;
    if (p == null) return;
    final cur = _adjOf(p);
    // Rotate the existing crop frame together with the photo so a portrait or
    // panorama crop stays on the same subject after turning.
    final old = Rect.fromLTWH(cur.cropX, cur.cropY, cur.cropW, cur.cropH);
    final rotated = left
        ? Rect.fromLTRB(old.top, 1 - old.right, old.bottom, 1 - old.left)
        : Rect.fromLTWH(1 - old.bottom, old.left, old.height, old.width);
    _applyAdj(
      p.id,
      cur.copyWith(
        quarterTurns: (cur.quarterTurns + (left ? 3 : 1)) % 4,
        cropX: rotated.left,
        cropY: rotated.top,
        cropW: rotated.width,
        cropH: rotated.height,
      ),
      label: 'Crop & Straighten',
    );
    // A locked aspect ratio describes the output shape, so keep it honoured
    // after a quarter turn instead of leaving a rotated portrait frame under
    // a landscape ratio button.
    if (_cropAspect != 'Free') _setCropAspect(_cropAspect);
  }

  void _setStraighten(double v) {
    final p = _current;
    if (p == null) return;
    _applyAdj(p.id, _adjOf(p).copyWith(straighten: v), label: 'Crop & Straighten');
  }

  void _resetCrop() {
    final p = _current;
    if (p == null) return;
    _applyAdj(
      p.id,
      _adjOf(p).copyWith(cropX: 0, cropY: 0, cropW: 1, cropH: 1, quarterTurns: 0, straighten: 0),
      label: 'Crop & Straighten',
    );
  }

  // --------------------------------------------------- spot heal & ratings

  void _toggleHealMode() {
    final p = _current;
    if (p == null) return;
    setState(() {
      _healMode = !_healMode;
      if (_healMode) {
        _cropMode = false;
        _maskId = null;
        _maskDraw = null;
        _showOriginal = false;
        _compare = false;
        _clearBeforeImage();
        _open['heal'] = true;
        _zoom.value = Matrix4.identity();
      }
    });
    _scheduleDeep();
    _scheduleHist();
  }

  void _toggleCompare() {
    final p = _current;
    if (p == null) return;
    final next = !_compare;
    setState(() {
      _compare = next;
      if (next) {
        _cropMode = false;
        _healMode = false;
        _showOriginal = false;
        _maskId = null;
        _maskDraw = null;
      }
    });
    if (next) {
      _scheduleBeforeImage();
    } else {
      _clearBeforeImage();
    }
  }

  /// Releases the ungraded compare frame (deferred so no disposed ui.Image
  /// can reach a frame that is still being rasterised).
  void _clearBeforeImage() {
    _beforeToken++;
    final old = _beforeImg;
    _beforeImg = null;
    _beforeImgId = null;
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  /// Renders the "before" frame for the compare wipe: the photo with the same
  /// crop / rotation / straighten as the edit, but none of the tone work, so
  /// the two halves of the wipe line up pixel for pixel.
  void _scheduleBeforeImage() {
    final p = _current;
    if (p == null) return;
    if (_beforeImg != null && _beforeImgId == p.id) return;
    final token = ++_beforeToken;
    final photo = p;
    Timer(const Duration(milliseconds: 16), () {
      if (!mounted || token != _beforeToken || !_compare || _current?.id != photo.id) return;
      final geometryOnly = ToneAdjustments.identity.withGeometryOf(_adjOf(photo));
      TonePreviewFrame? frame;
      try {
        frame = renderTonePreviewFrame(photo.bytes, geometryOnly, maxDim: 960);
      } catch (_) {
        frame = null;
      }
      if (frame == null || !mounted || token != _beforeToken || !_compare || _current?.id != photo.id) return;
      ui.decodeImageFromPixels(frame.rgba, frame.width, frame.height, ui.PixelFormat.rgba8888, (image) {
        if (!mounted || token != _beforeToken || !_compare || _current?.id != photo.id) {
          image.dispose();
          return;
        }
        final old = _beforeImg;
        setState(() {
          _beforeImg = image;
          _beforeImgId = photo.id;
        });
        if (old != null && !identical(old, image)) {
          WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
        }
      });
    });
  }

  void _addHealSpot(PcPhoto p, Offset norm) {
    final cur = _adjOf(p);
    if (cur.spots.length >= 80) {
      _showToast(pcT('Spot limit reached'));
      return;
    }
    final spot = HealSpot(
      x: norm.dx.clamp(0.0, 1.0).toDouble(),
      y: norm.dy.clamp(0.0, 1.0).toDouble(),
      radius: _healSize,
      strength: _healStrength,
    );
    _applyAdj(p.id, cur.copyWith(spots: [...cur.spots, spot]), label: 'Spot Heal', coalesceHistory: false);
  }

  void _removeHealSpot(PcPhoto p, int index) {
    final cur = _adjOf(p);
    if (index < 0 || index >= cur.spots.length) return;
    final next = [...cur.spots]..removeAt(index);
    _applyAdj(p.id, cur.copyWith(spots: next), label: 'Spot Heal', coalesceHistory: false);
  }

  void _clearHealSpots(PcPhoto p) {
    final cur = _adjOf(p);
    if (cur.spots.isEmpty) return;
    _applyAdj(p.id, cur.copyWith(spots: const <HealSpot>[]), label: 'Spot Heal', coalesceHistory: false);
  }

  void _setHealSize(double v) => setState(() => _healSize = v.clamp(0.004, 0.25).toDouble());

  void _setHealStrength(double v) => setState(() => _healStrength = v.clamp(0.0, 100.0).toDouble());

  /// Sets the star rating (clicking the same star, or 0, clears it).
  void _setRating(PcPhoto p, int value) {
    final v = value.clamp(0, 5);
    final prev = _ratings[p.id] ?? 0;
    final next = prev == v ? 0 : v;
    setState(() {
      if (next <= 0) {
        _ratings.remove(p.id);
      } else {
        _ratings[p.id] = next;
      }
      _draftSaved = false;
    });
    _scheduleAutosave();
  }

  void _setFlag(PcPhoto p, String flag) {
    final prev = _flags[p.id] ?? '';
    final next = prev == flag ? '' : flag;
    setState(() {
      if (next.isEmpty) {
        _flags.remove(p.id);
      } else {
        _flags[p.id] = next;
      }
      _draftSaved = false;
    });
    _scheduleAutosave();
  }

  /// True while keyboard focus sits in a text field (slider value boxes etc.),
  /// so single-key shortcuts never steal typed characters.
  bool get _typingInField {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _shortcutRating(int v) {
    if (_dialogOpen || _typingInField) return;
    final p = _current;
    if (p != null) _setRating(p, v);
  }

  void _shortcutFlag(String flag) {
    if (_dialogOpen || _typingInField) return;
    final p = _current;
    if (p != null) _setFlag(p, flag);
  }

  void _shortcutCompare() {
    if (_dialogOpen || _typingInField) return;
    _toggleCompare();
  }

  void _shortcutHeal() {
    if (_dialogOpen || _typingInField) return;
    _toggleHealMode();
  }

  void _shortcutFitZoom() {
    if (_typingInField) return;
    _fitZoom();
  }

  // ------------------------------------------------------------------ batch

  void _toggleSelect(PcPhoto p, {int? index}) {
    setState(() {
      if (!_selected.remove(p.id)) _selected.add(p.id);
      if (index != null) _selectAnchor = index;
    });
  }

  void _selectRangeTo(int index) {
    if (_catalog.isEmpty) return;
    final anchor = _selectAnchor.clamp(0, _catalog.length - 1);
    final lo = math.min(anchor, index), hi = math.max(anchor, index);
    setState(() {
      for (var i = lo; i <= hi; i++) {
        _selected.add(_catalog[i].id);
      }
    });
  }

  void _selectAll() {
    setState(() {
      for (final p in _catalog) {
        _selected.add(p.id);
      }
    });
  }

  void _clearSelection() => setState(_selected.clear);

  void _syncToSelected() {
    final src = _current;
    if (src == null) return;
    final targets = [
      for (final p in _catalog)
        if (p.id != src.id && _selected.contains(p.id)) p,
    ];
    if (targets.isEmpty) {
      _showToast(pcT('Select photos with Ctrl+click to sync'));
      return;
    }
    final srcAdj = _adjOf(src);
    final srcApplied = _applied[src.id];
    if (srcAdj.isIdentity && srcApplied == null) {
      _showToast(pcT('Adjust the current photo first'));
      return;
    }
    for (final t in targets) {
      _ensureHistory(t.id);
      final prev = _adjOf(t);
      // The look is copied, each photo keeps its own crop, straighten and
      // heal dabs (those belong to the photo's own pixels).
      final next = srcAdj.withGeometryOf(prev).copyWith(spots: prev.spots);
      PcAppliedPreset? nextApplied;
      if (srcApplied != null) {
        nextApplied = PcAppliedPreset(
          name: srcApplied.name,
          base: srcApplied.base.withGeometryOf(prev).copyWith(spots: prev.spots),
          amount: srcApplied.amount,
          custom: srcApplied.custom,
        );
      }
      setState(() {
        if (next.isIdentity) {
          _edits.remove(t.id);
        } else {
          _edits[t.id] = next;
        }
        if (nextApplied == null) {
          _applied.remove(t.id);
        } else {
          _applied[t.id] = nextApplied;
        }
      });
      _recordHistory(t.id, next, nextApplied, 'Synced look');
    }
    setState(() => _draftSaved = false);
    _scheduleAutosave();
    final n = targets.length;
    _showToast('${pcT('Synced look to')} $n ${n == 1 ? pcT('photo') : pcT('photos')}');
  }

  Future<void> _openBatchExport() async {
    if (_dialogOpen) return;
    var targets = [
      for (final p in _catalog)
        if (_selected.contains(p.id)) p,
    ];
    if (targets.isEmpty) {
      targets = [
        for (final p in _catalog)
          if ((_edits[p.id] != null && !_edits[p.id]!.isIdentity) || _applied.containsKey(p.id)) p,
      ];
    }
    if (targets.isEmpty) {
      _showToast(pcT('Nothing to export yet'));
      return;
    }
    final items = <PcBatchItem>[];
    for (final p in targets) {
      final adj = _adjOf(p);
      final src = _dims[p.id];
      ({int w, int h})? dims;
      if (src != null) {
        final out = adjustedPhotoSize(src, adj);
        dims = (w: out.width.round(), h: out.height.round());
      }
      items.add(PcBatchItem(photo: p, adj: adj, dims: dims));
    }
    final count = items.length;
    final ok = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => PcBatchExportDialog(items: items),
    );
    if (ok == true && mounted) {
      _showToast('${pcT('Exported')} $count ${count == 1 ? pcT('photo') : pcT('photos')}');
    }
  }

  // ------------------------------------------------------------- adjustments

  void _applyAdj(String id, ToneAdjustments next, {String? label, bool redraw = true, bool coalesceHistory = true}) {
    final prev = _edits[id] ?? ToneAdjustments.identity;
    final prevApplied = _applied[id];
    if (next.isIdentity && prev.isIdentity && prevApplied == null) return;
    _ensureHistory(id);
    setState(() {
      if (next.isIdentity) {
        _edits.remove(id);
      } else {
        _edits[id] = next;
      }
      _applied.remove(id);
      _draftSaved = false;
    });
    _recordHistory(
      id,
      next.isIdentity ? ToneAdjustments.identity : next,
      null,
      label ?? _inferHistoryLabel(prev, next),
      coalesce: coalesceHistory,
    );
    _scheduleAutosave();
    if (_current?.id == id && redraw) {
      _scheduleDeep();
      _scheduleHist();
    }
  }

  void _applyPreset(PcPresetEntry e) {
    final p = _current;
    if (p == null) return;
    final prev = _adjOf(p);
    _ensureHistory(p.id);
    // A preset never moves the crop and, without masks of its own, keeps the
    // photo's existing local corrections the way Lightroom does.
    final base = (e.adj.masks.isEmpty ? e.adj.copyWith(masks: prev.masks) : e.adj)
        .withGeometryOf(prev)
        .copyWith(spots: prev.spots);
    final applied = PcAppliedPreset(name: e.name, base: base, amount: 100, custom: e.custom);
    setState(() {
      _applied[p.id] = applied;
      _edits[p.id] = base;
      _draftSaved = false;
      _resetGradingUi();
    });
    _recordHistory(p.id, base, applied, 'Preset · ${e.name}');
    _scheduleAutosave();
    _scheduleDeep();
    _scheduleHist();
  }

  void _setPresetAmount(double v) {
    final p = _current;
    final a = p == null ? null : _applied[p.id];
    if (p == null || a == null) return;
    _ensureHistory(p.id);
    final geometry = _adjOf(p);
    final next = a.copyWith(amount: v);
    final eff = next.effective.withGeometryOf(geometry).copyWith(spots: geometry.spots);
    setState(() {
      _applied[p.id] = next;
      if (eff.isIdentity) {
        _edits.remove(p.id);
      } else {
        _edits[p.id] = eff;
      }
      _draftSaved = false;
      _resetGradingUi();
    });
    _recordHistory(p.id, eff, next, 'Preset amount');
    _scheduleAutosave();
    _scheduleDeep();
    _scheduleHist();
  }

  void _resetAll() {
    final p = _current;
    if (p == null) return;
    final prev = _adjOf(p);
    final prevApplied = _applied[p.id];
    if (prev.isIdentity && prevApplied == null) return;
    _ensureHistory(p.id);
    setState(() {
      _edits.remove(p.id);
      _applied.remove(p.id);
      _draftSaved = false;
      _resetGradingUi();
    });
    _recordHistory(p.id, ToneAdjustments.identity, null, 'Reset all');
    _scheduleAutosave();
    _scheduleDeep();
    _scheduleHist();
    _showToast(pcT('Adjustments reset'));
  }

  /// Copies the global look of [photo] (or the active photo) into the
  /// in-memory clipboard. Crop, local masks and heal spots are left out.
  void _copyAdjustments([PcPhoto? photo]) {
    final p = photo ?? _current;
    if (p == null) return;
    final look = _adjOf(p).withoutGeometry().copyWith(masks: const [], spots: const []);
    setState(() => _copiedLook = look);
    _showToast(pcT('Adjustments copied'));
  }

  /// Pastes the copied global look onto [photo] (or the active photo) as one
  /// undoable history step, keeping the target's own crop, masks and heal spots.
  void _pasteAdjustments([PcPhoto? photo]) {
    final copied = _copiedLook;
    final p = photo ?? _current;
    if (copied == null || p == null) return;
    final prev = _adjOf(p);
    final next = copied.withGeometryOf(prev).copyWith(masks: prev.masks, spots: prev.spots);
    _resetGradingUi();
    _applyAdj(p.id, next, label: 'Paste adjustments', coalesceHistory: false);
    _showToast(pcT('Adjustments pasted'));
  }

  void _setHsl(int ch, int component, double v) {
    final p = _current;
    if (p == null) return;
    final a = _adjOf(p);
    final list = List<double>.from(a.hsl);
    list[ch * 3 + component] = v;
    _applyAdj(p.id, a.copyWith(hsl: list));
  }

  // ------------------------------------------------------- colour grading

  void _setGrading(PcPhoto p, int zone, int component, double v) {
    final a = _adjOf(p);
    final g = List<double>.from(a.grading);
    if (g.length < 12) return;
    g[zone * 3 + component] = v;
    _gradingOn[zone] = true;
    _gradingStash.remove(zone);
    _applyAdj(p.id, a.copyWith(grading: g));
  }

  void _setGradingWheel(PcPhoto p, int zone, double hue, double sat) {
    final a = _adjOf(p);
    final g = List<double>.from(a.grading);
    if (g.length < 12) return;
    g[zone * 3] = hue;
    g[zone * 3 + 1] = sat;
    _gradingOn[zone] = true;
    _gradingStash.remove(zone);
    _applyAdj(p.id, a.copyWith(grading: g));
  }

  void _resetGradingZone(PcPhoto p, int zone) {
    final a = _adjOf(p);
    final g = List<double>.from(a.grading);
    if (g.length < 12) return;
    g[zone * 3] = 0;
    g[zone * 3 + 1] = 0;
    g[zone * 3 + 2] = 0;
    _gradingOn[zone] = true;
    _gradingStash.remove(zone);
    _applyAdj(p.id, a.copyWith(grading: g));
  }

  void _resetGradingAll(PcPhoto p) {
    final a = _adjOf(p);
    for (var i = 0; i < 4; i++) {
      _gradingOn[i] = true;
    }
    _gradingStash.clear();
    _applyAdj(p.id, a.copyWith(grading: identityGrading, gradingBw: false));
  }

  void _toggleGradingZone(PcPhoto p, int zone) {
    final a = _adjOf(p);
    final g = List<double>.from(a.grading);
    if (g.length < 12) return;
    setState(() {
      if (_gradingOn[zone]) {
        _gradingOn[zone] = false;
        _gradingStash[zone] = [g[zone * 3], g[zone * 3 + 1], g[zone * 3 + 2]];
        g[zone * 3] = 0;
        g[zone * 3 + 1] = 0;
        g[zone * 3 + 2] = 0;
      } else {
        _gradingOn[zone] = true;
        final s = _gradingStash.remove(zone);
        if (s != null) {
          g[zone * 3] = s[0];
          g[zone * 3 + 1] = s[1];
          g[zone * 3 + 2] = s[2];
        }
      }
    });
    _applyAdj(p.id, a.copyWith(grading: g));
  }

  // --------------------------------------------------------- save preset

  Future<void> _saveCustomPreset(String name, ToneAdjustments adj) async {
    final list = LocalStore.getJsonList(LocalStore.kCustomPresets);
    list.removeWhere(
      (m) => (m['name']?.toString().trim().toLowerCase() ?? '') == name.trim().toLowerCase(),
    );
    final entry = <String, dynamic>{
      'name': name.trim(),
      'adj': adj.toJson(),
      'created': DateTime.now().millisecondsSinceEpoch,
    };
    final next = [entry, ...list];
    await LocalStore.setJsonList(
      LocalStore.kCustomPresets,
      next.length > 60 ? next.sublist(0, 60) : next,
    );
    if (!mounted) return;
    setState(_loadCustomPresets);
  }

  Future<void> _promptSavePreset() async {
    if (_dialogOpen) return;
    final p = _current;
    if (p == null) return;
    final adj = _adjOf(p);
    if (adj.isIdentity) {
      _showToast(pcT('Adjust something first to save a preset'));
      return;
    }
    final name = await showDialog<String>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.58),
      builder: (_) => _PcPresetNameDialog(initial: pcT('My Preset')),
    );
    if (!mounted || name == null || name.trim().isEmpty) return;
    await _saveCustomPreset(name.trim(), adj);
    if (!mounted) return;
    setState(() => _presetsOpen = true);
    _showToast(pcT('Preset saved to My Presets'));
  }

  Future<void> _promptDeletePreset(PcPresetEntry e) async {
    if (!e.custom || _dialogOpen) return;
    final ok = await pcShowConfirmDialog(
      context,
      title: pcT('Delete preset?'),
      message: pcT('This preset will be removed from My Presets. Photos that use it keep their current look.'),
      confirmLabel: pcT('Delete'),
      icon: Icons.bookmark_remove_outlined,
      danger: true,
    );
    if (!ok || !mounted) return;
    final key = e.name.trim().toLowerCase();
    final list = LocalStore.getJsonList(LocalStore.kCustomPresets);
    final next = list
        .where((m) => (m['name']?.toString().trim().toLowerCase() ?? '') != key)
        .toList();
    await LocalStore.setJsonList(LocalStore.kCustomPresets, next);
    if (!mounted) return;
    setState(_loadCustomPresets);
    _showToast('${pcT('Preset deleted')} · ${e.name}');
  }

  // ------------------------------------------------------ projects / drafts

  bool get _hasWork =>
      _edits.values.any((a) => !a.isIdentity) ||
      _ratings.values.any((r) => r > 0) ||
      _flags.isNotEmpty ||
      (_livePhotoEnabled && _timelines.values.any((t) => !t.isDefault));

  String _bareName(String n) {
    final s = n.trim();
    final dot = s.lastIndexOf('.');
    return dot > 0 ? s.substring(0, dot) : s;
  }

  String get _draftTitle {
    final pn = widget.projectName?.trim();
    if (pn != null && pn.isNotEmpty) return pn;
    return _draftName?.trim() ?? '';
  }

  /// Name shown as the little chip in the top bar. Empty when a single photo
  /// with no named project is open (the chip would only repeat the file name).
  String get _projectBadge {
    final pn = widget.projectName?.trim();
    if (pn != null && pn.isNotEmpty) return pn;
    final dn = _draftName?.trim() ?? '';
    if (dn.isEmpty) return '';
    final edited = [
      for (final p in _catalog)
        if ((_edits[p.id] != null && !_edits[p.id]!.isIdentity) || _applied.containsKey(p.id)) p,
    ];
    if (edited.length == 1 && dn == _bareName(edited.first.name)) return '';
    return dn;
  }

  /// Snapshot of every edited photo in the current session, or null when
  /// nothing is edited.
  PcProjectDraft? _buildDraft() {
    final items = <PcProjectPhoto>[];
    for (final p in _catalog) {
      final applied = _applied[p.id];
      final adj = _edits[p.id];
      final rating = _ratings[p.id] ?? 0;
      final flag = _flags[p.id] ?? '';
      final timeline = _timelines[p.id];
      final timelineEdited =
          _livePhotoEnabled && p.isLive && timeline != null && !timeline.isDefault;
      final edited = (adj != null && !adj.isIdentity) || applied != null || timelineEdited;
      if (!edited && rating <= 0 && flag.isEmpty) continue;
      items.add(PcProjectPhoto(
        ref: p.id,
        name: p.name,
        adj: adj ?? applied?.base ?? ToneAdjustments.identity,
        preset: applied,
        rating: rating,
        flag: flag,
        timeline: timelineEdited ? timeline : null,
      ));
    }
    if (items.isEmpty) return null;
    final id = _draftId ??= 'prj-${DateTime.now().microsecondsSinceEpoch}';
    var name = _draftTitle;
    if (name.isEmpty) {
      final base = _bareName(items.first.name);
      name = items.length > 1 ? '$base +${items.length - 1}' : base;
    }
    return PcProjectDraft(
      id: id,
      name: name,
      updated: DateTime.now().millisecondsSinceEpoch,
      activeRef: _current?.id,
      photos: items,
      saved: _draftSaved,
      showSamples: _showSamples,
      showBuiltInPresets: _showBuiltInPresets,
      sampleOnly: _sampleOnly,
      livePhoto: _livePhotoEnabled,
    );
  }

  Future<void> _persistDraft() async {
    final draft = _buildDraft();
    if (draft == null) {
      final id = _draftId;
      if (id != null) await PcProjectStore.remove(id);
      _draftId = null;
      _draftName = widget.projectName;
      _draftSaved = false;
      return;
    }
    if (_draftName != draft.name) {
      _draftName = draft.name;
      if (mounted) setState(() {});
    }
    await PcProjectStore.upsert(draft);
  }

  void _scheduleAutosave() {
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 450), () {
      if (mounted) unawaited(_persistDraft());
    });
  }

  Future<void> _saveProject() async {
    if (_current == null || !_hasWork) {
      _showToast(pcT('Adjust something first to save the project'));
      return;
    }
    _autosaveTimer?.cancel();
    setState(() => _draftSaved = true);
    await _persistDraft();
    if (mounted) _showToast(pcT('Project saved · find it on the start screen'));
  }

  Future<void> _goStartScreen() async {
    final cb = widget.onBackToStart;
    if (cb == null) return;
    _autosaveTimer?.cancel();
    await _persistDraft();
    if (mounted) cb();
  }

  Future<void> _handleCloseRequest() async {
    if (!mounted) {
      PcDesktopBridge.instance.closeNow();
      return;
    }
    if (_closeDialogOpen) return;
    _autosaveTimer?.cancel();
    // Nothing edited yet or the project was explicitly saved: close directly.
    if (!_hasWork || _draftSaved) {
      await _persistDraft();
      PcDesktopBridge.instance.closeNow();
      return;
    }
    // Keep an auto-saved copy on the start screen first, so even an
    // unexpected shutdown during the dialog cannot lose the edits.
    await _persistDraft();
    if (!mounted) {
      PcDesktopBridge.instance.closeNow();
      return;
    }
    _closeDialogOpen = true;
    final choice = await showDialog<PcCloseChoice>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.64),
      builder: (_) => _PcCloseDialog(
        projectName: _draftName ?? _draftTitle,
        editedCount: _edits.length,
      ),
    );
    _closeDialogOpen = false;
    if (!mounted) {
      PcDesktopBridge.instance.closeNow();
      return;
    }
    switch (choice) {
      case PcCloseChoice.saveAndClose:
        _autosaveTimer?.cancel();
        setState(() => _draftSaved = true);
        await _persistDraft();
        PcDesktopBridge.instance.closeNow();
      case PcCloseChoice.export:
        final ok = await _export();
        if (ok && mounted) {
          _autosaveTimer?.cancel();
          setState(() => _draftSaved = true);
          await _persistDraft();
          PcDesktopBridge.instance.closeNow();
        }
      case PcCloseChoice.keepDraftAndClose:
        PcDesktopBridge.instance.closeNow();
      case PcCloseChoice.cancel:
      case null:
        break;
    }
  }

  void _newProjectAction() {
    final cb = widget.onNewProject;
    if (cb != null) {
      _autosaveTimer?.cancel();
      unawaited(_persistDraft());
      cb();
    } else {
      unawaited(_importPhotos());
    }
  }

  void _aboutAction() {
    final cb = widget.onAbout;
    if (cb != null) {
      cb();
    } else {
      unawaited(showPcAboutDialog(context));
    }
  }

  void _checkUpdatesAction() {
    final cb = widget.onCheckUpdates;
    if (cb != null) {
      cb();
    } else {
      unawaited(showPcUpdatesDialog(context));
    }
  }

  // ---------------------------------------------------------------- preview

  void _toggleOriginal() {
    setState(() {
      _showOriginal = !_showOriginal;
      if (_showOriginal) {
        _compare = false;
        _healMode = false;
        _clearBeforeImage();
      }
    });
    _scheduleHist();
  }

  // Interactive frames render at a lighter size while a control is being
  // dragged; the settled frame then upgrades to full preview quality.
  static const int _deepFastDim = 480;
  static const int _deepFullDim = 960;

  String _geometryKeyOf(ToneAdjustments a) =>
      '${a.quarterTurns}|${a.straighten.toStringAsFixed(5)}|${a.cropX.toStringAsFixed(5)}|'
      '${a.cropY.toStringAsFixed(5)}|${a.cropW.toStringAsFixed(5)}|${a.cropH.toStringAsFixed(5)}';

  bool _geoReady(PcPhoto p, ToneAdjustments adj) =>
      _geoImg != null && _geoImgId == p.id && _geoKey == _geometryKeyOf(adj);

  ui.Image? _geoFor(PcPhoto p, ToneAdjustments adj) => _geoReady(p, adj) ? _geoImg : null;

  /// Drops the geometry-applied GPU texture (photo switch). The image is
  /// released after the current frame so it never reaches the raster thread
  /// after being disposed.
  void _resetGeoPreview() {
    _geoBuildTimer?.cancel();
    _geoBuildTimer = null;
    _geoToken++;
    _geoPendingId = null;
    _geoPendingKey = null;
    final old = _geoImg;
    _geoImg = null;
    _geoImgId = null;
    _geoKey = '';
    if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  /// Builds the geometry-applied GPU preview texture when the crop / rotation
  /// / straighten state changes. Debounced so dragging the straighten slider
  /// rebuilds once the control rests; tone-slider updates arriving meanwhile
  /// do not restart an in-flight build.
  void _scheduleGeoPreview(PcPhoto p, ToneAdjustments adj) {
    final key = _geometryKeyOf(adj);
    if (_geoReady(p, adj)) return;
    if (_geoPendingId == p.id && _geoPendingKey == key) return;
    _geoPendingId = p.id;
    _geoPendingKey = key;
    final token = ++_geoToken;
    _geoBuildTimer?.cancel();
    _geoBuildTimer = Timer(const Duration(milliseconds: 24), () {
      _geoBuildTimer = null;
      if (!mounted || token != _geoToken || _current?.id != p.id) return;
      TonePreviewFrame? frame;
      try {
        frame = renderGeometryPreviewFrame(p.bytes, adj, maxDim: _deepFullDim);
      } catch (_) {
        frame = null;
      }
      if (!mounted || token != _geoToken) return;
      if (frame == null) {
        if (_geoPendingId == p.id && _geoPendingKey == key) {
          _geoPendingId = null;
          _geoPendingKey = null;
        }
        return;
      }
      ui.decodeImageFromPixels(frame.rgba, frame.width, frame.height, ui.PixelFormat.rgba8888, (image) {
        if (!mounted || token != _geoToken || _current?.id != p.id) {
          image.dispose();
          return;
        }
        final old = _geoImg;
        setState(() {
          _geoImg = image;
          _geoImgId = p.id;
          _geoKey = key;
          if (_geoPendingKey == key) {
            _geoPendingId = null;
            _geoPendingKey = null;
          }
        });
        if (old != null && !identical(old, image)) {
          WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
        }
        _scheduleDeep();
        _scheduleHist();
      });
    });
  }

  /// Drops the owned CPU preview frame. The old image is disposed after the
  /// current frame so a widget still painting it never touches freed memory.
  void _clearDeep() {
    _deepTimer?.cancel();
    _deepTimer = null;
    _deepSettleTimer?.cancel();
    _deepSettleTimer = null;
    _deepToken++;
    final old = _deepImg;
    _deepImg = null;
    _deepImgId = null;
    _deepBusy = false;
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  /// Adjustments used for the centre preview. While the crop editor is open
  /// the whole oriented frame is shown so the crop frame can be dragged over
  /// the full photo; straighten and quarter turns still apply.
  ToneAdjustments _previewAdj(PcPhoto p) {
    final adj = _adjOf(p);
    if (_cropMode && _current?.id == p.id) {
      return adj.copyWith(cropX: 0, cropY: 0, cropW: 1, cropH: 1);
    }
    return adj;
  }

  void _scheduleDeep() {
    final p = _current;
    if (p == null) return;
    final adj = _previewAdj(p);
    _ensureLut(adj);
    final needs = adj.hasPixelEffects;
    // Masks, sharpening / noise reduction and spot heal have no shader pass;
    // they (and builds without a GPU shader) always render on the CPU.
    final cpuOnly = adj.hasActiveMasks || adj.hasDetailEffects || adj.hasSpots;
    final useGpu = _gpuMixer && !cpuOnly;
    // A cropped / rotated / straightened photo needs its geometry texture
    // before the shader can draw it. While that texture is still being built
    // (e.g. the Straighten slider is being dragged) the CPU renders throttled
    // interactive frames so the canvas keeps following the control; the GPU
    // takes over as soon as the texture is ready.
    final geoPending = useGpu && adj.hasGeometry && !_geoReady(p, adj);
    if (useGpu && adj.hasGeometry) _scheduleGeoPreview(p, adj);
    if (!needs || (useGpu && !geoPending)) {
      // The GPU (or the plain preview) draws this state: no CPU pixel pass.
      final pending = (_deepTimer?.isActive ?? false) || (_deepSettleTimer?.isActive ?? false);
      if (_deepImg != null || _deepImgId != null || _deepBusy || pending) {
        setState(_clearDeep);
      } else {
        _deepToken++;
      }
      return;
    }
    final haveFrame = _deepImg != null && _deepImgId == p.id;
    final photo = p;
    if (!haveFrame && !_deepBusy) setState(() => _deepBusy = true);
    // Throttled, not debounced: rapid slider moves keep the already scheduled
    // tick and it renders the latest adjustments when it fires, so the photo
    // keeps updating while dragging instead of freezing until the pointer
    // stops. The first frame of a photo renders directly at settled quality.
    if (!(_deepTimer?.isActive ?? false)) {
      final delay = haveFrame ? const Duration(milliseconds: 8) : const Duration(milliseconds: 24);
      final dim = haveFrame ? _deepFastDim : _deepFullDim;
      _deepTimer = Timer(delay, () {
        _deepTimer = null;
        _renderDeepFrame(photo, dim);
      });
    }
    _deepSettleTimer?.cancel();
    _deepSettleTimer = Timer(const Duration(milliseconds: 300), () {
      _deepSettleTimer = null;
      _renderDeepFrame(photo, _deepFullDim);
    });
  }

  void _renderDeepFrame(PcPhoto photo, int maxDim) {
    if (!mounted || _current?.id != photo.id) return;
    final adj = _previewAdj(photo);
    final token = ++_deepToken;
    TonePreviewFrame? frame;
    try {
      frame = renderTonePreviewFrame(photo.bytes, adj, maxDim: maxDim);
    } catch (_) {
      frame = null;
    }
    if (!mounted || token != _deepToken) return;
    if (frame == null) {
      if (_deepImg == null || _deepImgId != photo.id) setState(() => _deepBusy = false);
      return;
    }
    ui.decodeImageFromPixels(frame.rgba, frame.width, frame.height, ui.PixelFormat.rgba8888, (image) {
      if (!mounted || token != _deepToken || _current?.id != photo.id) {
        image.dispose();
        return;
      }
      final old = _deepImg;
      setState(() {
        _deepImg = image;
        _deepImgId = photo.id;
        _deepBusy = false;
      });
      // Let the frame that swaps the RawImage paint first, then release the
      // previous frame (never let a disposed image reach the raster thread).
      if (old != null && !identical(old, image)) {
        WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      }
      // RawImage has no frameBuilder, so refresh the histogram once the new
      // CPU frame is on screen (histogram always matches the shown preview).
      _scheduleHist();
    });
  }

  void _scheduleHist() {
    _histTimer?.cancel();
    _histTimer = Timer(const Duration(milliseconds: 90), _refreshHist);
  }

  Future<void> _refreshHist() async {
    final token = ++_histToken;
    try {
      await WidgetsBinding.instance.endOfFrame;
    } catch (_) {}
    if (!mounted || token != _histToken) return;
    final ro = _previewKey.currentContext?.findRenderObject();
    if (ro is! RenderRepaintBoundary || !ro.hasSize || ro.size.isEmpty) return;
    final longSide = math.max(ro.size.width, ro.size.height);
    if (longSide <= 0) return;
    final ratio = (300 / longSide).clamp(0.02, 1.0).toDouble();
    try {
      final frame = await ro.toImage(pixelRatio: ratio);
      final hist = await computeHistogram(frame, bins: 64);
      frame.dispose();
      if (!mounted || token != _histToken) return;
      if (hist.isEmpty) {
        _retryHist(token);
        return;
      }
      _histRetries = 0;
      setState(() => _hist = hist);
    } catch (_) {
      _retryHist(token);
    }
  }

  void _retryHist(int token) {
    if (_histRetries >= 6) return;
    _histRetries++;
    Timer(const Duration(milliseconds: 180), () {
      if (mounted && token == _histToken) _scheduleHist();
    });
  }

  void _noteFrame() {
    if (_frameHook) return;
    _frameHook = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _frameHook = false;
      if (mounted) _scheduleHist();
    });
  }

  Widget _frameBuilder(BuildContext context, Widget child, int? frame, bool wasSync) {
    if (frame != null || wasSync) _noteFrame();
    return child;
  }

  Widget _gradedImage(PcPhoto p, ToneAdjustments adj) {
    final preview = _previewImgId == p.id ? _previewImg : null;
    final shader = _mixerShader;
    final lut = _lutImg;
    // Masks, sharpening / noise reduction and heal dabs are CPU-only passes.
    // Geometry is handled by _geoImg (a crop / rotate / straighten applied
    // texture), so tone sliders stay on the GPU even on a cropped photo.
    final cpuOnly = adj.hasActiveMasks || adj.hasDetailEffects || adj.hasSpots;
    final geo = _geoFor(p, adj);
    final gpuSource = adj.hasGeometry ? geo : preview;
    final gpu = shader != null && lut != null && !cpuOnly && gpuSource != null;

    if (_showOriginal) {
      if (preview != null) {
        return RawImage(
          image: preview,
          fit: BoxFit.fill,
          filterQuality: FilterQuality.medium,
        );
      }
      return Image.memory(
        p.bytes,
        fit: BoxFit.fill,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        frameBuilder: _frameBuilder,
      );
    }
    final needsDeep = adj.hasPixelEffects;
    final deep = _deepImgId == p.id ? _deepImg : null;
    final Widget base;
    if (gpu && needsDeep) {
      base = CustomPaint(
        painter: PcMixerPainter(shader: shader, image: gpuSource, lut: lut, adj: adj),
      );
    } else if (gpu) {
      base = RawImage(
        image: gpuSource,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.medium,
      );
    } else if (needsDeep && deep != null) {
      // The full CPU render already contains the colour matrix, curve, mixer,
      // grading, local effects, masks, vignette and grain; it is an owned
      // ui.Image so repeated renders never touch the global ImageCache.
      return RawImage(
        image: deep,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.medium,
      );
    } else {
      base = Image.memory(
        p.bytes,
        fit: BoxFit.fill,
        gaplessPlayback: true,
        filterQuality: FilterQuality.medium,
        frameBuilder: _frameBuilder,
      );
    }
    return ColorFiltered(colorFilter: ColorFilter.matrix(adj.toMatrix()), child: base);
  }

  /// Motion frame preview for the Live Photo timeline: the frame is graded
  /// with the same tone matrix as the still (the full-resolution GIF export
  /// bakes in crop, curve, mixer, masks and effects via renderToneImage).
  Widget _liveFrameImage(Uint8List bytes, ToneAdjustments adj) {
    final image = Image.memory(
      bytes,
      fit: BoxFit.fill,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
    );
    if (_showOriginal) return image;
    return ColorFiltered(colorFilter: ColorFilter.matrix(adj.toMatrix()), child: image);
  }

  /// Untouched source frame used by the before/after compare wipe when the
  /// geometry-matched before frame is not ready yet.
  Widget _originalImage(PcPhoto p) {
    final preview = _previewImgId == p.id ? _previewImg : null;
    if (preview != null) {
      return RawImage(
        image: preview,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.medium,
      );
    }
    return Image.memory(
      p.bytes,
      fit: BoxFit.fill,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      frameBuilder: _frameBuilder,
    );
  }

  /// "Before" half of the compare wipe: the crop/orientation-matched
  /// ungraded frame once ready, falling back to the plain source.
  Widget _compareOriginal(PcPhoto p) {
    final before = _beforeImgId == p.id ? _beforeImg : null;
    if (before != null) {
      return RawImage(
        image: before,
        fit: BoxFit.fill,
        filterQuality: FilterQuality.medium,
      );
    }
    return _originalImage(p);
  }

  /// Grain is drawn as a Dart speckle overlay for the GPU/plain preview paths;
  /// the CPU fallback render already bakes grain into the pixels.
  bool _grainOverlayVisible(PcPhoto p, ToneAdjustments adj) {
    final needsDeep = adj.hasPixelEffects;
    final cpuOnly = adj.hasActiveMasks || adj.hasDetailEffects || adj.hasSpots;
    final gpuSource = adj.hasGeometry ? _geoFor(p, adj) : (_previewImgId == p.id ? _previewImg : null);
    final gpu = !cpuOnly && _mixerShader != null && _lutImg != null && gpuSource != null;
    final deepReady = _deepImg != null && _deepImgId == p.id;
    // CPU renders already bake grain into the pixels when the frame is ready.
    if (gpu) return !deepReady;
    if (!needsDeep) return true;
    return !deepReady;
  }

  Size _displaySize(PcPhoto p) {
    final dims = _dims[p.id] ?? const Size(1500, 1000);
    final adj = _adjOf(p);
    if (_cropMode && _current?.id == p.id) return orientedPhotoSize(dims, adj.quarterTurns);
    return adjustedPhotoSize(dims, adj);
  }

  void _onZoomChanged() {
    final label = _zoomLabel();
    if (label != _lastZoomLabel) {
      _lastZoomLabel = label;
      if (mounted) setState(() {});
    }
  }

  double _zoomPercent() {
    final p = _current;
    if (p == null) return _zoom.value.getMaxScaleOnAxis() * 100;
    final dims = _dims[p.id];
    final display = _displaySize(p);
    final scale = _zoom.value.getMaxScaleOnAxis();
    if (dims == null || _fit.width <= 0 || display.width <= 0) return scale * 100;
    return scale * _fit.width / display.width * 100;
  }

  String _zoomLabel() {
    if ((_zoom.value.getMaxScaleOnAxis() - 1).abs() < 0.01) return 'FIT';
    return '${_zoomPercent().round()}%';
  }

  double _zoomScale() => _zoom.value.getMaxScaleOnAxis().clamp(1.0, _maxZoom).toDouble();

  void _fitZoom() {
    _setZoomScale(1);
  }

  /// Applies an absolute zoom factor (1 = fit) around [focal] given in viewport
  /// coordinates, defaulting to the centre of the canvas. Translation is
  /// clamped like InteractiveViewer's zero boundary margin so the photo can
  /// never be dragged off screen.
  void _setZoomScale(double next, {Offset? focal}) {
    final s1 = next.clamp(1.0, _maxZoom).toDouble();
    if (_viewport.isEmpty || _fit.isEmpty) {
      _zoom.value = Matrix4.identity()..scale(s1);
      if (mounted) setState(() => _lastZoomLabel = _zoomLabel());
      return;
    }
    final s0 = _zoomScale();
    final f = focal ?? Offset(_viewport.width / 2, _viewport.height / 2);
    final t0 = _zoom.value.getTranslation();
    final ratio = s1 / s0;
    final tx = (f.dx - ratio * (f.dx - t0.x)).clamp(_viewport.width * (1 - s1), 0.0).toDouble();
    final ty = (f.dy - ratio * (f.dy - t0.y)).clamp(_viewport.height * (1 - s1), 0.0).toDouble();
    _zoom.value = Matrix4.identity()
      ..translate(tx, ty)
      ..scale(s1);
    if (mounted) setState(() => _lastZoomLabel = _zoomLabel());
  }

  /// Zoom percentage (relative to the photo's real pixels) shown when the
  /// preview sits at fit.
  double _fitZoomPercent(PcPhoto? p) {
    if (p == null) return 100;
    final dims = _dims[p.id];
    final display = _displaySize(p);
    if (dims == null || _fit.width <= 0 || display.width <= 0) return 100;
    return _fit.width / display.width * 100;
  }

  void _setZoomPercent(double pct) {
    final p = _current;
    final fitPct = _fitZoomPercent(p);
    if (p == null || fitPct <= 0) return;
    _setZoomScale(pct / fitPct);
  }

  void _zoomBy(double factor, {Offset? focal}) => _setZoomScale(_zoomScale() * factor, focal: focal);

  void _onCanvasPointerSignal(PointerSignalEvent event, bool cropOn) {
    if (!cropOn || event is! PointerScrollEvent) return;
    final dy = event.scrollDelta.dy;
    if (dy == 0) return;
    // One mouse-wheel notch (~120) scales by about 1.22 around the cursor.
    final factor = math.exp(-dy.clamp(-240.0, 240.0) / 600.0);
    _zoomBy(factor, focal: event.localPosition);
  }

  /// Pans the zoomed preview by a drag delta expressed in crop-overlay
  /// (untransformed child) pixels while the crop frame is active.
  void _panByCanvasDelta(Offset childDelta) {
    if (_viewport.isEmpty) return;
    final s = _zoomScale();
    if (s <= 1.001) return;
    final t = _zoom.value.getTranslation();
    final tx = (t.x + childDelta.dx * s).clamp(_viewport.width * (1 - s), 0.0).toDouble();
    final ty = (t.y + childDelta.dy * s).clamp(_viewport.height * (1 - s), 0.0).toDouble();
    _zoom.value = Matrix4.identity()
      ..translate(tx, ty)
      ..scale(s);
  }

  void _actualZoom() {
    final p = _current;
    if (p == null || _fit.width <= 0 || _viewport.width <= 0) return;
    final display = _displaySize(p);
    if (display.width <= 0) return;
    _setZoomScale((display.width / _fit.width).clamp(1.0, _maxZoom).toDouble());
  }

  void _toggleZoom() {
    if (_zoom.value.getMaxScaleOnAxis() > 1.01) {
      _fitZoom();
    } else {
      _actualZoom();
    }
  }

  void _showToast(String msg) {
    _toastTimer?.cancel();
    setState(() => _toastText = msg);
    _toastTimer = Timer(const Duration(milliseconds: 2400), () {
      if (mounted) setState(() => _toastText = null);
    });
  }

  // ------------------------------------------------------------- Live Photo

  /// The motion timeline exists only for a captured Live Photo inside a
  /// project created with the "Live Photo" switch on. Every other photo simply
  /// never shows it.
  bool _liveActive(PcPhoto? p) =>
      _livePhotoEnabled && p != null && p.isLive && p.motion.length > 1;

  PcLiveTimeline _timelineOf(PcPhoto p) =>
      _timelines[p.id] ??= PcLiveTimeline.initial(p.motion.length);

  int _liveSelOf(PcPhoto p) {
    final tl = _timelineOf(p);
    final cur = _liveSelected[p.id];
    if (cur != null && tl.frameOf(cur) != null) return cur;
    final k = tl.keyEffective;
    return k >= 0 ? k : 0;
  }

  int? _livePreviewSource(PcPhoto p) {
    if (!_liveActive(p)) return null;
    final s = _livePreview[p.id];
    if (s == null || s < 0 || s >= p.motion.length) return null;
    return s;
  }

  void _stopLivePlayback() {
    _liveTimer?.cancel();
    _liveTimer = null;
    _livePlaying = false;
  }

  void _selectLiveFrame(PcPhoto p, int source) {
    if (!_liveActive(p)) return;
    final tl = _timelineOf(p);
    if (tl.frameOf(source) == null) return;
    setState(() {
      _stopLivePlayback();
      _liveSelected[p.id] = source;
      _livePreview[p.id] = source;
    });
  }

  void _showLiveStill(PcPhoto p) {
    setState(() {
      _stopLivePlayback();
      _livePreview.remove(p.id);
    });
  }

  void _toggleLivePlay(PcPhoto p) {
    if (!_liveActive(p)) return;
    if (_livePlaying) {
      setState(_stopLivePlayback);
      return;
    }
    final tl = _timelineOf(p);
    final order = tl.playbackOrder;
    if (order.isEmpty) return;
    setState(() {
      _livePlaying = true;
      final cur = _livePreview[p.id];
      if (cur == null || !order.any((f) => f.source == cur)) {
        _livePreview[p.id] = order.first.source;
        _liveSelected[p.id] = order.first.source;
      }
    });
    _scheduleLiveTick(p);
  }

  void _scheduleLiveTick(PcPhoto p) {
    _liveTimer?.cancel();
    if (!_livePlaying) return;
    final tl = _timelineOf(p);
    final order = tl.playbackOrder;
    if (order.isEmpty) return;
    final cur = _livePreview[p.id];
    var idx = cur == null ? -1 : order.indexWhere((f) => f.source == cur);
    if (idx < 0) idx = 0;
    final wait = order[idx].durationMs.clamp(kPcLiveMinDurationMs, kPcLiveMaxDurationMs);
    _liveTimer = Timer(Duration(milliseconds: wait), () {
      if (!mounted || !_livePlaying) return;
      final now = _current;
      if (now == null || now.id != p.id || !_liveActive(now)) {
        _stopLivePlayback();
        return;
      }
      final tl2 = _timelineOf(now);
      final ord = tl2.playbackOrder;
      if (ord.isEmpty) {
        setState(_stopLivePlayback);
        return;
      }
      final shown = _livePreview[now.id];
      var i = shown == null ? -1 : ord.indexWhere((f) => f.source == shown);
      final next = ord[(i + 1) % ord.length];
      setState(() {
        _livePreview[now.id] = next.source;
        _liveSelected[now.id] = next.source;
      });
      _scheduleLiveTick(now);
    });
  }

  void _setLiveTimeline(PcPhoto p, PcLiveTimeline next) {
    if (!_liveActive(p)) return;
    final prev = _timelineOf(p);
    if (next.signature == prev.signature) return;
    final order = next.playbackOrder;
    final activeSources = {for (final f in order) f.source};
    setState(() {
      _timelines[p.id] = next;
      var sel = _liveSelected[p.id] ?? next.keyEffective;
      if (!activeSources.contains(sel)) sel = next.keyEffective;
      if (sel >= 0) _liveSelected[p.id] = sel;
      final pv = _livePreview[p.id];
      if (_livePlaying) {
        if (pv == null || !activeSources.contains(pv)) _livePreview[p.id] = sel;
      } else if (pv != null && !activeSources.contains(pv)) {
        if (activeSources.contains(sel)) {
          _livePreview[p.id] = sel;
        } else {
          _livePreview.remove(p.id);
        }
      }
    });
    if (_livePlaying) _scheduleLiveTick(p);
    _scheduleAutosave();
  }

  Widget _liveSection(PcPhoto p) {
    final tl = _timelineOf(p);
    return PcSection(
      title: pcT('Live Photo timeline'),
      expanded: _open['live'] ?? true,
      onToggle: (v) => setState(() => _open['live'] = v),
      modified: !tl.isDefault,
      child: PcLiveTimelinePanel(
        frames: p.motion,
        timeline: tl,
        selectedSource: _liveSelOf(p),
        playing: _livePlaying,
        showingStill: _livePreview[p.id] == null,
        onSelect: (s) => _selectLiveFrame(p, s),
        onTogglePlay: () => _toggleLivePlay(p),
        onShowStill: () => _showLiveStill(p),
        onToggleEnabled: (s) => _setLiveTimeline(
          p,
          tl.setEnabled(s, !(tl.frameOf(s)?.enabled ?? true)),
        ),
        onMove: (s, d) => _setLiveTimeline(p, tl.move(s, d)),
        onDuration: (s, ms) => _setLiveTimeline(p, tl.setDuration(s, ms)),
        onSetKey: (s) => _setLiveTimeline(p, tl.setKey(s)),
        onReset: () => _setLiveTimeline(p, tl.reset()),
      ),
    );
  }

  Widget _liveMobilePanel(PcPhoto? p) {
    if (p == null || !_liveActive(p)) {
      return Container(
        color: PcColors.panel,
        alignment: Alignment.center,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            pcT('This photo has no Live Photo motion timeline.'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11.5, height: 1.5, color: PcColors.muted),
          ),
        ),
      );
    }
    final tl = _timelineOf(p);
    return Container(
      color: PcColors.panel,
      child: Column(
        children: [
          Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: PcColors.borderSoft)),
            ),
            child: Row(
              children: [
                const Icon(Icons.motion_photos_on_rounded, size: 13, color: PcColors.red),
                const SizedBox(width: 6),
                Text(pcT('Live Photo timeline').toUpperCase(), style: pcOverline),
                const Spacer(),
                Text(
                  '${tl.activeCount}/${p.motion.length}',
                  style: pcOverline.copyWith(fontSize: 8.6, letterSpacing: 1.0),
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
              child: PcLiveTimelinePanel(
                frames: p.motion,
                timeline: tl,
                selectedSource: _liveSelOf(p),
                playing: _livePlaying,
                showingStill: _livePreview[p.id] == null,
                onSelect: (s) => _selectLiveFrame(p, s),
                onTogglePlay: () => _toggleLivePlay(p),
                onShowStill: () => _showLiveStill(p),
                onToggleEnabled: (s) => _setLiveTimeline(
                  p,
                  tl.setEnabled(s, !(tl.frameOf(s)?.enabled ?? true)),
                ),
                onMove: (s, d) => _setLiveTimeline(p, tl.move(s, d)),
                onDuration: (s, ms) => _setLiveTimeline(p, tl.setDuration(s, ms)),
                onSetKey: (s) => _setLiveTimeline(p, tl.setKey(s)),
                onReset: () => _setLiveTimeline(p, tl.reset()),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<bool> _export() async {
    if (_dialogOpen) return false;
    final p = _current;
    if (p == null) return false;
    final d = _dims[p.id];
    final adj = _adjOf(p);
    final out = d == null ? null : adjustedPhotoSize(d, adj);
    final liveFrames = <Uint8List>[];
    final liveDurations = <int>[];
    if (_liveActive(p)) {
      final tl = _timelineOf(p);
      for (final f in tl.playbackOrder) {
        if (f.source >= 0 && f.source < p.motion.length) {
          liveFrames.add(p.motion[f.source]);
          liveDurations.add(f.durationMs);
        }
      }
    }
    final ok = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (_) => PcExportDialog(
        photo: p,
        adj: adj,
        dims: out == null ? null : (w: out.width.round(), h: out.height.round()),
        liveFrames: liveFrames,
        liveDurationsMs: liveDurations,
      ),
    );
    if (ok == true && mounted) _showToast(pcT('Export complete · filed in My Photos'));
    return ok == true;
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final p = _current;
    final adj = p == null ? ToneAdjustments.identity : _adjOf(p);
    PcDesktopBridge.instance.setDirty(_hasWork && !_draftSaved);
    final lang = PcSettings.instance.language;
    final pid = p?.id ?? '';
    final srcDims = p == null ? null : (_dims[p.id] ?? const Size(1500, 1000));
    final outDims = srcDims == null ? null : adjustedPhotoSize(srcDims, adj);
    final topSig = '$lang|$pid|${_b(!adj.isIdentity)}|${_b(p != null && _applied.containsKey(p.id))}'
        '|${outDims?.width.round() ?? -1}x${outDims?.height.round() ?? -1}'
        '|${p == null ? 0 : _histPos(p.id)}|${p == null ? 0 : _historyList(p.id).length}'
        '|${_b(_draftSaved)}|$_projectBadge|${_b(_showOriginal)}|${_b(_importing)}'
        '|${_b(widget.onBackToStart != null)}|${_b(_copiedLook != null)}';
    final topBar = _memoized('topBar', topSig, () => _topBar(p, adj));
    final leftPanel = _leftPanel(p, adj);
    final center = _center(p, adj);
    final rightPanel = _rightPanel(p, adj);
    final statusSig = '$lang|$pid|${outDims?.width.round() ?? -1}x${outDims?.height.round() ?? -1}|${_zoomLabel()}';
    final statusBar = _memoized('statusBar', statusSig, () => _statusBar(p, adj));
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.backslash): _toggleOriginal,
        const SingleActivator(LogicalKeyboardKey.keyE, control: true): () => unawaited(_export()),
        const SingleActivator(LogicalKeyboardKey.keyO, control: true): () => unawaited(_importPhotos()),
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): _newProjectAction,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): () =>
            unawaited(_saveProject()),
        const SingleActivator(LogicalKeyboardKey.keyS, control: true, shift: true): () =>
            unawaited(_promptSavePreset()),
        const SingleActivator(LogicalKeyboardKey.keyC, control: true, shift: true): () =>
            _copyAdjustments(),
        const SingleActivator(LogicalKeyboardKey.keyV, control: true, shift: true): () =>
            _pasteAdjustments(),
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true): _undo,
        const SingleActivator(LogicalKeyboardKey.keyY, control: true): _redo,
        const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true): _redo,
        if (_cropMode) const SingleActivator(LogicalKeyboardKey.escape): _toggleCropMode,
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _selectIndex(_index + 1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _selectIndex(_index + 1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _selectIndex(_index - 1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _selectIndex(_index - 1),
        const SingleActivator(LogicalKeyboardKey.keyZ): _shortcutFitZoom,
        const SingleActivator(LogicalKeyboardKey.keyC): _shortcutCompare,
        const SingleActivator(LogicalKeyboardKey.keyH): _shortcutHeal,
        const SingleActivator(LogicalKeyboardKey.keyP): () => _shortcutFlag('pick'),
        const SingleActivator(LogicalKeyboardKey.keyX): () => _shortcutFlag('reject'),
        const SingleActivator(LogicalKeyboardKey.digit0): () => _shortcutRating(0),
        const SingleActivator(LogicalKeyboardKey.digit1): () => _shortcutRating(1),
        const SingleActivator(LogicalKeyboardKey.digit2): () => _shortcutRating(2),
        const SingleActivator(LogicalKeyboardKey.digit3): () => _shortcutRating(3),
        const SingleActivator(LogicalKeyboardKey.digit4): () => _shortcutRating(4),
        const SingleActivator(LogicalKeyboardKey.digit5): () => _shortcutRating(5),
        if (_healMode) const SingleActivator(LogicalKeyboardKey.escape): _toggleHealMode,
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, box) {
            if (PcLayout.useMobileWorkspace(box.maxWidth, box.maxHeight)) {
              return _mobileWorkspace(context, box, p, adj, center);
            }
            final desktopColumn = Column(
              children: [
                RepaintBoundary(child: topBar),
                Expanded(
                  child: Row(
                    children: [
                      SizedBox(width: 250, child: RepaintBoundary(child: leftPanel)),
                      Container(width: 1, color: PcColors.border),
                      Expanded(child: center),
                      Container(width: 1, color: PcColors.border),
                      SizedBox(width: 302, child: RepaintBoundary(child: rightPanel)),
                    ],
                  ),
                ),
                RepaintBoundary(child: statusBar),
              ],
            );
            final insetBottom = PcLayout.isMobilePlatform ? MediaQuery.paddingOf(context).bottom : 0.0;
            final desktop = Scaffold(
              backgroundColor: PcColors.bg,
              body: Stack(
                children: [
                  if (PcLayout.isMobilePlatform) SafeArea(child: desktopColumn) else desktopColumn,
                  if (_toastText != null) _toastOverlay(bottom: 44 + insetBottom),
                ],
              ),
            );
            if (!PcLayout.isMobilePlatform) return desktop;
            // Tablets wide enough for the three panes keep the desktop layout;
            // system Back still returns to the start screen.
            return PopScope(
              canPop: false,
              onPopInvokedWithResult: (didPop, _) {
                if (didPop) return;
                if (widget.onBackToStart != null) {
                  unawaited(_goStartScreen());
                } else {
                  SystemNavigator.pop();
                }
              },
              child: desktop,
            );
          },
        ),
      ),
    );
  }

  Widget _toastOverlay({double bottom = 44}) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: bottom,
      child: IgnorePointer(
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            decoration: BoxDecoration(
              color: PcColors.panelAlt,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: PcColors.accent.withValues(alpha: 0.45)),
              boxShadow: [
                BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 18, offset: const Offset(0, 6)),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.check_circle_outline_rounded, size: 14, color: PcColors.accent),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    _toastText!,
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: PcColors.text),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ touch layout
  // Android phone layout: the same Lightroom-style chrome and the same panel
  // builders as the desktop workspace, arranged for touch — a compact header,
  // the photo stage, a slide-up panel (Photos / Presets / Adjust) and a bottom
  // tab bar. Landscape phones dock the panel to the right of the photo.

  void _toggleMobilePanel(String panel) {
    setState(() => _mobilePanel = _mobilePanel == panel ? null : panel);
  }

  Widget _mobileWorkspace(BuildContext context, BoxConstraints box, PcPhoto? p, ToneAdjustments adj, Widget center) {
    final panel = _mobilePanel;
    final landscapeSide = box.maxWidth > box.maxHeight && box.maxWidth >= 600;
    var panelHeight = 0.0;
    Widget? panelWidget;
    if (panel != null) {
      panelWidget = _mobilePanelContent(panel, p, adj);
    }
    final Widget body;
    if (landscapeSide) {
      body = Row(
        children: [
          Expanded(
            child: Column(
              children: [
                _mobileTopBar(p, adj),
                Expanded(child: center),
                _mobileBottomTabs(p),
              ],
            ),
          ),
          if (panelWidget != null) ...[
            Container(width: 1, color: PcColors.border),
            SizedBox(width: math.min(360, box.maxWidth * 0.44), child: panelWidget),
          ],
        ],
      );
    } else {
      // Leave the photo stage at least ~96px on very short screens; the panel
      // scrolls, so giving it less than 250px there is safe.
      final maxPanel = box.maxHeight - 48 - 54 - 96;
      panelHeight = (box.maxHeight * 0.46).clamp(250.0, 480.0).clamp(120.0, math.max(120.0, maxPanel));
      body = Column(
        children: [
          _mobileTopBar(p, adj),
          Expanded(child: center),
          if (panelWidget != null) ...[
            Container(height: 1, color: PcColors.border),
            SizedBox(height: panelHeight, child: panelWidget),
          ],
          _mobileBottomTabs(p),
        ],
      );
    }
    final toastBottom = landscapeSide ? 64.0 : (panelWidget == null ? 64.0 : panelHeight + 64.0);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_mobilePanel != null) {
          setState(() => _mobilePanel = null);
        } else if (widget.onBackToStart != null) {
          unawaited(_goStartScreen());
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: PcColors.bg,
        body: SafeArea(
          child: Stack(
            children: [
              Positioned.fill(child: body),
              if (_toastText != null) _toastOverlay(bottom: toastBottom),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mobileTopBar(PcPhoto? p, ToneAdjustments adj) {
    final pos = p == null ? 0 : _histPos(p.id);
    final histLen = p == null ? 0 : _historyList(p.id).length;
    final canUndo = p != null && pos > 0;
    final canRedo = p != null && pos < histLen - 1;
    return Container(
      height: 48,
      decoration: const BoxDecoration(
        color: PcColors.bar,
        border: Border(bottom: BorderSide(color: PcColors.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: LayoutBuilder(
        builder: (context, c) {
          final showBrandText = c.maxWidth >= 430;
          final showHistory = c.maxWidth >= 330;
          return Row(
            children: [
              const SizedBox(width: 2),
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(color: PcColors.accent, borderRadius: BorderRadius.circular(4)),
                child: const Icon(Icons.photo_camera_rounded, size: 16, color: PcColors.accentInk),
              ),
              if (showBrandText) ...[
                const SizedBox(width: 8),
                const Text(
                  'ZORA',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: 2.2, height: 1.1),
                ),
              ],
              const SizedBox(width: 2),
              PcMenuButton(
                label: 'File',
                icon: Icons.menu_rounded,
                tooltip: pcT('File'),
                entries: _fileMenuEntries(p, adj),
              ),
              PcMenuButton(
                label: 'Settings',
                icon: Icons.settings_outlined,
                tooltip: pcT('Settings'),
                entries: pcSettingsMenuEntries(onAbout: _aboutAction, onCheckUpdates: _checkUpdatesAction),
              ),
              const Spacer(),
              if (showHistory) ...[
                _MobileTopAction(
                  key: const ValueKey<String>('pc-top-undo'),
                  icon: Icons.undo_rounded,
                  tooltip: pcT('Undo (Ctrl+Z)'),
                  onTap: canUndo ? _undo : null,
                ),
                _MobileTopAction(
                  key: const ValueKey<String>('pc-top-redo'),
                  icon: Icons.redo_rounded,
                  tooltip: pcT('Redo (Ctrl+Y)'),
                  onTap: canRedo ? _redo : null,
                ),
              ],
              _MobileTopAction(
                icon: Icons.compare_rounded,
                tooltip: pcT('Before'),
                active: _showOriginal,
                onTap: p == null ? null : _toggleOriginal,
              ),
              const SizedBox(width: 4),
              _MobileExportButton(onTap: p == null ? null : () => unawaited(_export())),
              const SizedBox(width: 2),
            ],
          );
        },
      ),
    );
  }

  Widget _mobileBottomTabs(PcPhoto? p) {
    Widget tab(String id, IconData icon, String label) {
      final active = _mobilePanel == id;
      return Expanded(
        child: GestureDetector(
          key: ValueKey<String>('pc-mobile-tab-$id'),
          behavior: HitTestBehavior.opaque,
          onTap: () => _toggleMobilePanel(id),
          child: Container(
            height: 54,
            decoration: BoxDecoration(
              color: active ? PcColors.accent.withValues(alpha: 0.08) : Colors.transparent,
              border: Border(top: BorderSide(color: active ? PcColors.accent : Colors.transparent, width: 2)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: active ? PcColors.accentHi : PcColors.textDim),
                const SizedBox(height: 3),
                Text(
                  pcT(label),
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                    color: active ? PcColors.accentHi : PcColors.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: const BoxDecoration(
        color: PcColors.bar,
        border: Border(top: BorderSide(color: PcColors.border)),
      ),
      child: Row(
        children: [
          tab('photos', Icons.photo_library_outlined, 'Photos'),
          tab('presets', Icons.style_outlined, 'Presets'),
          tab('adjust', Icons.tune_rounded, 'Adjust'),
          if (_liveActive(p)) tab('live', Icons.motion_photos_on_rounded, 'Live'),
        ],
      ),
    );
  }

  Widget _mobilePanelContent(String panel, PcPhoto? p, ToneAdjustments adj) {
    switch (panel) {
      case 'photos':
        return Container(
          color: PcColors.panel,
          child: Column(
            children: [
              _catalogHeader(),
              Expanded(child: _catalogList()),
              Container(height: 1, color: PcColors.border),
              _currentLookFooter(p, adj),
            ],
          ),
        );
      case 'presets':
        final applied = p == null ? null : _applied[p.id];
        return Container(
          color: PcColors.panel,
          child: Column(
            children: [
              Container(
                height: 34,
                padding: const EdgeInsets.only(left: 12, right: 12),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: PcColors.borderSoft)),
                ),
                child: Row(
                  children: [
                    Text(pcT('Presets').toUpperCase(), style: pcOverline),
                    if (applied != null) ...[
                      const SizedBox(width: 6),
                      Container(
                        width: 4.5,
                        height: 4.5,
                        decoration: const BoxDecoration(color: PcColors.accent, shape: BoxShape.circle),
                      ),
                    ],
                    const Spacer(),
                    Text(
                      '${_customPresets.length + (_builtInsVisible ? _builtIn.length : 0)}',
                      style: pcOverline.copyWith(fontSize: 8.6, letterSpacing: 1.0),
                    ),
                  ],
                ),
              ),
              Expanded(child: _presetList(p)),
              Container(height: 1, color: PcColors.border),
              _currentLookFooter(p, adj),
            ],
          ),
        );
      case 'live':
        return _liveMobilePanel(p);
      default:
        return _rightPanel(p, adj, compact: true);
    }
  }

  // ---------------------------------------------------------------- top bar

  List<PcMenuEntry> _fileMenuEntries(PcPhoto? p, ToneAdjustments adj) {
    return [
      PcMenuEntry(
        label: 'New Project…',
        icon: Icons.note_add_outlined,
        shortcut: 'Ctrl+N',
        onTap: _newProjectAction,
      ),
      PcMenuEntry(
        label: 'Import Photos…',
        icon: Icons.add_photo_alternate_outlined,
        shortcut: 'Ctrl+O',
        onTap: _importing ? null : () => unawaited(_importPhotos()),
      ),
      if (canBrowseRawFiles)
        PcMenuEntry(
          label: 'RAW / DNG…',
          icon: Icons.raw_on_rounded,
          onTap: _importing ? null : () => unawaited(_importRawPhotos()),
        ),
      if (inAppCameraSupported)
        PcMenuEntry(
          label: 'Camera…',
          icon: Icons.photo_camera_outlined,
          onTap: _importing ? null : () => unawaited(_captureWithCamera()),
        ),
      PcMenuEntry.sep,
      PcMenuEntry(
        label: 'Save Project',
        icon: Icons.save_outlined,
        shortcut: 'Ctrl+S',
        onTap: p != null && !adj.isIdentity ? () => unawaited(_saveProject()) : null,
      ),
      PcMenuEntry(
        label: 'Save Preset…',
        icon: Icons.bookmark_add_outlined,
        shortcut: 'Ctrl+Shift+S',
        onTap: p != null && !adj.isIdentity ? () => unawaited(_promptSavePreset()) : null,
      ),
      PcMenuEntry(
        label: 'Export…',
        icon: Icons.save_alt_rounded,
        shortcut: 'Ctrl+E',
        onTap: p != null ? () => unawaited(_export()) : null,
      ),
      PcMenuEntry(
        label: 'Batch Export…',
        icon: Icons.burst_mode_outlined,
        onTap: p != null ? () => unawaited(_openBatchExport()) : null,
      ),
      PcMenuEntry.sep,
      PcMenuEntry(
        label: 'Copy adjustments',
        icon: Icons.copy_all_rounded,
        shortcut: 'Ctrl+Shift+C',
        onTap: p != null ? () => _copyAdjustments(p) : null,
      ),
      PcMenuEntry(
        label: 'Paste adjustments',
        icon: Icons.content_paste_rounded,
        shortcut: 'Ctrl+Shift+V',
        onTap: p != null && _copiedLook != null ? () => _pasteAdjustments(p) : null,
      ),
      PcMenuEntry.sep,
      PcMenuEntry(
        label: 'Undo',
        icon: Icons.undo_rounded,
        shortcut: 'Ctrl+Z',
        onTap: p != null && _histPos(p.id) > 0 ? _undo : null,
      ),
      PcMenuEntry(
        label: 'Redo',
        icon: Icons.redo_rounded,
        shortcut: 'Ctrl+Y',
        onTap: p != null && _histPos(p.id) < _historyList(p.id).length - 1 ? _redo : null,
      ),
      if (widget.onBackToStart != null) ...[
        PcMenuEntry.sep,
        PcMenuEntry(
          label: 'Start Screen',
          icon: Icons.home_outlined,
          onTap: () => unawaited(_goStartScreen()),
        ),
      ],
    ];
  }

  Widget _topBar(PcPhoto? p, ToneAdjustments adj) {
    final edited = !adj.isIdentity || _applied[p?.id] != null;
    final srcDims = p == null ? null : (_dims[p.id] ?? const Size(1500, 1000));
    final dims = p == null ? null : adjustedPhotoSize(srcDims!, adj);
    final pos = p == null ? 0 : _histPos(p.id);
    final histLen = p == null ? 0 : _historyList(p.id).length;
    final canUndo = p != null && pos > 0;
    final canRedo = p != null && pos < histLen - 1;
    final projectLabel = _projectBadge;
    return Container(
      height: 46,
      decoration: const BoxDecoration(
        color: PcColors.bar,
        border: Border(bottom: BorderSide(color: PcColors.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: PcColors.accent,
              borderRadius: BorderRadius.circular(4),
            ),
            child: const Icon(Icons.photo_camera_rounded, size: 15, color: PcColors.accentInk),
          ),
          const SizedBox(width: 9),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'ZORA',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: 2.4, height: 1.1),
              ),
              const SizedBox(height: 2),
              Text(
                pcT('STUDIO · DEVELOP'),
                style: pcOverline.copyWith(fontSize: 7.8, letterSpacing: 1.6),
              ),
            ],
          ),
          Container(
            width: 1,
            height: 20,
            color: PcColors.border,
            margin: const EdgeInsets.symmetric(horizontal: 14),
          ),
          PcMenuButton(
            label: 'File',
            entries: _fileMenuEntries(p, adj),
          ),
          PcMenuButton(
            label: 'Settings',
            entries: pcSettingsMenuEntries(onAbout: _aboutAction, onCheckUpdates: _checkUpdatesAction),
          ),
          Container(
            width: 1,
            height: 20,
            color: PcColors.border,
            margin: const EdgeInsets.symmetric(horizontal: 10),
          ),
          Expanded(
            child: Row(
              children: [
                if (projectLabel.isNotEmpty) ...[
                  Container(
                    constraints: const BoxConstraints(maxWidth: 160),
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                    decoration: BoxDecoration(
                      color: PcColors.accent.withValues(alpha: 0.13),
                      borderRadius: BorderRadius.circular(3),
                      border: Border.all(color: PcColors.accent.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _draftSaved ? Icons.cloud_done_outlined : Icons.folder_outlined,
                          size: 12,
                          color: PcColors.accentHi,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            projectLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10.4,
                              fontWeight: FontWeight.w700,
                              color: PcColors.accentHi,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 9),
                ],
                if (p != null) ...[
                  Flexible(
                    child: Text(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: PcColors.text),
                    ),
                  ),
                  if (edited) ...[
                    const SizedBox(width: 7),
                    Container(
                      width: 5,
                      height: 5,
                      decoration: const BoxDecoration(color: PcColors.accent, shape: BoxShape.circle),
                    ),
                  ],
                  const SizedBox(width: 10),
                  Flexible(
                    child: Tooltip(
                      message: '${pcT('Output size')} · ${pcT('Original size')}: ${srcDims!.width.round()} × ${srcDims.height.round()} px',
                      child: Text(
                        dims == null
                            ? formatBytes(p.bytes.length)
                            : '${dims.width.round()} × ${dims.height.round()} px  ·  ${formatBytes(p.bytes.length)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 10.5, color: PcColors.muted, fontWeight: FontWeight.w500),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          _TopIconAction(
            key: const ValueKey<String>('pc-top-undo'),
            icon: Icons.undo_rounded,
            tooltip: pcT('Undo (Ctrl+Z)'),
            onTap: canUndo ? _undo : null,
          ),
          const SizedBox(width: 2),
          _TopIconAction(
            key: const ValueKey<String>('pc-top-redo'),
            icon: Icons.redo_rounded,
            tooltip: pcT('Redo (Ctrl+Y)'),
            onTap: canRedo ? _redo : null,
          ),
          const SizedBox(width: 6),
          _BarAction(
            label: 'Import',
            icon: Icons.add_photo_alternate_outlined,
            tooltip: 'Import photos (Ctrl+O)',
            onTap: _importing ? null : () => unawaited(_importPhotos()),
          ),
          if (canBrowseRawFiles) ...[
            const SizedBox(width: 6),
            _BarAction(
              label: 'RAW / DNG',
              icon: Icons.raw_on_rounded,
              tooltip: pcT('RAW / DNG…'),
              onTap: _importing ? null : () => unawaited(_importRawPhotos()),
            ),
          ],
          const SizedBox(width: 6),
          _BarAction(
            label: 'Before',
            icon: Icons.compare_rounded,
            tooltip: 'Show the original (hold the backslash key)',
            active: _showOriginal,
            onTap: p == null ? null : _toggleOriginal,
          ),
          const SizedBox(width: 6),
          _BarAction(
            label: 'Reset',
            icon: Icons.restart_alt_rounded,
            tooltip: 'Reset every adjustment',
            onTap: edited ? _resetAll : null,
          ),
          const SizedBox(width: 6),
          _BarAction(
            label: 'Save preset',
            icon: Icons.bookmark_add_outlined,
            tooltip: 'Save the current look as a reusable preset',
            onTap: p != null && !adj.isIdentity ? () => unawaited(_promptSavePreset()) : null,
          ),
          const SizedBox(width: 6),
          _BarAction(
            label: 'Export',
            icon: Icons.save_alt_rounded,
            tooltip: 'Export at full resolution (Ctrl+E)',
            primary: true,
            onTap: p == null ? null : () => unawaited(_export()),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------- left panel

  Widget _leftPanel(PcPhoto? p, ToneAdjustments adj) {
    final lang = PcSettings.instance.language;
    final pid = p?.id ?? '';
    final header = _memoized(
      'leftHeader',
      '$lang|${_catalog.length}|${_b(_importing)}',
      _catalogHeader,
    );
    final catalogSig = StringBuffer('$lang|${_catalog.length}|$_index|');
    final sel = _selected.toList()..sort();
    catalogSig.write('${sel.join(',')}|');
    for (final ph in _catalog) {
      final edited = (_edits[ph.id] != null && !_edits[ph.id]!.isIdentity) || _applied.containsKey(ph.id);
      final sd = _dims[ph.id];
      final d = sd == null
          ? null
          : (edited ? adjustedPhotoSize(sd, _edits[ph.id] ?? ToneAdjustments.identity) : sd);
      catalogSig.write('${ph.id}:${_oid(ph.bytes)}:${ph.name}:${ph.kind}:'
          '${ph.isSample ? 1 : 0}${ph.isRaw ? 1 : 0}${ph.isLive ? 1 : 0}:'
          '${edited ? 1 : 0}:${_ratings[ph.id] ?? 0}:${_flags[ph.id] ?? ''}:'
          '${d == null ? '-' : '${d.width.round()}x${d.height.round()}'};');
    }
    final catalog = _memoized('leftCatalog', catalogSig.toString(), _catalogList);
    final presetsHeader = _memoized(
      'presetsHeader',
      '$lang|$pid|${_b(_applied[p?.id] != null)}|${_b(_presetsOpen)}|${_customPresets.length}|${_builtIn.length}|${_b(_builtInsVisible)}',
      () => _presetsHeader(p),
    );
    final presetList = _memoized(
      'presetList',
      '$lang|$pid|${_applied[p?.id]?.name ?? ''}|${_b(_presetsOpen)}|${_b(_builtInsVisible)}|${_oid(_customPresets)}|${_oid(_builtIn)}',
      () => _presetList(p),
    );
    return Container(
      color: PcColors.panel,
      child: Column(
        children: [
          header,
          Expanded(flex: 5, child: catalog),
          Container(height: 1, color: PcColors.border),
          presetsHeader,
          if (_presetsOpen) Expanded(flex: 4, child: presetList),
          Container(height: 1, color: PcColors.border),
          _currentLookFooter(p, adj),
        ],
      ),
    );
  }

  Widget _catalogHeader() {
    return _panelHeader(
      'Catalog',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${_catalog.length} PHOTOS',
            style: pcOverline.copyWith(fontSize: 8.6, letterSpacing: 1.1),
          ),
          if (inAppCameraSupported) ...[
            const SizedBox(width: 2),
            Tooltip(
              message: pcT('Take photo with the in-app camera'),
              child: PcHover(
                cursor: SystemMouseCursors.click,
                builder: (context, hover) => GestureDetector(
                  key: const ValueKey<String>('pc-catalog-camera'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _importing ? null : () => unawaited(_captureWithCamera()),
                  child: SizedBox(
                    width: 26,
                    height: 26,
                    child: Icon(
                      Icons.photo_camera_outlined,
                      size: 15,
                      color: hover ? PcColors.accentHi : PcColors.textDim,
                    ),
                  ),
                ),
              ),
            ),
          ],
          if (canBrowseRawFiles) ...[
            const SizedBox(width: 2),
            Tooltip(
              message: pcT('RAW / DNG…'),
              child: PcHover(
                cursor: SystemMouseCursors.click,
                builder: (context, hover) => GestureDetector(
                  key: const ValueKey<String>('pc-catalog-raw'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _importing ? null : () => unawaited(_importRawPhotos()),
                  child: SizedBox(
                    width: 26,
                    height: 26,
                    child: Icon(
                      Icons.raw_on_rounded,
                      size: 15,
                      color: hover ? PcColors.accentHi : PcColors.textDim,
                    ),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 4),
          Tooltip(
            message: 'Import photos (Ctrl+O)',
            child: PcHover(
              cursor: SystemMouseCursors.click,
              builder: (context, hover) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _importing ? null : () => unawaited(_importPhotos()),
                child: SizedBox(
                  width: 26,
                  height: 26,
                  child: Icon(
                    Icons.add_photo_alternate_outlined,
                    size: 15,
                    color: hover ? PcColors.accentHi : PcColors.textDim,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _panelHeader(String title, {Widget? trailing}) {
    return Container(
      height: 34,
      padding: const EdgeInsets.only(left: 12, right: 6),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: PcColors.borderSoft)),
      ),
      child: Row(
        children: [
          Text(pcT(title).toUpperCase(), style: pcOverline),
          const Spacer(),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  Widget _catalogList() {
    if (_catalog.isEmpty) {
      return Center(
        child: Text(
          pcT('No photos yet.\nImport a file to begin.'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11.5, height: 1.5, color: PcColors.faint),
        ),
      );
    }
    return Scrollbar(
      controller: _catScroll,
      child: ListView.builder(
        controller: _catScroll,
        padding: const EdgeInsets.only(top: 4, bottom: 4),
        itemCount: _catalog.length,
        itemBuilder: (context, i) => _catalogTile(i),
      ),
    );
  }

  Widget _catalogTile(int i) {
    final p = _catalog[i];
    final selected = i == _index;
    final inBatch = _selected.contains(p.id);
    final edited = (_edits[p.id] != null && !_edits[p.id]!.isIdentity) || _applied.containsKey(p.id);
    final rating = _ratings[p.id] ?? 0;
    final flag = _flags[p.id] ?? '';
    final srcDims = _dims[p.id];
    final dims = srcDims == null
        ? null
        : (edited ? adjustedPhotoSize(srcDims, _edits[p.id] ?? ToneAdjustments.identity) : srcDims);
    final kindText = p.isSample
        ? pcT('Sample')
        : p.kind == 'export' || p.kind == 'edit'
            ? pcT('My Photos')
            : p.isLive
                ? pcT('Live Photo')
                : p.isRaw
                    ? 'RAW'
                    : pcT('Imported');
    final kindColor = _badgeColor(p);
    return PcHover(
      cursor: SystemMouseCursors.click,
      builder: (context, hover) => GestureDetector(
        key: ValueKey<String>('pc-catalog-tile-${p.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          final keys = HardwareKeyboard.instance;
          if (keys.isShiftPressed) {
            _selectRangeTo(i);
            if (i != _index) _selectIndex(i);
          } else if (keys.isControlPressed || keys.isMetaPressed) {
            _toggleSelect(p, index: i);
          } else {
            _selectIndex(i);
          }
        },
        onSecondaryTapUp: (d) => unawaited(_showCatalogPhotoMenu(i, p, d.globalPosition)),
        onLongPressStart: (d) => unawaited(_showCatalogPhotoMenu(i, p, d.globalPosition)),
        child: Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            color: selected
                ? const Color(0xFF272B31)
                : inBatch
                    ? PcColors.accent.withValues(alpha: 0.08)
                    : hover
                        ? Colors.white.withValues(alpha: 0.028)
                        : Colors.transparent,
            border: Border(
              bottom: BorderSide(color: Colors.white.withValues(alpha: 0.035)),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 3,
                height: 40,
                decoration: BoxDecoration(
                  color: inBatch ? PcColors.accent : (selected ? PcColors.accentHi : Colors.transparent),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(width: 6),
              Tooltip(
                message: pcT('Select for batch (Ctrl+click)'),
                child: GestureDetector(
                  key: ValueKey<String>('pc-tile-select-${p.id}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _toggleSelect(p, index: i),
                  child: SizedBox(
                    width: 16,
                    height: 42,
                    child: Icon(
                      inBatch ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                      size: 14,
                      color: inBatch ? PcColors.accent : PcColors.faint.withValues(alpha: hover ? 1 : 0.55),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Container(
                width: 62,
                height: 42,
                decoration: BoxDecoration(
                  color: PcColors.inset,
                  borderRadius: BorderRadius.circular(2),
                  border: Border.all(color: Colors.white.withValues(alpha: selected ? 0.16 : 0.08)),
                ),
                clipBehavior: Clip.antiAlias,
                child: Image.memory(
                  p.bytes,
                  fit: BoxFit.cover,
                  cacheWidth: 160,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.low,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                              color: selected ? PcColors.text : PcColors.textDim,
                            ),
                          ),
                        ),
                        if (edited) ...[
                          const SizedBox(width: 5),
                          Container(
                            width: 4.5,
                            height: 4.5,
                            decoration: const BoxDecoration(color: PcColors.accent, shape: BoxShape.circle),
                          ),
                        ],
                        if (rating > 0) ...[
                          const SizedBox(width: 4),
                          const Icon(Icons.star_rounded, size: 11, color: Color(0xFFF2C14E)),
                          Text(
                            '$rating',
                            style: const TextStyle(
                              fontSize: 9.2,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFF2C14E),
                              height: 1.1,
                            ),
                          ),
                        ],
                        if (flag == 'pick') ...[
                          const SizedBox(width: 4),
                          const Icon(Icons.flag_rounded, size: 11, color: PcColors.green),
                        ] else if (flag == 'reject') ...[
                          const SizedBox(width: 4),
                          const Icon(Icons.close_rounded, size: 11, color: PcColors.red),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(color: kindColor, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          kindText,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 9.2,
                            fontWeight: FontWeight.w700,
                            color: kindColor,
                            height: 1.1,
                            letterSpacing: 0.15,
                          ),
                        ),
                        if (dims != null)
                          Flexible(
                            child: Text(
                              ' · ${dims.width.round()} × ${dims.height.round()}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 9.3, color: PcColors.muted, height: 1.1),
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
      ),
    );
  }

  Color _badgeColor(PcPhoto p) {
    if (p.isLive) return PcColors.red;
    if (p.isRaw) return PcColors.accentHi;
    switch (p.kind) {
      case 'export':
      case 'edit':
        return PcColors.accent;
      case 'sample':
        return PcColors.muted;
      default:
        return PcColors.blue;
    }
  }

  Widget _presetsHeader(PcPhoto? p) {
    final applied = p == null ? null : _applied[p.id];
    return PcHover(
      cursor: SystemMouseCursors.click,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _presetsOpen = !_presetsOpen),
        child: Container(
          height: 32,
          color: hover ? Colors.white.withValues(alpha: 0.025) : Colors.transparent,
          padding: const EdgeInsets.only(left: 8, right: 10),
          child: Row(
            children: [
              AnimatedRotation(
                turns: _presetsOpen ? 0 : -0.25,
                duration: const Duration(milliseconds: 130),
                child: Icon(
                  Icons.expand_more_rounded,
                  size: 16,
                  color: _presetsOpen ? PcColors.textDim : PcColors.muted,
                ),
              ),
              const SizedBox(width: 4),
              Text(pcT('Presets').toUpperCase(), style: pcOverline.copyWith(color: _presetsOpen ? PcColors.textDim : PcColors.muted)),
              if (applied != null) ...[
                const SizedBox(width: 6),
                Container(width: 4.5, height: 4.5, decoration: const BoxDecoration(color: PcColors.accent, shape: BoxShape.circle)),
              ],
              const Spacer(),
              Text(
                '${_customPresets.length + (_builtInsVisible ? _builtIn.length : 0)}',
                style: pcOverline.copyWith(fontSize: 8.6, letterSpacing: 1.0),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _presetList(PcPhoto? p) {
    final appliedName = p == null ? null : _applied[p.id]?.name;
    final rows = <Widget>[];
    void group(String title, List<PcPresetEntry> items) {
      if (items.isEmpty) return;
      rows.add(_PresetGroupHeader(
        title: title,
        count: items.length,
        color: presetCategoryColor(items.first.category),
      ));
      for (final e in items) {
        rows.add(_presetRow(e, appliedName == e.name));
      }
    }

    // My Presets are always available; built-in groups can be hidden per
    // project in the New Project dialog.
    group('My Presets', _customPresets);
    if (_builtInsVisible) {
      for (final cat in presetCategories) {
        group(cat, [for (final e in _builtIn) if (e.category == cat) e]);
      }
    }
    if (rows.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            pcT('Built-in presets are hidden in this project.'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 10.8, height: 1.45, color: PcColors.faint),
          ),
        ),
      );
    }
    return Scrollbar(
      controller: _presetScroll,
      child: ListView(
        controller: _presetScroll,
        padding: const EdgeInsets.only(top: 2, bottom: 8),
        children: rows,
      ),
    );
  }

  Widget _presetRow(PcPresetEntry e, bool applied) {
    final color = presetCategoryColor(e.category);
    return PcHover(
      cursor: SystemMouseCursors.click,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _applyPreset(e),
        child: Container(
          height: 28,
          padding: const EdgeInsets.only(left: 13, right: 10),
          color: applied
              ? PcColors.accent.withValues(alpha: 0.13)
              : hover
                  ? Colors.white.withValues(alpha: 0.03)
                  : Colors.transparent,
          child: Row(
            children: [
              Container(
                width: 20,
                height: 14,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(2),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.13), width: 0.8),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [color, color.withValues(alpha: 0.35)],
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  e.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: applied ? FontWeight.w700 : FontWeight.w500,
                    color: applied ? PcColors.accentHi : (hover ? PcColors.text : PcColors.textDim),
                  ),
                ),
              ),
              if (applied) const Icon(Icons.check_rounded, size: 12, color: PcColors.accent),
              if (e.custom) ...[
                const SizedBox(width: 4),
                Tooltip(
                  message: pcT('Delete preset'),
                  child: PcHover(
                    cursor: SystemMouseCursors.click,
                    builder: (context, hov) => GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => unawaited(_promptDeletePreset(e)),
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: Icon(
                          Icons.delete_outline_rounded,
                          size: 14,
                          color: hov ? PcColors.red : PcColors.faint,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _currentLookFooter(PcPhoto? p, ToneAdjustments adj) {
    final applied = p == null ? null : _applied[p.id];
    return Container(
      width: double.infinity,
      color: PcColors.section,
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(pcT('Current look').toUpperCase(), style: pcOverline.copyWith(fontSize: 8.8)),
              const Spacer(),
              if (p != null && (!adj.isIdentity || applied != null))
                PcHover(
                  cursor: SystemMouseCursors.click,
                  builder: (context, hover) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _resetAll,
                    child: Text(
                      pcT('Reset').toUpperCase(),
                      style: TextStyle(
                        fontSize: 8.6,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.0,
                        color: hover ? PcColors.accentHi : PcColors.accent,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            applied?.name ?? (adj.isIdentity ? pcT('Original') : pcT('Custom look')),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.8, fontWeight: FontWeight.w700, color: PcColors.text),
          ),
          const SizedBox(height: 2),
          Text(
            p == null ? pcT('No photo selected') : describeAdjustments(adj),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.1, height: 1.35, color: PcColors.muted),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ centre

  Widget _center(PcPhoto? p, ToneAdjustments adj) {
    if (p == null) {
      return Container(
        color: PcColors.canvas,
        alignment: Alignment.center,
        child: Text(
          pcT('Import a photo to start developing'),
          style: const TextStyle(fontSize: 12, color: PcColors.faint),
        ),
      );
    }
    final dims = _displaySize(p);
    final selMask = _maskOf(adj, _maskId);
    final cropOn = _cropMode && p.id == _current?.id;
    final healOn = _healMode && p.id == _current?.id && !cropOn;
    final compareOn = _compare && !_showOriginal && !cropOn && !healOn;
    final viewAdj = _previewAdj(p);
    final liveSource = _livePreviewSource(p);
    final liveBytes = liveSource == null ? null : p.motion[liveSource];
    final editingMask = _maskDraw != null || selMask != null;
    final editingPins = editingMask || healOn;
    return Container(
      color: PcColors.canvas,
      child: Stack(
        children: [
          Positioned.fill(
            child: LayoutBuilder(builder: (context, c) {
              final availW = math.max(160.0, c.maxWidth - 72);
              final availH = math.max(160.0, c.maxHeight - 72);
              final fit = applyBoxFit(BoxFit.contain, dims, Size(availW, availH)).destination;
              _fit = fit;
              _viewport = Size(c.maxWidth, c.maxHeight);
              return Listener(
                // Mouse-wheel zoom while the crop frame is active; the
                // InteractiveViewer handles wheel zoom in normal mode.
                onPointerSignal: (e) => _onCanvasPointerSignal(e, cropOn),
                child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onDoubleTap: cropOn || healOn ? null : _toggleZoom,
                onSecondaryTapUp: cropOn || healOn || editingMask
                    ? null
                    : (d) => unawaited(_showStagePhotoMenu(p, d.globalPosition)),
                onLongPressStart: cropOn || healOn || editingMask ||
                        !PcLayout.useMobileWorkspace(c.maxWidth, c.maxHeight)
                    ? null
                    : (d) => unawaited(_showStagePhotoMenu(p, d.globalPosition)),
                child: InteractiveViewer(
                  transformationController: _zoom,
                  minScale: 1,
                  maxScale: _maxZoom,
                  // While a mask tool is armed, a mask is selected, the heal
                  // brush is active or the crop frame is being edited, drags
                  // belong to the overlay instead of panning.
                  panEnabled: !editingPins && !cropOn,
                  scaleEnabled: !editingPins && !cropOn,
                  boundaryMargin: EdgeInsets.zero,
                  clipBehavior: Clip.hardEdge,
                  child: Center(
                    child: Container(
                      width: fit.width,
                      height: fit.height,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.white.withValues(alpha: 0.06), width: 0.5),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.62),
                            blurRadius: 34,
                            offset: const Offset(0, 14),
                          ),
                        ],
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          RepaintBoundary(
                            key: _previewKey,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (liveBytes != null)
                                  _liveFrameImage(liveBytes, viewAdj)
                                else
                                  _gradedImage(p, viewAdj),
                                if (liveBytes == null && !_showOriginal && viewAdj.grain > 0 && _grainOverlayVisible(p, viewAdj))
                                  IgnorePointer(
                                    child: CustomPaint(
                                      painter: _PcGrainPainter(seed: 7, intensity: viewAdj.grain),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          // Mask pins / tint overlay: outside the histogram
                          // capture boundary, never part of exports.
                          if (!cropOn && !_showOriginal && (selMask != null || _maskDraw != null))
                            Positioned.fill(
                              child: PcMaskOverlay(
                                selected: selMask,
                                masks: adj.masks,
                                drawKind: _maskDraw,
                                brushRadius: _maskBrushSize,
                                onUpdatePoints: (pts) {
                                  if (selMask != null) _updateMaskPoints(selMask.id, pts);
                                },
                                onCreate: _createMaskOnCanvas,
                                onSelect: (id) => setState(() {
                                  _maskId = id;
                                  _maskDraw = null;
                                }),
                              ),
                            ),
                          // Interactive non-destructive crop frame: shown over
                          // the whole oriented frame while crop mode is active.
                          if (cropOn)
                            Positioned.fill(
                              child: PcCropOverlay(
                                key: const ValueKey<String>('pc-crop-overlay'),
                                crop: Rect.fromLTWH(
                                  adj.cropX.clamp(0.0, 1.0).toDouble(),
                                  adj.cropY.clamp(0.0, 1.0).toDouble(),
                                  adj.cropW.clamp(0.04, 1.0).toDouble(),
                                  adj.cropH.clamp(0.04, 1.0).toDouble(),
                                ),
                                imageAspect: dims.width / dims.height,
                                lockAspect: _cropLockAspect(p),
                                canPan: _zoomScale() > 1.001,
                                onPanCanvas: _zoomScale() > 1.001 ? _panByCanvasDelta : null,
                                onChanged: (r) => _setCropRect(p, r),
                              ),
                            ),
                          // Spot-heal brush: click to dab, right-click a dab
                          // to remove it. Outside the histogram capture.
                          if (healOn)
                            Positioned.fill(
                              child: _HealOverlay(
                                key: const ValueKey<String>('pc-heal-overlay'),
                                spots: adj.spots,
                                brushRadius: _healSize,
                                brushStrength: _healStrength,
                                onAdd: (pt) => _addHealSpot(p, pt),
                                onRemove: (idx) => _removeHealSpot(p, idx),
                              ),
                            ),
                          // Before / after wipe: the original sits above the
                          // graded frame, clipped to the left of the divider.
                          if (compareOn)
                            Positioned.fill(
                              child: _CompareWipe(
                                key: const ValueKey<String>('pc-compare-overlay'),
                                split: _compareSplit,
                                original: _compareOriginal(p),
                                onSplit: (v) => setState(() => _compareSplit = v),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                ),
              );
            }),
          ),
          // Monitoring chrome — outside the capture boundary, never exported.
          if (!compareOn && _showOriginal)
            Positioned(
              left: 16,
              top: 14,
              child: _Chip(text: pcT('BEFORE · ORIGINAL'), color: PcColors.blue),
            )
          else if (!compareOn && !adj.isIdentity)
            Positioned(
              left: 16,
              top: 14,
              child: _Chip(text: pcT('AFTER · EDITED'), color: PcColors.accent),
            ),
          if (liveSource != null)
            Positioned(
              left: 16,
              top: 44,
              child: _Chip(
                key: const ValueKey<String>('pc-live-canvas-chip'),
                text: 'LIVE · ${liveSource + 1}/${p.motion.length}',
                color: PcColors.red,
              ),
            ),
          Positioned(
            right: 16,
            top: 14,
            child: _Chip(text: _zoomLabel(), color: PcColors.muted),
          ),
          if (p.isRaw && p.raw != null)
            Positioned(
              left: 16,
              bottom: 14,
              child: _RawInfoChip(key: const ValueKey<String>('pc-raw-chip'), info: p.raw!),
            ),
          if (!_showOriginal && !cropOn && editingMask)
            Positioned(
              top: 14,
              left: 0,
              right: 0,
              child: Center(child: _maskHintChip(selMask)),
            ),
          if (cropOn)
            Positioned(
              top: 14,
              left: 0,
              right: 0,
              child: Center(child: _cropHintChip(p, adj)),
            ),
          if (healOn)
            Positioned(
              top: 14,
              left: 0,
              right: 0,
              child: Center(child: _healHintChip(adj)),
            ),
          if (!cropOn && !healOn)
            Positioned(
              left: 0,
              right: 0,
              bottom: 10,
              child: Center(
                child: _memoized(
                  'ratingBar',
                  '${PcSettings.instance.language}|${p.id}|${_ratings[p.id] ?? 0}|${_flags[p.id] ?? ''}|${_b(_compare)}',
                  () => _ratingBar(p),
                ),
              ),
            ),
          if (_deepBusy)
            Positioned(
              right: 16,
              bottom: 14,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 10,
                    height: 10,
                    child: CircularProgressIndicator(strokeWidth: 1.2, color: PcColors.accent),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    pcT('Rendering curve & colour mixer…'),
                    style: TextStyle(fontSize: 10, color: PcColors.textDim.withValues(alpha: 0.9)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------- right panel

  Widget _rightPanel(PcPhoto? p, ToneAdjustments adj, {bool compact = false}) {
    final lang = PcSettings.instance.language;
    final pid = p?.id ?? '';
    final hist = _memoized('histogram', '$lang|${_oid(_hist)}', _histogramBlock);
    final footer = _memoized('rightFooter', lang, _rightFooter);
    Widget body;
    if (p == null) {
      body = const SizedBox(height: 0);
    } else {
      final a = adj;
      final open = _open;
      final masks = a.masks;
      _ensureHistory(p.id);
      final histList = _historyList(p.id);
      final histLabels = histList.map((e) => e.label).join('~');
      Widget section(String name, String sig, Widget Function() build) =>
          _memoized('sec:$name', '$lang|$pid|$sig', build);
      body = Column(
        children: [
          _lookCard(p, a),
          if (_liveActive(p) && !compact)
            section(
              'live',
              '${_b(open['live'] ?? true)}|${p.motion.length}|${_timelineOf(p).signature}|'
                  '${_liveSelOf(p)}|${_livePreview[p.id] ?? -1}|${_b(_livePlaying)}',
              () => _liveSection(p),
            ),
          section(
            'light',
            '${_b(open['light'] ?? false)}|${_fkey([a.exposure, a.contrast, a.highlights, a.shadows, a.whites, a.blacks])}',
            () => _lightSection(p, a),
          ),
          section(
            'color',
            '${_b(open['color'] ?? false)}|${_fkey([a.temp, a.tint, a.vibrance, a.saturation])}',
            () => _colorSection(p, a),
          ),
          section(
            'masking',
            '${_b(open['masking'] ?? false)}|${_b(masks.isNotEmpty)}|${_oid(masks)}|${_maskId ?? ''}|${_maskDraw?.name ?? ''}',
            () => _maskingSection(p, a),
          ),
          section(
            'curve',
            '${_b(open['curve'] ?? false)}|${_b(a.hasCustomCurve)}|'
                '${a.curve.map((o) => '${o.dx.toStringAsFixed(5)}:${o.dy.toStringAsFixed(5)}').join(';')}'
                '|$_curveHistMode|${_oid(_hist)}',
            () => _curveSection(p, a),
          ),
          section(
            'mixer',
            '${_b(open['mixer'] ?? false)}|$_hslChannel|${_b(a.hasHsl)}|${_fkey(a.hsl)}',
            () => _mixerSection(p, a),
          ),
          section(
            'grading',
            '${_b(open['grading'] ?? false)}|$_gradingZone|${_gradingOn.map((e) => e ? 1 : 0).join()}|'
                '${_b(a.gradingBw)}|${_b(a.hasGrading)}|${_fkey(a.grading)}',
            () => _gradingSection(p, a),
          ),
          section(
            'effects',
            '${_b(open['effects'] ?? false)}|${_fkey([
              a.clarity,
              a.texture,
              a.dehaze,
              a.sharpness,
              a.noiseReduction,
              a.colorNoiseReduction,
              a.vignette,
              a.vignetteMidpoint,
              a.vignetteRoundness,
              a.vignetteFeather,
              a.vignetteHighlights,
              a.grain,
              a.vignetteStyle.toDouble(),
            ])}',
            () => _effectsSection(p, a),
          ),
          section(
            'crop',
            '${_b(open['crop'] ?? false)}|${_b(_cropMode)}|$_cropAspect|'
                '${_fkey([a.straighten, a.cropX, a.cropY, a.cropW, a.cropH])}|${a.quarterTurns}|'
                '${_dims[p.id]?.width ?? -1}x${_dims[p.id]?.height ?? -1}|'
                '${_fkey([_zoomPercent(), _fitZoomPercent(p), _zoomScale()])}',
            () => _cropSection(p, a),
          ),
          section(
            'heal',
            '${_b(open['heal'] ?? false)}|${_b(_healMode)}|${_fkey([_healSize, _healStrength])}|'
                '${_oid(a.spots)}|${a.spots.length}',
            () => _healSection(p, a),
          ),
          section(
            'history',
            '${_b(open['history'] ?? false)}|${_histPos(p.id)}|${histList.length}|$histLabels',
            () => _historySection(p, a),
          ),
          section(
            'batch',
            '${_b(open['batch'] ?? false)}|${(_selected.toList()..sort()).join(',')}|'
                '${_catalog.map((c) => c.id).join(',')}|${_catalog.where((c) => (_edits[c.id] != null && !_edits[c.id]!.isIdentity) || _applied.containsKey(c.id)).length}',
            () => _batchSection(p, a),
          ),
          footer,
        ],
      );
    }
    if (compact) {
      // Touch panel: a shorter panel cannot spare a fixed histogram header, so
      // the histogram scrolls together with the look card and the sections.
      return Container(
        color: PcColors.panel,
        child: p == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    pcT('Select a photo to adjust'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11.5, height: 1.5, color: PcColors.muted),
                  ),
                ),
              )
            : Scrollbar(
                controller: _rightScroll,
                child: SingleChildScrollView(
                  controller: _rightScroll,
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    children: [
                      hist,
                      Container(height: 1, color: PcColors.border),
                      body,
                    ],
                  ),
                ),
              ),
      );
    }
    return Container(
      color: PcColors.panel,
      child: Column(
        children: [
          hist,
          Container(height: 1, color: PcColors.border),
          Expanded(
            child: Scrollbar(
              controller: _rightScroll,
              child: SingleChildScrollView(
                controller: _rightScroll,
                padding: const EdgeInsets.only(bottom: 10),
                child: body,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _histogramBlock() {
    final low = _clipPct(true);
    final high = _clipPct(false);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(pcT('Histogram').toUpperCase(), style: pcOverline),
              const Spacer(),
              _legendDot(const Color(0xFFFF6B63), 'R'),
              const SizedBox(width: 7),
              _legendDot(const Color(0xFF67E08A), 'G'),
              const SizedBox(width: 7),
              _legendDot(const Color(0xFF5EA8FF), 'B'),
            ],
          ),
          const SizedBox(height: 7),
          PcHistogram(data: _hist, height: 88),
          const SizedBox(height: 5),
          Row(
            children: [
              Text(
                '${pcT('Shadows').toUpperCase()} $low',
                style: pcOverline.copyWith(
                  fontSize: 8.4,
                  letterSpacing: 0.9,
                  color: (double.tryParse(low.replaceAll('%', '')) ?? 0) >= 1.0 ? PcColors.red : PcColors.muted,
                ),
              ),
              const Spacer(),
              Text(
                '${pcT('Highlights').toUpperCase()} $high',
                style: pcOverline.copyWith(
                  fontSize: 8.4,
                  letterSpacing: 0.9,
                  color: (double.tryParse(high.replaceAll('%', '')) ?? 0) >= 1.0 ? PcColors.red : PcColors.muted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 5, height: 5, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 3),
        Text(
          label,
          style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.w700, color: PcColors.muted),
        ),
      ],
    );
  }

  String _clipPct(bool low) {
    final l = _hist.luma;
    if (l.isEmpty) return '—';
    final total = l.fold<int>(0, (a, b) => a + b);
    if (total == 0) return '—';
    final v = low
        ? l[0] + (l.length > 1 ? l[1] : 0)
        : l[l.length - 1] + (l.length > 1 ? l[l.length - 2] : 0);
    final pct = v / total * 100;
    return '${pct.toStringAsFixed(1)}%';
  }

  Widget _lookCard(PcPhoto p, ToneAdjustments adj) {
    final applied = _applied[p.id];
    final modified = !adj.isIdentity || applied != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 9, 10, 8),
        decoration: BoxDecoration(
          color: PcColors.inset,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: PcColors.borderSoft),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  applied != null ? pcT('PRESET') : pcT('LOOK'),
                  style: pcOverline.copyWith(fontSize: 8.8, letterSpacing: 1.2),
                ),
                const Spacer(),
                if (modified)
                  PcHover(
                    cursor: SystemMouseCursors.click,
                    builder: (context, hover) => GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _resetAll,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.restart_alt_rounded, size: 12, color: hover ? PcColors.accentHi : PcColors.accent),
                          const SizedBox(width: 3),
                          Text(
                            pcT('Reset'),
                            style: TextStyle(
                              fontSize: 9.4,
                              fontWeight: FontWeight.w700,
                              color: hover ? PcColors.accentHi : PcColors.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              applied?.name ?? (adj.isIdentity ? pcT('Original · no adjustments') : pcT('Custom look')),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: PcColors.text),
            ),
            const SizedBox(height: 3),
            Text(
              applied != null
                  ? '${editCount(adj)} ${pcT('parameters · non-destructive')}'
                  : describeAdjustments(adj),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 10.2, height: 1.4, color: PcColors.muted),
            ),
            if (applied != null)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: PcSlider(
                  label: pcT('Amount'),
                  value: applied.amount,
                  min: 10,
                  max: 100,
                  defaultValue: 100,
                  step: 0.01,
                  format: decimalText,
                  onChanged: _setPresetAmount,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    double def,
    double step,
    String Function(double) format,
    ValueChanged<double> onChanged, {
    Color? fill,
  }) {
    return PcSlider(
      label: pcT(label),
      value: value,
      min: min,
      max: max,
      defaultValue: def,
      step: step,
      format: format,
      fillColor: fill ?? PcColors.accent,
      onChanged: onChanged,
    );
  }

  Widget _lightSection(PcPhoto p, ToneAdjustments a) {
    final modified = [a.exposure, a.contrast, a.highlights, a.shadows, a.whites, a.blacks]
        .any((v) => v.abs() > 0.001);
    return PcSection(
      title: pcT('Light'),
      expanded: _open['light'] ?? false,
      onToggle: (v) => setState(() => _open['light'] = v),
      modified: modified,
      onReset: modified
          ? () => _applyAdj(
                p.id,
                _adjOf(p).copyWith(exposure: 0, contrast: 0, highlights: 0, shadows: 0, whites: 0, blacks: 0),
              )
          : null,
      child: Column(
        children: [
          _slider('Exposure', a.exposure, -2, 2, 0, 0.01, signedEv,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(exposure: v))),
          _slider('Contrast', a.contrast, -100, 100, 0, 0.01, signedDecimal,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(contrast: v))),
          _slider('Highlights', a.highlights, -100, 100, 0, 0.01, signedDecimal,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(highlights: v))),
          _slider('Shadows', a.shadows, -100, 100, 0, 0.01, signedDecimal,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(shadows: v))),
          _slider('Whites', a.whites, -100, 100, 0, 0.01, signedDecimal,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(whites: v))),
          _slider('Blacks', a.blacks, -100, 100, 0, 0.01, signedDecimal,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(blacks: v))),
        ],
      ),
    );
  }

  Widget _colorSection(PcPhoto p, ToneAdjustments a) {
    final modified = [a.temp, a.tint, a.vibrance, a.saturation].any((v) => v.abs() > 0.001);
    return PcSection(
      title: pcT('Color'),
      expanded: _open['color'] ?? false,
      onToggle: (v) => setState(() => _open['color'] = v),
      modified: modified,
      onReset: modified
          ? () => _applyAdj(p.id, _adjOf(p).copyWith(temp: 0, tint: 0, vibrance: 0, saturation: 0))
          : null,
      child: Column(
        children: [
          _slider('Temp', a.temp, -100, 100, 0, 0.01, signedDecimal,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(temp: v)), fill: const Color(0xFFC99659)),
          _slider('Tint', a.tint, -100, 100, 0, 0.01, signedDecimal,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(tint: v)), fill: const Color(0xFF9C80B8)),
          _slider('Vibrance', a.vibrance, -100, 100, 0, 0.01, signedDecimal,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(vibrance: v))),
          _slider('Saturation', a.saturation, -100, 100, 0, 0.01, signedDecimal,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(saturation: v))),
        ],
      ),
    );
  }

  void _applyCurve(PcPhoto p, List<Offset> pts, {bool coalesce = false}) {
    _applyAdj(p.id, _adjOf(p).copyWith(curve: pts), label: 'Tone Curve', coalesceHistory: coalesce);
  }

  Widget _curveSection(PcPhoto p, ToneAdjustments a) {
    final modified = a.hasCustomCurve;
    final points = a.curve;
    final histLuma = _curveHistMode == 0;
    return PcSection(
      title: pcT('Tone Curve'),
      expanded: _open['curve'] ?? false,
      onToggle: (v) => setState(() => _open['curve'] = v),
      modified: modified,
      onReset: modified ? () => _applyCurve(p, identityCurvePoints) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PcCurveEditor(
            points: points,
            histogram: _hist,
            histogramMode: _curveHistMode,
            onChanged: (pts) => _applyCurve(p, pts, coalesce: true),
            onChangeStart: () {},
            onChangeEnd: () {},
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  pcT('RGB composite · input → output'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 9.8, color: PcColors.muted.withValues(alpha: 0.95)),
                ),
              ),
              const SizedBox(width: 6),
              _MaskPillButton(
                key: const ValueKey<String>('pc-curve-hist-luma'),
                label: pcT('Luma'),
                active: histLuma,
                onTap: () => setState(() => _curveHistMode = 0),
              ),
              const SizedBox(width: 3),
              _MaskPillButton(
                key: const ValueKey<String>('pc-curve-hist-rgb'),
                label: 'RGB',
                active: !histLuma,
                onTap: () => setState(() => _curveHistMode = 1),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                pcT('Curve presets').toUpperCase(),
                style: pcOverline.copyWith(fontSize: 8.6, letterSpacing: 1.2, color: PcColors.muted),
              ),
              const Spacer(),
              Text(
                '${points.length}/16',
                style: const TextStyle(fontSize: 9.2, color: PcColors.faint),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final preset in pcCurvePresets)
                _MaskPillButton(
                  key: ValueKey<String>('pc-curve-preset-${preset.id}'),
                  label: pcT(preset.label),
                  active: _sameCurve(points, preset.points),
                  onTap: () => _applyCurve(p, preset.points),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            pcT(
              'Click the grid to add a point and drag it to shape the curve. Double-click a point to reset it to the diagonal, right-click a point to remove it.',
            ),
            style: const TextStyle(fontSize: 9.2, height: 1.35, color: PcColors.faint),
          ),
        ],
      ),
    );
  }

  Widget _mixerSection(PcPhoto p, ToneAdjustments a) {
    final ch = _hslChannel;
    final color = pcChannelColors[ch];
    final modified = a.hasHsl;
    return PcSection(
      title: pcT('Color Mixer'),
      expanded: _open['mixer'] ?? false,
      onToggle: (v) => setState(() => _open['mixer'] = v),
      modified: modified,
      onReset: modified ? () => _applyAdj(p.id, _adjOf(p).copyWith(hsl: identityHsl)) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (var i = 0; i < 8; i++)
                Expanded(
                  child: _ChannelDot(
                    index: i,
                    selected: i == ch,
                    onTap: () => setState(() => _hslChannel = i),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                pcT(hslChannelNames[ch]).toUpperCase(),
                style: pcOverline.copyWith(fontSize: 9.2, letterSpacing: 1.2, color: color),
              ),
              const Spacer(),
              Text(pcT('8-channel mixer'), style: const TextStyle(fontSize: 9.2, color: PcColors.faint)),
            ],
          ),
          const SizedBox(height: 2),
          _slider('Hue', a.hsl[ch * 3], -100, 100, 0, 0.01, signedDecimal,
              (v) => _setHsl(ch, 0, v), fill: color),
          _slider('Saturation', a.hsl[ch * 3 + 1], -100, 100, 0, 0.01, signedDecimal,
              (v) => _setHsl(ch, 1, v), fill: color),
          _slider('Luminance', a.hsl[ch * 3 + 2], -100, 100, 0, 0.01, signedDecimal,
              (v) => _setHsl(ch, 2, v), fill: color),
        ],
      ),
    );
  }

  Widget _gradingSection(PcPhoto p, ToneAdjustments a) {
    final modified = a.hasGrading;
    final z = _gradingZone.clamp(0, 3);
    final g = a.grading;
    final hue = z * 3 + 2 < g.length ? g[z * 3] : 0.0;
    final sat = z * 3 + 2 < g.length ? g[z * 3 + 1] : 0.0;
    final lum = z * 3 + 2 < g.length ? g[z * 3 + 2] : 0.0;
    final zoneOn = _gradingOn[z];
    final zoneHasValues = sat.abs() > 0.001 || lum.abs() > 0.001;
    final zoneColor = sat > 0.5
        ? HSVColor.fromAHSV(1, hue % 360, 1, 1).toColor()
        : PcColors.accent;
    return PcSection(
      title: pcT('Color Grading'),
      expanded: _open['grading'] ?? false,
      onToggle: (v) => setState(() => _open['grading'] = v),
      modified: modified,
      onReset: modified ? () => _resetGradingAll(p) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (var i = 0; i < 4; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(right: i == 3 ? 0 : 4),
                    child: _GradingZoneTab(
                      label: pcT(gradingZoneNames[i]).toUpperCase(),
                      selected: i == z,
                      on: _gradingOn[i],
                      active: (i * 3 + 2 < g.length) &&
                          (g[i * 3 + 1].abs() > 0.01 || g[i * 3 + 2].abs() > 0.01),
                      hue: i * 3 + 2 < g.length ? g[i * 3] : 0.0,
                      sat: i * 3 + 2 < g.length ? g[i * 3 + 1] : 0.0,
                      onTap: () => setState(() => _gradingZone = i),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.fromLTRB(8, 7, 6, 8),
            decoration: BoxDecoration(
              color: PcColors.inset,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: PcColors.borderSoft),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        pcT(gradingZoneNames[z]).toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: pcOverline.copyWith(
                            fontSize: 8.8, letterSpacing: 1.2, color: PcColors.accentHi),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: PcMiniDropdown(
                          tooltip: 'Color mode',
                          options: const ['Color', 'B&W'],
                          selectedIndex: a.gradingBw ? 1 : 0,
                          onChanged: (i) => _applyAdj(p.id, _adjOf(p).copyWith(gradingBw: i == 1)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    _ZoneIconButton(
                      icon: zoneOn ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                      tooltip: pcT('Toggle zone'),
                      active: zoneOn,
                      onTap: () => _toggleGradingZone(p, z),
                    ),
                    _ZoneIconButton(
                      icon: Icons.restart_alt_rounded,
                      tooltip: pcT('Reset zone'),
                      active: zoneHasValues,
                      onTap: zoneHasValues ? () => _resetGradingZone(p, z) : null,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Opacity(
                  opacity: zoneOn ? 1 : 0.38,
                  child: IgnorePointer(
                    ignoring: !zoneOn,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 2, bottom: 2),
                            child: PcColorWheel(
                              hue: hue,
                              saturation: sat,
                              size: 112,
                              selected: true,
                              onChanged: (v) => _setGradingWheel(p, z, v.hue, v.sat),
                            ),
                          ),
                        ),
                        _slider('Hue', hue, 0, 360, 0, 0.01, (v) => '${decimalText(v)}°',
                            (v) => _setGrading(p, z, 0, v), fill: zoneColor),
                        _slider('Saturation', sat, 0, 100, 0, 0.01, decimalText,
                            (v) => _setGrading(p, z, 1, v), fill: zoneColor),
                        _slider('Luminance', lum, -100, 100, 0, 0.01, signedDecimal,
                            (v) => _setGrading(p, z, 2, v), fill: zoneColor),
                      ],
                    ),
                  ),
                ),
                if (!zoneOn)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      pcT('Zone hidden · tap the eye to restore it'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 9.2, color: PcColors.faint),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            pcT('Drag the wheel for hue & saturation; use the sliders for fine control.'),
            style: const TextStyle(fontSize: 9.2, height: 1.35, color: PcColors.faint),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------- crop & history UI

  Widget _cropHintChip(PcPhoto p, ToneAdjustments adj) {
    return Container(
      key: const ValueKey<String>('pc-crop-hint'),
      constraints: const BoxConstraints(maxWidth: 560),
      padding: const EdgeInsets.fromLTRB(10, 5, 5, 5),
      decoration: BoxDecoration(
        color: const Color(0xF21A1D21),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: PcColors.accent.withValues(alpha: 0.5)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 14, offset: const Offset(0, 4))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.crop_rounded, size: 14, color: PcColors.accentHi),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              pcT('Drag inside the frame to move; drag corners or edges to resize.'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: PcColors.text, height: 1.25),
            ),
          ),
          const SizedBox(width: 8),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              key: const ValueKey<String>('pc-crop-done'),
              behavior: HitTestBehavior.opaque,
              onTap: _toggleCropMode,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(color: PcColors.accent, borderRadius: BorderRadius.circular(12)),
                child: Text(
                  pcT('Done'),
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: PcColors.accentInk),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _healHintChip(ToneAdjustments a) {
    return Container(
      key: const ValueKey<String>('pc-heal-hint'),
      constraints: const BoxConstraints(maxWidth: 560),
      padding: const EdgeInsets.fromLTRB(10, 5, 5, 5),
      decoration: BoxDecoration(
        color: const Color(0xF21A1D21),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: PcColors.accent.withValues(alpha: 0.5)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 14, offset: const Offset(0, 4))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.healing_rounded, size: 14, color: PcColors.accentHi),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              pcT('Click the photo to heal a blemish. Right-click a spot to remove it.'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: PcColors.text, height: 1.25),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${a.spots.length}',
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: PcColors.muted.withValues(alpha: 0.9)),
          ),
          const SizedBox(width: 8),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              key: const ValueKey<String>('pc-heal-done'),
              behavior: HitTestBehavior.opaque,
              onTap: _toggleHealMode,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(color: PcColors.accent, borderRadius: BorderRadius.circular(12)),
                child: Text(
                  pcT('Done'),
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: PcColors.accentInk),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Floating review bar over the canvas: five stars, pick / reject flags and
  /// the before/after compare wipe toggle. Pure metadata — never exported.
  Widget _ratingBar(PcPhoto p) {
    final rating = _ratings[p.id] ?? 0;
    final flag = _flags[p.id] ?? '';
    const starColor = Color(0xFFF2C14E);
    Widget star(int i) {
      return Tooltip(
        message: '${pcT('Rate')} $i',
        child: GestureDetector(
          key: ValueKey<String>('pc-rating-star-$i'),
          behavior: HitTestBehavior.opaque,
          onTap: () => _setRating(p, i),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1.5, vertical: 4),
            child: Icon(
              i <= rating ? Icons.star_rounded : Icons.star_outline_rounded,
              size: 17,
              color: i <= rating ? starColor : PcColors.muted,
            ),
          ),
        ),
      );
    }

    Widget flagButton({
      required Key key,
      required IconData icon,
      required String tip,
      required String which,
      required Color activeColor,
    }) {
      final on = flag == which;
      return Tooltip(
        message: tip,
        child: GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          onTap: () => _setFlag(p, which),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: on ? activeColor.withValues(alpha: 0.16) : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: on ? activeColor.withValues(alpha: 0.6) : Colors.transparent),
            ),
            child: Icon(icon, size: 15, color: on ? activeColor : PcColors.muted),
          ),
        ),
      );
    }

    return Container(
      key: const ValueKey<String>('pc-rating-bar'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xE61A1D21),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: PcColors.border),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 4))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 5; i++) star(i),
          Container(width: 1, height: 16, color: PcColors.border, margin: const EdgeInsets.symmetric(horizontal: 5)),
          flagButton(
            key: const ValueKey<String>('pc-flag-pick'),
            icon: Icons.flag_rounded,
            tip: '${pcT('Pick')} (P)',
            which: 'pick',
            activeColor: PcColors.green,
          ),
          flagButton(
            key: const ValueKey<String>('pc-flag-reject'),
            icon: Icons.close_rounded,
            tip: '${pcT('Reject')} (X)',
            which: 'reject',
            activeColor: PcColors.red,
          ),
          Container(width: 1, height: 16, color: PcColors.border, margin: const EdgeInsets.symmetric(horizontal: 5)),
          Tooltip(
            message: pcT('Compare before and after (C)'),
            child: GestureDetector(
              key: const ValueKey<String>('pc-compare-toggle'),
              behavior: HitTestBehavior.opaque,
              onTap: _toggleCompare,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(
                  color: _compare ? PcColors.accent.withValues(alpha: 0.18) : Colors.transparent,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: _compare ? PcColors.accent.withValues(alpha: 0.55) : Colors.transparent),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.compare_rounded, size: 15, color: _compare ? PcColors.accentHi : PcColors.muted),
                    const SizedBox(width: 4),
                    Text(
                      pcT('Compare'),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: _compare ? PcColors.accentHi : PcColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _healSection(PcPhoto p, ToneAdjustments a) {
    final modified = a.spots.isNotEmpty;
    return PcSection(
      title: pcT('Spot Heal'),
      expanded: _open['heal'] ?? false,
      onToggle: (v) => setState(() => _open['heal'] = v),
      modified: modified,
      onReset: modified ? () => _clearHealSpots(p) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: _MaskPillButton(
                  key: const ValueKey<String>('pc-heal-toggle'),
                  label: _healMode ? pcT('Done') : pcT('Heal'),
                  active: _healMode,
                  onTap: _toggleHealMode,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${pcT('Spots')}: ${a.spots.length}',
                style: const TextStyle(fontSize: 9.6, fontWeight: FontWeight.w700, color: PcColors.muted),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _slider(
            'Heal size',
            _healSize * 100,
            0.6,
            25,
            2.8,
            0.01,
            decimalText,
            (v) => _setHealSize(v / 100),
          ),
          _slider(
            'Heal strength',
            _healStrength,
            0,
            100,
            80,
            0.01,
            decimalText,
            _setHealStrength,
          ),
          const SizedBox(height: 2),
          Text(
            pcT('Each dab borrows colour from the ring around it. Size and strength apply to the next dab; Undo removes dabs one by one.'),
            style: const TextStyle(fontSize: 9.2, height: 1.35, color: PcColors.faint),
          ),
        ],
      ),
    );
  }

  Widget _batchSection(PcPhoto p, ToneAdjustments a) {
    final selectedCount = _catalog.where((c) => _selected.contains(c.id)).length;
    final syncTargets = _selected.where((id) => id != p.id && _catalog.any((c) => c.id == id)).length;
    final editedCount =
        _catalog.where((c) => (_edits[c.id] != null && !_edits[c.id]!.isIdentity) || _applied.containsKey(c.id)).length;
    final expanded = _open['batch'] ?? false;
    return PcSection(
      title: pcT('Batch'),
      expanded: expanded,
      onToggle: (v) => setState(() => _open['batch'] = v),
      modified: selectedCount > 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            selectedCount == 0
                ? pcT('Ctrl+click photos in the catalog to select them for syncing or batch export.')
                : selectedCount == 1
                    ? pcT('1 photo selected')
                    : '$selectedCount ${pcT('photos selected')}',
            style: const TextStyle(fontSize: 9.8, height: 1.35, color: PcColors.muted),
          ),
          const SizedBox(height: 7),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              _MaskPillButton(
                key: const ValueKey<String>('pc-batch-sync'),
                label: pcT('Sync to selected'),
                active: syncTargets > 0,
                onTap: _syncToSelected,
              ),
              _MaskPillButton(
                key: const ValueKey<String>('pc-batch-export'),
                label: pcT('Batch export…'),
                active: false,
                onTap: () => unawaited(_openBatchExport()),
              ),
              _MaskPillButton(
                key: const ValueKey<String>('pc-batch-select-all'),
                label: pcT('Select all'),
                active: false,
                onTap: _selectAll,
              ),
              _MaskPillButton(
                key: const ValueKey<String>('pc-batch-clear'),
                label: pcT('Clear'),
                active: false,
                onTap: _clearSelection,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            selectedCount == 0 && editedCount > 0
                ? '${pcT('Batch export uses the')} $editedCount ${editedCount == 1 ? pcT('edited photo') : pcT('edited photos')} ${pcT('when nothing is selected.')}'
                : pcT('Sync copies this photo\'s look to the selected photos and keeps each photo\'s own crop.'),
            style: const TextStyle(fontSize: 9.2, height: 1.35, color: PcColors.faint),
          ),
        ],
      ),
    );
  }

  Widget _cropSection(PcPhoto p, ToneAdjustments a) {
    final modified = a.hasGeometry;
    final source = _dims[p.id] ?? const Size(1500, 1000);
    final full = adjustedPhotoSize(source, a);
    final zoomPct = _zoomPercent();
    final fitPct = math.max(0.1, _fitZoomPercent(p));
    final zoomMin = fitPct;
    final zoomMax = fitPct * _maxZoom;
    final zoomValue = zoomPct.clamp(zoomMin, zoomMax).toDouble();
    final atFit = _zoomScale() <= 1.001;
    final ratio = full.height <= 0 ? 1.0 : full.width / full.height;
    const aspects = ['Original', 'Free', '1:1', '4:5', '3:2', '16:9'];
    String aspectLabel(String key) {
      if (key == 'Original') return pcT('Original');
      if (key == 'Free') return pcT('Free');
      return key;
    }

    Widget aspectCell(int i) {
      final key = aspects[i];
      return Expanded(
        child: _MaskPillButton(
          key: ValueKey<String>('pc-crop-aspect-$key'),
          label: aspectLabel(key),
          active: _cropAspect == key,
          center: true,
          onTap: () {
            if (!_cropMode) _toggleCropMode();
            _setCropAspect(key);
          },
        ),
      );
    }

    return PcSection(
      title: pcT('Crop & Straighten'),
      expanded: _open['crop'] ?? false,
      onToggle: (v) => setState(() => _open['crop'] = v),
      modified: modified,
      onReset: modified ? _resetCrop : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                flex: 5,
                child: _MaskPillButton(
                  key: const ValueKey<String>('pc-crop-toggle'),
                  label: _cropMode ? pcT('Done') : pcT('Crop'),
                  active: _cropMode,
                  center: true,
                  onTap: _toggleCropMode,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 3,
                child: _MaskIconPillButton(
                  key: const ValueKey<String>('pc-crop-rotate-left'),
                  icon: Icons.rotate_90_degrees_ccw_rounded,
                  tooltip: pcT('Rotate 90° left'),
                  active: false,
                  onTap: () => _rotateQuarter(left: true),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 3,
                child: _MaskIconPillButton(
                  key: const ValueKey<String>('pc-crop-rotate'),
                  icon: Icons.rotate_90_degrees_cw_rounded,
                  tooltip: pcT('Rotate 90° right'),
                  active: false,
                  onTap: _rotateQuarter,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            pcT('Aspect').toUpperCase(),
            style: pcOverline.copyWith(fontSize: 8.6, letterSpacing: 1.2, color: PcColors.muted),
          ),
          const SizedBox(height: 4),
          Row(children: [aspectCell(0), const SizedBox(width: 4), aspectCell(1), const SizedBox(width: 4), aspectCell(2)]),
          const SizedBox(height: 4),
          Row(children: [aspectCell(3), const SizedBox(width: 4), aspectCell(4), const SizedBox(width: 4), aspectCell(5)]),
          const SizedBox(height: 6),
          _slider(
            'Zoom',
            zoomValue,
            zoomMin,
            zoomMax,
            fitPct,
            0.01,
            (v) => '${v.round()}%',
            _setZoomPercent,
          ),
          const SizedBox(height: 1),
          Row(
            children: [
              Expanded(
                child: _MaskPillButton(
                  key: const ValueKey<String>('pc-crop-zoom-fit'),
                  label: pcT('Fit'),
                  active: atFit,
                  center: true,
                  onTap: _fitZoom,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _MaskPillButton(
                  key: const ValueKey<String>('pc-crop-zoom-actual'),
                  label: '100%',
                  active: (zoomPct - 100).abs() < 0.5,
                  center: true,
                  onTap: _actualZoom,
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _MaskPillButton(
                  key: const ValueKey<String>('pc-crop-zoom-2x'),
                  label: '200%',
                  active: (zoomPct - 200).abs() < 0.5,
                  center: true,
                  onTap: () => _setZoomPercent(200),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _slider(
            'Straighten',
            a.straighten,
            -45,
            45,
            0,
            0.01,
            (v) => '${v > 0 ? '+' : ''}${decimalText(v)}°',
            _setStraighten,
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${full.width.round()} × ${full.height.round()} px',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 9.4, color: PcColors.muted),
                ),
              ),
              Text(
                '${a.quarterTurns * 90}°',
                style: const TextStyle(fontSize: 9.4, color: PcColors.faint),
              ),
              const SizedBox(width: 6),
              Text(
                '${ratio.toStringAsFixed(2)} : 1',
                style: const TextStyle(fontSize: 9.4, color: PcColors.faint),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            _cropMode
                ? pcT('Scroll to zoom over the photo; drag outside the frame (or with the right mouse button) to pan.')
                : pcT('Non-destructive crop and straighten. Exports use the cropped frame.'),
            style: const TextStyle(fontSize: 9.2, height: 1.35, color: PcColors.faint),
          ),
        ],
      ),
    );
  }

  Widget _historySection(PcPhoto p, ToneAdjustments a) {
    _ensureHistory(p.id);
    final list = _historyList(p.id);
    final pos = _histPos(p.id);
    final canUndo = pos > 0;
    final canRedo = pos < list.length - 1;
    final expanded = _open['history'] ?? false;
    return PcSection(
      title: pcT('History'),
      expanded: expanded,
      onToggle: (v) => setState(() => _open['history'] = v),
      modified: canUndo || canRedo,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Opacity(
                  opacity: canUndo ? 1 : 0.45,
                  child: IgnorePointer(
                    ignoring: !canUndo,
                    child: Tooltip(
                      message: pcT('Undo (Ctrl+Z)'),
                      child: _MaskPillButton(
                        key: const ValueKey<String>('pc-history-undo'),
                        label: pcT('Undo'),
                        active: canUndo,
                        onTap: _undo,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Opacity(
                  opacity: canRedo ? 1 : 0.45,
                  child: IgnorePointer(
                    ignoring: !canRedo,
                    child: Tooltip(
                      message: pcT('Redo (Ctrl+Y)'),
                      child: _MaskPillButton(
                        key: const ValueKey<String>('pc-history-redo'),
                        label: pcT('Redo'),
                        active: canRedo,
                        onTap: _redo,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          if (list.isEmpty)
            Text(
              pcT('No history yet'),
              style: const TextStyle(fontSize: 9.6, color: PcColors.faint),
            )
          else
            for (var i = 0; i < list.length; i++)
              _HistoryRow(
                key: ValueKey<String>('pc-history-row-$i'),
                index: i,
                label: _historyLabelText(list[i].label),
                selected: i == pos,
                future: i > pos,
                onTap: () => _jumpHistory(i),
              ),
          const SizedBox(height: 3),
          Text(
            pcT('Press Ctrl+Z to undo and Ctrl+Y to redo. Steps are kept while this project is open.'),
            style: const TextStyle(fontSize: 9.2, height: 1.35, color: PcColors.faint),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- masking UI

  Widget _maskHintChip(MaskLayer? sel) {
    final kind = _maskDraw ?? sel?.kind ?? MaskKind.linear;
    final String hint;
    if (_maskDraw == MaskKind.linear) {
      hint = pcT('Drag on the photo: from where the effect starts to where it is strongest.');
    } else if (_maskDraw == MaskKind.radial) {
      hint = pcT('Drag on the photo from the centre outwards to set the size.');
    } else if (_maskDraw == MaskKind.brush) {
      hint = pcT('Paint on the photo. Each stroke becomes its own mask.');
    } else {
      hint = pcT('Drag the pins on the photo to move or resize this mask.');
    }
    final icon = _maskKindIcon(kind);
    return Container(
      key: const ValueKey<String>('pc-mask-hint'),
      constraints: const BoxConstraints(maxWidth: 560),
      padding: const EdgeInsets.fromLTRB(10, 5, 5, 5),
      decoration: BoxDecoration(
        color: const Color(0xF21A1D21),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: PcColors.accent.withValues(alpha: 0.5)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 14, offset: const Offset(0, 4))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: PcColors.accentHi),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              hint,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: PcColors.text, height: 1.25),
            ),
          ),
          const SizedBox(width: 8),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              key: const ValueKey<String>('pc-mask-done'),
              behavior: HitTestBehavior.opaque,
              onTap: _finishMaskEdit,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(color: PcColors.accent, borderRadius: BorderRadius.circular(12)),
                child: Text(
                  pcT('Done'),
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: PcColors.accentInk),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _maskingSection(PcPhoto p, ToneAdjustments a) {
    final masks = a.masks;
    final sel = _maskOf(a, _maskId);
    final modified = masks.isNotEmpty;
    final adj = sel?.adjust ?? MaskAdjust.none;
    return PcSection(
      title: pcT('Masking'),
      expanded: _open['masking'] ?? false,
      onToggle: (v) => setState(() => _open['masking'] = v),
      modified: modified,
      onReset: modified ? () => _clearMasks(p) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            pcT('Local adjustments: brighten a sky, darken the background or paint light only where you want it.'),
            style: const TextStyle(fontSize: 9.8, height: 1.4, color: PcColors.faint),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _MaskToolButton(
                  key: const ValueKey<String>('pc-mask-tool-linear'),
                  icon: Icons.gradient,
                  label: pcT('Linear'),
                  sub: pcT('Gradient'),
                  active: _maskDraw == MaskKind.linear,
                  onTap: () => _armMaskTool(MaskKind.linear),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: _MaskToolButton(
                  key: const ValueKey<String>('pc-mask-tool-radial'),
                  icon: Icons.trip_origin,
                  label: pcT('Radial'),
                  sub: pcT('Gradient'),
                  active: _maskDraw == MaskKind.radial,
                  onTap: () => _armMaskTool(MaskKind.radial),
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: _MaskToolButton(
                  key: const ValueKey<String>('pc-mask-tool-brush'),
                  icon: Icons.brush_outlined,
                  label: pcT('Brush'),
                  sub: pcT('Paint'),
                  active: _maskDraw == MaskKind.brush,
                  onTap: () => _armMaskTool(MaskKind.brush),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _maskDraw == MaskKind.linear
                ? pcT('Drag on the photo: from where the effect starts to where it is strongest.')
                : _maskDraw == MaskKind.radial
                    ? pcT('Drag on the photo from the centre outwards to set the size.')
                    : _maskDraw == MaskKind.brush
                        ? pcT('Paint on the photo. Each stroke becomes its own mask.')
                        : sel != null
                            ? pcT('Drag the pins on the photo to move or resize this mask.')
                            : pcT('Pick a tool, then drag or paint on the photo.'),
            style: TextStyle(
              fontSize: 9.4,
              height: 1.35,
              color: _maskDraw != null ? PcColors.accentHi : PcColors.muted,
            ),
          ),
          if (masks.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (var i = 0; i < masks.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: _MaskRow(
                  key: ValueKey<String>('pc-mask-row-${masks[i].id}'),
                  index: i + 1,
                  mask: masks[i],
                  selected: masks[i].id == sel?.id,
                  onTap: () => setState(() {
                    _maskId = masks[i].id;
                    _maskDraw = null;
                  }),
                  onToggle: () => _updateMask(masks[i].copyWith(enabled: !masks[i].enabled)),
                  onDelete: () => _deleteMask(masks[i].id),
                ),
              ),
          ] else
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                pcT('No masks yet. Linear, Radial and Brush appear here once placed.'),
                style: const TextStyle(fontSize: 9.2, height: 1.35, color: PcColors.faint),
              ),
            ),
          if (sel != null) ...[
            const SizedBox(height: 6),
            Container(
              key: const ValueKey<String>('pc-mask-controls'),
              padding: const EdgeInsets.fromLTRB(8, 7, 8, 8),
              decoration: BoxDecoration(
                color: PcColors.inset,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: PcColors.borderSoft),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(_maskKindIcon(sel.kind), size: 13, color: PcColors.accentHi),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          sel.name.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: pcOverline.copyWith(fontSize: 8.8, letterSpacing: 1.2, color: PcColors.accentHi),
                        ),
                      ),
                      const SizedBox(width: 6),
                      _MaskPillButton(
                        key: const ValueKey<String>('pc-mask-invert'),
                        label: pcT('Invert'),
                        active: sel.inverted,
                        onTap: () => _updateMask(sel.copyWith(inverted: !sel.inverted)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  _slider('Feather', sel.feather, 0, 100, 50, 0.01, decimalText,
                      (v) => _updateMask(sel.copyWith(feather: v))),
                  _slider('Opacity', sel.opacity, 0, 100, 100, 0.01, decimalText,
                      (v) => _updateMask(sel.copyWith(opacity: v))),
                  if (sel.kind == MaskKind.brush)
                    _slider('Size', (sel.radius * 100).clamp(1, 40).toDouble(), 1, 40, 6, 0.01, (v) => '${decimalText(v)}%', (v) {
                      setState(() => _maskBrushSize = v / 100);
                      _updateMask(sel.copyWith(radius: v / 100));
                    }),
                  const SizedBox(height: 3),
                  Text(
                    pcT('Local adjustments').toUpperCase(),
                    style: pcOverline.copyWith(fontSize: 8.6, letterSpacing: 1.2, color: PcColors.muted),
                  ),
                  const SizedBox(height: 1),
                  _slider('Exposure', adj.exposure, -2, 2, 0, 0.01, signedEv,
                      (v) => _updateMask(sel.copyWith(adjust: adj.copyWith(exposure: v)))),
                  _slider('Contrast', adj.contrast, -100, 100, 0, 0.01, signedDecimal,
                      (v) => _updateMask(sel.copyWith(adjust: adj.copyWith(contrast: v)))),
                  _slider('Highlights', adj.highlights, -100, 100, 0, 0.01, signedDecimal,
                      (v) => _updateMask(sel.copyWith(adjust: adj.copyWith(highlights: v)))),
                  _slider('Shadows', adj.shadows, -100, 100, 0, 0.01, signedDecimal,
                      (v) => _updateMask(sel.copyWith(adjust: adj.copyWith(shadows: v)))),
                  _slider('Temp', adj.temp, -100, 100, 0, 0.01, signedDecimal,
                      (v) => _updateMask(sel.copyWith(adjust: adj.copyWith(temp: v))),
                      fill: const Color(0xFFC99659)),
                  _slider('Tint', adj.tint, -100, 100, 0, 0.01, signedDecimal,
                      (v) => _updateMask(sel.copyWith(adjust: adj.copyWith(tint: v))),
                      fill: const Color(0xFF9C80B8)),
                  _slider('Saturation', adj.saturation, -100, 100, 0, 0.01, signedDecimal,
                      (v) => _updateMask(sel.copyWith(adjust: adj.copyWith(saturation: v)))),
                  _slider('Vibrance', adj.vibrance, -100, 100, 0, 0.01, signedDecimal,
                      (v) => _updateMask(sel.copyWith(adjust: adj.copyWith(vibrance: v)))),
                  _slider('Clarity', adj.clarity, -100, 100, 0, 0.01, signedDecimal,
                      (v) => _updateMask(sel.copyWith(adjust: adj.copyWith(clarity: v)))),
                  _slider('Dehaze', adj.dehaze, -100, 100, 0, 0.01, signedDecimal,
                      (v) => _updateMask(sel.copyWith(adjust: adj.copyWith(dehaze: v)))),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _effectsSection(PcPhoto p, ToneAdjustments a) {
    final modified = [a.clarity, a.texture, a.dehaze, a.sharpness, a.noiseReduction, a.colorNoiseReduction, a.vignette, a.grain].any((v) => v.abs() > 0.001) ||
        a.vignetteStyle != 0 ||
        a.vignetteMidpoint != 50 ||
        a.vignetteRoundness != 0 ||
        a.vignetteFeather != 50 ||
        a.vignetteHighlights != 0;
    return PcSection(
      title: pcT('Effects'),
      expanded: _open['effects'] ?? false,
      onToggle: (v) => setState(() => _open['effects'] = v),
      modified: modified,
      onReset: modified
          ? () => _applyAdj(
                p.id,
                _adjOf(p).copyWith(
                  clarity: 0,
                  texture: 0,
                  dehaze: 0,
                  sharpness: 0,
                  noiseReduction: 0,
                  colorNoiseReduction: 0,
                  vignette: 0,
                  vignetteStyle: 0,
                  vignetteMidpoint: 50,
                  vignetteRoundness: 0,
                  vignetteFeather: 50,
                  vignetteHighlights: 0,
                  grain: 0,
                ),
              )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _slider('Texture', a.texture, -100, 100, 0, 0.01, signedDecimal,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(texture: v))),
          _slider('Clarity', a.clarity, -100, 100, 0, 0.01, signedDecimal,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(clarity: v))),
          _slider('Dehaze', a.dehaze, -100, 100, 0, 0.01, signedDecimal,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(dehaze: v))),
          const SizedBox(height: 2),
          Text(
            pcT('Detail').toUpperCase(),
            style: pcOverline.copyWith(fontSize: 8.8, letterSpacing: 1.2, color: PcColors.muted),
          ),
          const SizedBox(height: 2),
          _slider('Sharpening', a.sharpness, 0, 100, 0, 0.01, decimalText,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(sharpness: v))),
          _slider('Noise Reduction', a.noiseReduction, 0, 100, 0, 0.01, decimalText,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(noiseReduction: v))),
          _slider('Color Noise Reduction', a.colorNoiseReduction, 0, 100, 0, 0.01, decimalText,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(colorNoiseReduction: v))),
          const SizedBox(height: 2),
          Row(
            children: [
              Text(
                pcT('Vignette').toUpperCase(),
                style: pcOverline.copyWith(fontSize: 8.8, letterSpacing: 1.2, color: PcColors.muted),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: PcMiniDropdown(
                    tooltip: 'Vignette style',
                    options: const ['Highlight Priority', 'Color Priority', 'Paint Overlay'],
                    selectedIndex: a.vignetteStyle,
                    onChanged: (i) => _applyAdj(p.id, _adjOf(p).copyWith(vignetteStyle: i)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          _slider('Vignette', a.vignette, -100, 100, 0, 0.01, signedDecimal,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(vignette: v))),
          _slider('Midpoint', a.vignetteMidpoint, 0, 100, 50, 0.01, decimalText,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(vignetteMidpoint: v))),
          _slider('Roundness', a.vignetteRoundness, -100, 100, 0, 0.01, signedDecimal,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(vignetteRoundness: v))),
          _slider('Feather', a.vignetteFeather, 0, 100, 50, 0.01, decimalText,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(vignetteFeather: v))),
          _slider('Highlights', a.vignetteHighlights, 0, 100, 0, 0.01, decimalText,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(vignetteHighlights: v))),
          _slider('Grain', a.grain, 0, 100, 0, 0.01, decimalText,
              (v) => _applyAdj(p.id, _adjOf(p).copyWith(grain: v))),
        ],
      ),
    );
  }

  Widget _rightFooter() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(Icons.offline_bolt_outlined, size: 12, color: PcColors.green),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  pcT('Exports are rendered on this PC at full resolution and filed in My Photos.'),
                  style: TextStyle(fontSize: 9.8, height: 1.45, color: PcColors.faint.withValues(alpha: 0.95)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            pcT('NO ACCOUNT · NO CLOUD · FREE FOREVER'),
            style: pcOverline.copyWith(fontSize: 7.8, letterSpacing: 1.1, color: PcColors.faint),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------- status bar

  Widget _statusBar(PcPhoto? p, ToneAdjustments adj) {
    final srcDims = p == null ? null : _dims[p.id];
    final dims = srcDims == null ? null : adjustedPhotoSize(srcDims, adj);
    return Container(
      height: 26,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        color: PcColors.bar,
        border: Border(top: BorderSide(color: PcColors.border)),
      ),
      child: Row(
        children: [
          if (p != null) ...[
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(color: _badgeColor(p), shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              p.badge,
              style: pcOverline.copyWith(fontSize: 8.2, letterSpacing: 1.1, color: PcColors.textDim),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                p.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.2, color: PcColors.muted),
              ),
            ),
            const SizedBox(width: 8),
            if (dims != null)
              Text(
                '${dims.width.round()} × ${dims.height.round()} px',
                style: const TextStyle(fontSize: 10.2, color: PcColors.faint),
              ),
          ],
          const Spacer(),
          _ZoomTextButton(label: pcT('Fit'), active: _zoomLabel() == 'FIT', onTap: _fitZoom),
          const SizedBox(width: 2),
          _ZoomTextButton(label: '100%', active: _zoomLabel() == '100%', onTap: _actualZoom),
          const Spacer(),
          const Icon(Icons.offline_bolt_outlined, size: 11, color: PcColors.green),
          const SizedBox(width: 5),
          Text(
            pcT('Local render · scroll to zoom · double-click 100%'),
            style: TextStyle(fontSize: 9.8, color: PcColors.faint.withValues(alpha: 0.95)),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- small parts

/// One memoised widget subtree: the signature of the inputs it was built from
/// plus the built widget instance that is handed back while the signature is
/// unchanged.
class _MemoEntry {
  final String sig;
  final Widget widget;
  const _MemoEntry(this.sig, this.widget);
}

/// One undo/redo step for a photo: its full non-destructive adjustment state
/// plus the applied preset (for the Amount slider). [label] is the history
/// row text; [time] lets rapid changes to the same parameter coalesce.
class _EditSnapshot {
  final ToneAdjustments adj;
  final PcAppliedPreset? applied;
  final String label;
  final int time;

  const _EditSnapshot({
    required this.adj,
    required this.applied,
    required this.label,
    required this.time,
  });
}

bool _sameGeometry(ToneAdjustments a, ToneAdjustments b) =>
    a.quarterTurns == b.quarterTurns &&
    (a.straighten - b.straighten).abs() < 1e-9 &&
    (a.cropX - b.cropX).abs() < 1e-9 &&
    (a.cropY - b.cropY).abs() < 1e-9 &&
    (a.cropW - b.cropW).abs() < 1e-9 &&
    (a.cropH - b.cropH).abs() < 1e-9;

bool _sameDoubleList(List<double> a, List<double> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if ((a[i] - b[i]).abs() > 1e-9) return false;
  }
  return true;
}

bool _sameCurve(List<Offset> a, List<Offset> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if ((a[i].dx - b[i].dx).abs() > 1e-9 || (a[i].dy - b[i].dy).abs() > 1e-9) return false;
  }
  return true;
}

bool _sameMaskList(List<MaskLayer> a, List<MaskLayer> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].toJson().toString() != b[i].toJson().toString()) return false;
  }
  return true;
}

bool _sameSpots(List<HealSpot> a, List<HealSpot> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if ((a[i].x - b[i].x).abs() > 1e-9 ||
        (a[i].y - b[i].y).abs() > 1e-9 ||
        (a[i].radius - b[i].radius).abs() > 1e-9 ||
        (a[i].strength - b[i].strength).abs() > 1e-9) {
      return false;
    }
  }
  return true;
}

/// One clickable step in the develop History panel. Clicking restores that
/// exact state; steps after the current one stay available as redo.
class _HistoryRow extends StatelessWidget {
  final int index;
  final String label;
  final bool selected;
  final bool future;
  final VoidCallback onTap;

  const _HistoryRow({
    super.key,
    required this.index,
    required this.label,
    required this.selected,
    required this.future,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: future ? 0.55 : 1,
      child: PcHover(
        cursor: SystemMouseCursors.click,
        builder: (context, hover) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            height: 28,
            margin: const EdgeInsets.only(bottom: 2),
            padding: const EdgeInsets.only(left: 6, right: 6),
            decoration: BoxDecoration(
              color: selected
                  ? PcColors.accent.withValues(alpha: 0.14)
                  : (hover ? Colors.white.withValues(alpha: 0.03) : Colors.transparent),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: selected ? PcColors.accent.withValues(alpha: 0.5) : PcColors.borderSoft,
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 17,
                  child: Text(
                    '${index + 1}',
                    style: TextStyle(
                      fontSize: 8.8,
                      fontWeight: FontWeight.w700,
                      color: selected ? PcColors.accent : PcColors.faint,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.8,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? PcColors.accentHi : (future ? PcColors.muted : PcColors.textDim),
                    ),
                  ),
                ),
                if (selected) const Icon(Icons.check_rounded, size: 12, color: PcColors.accent),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One tonal zone tab of the Colour Grading wheel panel (Shadows, Midtones,
/// Highlights, Global). Shows a tiny hue dot when the zone carries a tint.
class _GradingZoneTab extends StatelessWidget {
  final String label;
  final bool selected;
  final bool on;
  final bool active;
  final double hue;
  final double sat;
  final VoidCallback onTap;

  const _GradingZoneTab({
    required this.label,
    required this.selected,
    required this.on,
    required this.active,
    required this.hue,
    required this.sat,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final dot = !active
        ? Colors.white.withValues(alpha: on ? 0.22 : 0.10)
        : HSVColor.fromAHSV(1, hue % 360, 1, 1).toColor().withValues(alpha: on ? 1 : 0.3);
    return PcHover(
      cursor: SystemMouseCursors.click,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 25,
          padding: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: selected
                ? PcColors.accent.withValues(alpha: 0.16)
                : (hover ? Colors.white.withValues(alpha: 0.05) : PcColors.inset),
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: selected ? PcColors.accent : PcColors.borderSoft),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(width: 5, height: 5, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 8.1,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    letterSpacing: 0.45,
                    height: 1.1,
                    color: selected ? PcColors.accentHi : (on ? PcColors.textDim : PcColors.faint),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ZoneIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback? onTap;

  const _ZoneIconButton({required this.icon, required this.tooltip, required this.active, this.onTap});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: PcHover(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        builder: (context, hover) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 23,
            height: 23,
            child: Icon(
              icon,
              size: 14,
              color: !enabled
                  ? PcColors.faint.withValues(alpha: 0.65)
                  : active
                      ? (hover ? PcColors.accentHi : PcColors.accent)
                      : (hover ? PcColors.text : PcColors.muted),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small dialog that names the preset before it is written to My Presets.
class _PcPresetNameDialog extends StatefulWidget {
  final String initial;
  const _PcPresetNameDialog({required this.initial});

  @override
  State<_PcPresetNameDialog> createState() => _PcPresetNameDialogState();
}

class _PcPresetNameDialogState extends State<_PcPresetNameDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initial);
    _ctrl.selection = TextSelection(baseOffset: 0, extentOffset: _ctrl.text.length);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _ctrl.text.trim();
    Navigator.of(context).pop(name.isEmpty ? null : name);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 390,
        decoration: BoxDecoration(
          color: PcColors.panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: PcColors.border),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.55), blurRadius: 36, offset: const Offset(0, 14))],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: PcColors.bar,
              padding: const EdgeInsets.fromLTRB(16, 11, 8, 11),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(color: PcColors.accent.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(5)),
                    child: const Icon(Icons.bookmark_add_outlined, size: 15, color: PcColors.accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      pcT('Save preset…'),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: pcT('Close'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 18, color: PcColors.muted),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: PcColors.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    pcT('Give the preset a name'),
                    style: pcLabel.copyWith(fontWeight: FontWeight.w600, color: PcColors.textDim),
                  ),
                  const SizedBox(height: 7),
                  TextField(
                    controller: _ctrl,
                    autofocus: true,
                    style: const TextStyle(fontSize: 12.5, color: PcColors.text, fontWeight: FontWeight.w500),
                    onSubmitted: (_) => _submit(),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _PcDialogTextButton(label: pcT('Cancel'), onTap: () => Navigator.of(context).pop()),
                  const SizedBox(width: 8),
                  _PcDialogTextButton(
                    label: pcT('Save'),
                    icon: Icons.bookmark_add_outlined,
                    primary: true,
                    onTap: _submit,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PcDialogTextButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool primary;

  const _PcDialogTextButton({required this.label, this.icon, this.onTap, this.primary = false});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return PcHover(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Opacity(
          opacity: enabled ? 1 : 0.42,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 13),
            decoration: BoxDecoration(
              color: primary
                  ? (hover ? PcColors.accentHi : PcColors.accent)
                  : (hover ? Colors.white.withValues(alpha: 0.06) : PcColors.panelAlt),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: primary ? PcColors.accent : PcColors.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 13, color: primary ? PcColors.accentInk : PcColors.textDim),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.6,
                    fontWeight: FontWeight.w700,
                    color: primary ? PcColors.accentInk : PcColors.text,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

IconData _maskKindIcon(MaskKind kind) {
  switch (kind) {
    case MaskKind.linear:
      return Icons.gradient;
    case MaskKind.radial:
      return Icons.trip_origin;
    case MaskKind.brush:
      return Icons.brush_outlined;
  }
}

/// One of the three mask placement tools (Linear / Radial / Brush) in the
/// Masking panel. Tapping it arms the tool; the next drag / stroke on the
/// photo creates the mask.
class _MaskToolButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final String sub;
  final bool active;
  final VoidCallback onTap;

  const _MaskToolButton({
    super.key,
    required this.icon,
    required this.label,
    required this.sub,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return PcHover(
      cursor: SystemMouseCursors.click,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 110),
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: active
                ? PcColors.accent.withValues(alpha: 0.16)
                : (hover ? PcColors.panelAlt : PcColors.inset),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: active ? PcColors.accent : PcColors.borderSoft, width: active ? 1.2 : 1),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 17, color: active ? PcColors.accentHi : PcColors.textDim),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  height: 1.1,
                  color: active ? PcColors.accentHi : PcColors.text,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 8.2, height: 1.1, color: PcColors.faint),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One row in the mask list: number, kind icon, name, enable toggle, delete.
class _MaskRow extends StatelessWidget {
  final int index;
  final MaskLayer mask;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  const _MaskRow({
    super.key,
    required this.index,
    required this.mask,
    required this.selected,
    required this.onTap,
    required this.onToggle,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return PcHover(
      cursor: SystemMouseCursors.click,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 30,
          padding: const EdgeInsets.only(left: 6, right: 2),
          decoration: BoxDecoration(
            color: selected ? PcColors.inset : (hover ? Colors.white.withValues(alpha: 0.025) : Colors.transparent),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: selected ? PcColors.accent.withValues(alpha: 0.6) : PcColors.borderSoft,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 17,
                height: 17,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: PcColors.accent.withValues(alpha: selected ? 0.28 : 0.12),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '$index',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    height: 1.0,
                    color: selected ? PcColors.accentHi : PcColors.accent,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(_maskKindIcon(mask.kind), size: 13, color: mask.enabled ? PcColors.textDim : PcColors.faint),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  mask.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: mask.enabled ? PcColors.text : PcColors.faint,
                  ),
                ),
              ),
              _MaskIconBtn(
                icon: mask.enabled ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                tooltip: mask.enabled ? pcT('Hide mask') : pcT('Show mask'),
                active: mask.enabled,
                onTap: onToggle,
              ),
              _MaskIconBtn(
                icon: Icons.delete_outline_rounded,
                tooltip: pcT('Delete mask'),
                hoverColor: PcColors.red,
                onTap: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MaskIconBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final Color? hoverColor;
  final VoidCallback onTap;

  const _MaskIconBtn({
    required this.icon,
    required this.tooltip,
    this.active = false,
    this.hoverColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: PcHover(
        cursor: SystemMouseCursors.click,
        builder: (context, hover) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 24,
            height: 24,
            child: Icon(
              icon,
              size: 14,
              color: hover ? (hoverColor ?? PcColors.accentHi) : (active ? PcColors.textDim : PcColors.faint),
            ),
          ),
        ),
      ),
    );
  }
}

/// Small pill toggle used for "Invert" inside the selected mask controls.
class _MaskPillButton extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  final bool center;

  const _MaskPillButton({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    this.center = false,
  });

  @override
  Widget build(BuildContext context) {
    return PcHover(
      cursor: SystemMouseCursors.click,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          alignment: center ? Alignment.center : null,
          decoration: BoxDecoration(
            color: active
                ? PcColors.accent.withValues(alpha: 0.2)
                : (hover ? PcColors.panelAlt : PcColors.panel),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: active ? PcColors.accent : PcColors.border),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 9.6,
              fontWeight: FontWeight.w700,
              height: 1.1,
              color: active ? PcColors.accentHi : PcColors.muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// Square-ish pill with an icon only (used for the crop rotate buttons) so
/// the crop toolbar can offer both clockwise and counter-clockwise turns.
class _MaskIconPillButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool active;
  final VoidCallback onTap;

  const _MaskIconPillButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: PcHover(
        cursor: SystemMouseCursors.click,
        builder: (context, hover) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active
                  ? PcColors.accent.withValues(alpha: 0.2)
                  : (hover ? PcColors.panelAlt : PcColors.panel),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: active ? PcColors.accent : PcColors.border),
            ),
            child: Icon(icon, size: 13, color: active ? PcColors.accentHi : (hover ? PcColors.text : PcColors.muted)),
          ),
        ),
      ),
    );
  }
}

/// RAW badge + camera chip shown on the canvas while a RAW photo is open
/// (e.g. `CR3 · RAW  Canon EOS R6 · ISO 400 · 1/250 s · f/4`).
class _RawInfoChip extends StatelessWidget {
  final RawInfo info;
  const _RawInfoChip({super.key, required this.info});

  @override
  Widget build(BuildContext context) {
    final details = info.details;
    return Tooltip(
      message: pcT('RAW file · edited from the embedded camera preview'),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 460),
        padding: const EdgeInsets.fromLTRB(4, 3, 8, 3),
        decoration: BoxDecoration(
          color: const Color(0xD90C0D0F),
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: PcColors.accent.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(color: PcColors.accent, borderRadius: BorderRadius.circular(2)),
              child: Text(
                '${info.format} · RAW',
                style: const TextStyle(
                  fontSize: 8.2,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 0.6,
                  color: PcColors.accentInk,
                  height: 1.15,
                ),
              ),
            ),
            if (details.isNotEmpty) ...[
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  details,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 9.8,
                    fontWeight: FontWeight.w600,
                    color: PcColors.text,
                    height: 1.15,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Small icon-only action for the top bar (Undo / Redo). Disabled when
/// [onTap] is null.
class _TopIconAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  const _TopIconAction({super.key, required this.icon, required this.tooltip, this.onTap});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return PcHover(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      builder: (context, hover) => Tooltip(
        message: tooltip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: enabled && hover ? Colors.white.withValues(alpha: 0.06) : Colors.transparent,
              borderRadius: BorderRadius.circular(3),
            ),
            child: Icon(
              icon,
              size: 15,
              color: enabled ? PcColors.textDim : PcColors.faint.withValues(alpha: 0.55),
            ),
          ),
        ),
      ),
    );
  }
}

/// Touch-sized icon button for the compact Android header.
class _MobileTopAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool active;

  const _MobileTopAction({super.key, required this.icon, required this.tooltip, this.onTap, this.active = false});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          width: 34,
          height: 38,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? PcColors.accent.withValues(alpha: 0.16) : Colors.transparent,
            borderRadius: BorderRadius.circular(4),
          ),
          child: Icon(
            icon,
            size: 19,
            color: !enabled ? PcColors.faint.withValues(alpha: 0.6) : (active ? PcColors.accentHi : PcColors.textDim),
          ),
        ),
      ),
    );
  }
}

/// Compact amber Export button for the Android header.
class _MobileExportButton extends StatelessWidget {
  final VoidCallback? onTap;

  const _MobileExportButton({this.onTap});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: enabled ? PcColors.accent : PcColors.track,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.save_alt_rounded, size: 15, color: enabled ? PcColors.accentInk : PcColors.muted),
            const SizedBox(width: 5),
            Text(
              pcT('Export'),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: enabled ? PcColors.accentInk : PcColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Interactive spot-heal layer: left click places a dab (normalized to the
/// preview frame), right click on a dab removes it. Purely an editor overlay —
/// never part of the histogram capture or exports.
class _HealOverlay extends StatefulWidget {
  final List<HealSpot> spots;
  final double brushRadius;
  final double brushStrength;
  final ValueChanged<Offset> onAdd;
  final ValueChanged<int> onRemove;

  const _HealOverlay({
    super.key,
    required this.spots,
    required this.brushRadius,
    required this.brushStrength,
    required this.onAdd,
    required this.onRemove,
  });

  @override
  State<_HealOverlay> createState() => _HealOverlayState();
}

class _HealOverlayState extends State<_HealOverlay> {
  Offset? _hover;
  Size _size = Size.zero;

  int? _hit(Offset local) {
    if (_size.isEmpty) return null;
    final minSide = math.min(_size.width, _size.height);
    if (minSide <= 0) return null;
    for (var i = widget.spots.length - 1; i >= 0; i--) {
      final s = widget.spots[i];
      final c = Offset(s.x * _size.width, s.y * _size.height);
      final r = math.max(9.0, s.radius * minSide);
      if ((local - c).distance <= r) return i;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      _size = Size(c.maxWidth, c.maxHeight);
      final w = c.maxWidth, h = c.maxHeight;
      return MouseRegion(
        cursor: SystemMouseCursors.precise,
        onHover: (e) => setState(() => _hover = e.localPosition),
        onExit: (_) => setState(() => _hover = null),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            if (w <= 0 || h <= 0) return;
            widget.onAdd(Offset(
              (d.localPosition.dx / w).clamp(0.0, 1.0).toDouble(),
              (d.localPosition.dy / h).clamp(0.0, 1.0).toDouble(),
            ));
          },
          onSecondaryTapUp: (d) {
            final i = _hit(d.localPosition);
            if (i != null) widget.onRemove(i);
          },
          child: CustomPaint(
            painter: _HealSpotsPainter(
              spots: widget.spots,
              hover: _hover,
              brushRadius: widget.brushRadius,
              brushStrength: widget.brushStrength,
            ),
            child: const SizedBox.expand(),
          ),
        ),
      );
    });
  }
}

class _HealSpotsPainter extends CustomPainter {
  final List<HealSpot> spots;
  final Offset? hover;
  final double brushRadius;
  final double brushStrength;

  const _HealSpotsPainter({
    required this.spots,
    required this.hover,
    required this.brushRadius,
    required this.brushStrength,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final minSide = math.min(size.width, size.height);
    if (minSide <= 0) return;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = PcColors.accent.withValues(alpha: 0.95);
    final fill = Paint()..color = PcColors.accent.withValues(alpha: 0.1);
    final dot = Paint()..color = PcColors.accentHi;
    for (final s in spots) {
      final c = Offset(s.x * size.width, s.y * size.height);
      final r = s.radius * minSide;
      canvas.drawCircle(c, r, fill);
      canvas.drawCircle(c, r, ring);
      canvas.drawCircle(c, math.max(1.6, r * 0.12), dot);
    }
    final hv = hover;
    if (hv != null) {
      final r = brushRadius * minSide;
      final a = 0.05 + 0.12 * (brushStrength / 100.0).clamp(0.0, 1.0);
      canvas.drawCircle(hv, r, Paint()..color = Colors.white.withValues(alpha: a));
      canvas.drawCircle(
        hv,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Colors.white.withValues(alpha: 0.85),
      );
      final cross = Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..strokeWidth = 1.0;
      canvas.drawLine(hv - const Offset(4, 0), hv + const Offset(4, 0), cross);
      canvas.drawLine(hv - const Offset(0, 4), hv + const Offset(0, 4), cross);
    }
  }

  @override
  bool shouldRepaint(covariant _HealSpotsPainter old) =>
      old.spots != spots ||
      old.hover != hover ||
      old.brushRadius != brushRadius ||
      old.brushStrength != brushStrength;
}

/// Before/after wipe. The ungraded [original] sits over the graded frame,
/// clipped to the left of a draggable divider.
class _CompareWipe extends StatelessWidget {
  final double split;
  final Widget original;
  final ValueChanged<double> onSplit;

  const _CompareWipe({super.key, required this.split, required this.original, required this.onSplit});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final w = math.max(1.0, c.maxWidth);
      final h = c.maxHeight;
      final s = split.clamp(0.0, 1.0).toDouble();
      final x = s * w;
      void move(double localX) => onSplit((localX / w).clamp(0.0, 1.0).toDouble());
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => move(d.localPosition.dx),
        onHorizontalDragStart: (d) => move(d.localPosition.dx),
        onHorizontalDragUpdate: (d) => move(d.localPosition.dx),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ClipRect(
              clipper: _CompareLeftClipper(s),
              child: original,
            ),
            Positioned(
              left: x - 1,
              top: 0,
              bottom: 0,
              width: 2,
              child: IgnorePointer(
                child: Container(color: Colors.white.withValues(alpha: 0.92)),
              ),
            ),
            Positioned(
              left: x - 16,
              top: h.isFinite ? math.max(0.0, h / 2 - 16) : 0,
              child: IgnorePointer(
                child: Container(
                  key: const ValueKey<String>('pc-compare-handle'),
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.94),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 10, offset: const Offset(0, 2)),
                    ],
                  ),
                  child: const Icon(Icons.compare_arrows_rounded, size: 18, color: Color(0xFF15171A)),
                ),
              ),
            ),
            Positioned(
              left: 16,
              top: 42,
              child: IgnorePointer(child: _Chip(text: pcT('BEFORE'), color: PcColors.blue)),
            ),
            Positioned(
              right: 16,
              top: 42,
              child: IgnorePointer(child: _Chip(text: pcT('AFTER'), color: PcColors.accent)),
            ),
          ],
        ),
      );
    });
  }
}

class _CompareLeftClipper extends CustomClipper<Rect> {
  final double fraction;

  const _CompareLeftClipper(this.fraction);

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * fraction.clamp(0.0, 1.0), size.height);

  @override
  bool shouldReclip(covariant _CompareLeftClipper oldClipper) => (oldClipper.fraction - fraction).abs() > 0.0001;
}

class _Chip extends StatelessWidget {
  final String text;
  final Color color;
  const _Chip({super.key, required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(2),
        border: Border.all(color: color.withValues(alpha: 0.38), width: 0.8),
      ),
      child: Text(
        text,
        maxLines: 1,
        style: TextStyle(
          fontSize: 7.8,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.9,
          color: color,
          height: 1.15,
        ),
      ),
    );
  }
}

class _BarAction extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool primary;
  final bool active;
  const _BarAction({
    required this.label,
    required this.icon,
    this.onTap,
    this.tooltip,
    this.primary = false,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return PcHover(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      builder: (context, hover) {
        final Color bg;
        final Color fg;
        Border? border;
        if (primary) {
          bg = enabled ? (hover ? PcColors.accentHi : PcColors.accent) : PcColors.track;
          fg = enabled ? PcColors.accentInk : PcColors.muted;
        } else if (active) {
          bg = PcColors.accent.withValues(alpha: hover ? 0.22 : 0.15);
          fg = PcColors.accentHi;
          border = Border.all(color: PcColors.accent.withValues(alpha: 0.55), width: 0.9);
        } else {
          bg = enabled && hover ? Colors.white.withValues(alpha: 0.06) : Colors.transparent;
          fg = enabled ? PcColors.textDim : PcColors.faint;
          border = Border.all(color: PcColors.border, width: 0.9);
        }
        return Tooltip(
          message: pcT(tooltip ?? label),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 110),
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(3),
                border: border,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 14, color: fg),
                  const SizedBox(width: 6),
                  Text(
                    pcT(label),
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: fg, letterSpacing: 0.1),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ZoomTextButton extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _ZoomTextButton({required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return PcHover(
      cursor: SystemMouseCursors.click,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 18,
          padding: const EdgeInsets.symmetric(horizontal: 6),
          decoration: BoxDecoration(
            color: active
                ? PcColors.accent.withValues(alpha: 0.14)
                : hover
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.transparent,
            borderRadius: BorderRadius.circular(2),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 9.6,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
                color: active ? PcColors.accentHi : (hover ? PcColors.text : PcColors.muted),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PresetGroupHeader extends StatelessWidget {
  final String title;
  final int count;
  final Color color;
  const _PresetGroupHeader({required this.title, required this.count, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 27,
      padding: const EdgeInsets.only(left: 13, right: 10, top: 4),
      child: Row(
        children: [
          Container(width: 5, height: 5, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(
            pcT(title).toUpperCase(),
            style: pcOverline.copyWith(fontSize: 8.6, letterSpacing: 1.15),
          ),
          const SizedBox(width: 7),
          Expanded(child: Container(height: 1, color: PcColors.borderSoft)),
          const SizedBox(width: 7),
          Text(
            '$count',
            style: pcOverline.copyWith(fontSize: 8.2, letterSpacing: 0.8, color: PcColors.faint),
          ),
        ],
      ),
    );
  }
}

class _ChannelDot extends StatelessWidget {
  final int index;
  final bool selected;
  final VoidCallback onTap;
  const _ChannelDot({required this.index, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = pcChannelColors[index];
    return Tooltip(
      message: pcT(hslChannelNames[index]),
      child: PcHover(
        cursor: SystemMouseCursors.click,
        builder: (context, hover) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            height: 28,
            child: Center(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 110),
                width: selected ? 22 : 18,
                height: selected ? 22 : 18,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? PcColors.text
                        : hover
                            ? Colors.white.withValues(alpha: 0.65)
                            : Colors.black.withValues(alpha: 0.35),
                    width: selected ? 2 : 1,
                  ),
                  boxShadow: selected
                      ? [BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 7, spreadRadius: 1)]
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Deterministic film grain, identical to the mobile preview so exports match.
class _PcGrainPainter extends CustomPainter {
  final int seed;
  final double intensity;
  const _PcGrainPainter({required this.seed, required this.intensity});

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || intensity <= 0) return;
    final rnd = math.Random(seed);
    final area = size.width * size.height;
    final count = (area / 140 * (0.35 + intensity / 100)).round().clamp(60, 9000);
    final light = Paint()..color = Colors.white.withValues(alpha: (0.04 + intensity / 100 * 0.16));
    final dark = Paint()..color = Colors.black.withValues(alpha: (0.05 + intensity / 100 * 0.20));
    for (var i = 0; i < count; i++) {
      final p = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height);
      final r = 0.55 + rnd.nextDouble() * 0.9;
      canvas.drawCircle(p, r, i.isEven ? light : dark);
    }
  }

  @override
  bool shouldRepaint(covariant _PcGrainPainter old) =>
      old.seed != seed || old.intensity != intensity;
}

/// What to do when the window is closed with unsaved edits.
enum PcCloseChoice { saveAndClose, export, keepDraftAndClose, cancel }

/// Shown when Zora Studio is closed while the current project still has
/// unsaved edits: save it, export the photo, or just leave it on the start
/// screen as a draft (never silently discarded).
class _PcCloseDialog extends StatelessWidget {
  final String projectName;
  final int editedCount;

  const _PcCloseDialog({required this.projectName, required this.editedCount});

  @override
  Widget build(BuildContext context) {
    final title = projectName.trim().isEmpty ? pcT('Untitled Project') : projectName.trim();
    final photosLabel = editedCount == 1
        ? '1 ${pcT('edited photo')}'
        : '$editedCount ${pcT('edited photos')}';
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 470,
        decoration: BoxDecoration(
          color: PcColors.panel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: PcColors.border),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.58), blurRadius: 38, offset: const Offset(0, 16)),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: PcColors.bar,
              padding: const EdgeInsets.fromLTRB(16, 11, 8, 11),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: PcColors.accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: const Icon(Icons.save_outlined, size: 15, color: PcColors.accent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      pcT('Save your project before closing?'),
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                  ),
                  IconButton(
                    tooltip: pcT('Cancel'),
                    onPressed: () => Navigator.of(context).pop(PcCloseChoice.cancel),
                    icon: const Icon(Icons.close_rounded, size: 18, color: PcColors.muted),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: PcColors.border),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                    decoration: BoxDecoration(
                      color: PcColors.inset,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: PcColors.borderSoft),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.folder_outlined, size: 15, color: PcColors.accentHi),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.2, fontWeight: FontWeight.w700, color: PcColors.text),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          photosLabel,
                          style: const TextStyle(fontSize: 10.6, color: PcColors.muted, fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    pcT('You have unsaved edits in this project. Save it, export the photo, or close and keep it as a draft on the start screen — you can continue or delete it there whenever you want.'),
                    style: const TextStyle(fontSize: 11.7, height: 1.5, color: PcColors.textDim),
                  ),
                  const SizedBox(height: 16),
                  _PcCloseButton(
                    label: pcT('Save & close'),
                    icon: Icons.save_outlined,
                    primary: true,
                    onTap: () => Navigator.of(context).pop(PcCloseChoice.saveAndClose),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _PcCloseButton(
                          label: pcT('Export…'),
                          icon: Icons.save_alt_rounded,
                          onTap: () => Navigator.of(context).pop(PcCloseChoice.export),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _PcCloseButton(
                          label: pcT('Keep as draft & close'),
                          icon: Icons.inventory_2_outlined,
                          onTap: () => Navigator.of(context).pop(PcCloseChoice.keepDraftAndClose),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    pcT('If you close without saving or exporting, the project stays on the start screen as a draft so nothing is lost.'),
                    style: const TextStyle(fontSize: 10.4, height: 1.45, color: PcColors.faint),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
              child: Align(
                alignment: Alignment.centerRight,
                child: _PcDialogTextButton(
                  label: pcT('Cancel'),
                  onTap: () => Navigator.of(context).pop(PcCloseChoice.cancel),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PcCloseButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool primary;

  const _PcCloseButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    return PcHover(
      cursor: SystemMouseCursors.click,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: primary
                ? (hover ? PcColors.accentHi : PcColors.accent)
                : (hover ? const Color(0xFF2A2E34) : PcColors.panelAlt),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: primary ? PcColors.accent : PcColors.border),
          ),
          child: Row(
            mainAxisSize: primary ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 14, color: primary ? PcColors.accentInk : PcColors.accentHi),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.8,
                    fontWeight: FontWeight.w700,
                    color: primary ? PcColors.accentInk : PcColors.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
