import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/editing/tone_adjustments.dart';
import '../../../core/editing/tone_processor.dart';
import '../../../core/services/export_service.dart';
import '../../../core/services/image_utils.dart';
import '../../../core/services/photo_data.dart';
import '../../../core/services/photo_library.dart';
import '../../../core/services/sample_photos.dart';
import '../../../core/state/app_state.dart';
import '../../../core/storage/local_storage.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';
import '../widgets/editing_widgets.dart';

class ProToneTool extends ConsumerStatefulWidget {
  const ProToneTool({super.key});
  @override
  ConsumerState<ProToneTool> createState() => _ProToneToolState();
}

class _ProToneToolState extends ConsumerState<ProToneTool> {
  final GlobalKey _captureKey = GlobalKey();
  final TextEditingController _nameCtl = TextEditingController();

  PhotoData _photo = SamplePhotos.primary;
  ToneAdjustments _adj = ToneAdjustments.identity;
  String _section = 'Light';
  int _hslChannel = 0;
  bool _showHist = true;
  double _aspect = 4 / 3;

  HistogramData _hist = HistogramData.empty;
  Timer? _histTimer;
  int _histToken = 0;
  Uint8List? _deepBytes;
  int _deepToken = 0;
  Timer? _deepTimer;
  bool _deepBusy = false;
  Timer? _autoSaveTimer;
  int _autoSaveToken = 0;

  // Local mask (lives only on this edit, not saved in presets).
  int _maskType = 0; // 0 none, 1 linear, 2 radial
  double _maskStrength = -45;
  double _maskFeather = 55;
  double _maskAngle = 35;
  double _maskRadius = 0.55;
  Offset _maskCenter = const Offset(0.5, 0.5);

  @override
  void initState() {
    super.initState();
    final st = ref.read(appStateProvider);
    final bool hadHandoff = st.handoff != null || st.handoffPhoto != null;
    if (st.handoffPhoto != null) _photo = st.handoffPhoto!;
    if (st.handoff != null) {
      _adj = ToneAdjustments.lerp(ToneAdjustments.identity, st.handoff!, st.strength);
      _nameCtl.text = st.handoffName ?? '';
    }
    if (hadHandoff) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(appStateProvider.notifier).clearHandoff();
      });
    }
    _loadPhoto(_photo);
    if (!_adj.isIdentity) _scheduleAutoSave();
  }

  @override
  void dispose() {
    _deepTimer?.cancel();
    _histTimer?.cancel();
    _autoSaveTimer?.cancel();
    _nameCtl.dispose();
    super.dispose();
  }

  Future<void> _loadPhoto(PhotoData p) async {
    setState(() {
      _photo = p;
      _deepBytes = null;
      _hist = HistogramData.empty;
    });
    try {
      final img = await decodeUiImage(p.bytes);
      final w = img.width, h = img.height;
      img.dispose();
      if (!mounted || _photo != p) return;
      if (w > 0 && h > 0) setState(() => _aspect = (w / h).clamp(0.5, 3.2).toDouble());
    } catch (_) {}
    if (!mounted || _photo != p) return;
    _scheduleDeep();
    _scheduleHist();
  }

  void _setAdj(ToneAdjustments a) {
    setState(() => _adj = a);
    _scheduleDeep();
    _scheduleHist();
    _scheduleAutoSave();
  }

  bool get _hasEdits => !_adj.isIdentity || (_maskType != 0 && _maskStrength != 0);

  String _autoEditName() {
    var n = _photo.name.trim();
    final dot = n.lastIndexOf('.');
    if (dot > 0) n = n.substring(0, dot);
    if (n.isEmpty) n = 'Pro Tone';
    if (n.toLowerCase().endsWith('_edit')) return '$n.png';
    return '${n}_edit.png';
  }

  /// Auto-saves the edited result into the in-app My Photos library shortly
  /// after the last adjustment, so the edit can be reused in any other tool
  /// without exporting or picking the file again. Identical results dedupe to
  /// a single newest-first entry.
  void _scheduleAutoSave({Duration delay = const Duration(milliseconds: 1400)}) {
    _autoSaveTimer?.cancel();
    final token = ++_autoSaveToken;
    if (!_hasEdits) return;
    _autoSaveTimer = Timer(delay, () => _autoSaveNow(token));
  }

  Future<void> _autoSaveNow(int token) async {
    if (!mounted || token != _autoSaveToken || !_hasEdits) return;
    if (_deepBusy) {
      _scheduleAutoSave(delay: const Duration(milliseconds: 380));
      return;
    }
    final bytes = await ExportService.capture(_captureKey, targetLongEdge: 1400);
    if (bytes == null || !mounted || token != _autoSaveToken || !_hasEdits) return;
    try {
      final name = _autoEditName();
      final lib = PhotoLibrary.instance;
      // Keep only the latest auto-saved edit per source photo so intermediate
      // slider positions never flood My Photos.
      final stale = [
        for (final it in lib.items)
          if (it.kind == 'edit' && it.name == name) it.id,
      ];
      for (final id in stale) {
        await lib.remove(id);
      }
      await lib.addBytes(bytes, name: name, kind: 'edit');
    } catch (_) {}
  }

  /// Reads the live rendered preview (after the colour matrix, curve/HSL
  /// pixel pass, mask, vignette and grain) and bins it into a histogram, so
  /// the graph always reflects what is actually on screen — and in exports.
  void _scheduleHist() {
    _histTimer?.cancel();
    if (!_showHist) return;
    _histTimer = Timer(const Duration(milliseconds: 90), _refreshHist);
  }

  Future<void> _refreshHist() async {
    final token = ++_histToken;
    try {
      await WidgetsBinding.instance.endOfFrame;
    } catch (_) {}
    if (!mounted || token != _histToken || !_showHist) return;
    final ro = _captureKey.currentContext?.findRenderObject();
    if (ro is! RenderRepaintBoundary || !ro.hasSize || ro.size.isEmpty) return;
    final longSide = math.max(ro.size.width, ro.size.height);
    final ratio = (280 / longSide).clamp(0.02, 1.0).toDouble();
    try {
      final frame = await ro.toImage(pixelRatio: ratio);
      final hist = await computeHistogram(frame, bins: 64);
      frame.dispose();
      if (!mounted || token != _histToken) return;
      setState(() => _hist = hist);
    } catch (_) {
      // Keep the last good histogram if this frame could not be sampled.
    }
  }

  void _toggleHist() {
    setState(() => _showHist = !_showHist);
    if (_showHist) {
      _scheduleHist();
    } else {
      _histTimer?.cancel();
      _histToken++;
    }
  }

  void _scheduleDeep() {
    _deepTimer?.cancel();
    final needs = _adj.hasCustomCurve || _adj.hasHsl;
    if (!needs) {
      setState(() {
        _deepBytes = null;
        _deepBusy = false;
        _deepToken++;
      });
      return;
    }
    setState(() => _deepBusy = true);
    _deepTimer = Timer(const Duration(milliseconds: 240), () async {
      final token = ++_deepToken;
      final bytes = await runDeepPipeline(_photo.bytes, _adj, maxDim: 1100);
      if (!mounted || token != _deepToken) return;
      setState(() {
        _deepBytes = bytes;
        _deepBusy = false;
      });
    });
  }

  Future<void> _savePreset() async {
    final name = _nameCtl.text.trim().isEmpty
        ? 'Custom Look ${LocalStore.getJsonList(LocalStore.kCustomPresets).length + 1}'
        : _nameCtl.text.trim();
    final list = LocalStore.getJsonList(LocalStore.kCustomPresets);
    list.insert(0, {'name': name, 'adj': _adj.toJson(), 'ts': DateTime.now().millisecondsSinceEpoch});
    await LocalStore.setJsonList(LocalStore.kCustomPresets, list);
    if (!mounted) return;
    showToast(context, 'Saved “$name” to Saved & Presets');
  }

  @override
  Widget build(BuildContext context) {
    final adj = _adj;
    return ToolScaffold(
      title: 'Pro Tone Editor',
      subtitle: 'Non-destructive tone, curve, HSL & local masks',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PreviewFrame(
            child: Stack(
              children: [
                RepaintBoundary(
                  key: _captureKey,
                  child: AspectRatio(
                    aspectRatio: _aspect,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColorFiltered(
                          colorFilter: ColorFilter.matrix(adj.toMatrix()),
                          child: _deepBytes != null
                              ? Image.memory(_deepBytes!, fit: BoxFit.cover, gaplessPlayback: true)
                              : PhotoView(bytes: _photo.bytes),
                        ),
                        if (adj.vignette > 0)
                          IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: RadialGradient(
                                  radius: 0.95,
                                  colors: [
                                    Colors.transparent,
                                    Colors.black.withValues(alpha: (adj.vignette / 100 * 0.85).clamp(0.0, 0.9)),
                                  ],
                                  stops: const [0.45, 1.0],
                                ),
                              ),
                            ),
                          ),
                        if (adj.grain > 0)
                          IgnorePointer(
                            child: CustomPaint(painter: _GrainPainter(seed: 7, intensity: adj.grain)),
                          ),
                        if (_maskType != 0 && _maskStrength != 0) _maskOverlay(),
                      ],
                    ),
                  ),
                ),
                // Monitoring chrome lives outside the capture boundary so it
                // never ends up in the exported photo.
                if (_showHist)
                  Positioned(
                    right: 8,
                    top: 8,
                    child: IgnorePointer(
                      child: HistogramOverlay(data: _hist, width: 128, height: 54),
                    ),
                  ),
                if (_deepBusy)
                  const Positioned(
                    left: 8,
                    bottom: 8,
                    child: _Badge(text: 'Rendering curve + HSL…', color: AppColors.amber),
                  )
                else if (_maskType != 0)
                  const Positioned(left: 8, bottom: 8, child: _Badge(text: 'LOCAL MASK', color: AppColors.cyan)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          PhotoInputBar(photo: _photo, onChanged: (p) => _loadPhoto(p)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: GhostButton(
                  label: _showHist ? 'Histogram on' : 'Histogram off',
                  icon: Icons.bar_chart_rounded,
                  small: true,
                  color: _showHist ? AppColors.cyan : AppColors.muted,
                  onPressed: _toggleHist,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GhostButton(
                  label: 'Reset all',
                  icon: Icons.restart_alt_rounded,
                  small: true,
                  color: adj.isIdentity && _maskType == 0 ? AppColors.muted : AppColors.amber,
                  onPressed: adj.isIdentity && _maskType == 0
                      ? null
                      : () {
                          _setAdj(ToneAdjustments.identity);
                          setState(() {
                            _maskType = 0;
                            _maskStrength = -45;
                          });
                          _scheduleHist();
                          _scheduleAutoSave();
                          showToast(context, 'Adjustments reset');
                        },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SegPills<String>(
            options: const ['Light', 'Color', 'Curve', 'HSL', 'Mask'],
            selected: _section,
            accent: AppColors.amber,
            onSelected: (s) => setState(() => _section = s),
          ),
          const SizedBox(height: 4),

          if (_section == 'Light') _lightCard(),
          if (_section == 'Color') _colorCard(),
          if (_section == 'Curve') _curveCard(),
          if (_section == 'HSL') _hslCard(),
          if (_section == 'Mask') _maskCard(),

          const SizedBox(height: 12),
          SectionCard(
            title: 'Save your look',
            subtitle: 'Store these adjustments as a reusable custom preset',
            icon: Icons.bookmark_add_outlined,
            accent: AppColors.cyan,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppField(
                  label: 'Preset name',
                  hint: 'e.g. Moody Alps',
                  controller: _nameCtl,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 10),
                PrimaryButton(
                  label: 'Save Preset to Saved & Presets',
                  icon: Icons.bookmark_add_rounded,
                  color: AppColors.cyan,
                  onPressed: adj.isIdentity ? null : _savePreset,
                ),
                if (adj.isIdentity)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('Move a slider first to save a look.',
                        style: TextStyle(fontSize: 11, color: AppColors.muted)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Export',
            subtitle: 'Masks, vignette and grain are baked into the exported file',
            icon: Icons.download_rounded,
            accent: AppColors.green,
            child: ExportBar(
              captureKey: _captureKey,
              baseName: 'zora_pro_tone',
              saveLabel: 'Export Edited Photo',
            ),
          ),
          const SizedBox(height: 10),
          const InfoBanner(
            'Tone, colour and white balance update live on the GPU. The tone curve and 8-channel HSL mixer are rendered by the offline pixel engine — the preview catches up a moment after you stop dragging. Exports go up to 4K.',
            color: AppColors.cyan,
            icon: Icons.bolt_rounded,
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ masks
  Widget _maskOverlay() {
    final s = _maskStrength;
    final op = (s.abs() / 100 * 0.68).clamp(0.0, 0.85);
    final c = s < 0 ? Colors.black : Colors.white;
    final feather = (_maskFeather / 100).clamp(0.05, 1.0);
    if (_maskType == 1) {
      final a = _maskAngle * math.pi / 180;
      final dir = Offset(math.cos(a), math.sin(a));
      return IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(dir.dx, dir.dy),
              end: Alignment(-dir.dx, -dir.dy),
              colors: [c.withValues(alpha: op), c.withValues(alpha: 0), c.withValues(alpha: 0)],
              stops: [0.0, feather, 1.0],
            ),
          ),
        ),
      );
    }
    // radial
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(_maskCenter.dx * 2 - 1, _maskCenter.dy * 2 - 1),
            radius: _maskRadius.clamp(0.15, 1.2),
            colors: [c.withValues(alpha: op), c.withValues(alpha: op), c.withValues(alpha: 0)],
            stops: [0.0, (1 - feather * 0.85).clamp(0.0, 0.92), 1.0],
          ),
        ),
      ),
    );
  }

  Widget _maskCard() {
    return SectionCard(
      title: 'Local masks',
      subtitle: 'Graduated ND (linear) or spotlight (radial) — baked in on export',
      icon: Icons.gradient_rounded,
      accent: AppColors.cyan,
      child: Column(
        children: [
          SegPills<int>(
            options: const [0, 1, 2],
            selected: _maskType,
            labelOf: (v) => v == 0 ? 'None' : (v == 1 ? 'Linear ND' : 'Radial'),
            accent: AppColors.cyan,
            onSelected: (v) {
              setState(() => _maskType = v);
              _scheduleHist();
              _scheduleAutoSave();
            },
          ),
          if (_maskType != 0) ...[
            ParamSlider(
              label: 'Strength (negative darkens, positive lightens)',
              value: _maskStrength,
              min: -100,
              max: 100,
              divisions: 40,
              valueText: '${_maskStrength >= 0 ? '+' : ''}${_maskStrength.round()}',
              accent: AppColors.cyan,
              onChanged: (v) {
                setState(() => _maskStrength = v);
                _scheduleHist();
                _scheduleAutoSave();
              },
            ),
            ParamSlider(
              label: 'Feather',
              value: _maskFeather,
              min: 5,
              max: 100,
              divisions: 19,
              valueText: '${_maskFeather.round()}%',
              accent: AppColors.cyan,
              onChanged: (v) {
                setState(() => _maskFeather = v);
                _scheduleHist();
                _scheduleAutoSave();
              },
            ),
            if (_maskType == 1)
              ParamSlider(
                label: 'Gradient angle',
                value: _maskAngle,
                min: 0,
                max: 360,
                divisions: 24,
                valueText: '${_maskAngle.round()}°',
                accent: AppColors.cyan,
                onChanged: (v) {
                  setState(() => _maskAngle = v);
                  _scheduleHist();
                  _scheduleAutoSave();
                },
              ),
            if (_maskType == 2) ...[
              ParamSlider(
                label: 'Radius',
                value: _maskRadius,
                min: 0.2,
                max: 1.1,
                divisions: 18,
                valueText: _maskRadius.toStringAsFixed(2),
                accent: AppColors.cyan,
                onChanged: (v) {
                  setState(() => _maskRadius = v);
                  _scheduleHist();
                  _scheduleAutoSave();
                },
              ),
              ParamSlider(
                label: 'Centre X',
                value: _maskCenter.dx,
                min: 0,
                max: 1,
                divisions: 20,
                valueText: '${(_maskCenter.dx * 100).round()}%',
                accent: AppColors.cyan,
                onChanged: (v) {
                  setState(() => _maskCenter = Offset(v, _maskCenter.dy));
                  _scheduleHist();
                  _scheduleAutoSave();
                },
              ),
              ParamSlider(
                label: 'Centre Y',
                value: _maskCenter.dy,
                min: 0,
                max: 1,
                divisions: 20,
                valueText: '${(_maskCenter.dy * 100).round()}%',
                accent: AppColors.cyan,
                onChanged: (v) {
                  setState(() => _maskCenter = Offset(_maskCenter.dx, v));
                  _scheduleHist();
                  _scheduleAutoSave();
                },
              ),
            ],
            const SizedBox(height: 4),
            const InfoBanner(
              'A graduated ND at −45 darkens the sky from the top without touching the landscape; a radial mask at +35 lifts a subject. Masks are non-destructive and applied to the exported photo.',
              color: AppColors.cyan,
            ),
          ],
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ Light
  Widget _lightCard() {
    final a = _adj;
    return SectionCard(
      title: 'Light',
      subtitle: 'Exposure and tonal range',
      icon: Icons.wb_sunny_outlined,
      child: Column(
        children: [
          ParamSlider(
            label: 'Exposure',
            value: a.exposure,
            min: -2,
            max: 2,
            divisions: 40,
            valueText: '${a.exposure >= 0 ? '+' : ''}${a.exposure.toStringAsFixed(2)} EV',
            icon: Icons.exposure_rounded,
            accent: AppColors.amber,
            onReset: a.exposure == 0 ? null : () => _setAdj(a.copyWith(exposure: 0)),
            onChanged: (v) => _setAdj(a.copyWith(exposure: v)),
          ),
          ParamSlider(
            label: 'Contrast',
            value: a.contrast,
            min: -100,
            max: 100,
            divisions: 40,
            valueText: _signed(a.contrast),
            icon: Icons.contrast_rounded,
            accent: AppColors.amber,
            onReset: a.contrast == 0 ? null : () => _setAdj(a.copyWith(contrast: 0)),
            onChanged: (v) => _setAdj(a.copyWith(contrast: v)),
          ),
          ParamSlider(
            label: 'Highlights',
            value: a.highlights,
            min: -100,
            max: 100,
            divisions: 40,
            valueText: _signed(a.highlights),
            icon: Icons.brightness_high_rounded,
            onReset: a.highlights == 0 ? null : () => _setAdj(a.copyWith(highlights: 0)),
            onChanged: (v) => _setAdj(a.copyWith(highlights: v)),
          ),
          ParamSlider(
            label: 'Shadows',
            value: a.shadows,
            min: -100,
            max: 100,
            divisions: 40,
            valueText: _signed(a.shadows),
            icon: Icons.brightness_low_rounded,
            onReset: a.shadows == 0 ? null : () => _setAdj(a.copyWith(shadows: 0)),
            onChanged: (v) => _setAdj(a.copyWith(shadows: v)),
          ),
          ParamSlider(
            label: 'Whites',
            value: a.whites,
            min: -100,
            max: 100,
            divisions: 40,
            valueText: _signed(a.whites),
            icon: Icons.brightness_7_outlined,
            onReset: a.whites == 0 ? null : () => _setAdj(a.copyWith(whites: 0)),
            onChanged: (v) => _setAdj(a.copyWith(whites: v)),
          ),
          ParamSlider(
            label: 'Blacks',
            value: a.blacks,
            min: -100,
            max: 100,
            divisions: 40,
            valueText: _signed(a.blacks),
            icon: Icons.brightness_3_outlined,
            onReset: a.blacks == 0 ? null : () => _setAdj(a.copyWith(blacks: 0)),
            onChanged: (v) => _setAdj(a.copyWith(blacks: v)),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ Color
  Widget _colorCard() {
    final a = _adj;
    return SectionCard(
      title: 'Colour & finish',
      subtitle: 'White balance, vibrance, detail and texture',
      icon: Icons.palette_outlined,
      accent: AppColors.violet,
      child: Column(
        children: [
          ParamSlider(
            label: 'Temperature',
            value: a.temp,
            min: -100,
            max: 100,
            divisions: 40,
            valueText: _signed(a.temp),
            icon: Icons.thermostat_rounded,
            accent: AppColors.amber,
            onReset: a.temp == 0 ? null : () => _setAdj(a.copyWith(temp: 0)),
            onChanged: (v) => _setAdj(a.copyWith(temp: v)),
          ),
          ParamSlider(
            label: 'Tint (green ↔ magenta)',
            value: a.tint,
            min: -100,
            max: 100,
            divisions: 40,
            valueText: _signed(a.tint),
            icon: Icons.tonality_rounded,
            accent: AppColors.pink,
            onReset: a.tint == 0 ? null : () => _setAdj(a.copyWith(tint: 0)),
            onChanged: (v) => _setAdj(a.copyWith(tint: v)),
          ),
          ParamSlider(
            label: 'Vibrance',
            value: a.vibrance,
            min: -100,
            max: 100,
            divisions: 40,
            valueText: _signed(a.vibrance),
            icon: Icons.color_lens_outlined,
            accent: AppColors.violet,
            onReset: a.vibrance == 0 ? null : () => _setAdj(a.copyWith(vibrance: 0)),
            onChanged: (v) => _setAdj(a.copyWith(vibrance: v)),
          ),
          ParamSlider(
            label: 'Saturation',
            value: a.saturation,
            min: -100,
            max: 100,
            divisions: 40,
            valueText: a.saturation <= -99 ? 'B&W' : _signed(a.saturation),
            icon: Icons.water_drop_outlined,
            accent: AppColors.violet,
            onReset: a.saturation == 0 ? null : () => _setAdj(a.copyWith(saturation: 0)),
            onChanged: (v) => _setAdj(a.copyWith(saturation: v)),
          ),
          ParamSlider(
            label: 'Clarity (local contrast)',
            value: a.clarity,
            min: -100,
            max: 100,
            divisions: 40,
            valueText: _signed(a.clarity),
            icon: Icons.auto_awesome_outlined,
            accent: AppColors.cyan,
            onReset: a.clarity == 0 ? null : () => _setAdj(a.copyWith(clarity: 0)),
            onChanged: (v) => _setAdj(a.copyWith(clarity: v)),
          ),
          ParamSlider(
            label: 'Sharpness (stored for export/presets)',
            value: a.sharpness,
            min: 0,
            max: 100,
            divisions: 20,
            valueText: a.sharpness.round().toString(),
            icon: Icons.details_rounded,
            accent: AppColors.cyan,
            onReset: a.sharpness == 0 ? null : () => _setAdj(a.copyWith(sharpness: 0)),
            onChanged: (v) => _setAdj(a.copyWith(sharpness: v)),
          ),
          ParamSlider(
            label: 'Vignette',
            value: a.vignette,
            min: 0,
            max: 100,
            divisions: 20,
            valueText: a.vignette.round().toString(),
            icon: Icons.vignette_rounded,
            accent: AppColors.amber,
            onReset: a.vignette == 0 ? null : () => _setAdj(a.copyWith(vignette: 0)),
            onChanged: (v) => _setAdj(a.copyWith(vignette: v)),
          ),
          ParamSlider(
            label: 'Film grain',
            value: a.grain,
            min: 0,
            max: 100,
            divisions: 20,
            valueText: a.grain.round().toString(),
            icon: Icons.grain_rounded,
            accent: AppColors.amber,
            onReset: a.grain == 0 ? null : () => _setAdj(a.copyWith(grain: 0)),
            onChanged: (v) => _setAdj(a.copyWith(grain: v)),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ Curve
  Widget _curveCard() {
    final a = _adj;
    return SectionCard(
      title: 'Tone curve',
      subtitle: 'Drag points to reshape brightness · tap empty space to add · double-tap to remove',
      icon: Icons.show_chart_rounded,
      accent: AppColors.amber,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ToneCurveEditor(
            points: a.curve,
            onChanged: (pts) => _setAdj(a.copyWith(curve: pts)),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: GhostButton(
                  label: 'Reset curve',
                  icon: Icons.restart_alt_rounded,
                  small: true,
                  color: a.hasCustomCurve ? AppColors.amber : AppColors.muted,
                  onPressed: a.hasCustomCurve ? () => _setAdj(a.copyWith(curve: identityCurvePoints)) : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GhostButton(
                  label: 'S-curve',
                  icon: Icons.timeline_rounded,
                  small: true,
                  color: AppColors.cyan,
                  onPressed: () => _setAdj(a.copyWith(curve: const [
                    Offset(0, 0),
                    Offset(0.25, 0.20),
                    Offset(0.75, 0.80),
                    Offset(1, 1),
                  ])),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GhostButton(
                  label: 'Fade (matte)',
                  icon: Icons.low_priority_rounded,
                  small: true,
                  color: AppColors.violet,
                  onPressed: () => _setAdj(a.copyWith(curve: const [
                    Offset(0, 0.08),
                    Offset(0.3, 0.33),
                    Offset(0.7, 0.72),
                    Offset(1, 0.94),
                  ])),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const InfoBanner(
            'The curve is applied per channel through a 256-step lookup table by the offline pixel engine, so what you see is what gets exported.',
            color: AppColors.amber,
            icon: Icons.show_chart_rounded,
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ HSL
  Widget _hslCard() {
    final a = _adj;
    final ch = _hslChannel;
    final hue = a.hsl[ch * 3];
    final sat = a.hsl[ch * 3 + 1];
    final lum = a.hsl[ch * 3 + 2];
    void setVal(int k, double v) {
      final h = List<double>.from(a.hsl);
      h[ch * 3 + k] = v;
      _setAdj(a.copyWith(hsl: h));
    }

    return SectionCard(
      title: 'HSL colour mixer',
      subtitle: 'Shift hue, saturation and luminance of 8 colour ranges independently',
      icon: Icons.gradient_rounded,
      accent: AppColors.pink,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 0; i < hslChannelNames.length; i++)
                GestureDetector(
                  onTap: () => setState(() => _hslChannel = i),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    decoration: BoxDecoration(
                      color: HSLColor.fromAHSL(1, hslChannelHues[i], 0.6, 0.5).toColor().withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: i == ch
                            ? HSLColor.fromAHSL(1, hslChannelHues[i], 0.75, 0.55).toColor()
                            : AppColors.border,
                        width: i == ch ? 1.6 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: HSLColor.fromAHSL(1, hslChannelHues[i], 0.75, 0.55).toColor(),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(hslChannelNames[i],
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: i == ch ? FontWeight.w800 : FontWeight.w500,
                                color: i == ch ? AppColors.text : AppColors.muted)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          ParamSlider(
            label: '${hslChannelNames[ch]} · Hue',
            value: hue,
            min: -100,
            max: 100,
            divisions: 40,
            valueText: _signed(hue),
            icon: Icons.rotate_right_rounded,
            accent: AppColors.pink,
            onReset: hue == 0 ? null : () => setVal(0, 0),
            onChanged: (v) => setVal(0, v),
          ),
          ParamSlider(
            label: '${hslChannelNames[ch]} · Saturation',
            value: sat,
            min: -100,
            max: 100,
            divisions: 40,
            valueText: _signed(sat),
            icon: Icons.water_drop_outlined,
            accent: AppColors.pink,
            onReset: sat == 0 ? null : () => setVal(1, 0),
            onChanged: (v) => setVal(1, v),
          ),
          ParamSlider(
            label: '${hslChannelNames[ch]} · Luminance',
            value: lum,
            min: -100,
            max: 100,
            divisions: 40,
            valueText: _signed(lum),
            icon: Icons.light_mode_outlined,
            accent: AppColors.pink,
            onReset: lum == 0 ? null : () => setVal(2, 0),
            onChanged: (v) => setVal(2, v),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: GhostButton(
                  label: 'Reset channel',
                  icon: Icons.restart_alt_rounded,
                  small: true,
                  color: (hue != 0 || sat != 0 || lum != 0) ? AppColors.pink : AppColors.muted,
                  onPressed: (hue != 0 || sat != 0 || lum != 0)
                      ? () {
                          final h = List<double>.from(a.hsl);
                          h[ch * 3] = 0;
                          h[ch * 3 + 1] = 0;
                          h[ch * 3 + 2] = 0;
                          _setAdj(a.copyWith(hsl: h));
                        }
                      : null,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GhostButton(
                  label: 'Reset all HSL',
                  icon: Icons.layers_clear_rounded,
                  small: true,
                  color: a.hasHsl ? AppColors.amber : AppColors.muted,
                  onPressed: a.hasHsl ? () => _setAdj(a.copyWith(hsl: identityHsl)) : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const InfoBanner(
            'Example: pull Blue saturation down for a calmer sky, lift Orange luminance for warmer skin, or push Aqua hue to turn a lake turquoise. Mixer changes render through the offline pixel engine.',
            color: AppColors.pink,
            icon: Icons.palette_outlined,
          ),
        ],
      ),
    );
  }

  String _signed(double v) => '${v > 0 ? '+' : ''}${v.round()}';
}

class _Badge extends StatelessWidget {
  final String text;
  final Color color;
  const _Badge({required this.text, required this.color});
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xB305070A),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Text(text, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: color)),
    );
  }
}

/// Deterministic film-grain overlay (seeded so preview and export match).
class _GrainPainter extends CustomPainter {
  final int seed;
  final double intensity;
  const _GrainPainter({required this.seed, required this.intensity});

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
  bool shouldRepaint(covariant _GrainPainter old) => old.seed != seed || old.intensity != intensity;
}
