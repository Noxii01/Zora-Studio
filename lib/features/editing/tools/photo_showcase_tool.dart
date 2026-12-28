import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../../core/services/photo_data.dart';
import '../../../core/services/sample_photos.dart';
import '../../../core/theme/app_theme.dart';
import '../../../shared/widgets/photo_input.dart';
import '../../../shared/widgets/ui.dart';

class _Motion {
  final String name;
  final String slug;
  final IconData icon;
  final double z0, z1;
  final Offset a0, a1;
  const _Motion(this.name, this.slug, this.icon, this.z0, this.z1, this.a0, this.a1);
}

const List<_Motion> _motions = [
  _Motion('Zoom In', 'zoom_in', Icons.zoom_in_rounded, 1.0, 1.36, Offset(0, 0), Offset(0, -0.1)),
  _Motion('Zoom Out', 'zoom_out', Icons.zoom_out_rounded, 1.36, 1.0, Offset(0, -0.1), Offset(0, 0)),
  _Motion('Pan Left → Right', 'pan_lr', Icons.swap_horiz_rounded, 1.38, 1.38, Offset(-1, 0), Offset(1, 0)),
  _Motion('Pan Right → Left', 'pan_rl', Icons.swap_horiz_rounded, 1.38, 1.38, Offset(1, 0), Offset(-1, 0)),
  _Motion('Tilt Up', 'tilt_up', Icons.swap_vert_rounded, 1.38, 1.38, Offset(0, 1), Offset(0, -1)),
  _Motion('Tilt Down', 'tilt_down', Icons.swap_vert_rounded, 1.38, 1.38, Offset(0, -1), Offset(0, 1)),
  _Motion('Drift In', 'drift_in', Icons.slideshow_rounded, 1.12, 1.34, Offset(-0.45, -0.3), Offset(0.35, 0.25)),
  _Motion('Orbit Out', 'orbit_out', Icons.cameraswitch_outlined, 1.42, 1.08, Offset(0.8, 0.25), Offset(-0.45, -0.2)),
];

const List<String> _formats = ['16:9', '4:5', '1:1', '9:16'];

class PhotoShowcaseTool extends StatefulWidget {
  const PhotoShowcaseTool({super.key});
  @override
  State<PhotoShowcaseTool> createState() => _PhotoShowcaseToolState();
}

class _PhotoShowcaseToolState extends State<PhotoShowcaseTool> with SingleTickerProviderStateMixin {
  final GlobalKey _captureKey = GlobalKey();
  final TextEditingController _titleCtl = TextEditingController(text: 'Golden Hour');
  final TextEditingController _subCtl = TextEditingController(text: 'Lago di Braies · Dolomites');

  late final AnimationController _controller;
  PhotoData _photo = SamplePhotos.primary;
  int _motionIdx = 0;
  String _format = '16:9';
  double _seconds = 6;
  bool _playing = true;
  bool _showCaption = true;

  _Motion get _motion => _motions[_motionIdx];

  double get _aspect {
    switch (_format) {
      case '4:5':
        return 4 / 5;
      case '1:1':
        return 1;
      case '9:16':
        return 9 / 16;
      default:
        return 16 / 9;
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: (_seconds * 1000).round()),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    _titleCtl.dispose();
    _subCtl.dispose();
    super.dispose();
  }

  void _setDuration(double v) {
    setState(() => _seconds = v);
    _controller.duration = Duration(milliseconds: (_seconds * 1000).round());
    if (_playing) {
      _controller.repeat();
    }
  }

  void _togglePlay() {
    setState(() {
      _playing = !_playing;
      if (_playing) {
        _controller.repeat();
      } else {
        _controller.stop();
      }
    });
  }

  void _restart() {
    _controller.value = 0;
    if (_playing) {
      _controller.repeat();
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = _motion;
    return ToolScaffold(
      title: 'Photo Showcase',
      subtitle: 'Ken Burns motion preview · 8 moves · poster frame export',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PreviewFrame(
            child: SizedBox(
              height: 350,
              width: double.infinity,
              child: Center(
                child: AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final t = _controller.value;
                    final scale = lerpDouble(m.z0, m.z1, t) ?? 1.0;
                    final align = Offset.lerp(m.a0, m.a1, t) ?? Offset.zero;
                    return RepaintBoundary(
                      key: _captureKey,
                      child: AspectRatio(
                        aspectRatio: _aspect,
                        child: ClipRect(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Transform(
                                alignment: Alignment(align.dx, align.dy),
                                transform: Matrix4.diagonal3Values(scale, scale, 1.0),
                                child: PhotoView(bytes: _photo.bytes),
                              ),
                              if (_showCaption) _caption(),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _controller.value;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: t,
                            minHeight: 4,
                            backgroundColor: AppColors.border,
                            color: AppColors.amber,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('${(t * 100).round().toString().padLeft(2, '0')}%',
                          style: const TextStyle(fontSize: 10.5, color: AppColors.muted, fontWeight: FontWeight.w700)),
                    ],
                  ),
                  ParamSlider(
                    label: 'Scrub · choose the poster frame',
                    value: t.clamp(0.0, 1.0),
                    min: 0,
                    max: 1,
                    divisions: 50,
                    valueText: '${(t * 100).round()}%',
                    icon: Icons.slideshow_rounded,
                    accent: AppColors.cyan,
                    onChanged: (v) {
                      _controller.value = v;
                      if (_playing) _controller.repeat();
                    },
                  ),
                ],
              );
            },
          ),
          Row(
            children: [
              Expanded(
                child: PrimaryButton(
                  label: _playing ? 'Pause motion' : 'Play motion',
                  icon: _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: AppColors.cyan,
                  onPressed: _togglePlay,
                ),
              ),
              const SizedBox(width: 8),
              GhostButton(
                label: 'Restart',
                icon: Icons.replay_rounded,
                color: AppColors.amber,
                onPressed: _restart,
              ),
            ],
          ),
          const SizedBox(height: 8),
          PhotoInputBar(photo: _photo, onChanged: (p) => setState(() => _photo = p)),
          const SizedBox(height: 10),
          const Padding(
            padding: EdgeInsets.only(left: 2, bottom: 6),
            child: Text('KEN BURNS MOTION',
                style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (var i = 0; i < _motions.length; i++) _motionTile(i)],
          ),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('FRAME FORMAT',
                    style: TextStyle(fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                SegPills<String>(
                  options: _formats,
                  selected: _format,
                  accent: AppColors.violet,
                  onSelected: (f) => setState(() => _format = f),
                ),
                ParamSlider(
                  label: 'Loop duration',
                  value: _seconds,
                  min: 2,
                  max: 12,
                  divisions: 20,
                  valueText: '${_seconds.round()}s',
                  icon: Icons.timer_outlined,
                  accent: AppColors.violet,
                  onReset: _seconds == 6 ? null : () => _setDuration(6),
                  onChanged: _setDuration,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Expanded(
                      child: Text('Title overlay', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ),
                    Switch(
                      value: _showCaption,
                      activeTrackColor: AppColors.amber,
                      onChanged: (v) => setState(() => _showCaption = v),
                    ),
                  ],
                ),
                if (_showCaption) ...[
                  AppField(
                    label: 'Title',
                    hint: 'Golden Hour',
                    controller: _titleCtl,
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 8),
                  AppField(
                    label: 'Subtitle',
                    hint: 'Lago di Braies · Dolomites',
                    controller: _subCtl,
                    onChanged: (_) => setState(() {}),
                  ),
                ],
                const SizedBox(height: 6),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SectionCard(
            title: 'Export poster frame',
            subtitle: 'Captures the current frame of the motion at 1080p, 2K or 4K',
            icon: Icons.download_rounded,
            accent: AppColors.green,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ExportBar(
                  captureKey: _captureKey,
                  baseName: 'zora_showcase_${m.slug}_${_format.replaceAll(':', 'x')}',
                  saveLabel: 'Export Poster Frame',
                ),
                const SizedBox(height: 6),
                const Text(
                  'Scrub to the perfect moment, then export it as a still. The title overlay and crop are baked in at your chosen resolution.',
                  style: TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const InfoBanner(
            'Photo Showcase previews smooth Ken Burns moves — zooms, pans, tilts and drifts — that bring still photos to life. Try each move on your shot, pick the strongest frame, and export a crisp poster image for carousels, thumbnails or video covers.',
            color: AppColors.cyan,
            icon: Icons.play_circle_outline_rounded,
          ),
        ],
      ),
    );
  }

  Widget _caption() {
    final title = _titleCtl.text.trim();
    final sub = _subCtl.text.trim();
    if (title.isEmpty && sub.isEmpty) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 34, 16, 14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.black.withValues(alpha: 0.72)],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title.isNotEmpty)
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 20,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: -0.2,
                  shadows: [Shadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 2))],
                ),
              ),
            if (sub.isNotEmpty) ...[
              const SizedBox(height: 3),
              Row(
                children: [
                  Container(width: 16, height: 2, color: AppColors.amber),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.7,
                        color: Colors.white.withValues(alpha: 0.86),
                        shadows: const [Shadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 1))],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _motionTile(int i) {
    final m = _motions[i];
    final sel = i == _motionIdx;
    return GestureDetector(
      onTap: () => setState(() => _motionIdx = i),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: sel ? AppColors.amber.withValues(alpha: 0.14) : AppColors.card,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: sel ? AppColors.amber : AppColors.border, width: sel ? 1.4 : 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(m.icon, size: 14, color: sel ? AppColors.amber : AppColors.muted),
            const SizedBox(width: 6),
            Text(
              m.name,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                color: sel ? AppColors.amber : AppColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
