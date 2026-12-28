import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/editing/presets.dart';
import '../../../core/editing/tone_adjustments.dart';
import '../../../core/editing/tone_processor.dart';
import '../../../core/services/image_utils.dart';
import '../../../core/services/photo_data.dart';
import '../../../core/services/sample_photos.dart';
import '../../../core/state/app_state.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';

class PresetsTool extends ConsumerStatefulWidget {
  const PresetsTool({super.key});
  @override
  ConsumerState<PresetsTool> createState() => _PresetsToolState();
}

class _PresetsToolState extends ConsumerState<PresetsTool> {
  final GlobalKey _captureKey = GlobalKey();

  PhotoData _photo = SamplePhotos.primary;
  PresetDef _preset = builtInPresets.first;
  String _category = 'All';
  double _strength = 100; // percent
  double _aspect = 4 / 3;

  Uint8List? _deepBytes;
  int _deepToken = 0;
  Timer? _deepTimer;
  bool _deepBusy = false;

  ToneAdjustments get _effective =>
      ToneAdjustments.lerp(ToneAdjustments.identity, _preset.adj, _strength / 100);

  @override
  void initState() {
    super.initState();
    _loadPhoto(_photo);
  }

  @override
  void dispose() {
    _deepTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadPhoto(PhotoData p) async {
    setState(() => _photo = p);
    try {
      final img = await decodeUiImage(p.bytes);
      final w = img.width, h = img.height;
      img.dispose();
      if (!mounted || w <= 0 || h <= 0) return;
      setState(() => _aspect = (w / h).clamp(0.5, 3.2).toDouble());
    } catch (_) {}
    _scheduleDeep();
  }

  void _scheduleDeep() {
    _deepTimer?.cancel();
    final eff = _effective;
    if (!eff.hasCustomCurve && !eff.hasHsl) {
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
      final bytes = await runDeepPipeline(_photo.bytes, eff, maxDim: 1400);
      if (!mounted || token != _deepToken) return;
      setState(() {
        _deepBytes = bytes;
        _deepBusy = false;
      });
    });
  }

  void _selectPreset(PresetDef p) {
    setState(() => _preset = p);
    _scheduleDeep();
  }

  void _openInPro() {
    ref.read(appStateProvider.notifier).handoffToProEditor(_preset.adj, _preset.name, _strength / 100);
    context.push('/tool/pro_tone');
  }

  @override
  Widget build(BuildContext context) {
    final eff = _effective;
    final cats = ['All', ...presetCategories];
    final list = _category == 'All' ? builtInPresets : builtInPresets.where((p) => p.category == _category).toList();
    return ToolScaffold(
      title: 'Film Presets',
      subtitle: '49 curated looks · one tap · adjustable strength',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PreviewFrame(
            child: RepaintBoundary(
              key: _captureKey,
              child: AspectRatio(
                aspectRatio: _aspect,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColorFiltered(
                      colorFilter: ColorFilter.matrix(eff.toMatrix()),
                      child: _deepBytes != null
                          ? Image.memory(_deepBytes!, fit: BoxFit.cover, gaplessPlayback: true)
                          : PhotoView(bytes: _photo.bytes),
                    ),
                    if (eff.vignette > 0)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            radius: 0.95,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: (eff.vignette / 100 * 0.85).clamp(0.0, 0.9)),
                            ],
                            stops: const [0.45, 1.0],
                          ),
                        ),
                      ),
                    Positioned(
                      left: 10,
                      bottom: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xCC05070A),
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: AppColors.amber.withValues(alpha: 0.55)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.auto_awesome_rounded, size: 12, color: AppColors.amber),
                            const SizedBox(width: 6),
                            Text('${_preset.name} · ${_strength.round()}%',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: AppColors.text)),
                          ],
                        ),
                      ),
                    ),
                    if (_deepBusy)
                      const Positioned(
                        right: 10,
                        top: 10,
                        child: TinyTag('RENDERING…', color: AppColors.amber),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          PhotoInputBar(photo: _photo, onChanged: _loadPhoto),
          const SizedBox(height: 8),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_preset.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 2),
                          Text(_preset.description, style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                        ],
                      ),
                    ),
                    TinyTag(_preset.category.toUpperCase(), color: AppColors.amber),
                  ],
                ),
                const SizedBox(height: 8),
                ParamSlider(
                  label: 'Preset strength',
                  value: _strength,
                  min: 0,
                  max: 100,
                  divisions: 40,
                  valueText: '${_strength.round()}%',
                  icon: Icons.tune_rounded,
                  accent: AppColors.amber,
                  onReset: _strength == 100 ? null : () => setState(() => _strength = 100),
                  onChanged: (v) {
                    setState(() => _strength = v);
                    _scheduleDeep();
                  },
                ),
                const SizedBox(height: 6),
                PrimaryButton(
                  label: 'Open in Pro Tone Editor',
                  icon: Icons.tune_rounded,
                  onPressed: _openInPro,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Opens the look as editable sliders in the Pro Editor — fine-tune it there, save it as your own preset, or export up to 4K.',
                  style: TextStyle(fontSize: 11, color: AppColors.muted, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SegPills<String>(
            options: cats,
            selected: _category,
            labelOf: (c) => c == 'All' ? 'All 49' : '$c (${builtInPresets.where((p) => p.category == c).length})',
            accent: AppColors.amber,
            onSelected: (c) => setState(() => _category = c),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final p in list) _presetTile(p)],
          ),
          const SizedBox(height: 12),
          SectionCard(
            title: 'Export this look',
            subtitle: 'Bakes the preset into the photo at your chosen resolution',
            icon: Icons.download_rounded,
            accent: AppColors.green,
            child: ExportBar(
              captureKey: _captureKey,
              baseName: 'zora_${_preset.name.toLowerCase().replaceAll(' ', '_')}',
              saveLabel: 'Export with “${_preset.name}”',
            ),
          ),
          const SizedBox(height: 10),
          const InfoBanner(
            'All 49 presets are unlocked and free forever. Each look is a recipe of exposure, white balance, colour mixer channels and a tone curve — no filters are downloaded, everything is computed on your device.',
            color: AppColors.amber,
            icon: Icons.lock_open_rounded,
          ),
        ],
      ),
    );
  }

  Widget _presetTile(PresetDef p) {
    final sel = p.name == _preset.name;
    return GestureDetector(
      onTap: () => _selectPreset(p),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: 150,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: sel ? AppColors.amber.withValues(alpha: 0.14) : AppColors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: sel ? AppColors.amber : AppColors.border, width: sel ? 1.4 : 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: sel ? AppColors.amber : AppColors.muted.withValues(alpha: 0.5),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 11.5, fontWeight: sel ? FontWeight.w800 : FontWeight.w600, color: sel ? AppColors.amber : AppColors.text)),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(p.category, style: const TextStyle(fontSize: 9.5, color: AppColors.muted, letterSpacing: 0.3)),
          ],
        ),
      ),
    );
  }
}
