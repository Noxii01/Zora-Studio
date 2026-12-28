import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Plays a Live Photo: shows the still image and cycles through the captured
/// motion frames when tapped or held (like pressing a Live Photo).
class LivePhotoPlayer extends StatefulWidget {
  final Uint8List still;
  final List<Uint8List> motion;
  final bool autoPlay;
  final bool showBadge;
  final BoxFit fit;
  final Duration frameDuration;

  const LivePhotoPlayer({
    super.key,
    required this.still,
    required this.motion,
    this.autoPlay = false,
    this.showBadge = true,
    this.fit = BoxFit.cover,
    this.frameDuration = const Duration(milliseconds: 150),
  });

  @override
  State<LivePhotoPlayer> createState() => LivePhotoPlayerState();
}

class LivePhotoPlayerState extends State<LivePhotoPlayer> {
  Timer? _timer;
  int _idx = 0;
  bool _playing = false;

  bool get canPlay => widget.motion.length > 1;
  bool get playing => _playing;

  @override
  void initState() {
    super.initState();
    if (widget.autoPlay && canPlay) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) play();
      });
    }
  }

  @override
  void didUpdateWidget(covariant LivePhotoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.motion, widget.motion) || !identical(oldWidget.still, widget.still)) {
      _timer?.cancel();
      _timer = null;
      _playing = false;
      _idx = 0;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void play() {
    if (!canPlay) return;
    _timer?.cancel();
    setState(() {
      _playing = true;
      _idx = 0;
    });
    _timer = Timer.periodic(widget.frameDuration, (_) {
      if (!mounted) return;
      final next = _idx + 1;
      if (next >= widget.motion.length) {
        stop();
      } else {
        setState(() => _idx = next);
      }
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    if (mounted) {
      setState(() {
        _playing = false;
        _idx = 0;
      });
    }
  }

  void toggle() => _playing ? stop() : play();

  @override
  Widget build(BuildContext context) {
    final frame = (_playing && _idx < widget.motion.length) ? widget.motion[_idx] : widget.still;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: canPlay ? toggle : null,
      onLongPressStart: canPlay ? (_) => play() : null,
      onLongPressEnd: canPlay ? (_) => stop() : null,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.memory(
            frame,
            fit: widget.fit,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (context, error, stack) => const ColoredBox(
              color: AppColors.cardAlt,
              child: Center(child: Icon(Icons.broken_image_outlined, color: AppColors.muted)),
            ),
          ),
          if (widget.showBadge && canPlay)
            Positioned(
              left: 8,
              bottom: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xB805070A),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: AppColors.cyan.withValues(alpha: 0.55)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _playing ? Icons.pause_rounded : Icons.motion_photos_on_rounded,
                      size: 12,
                      color: AppColors.cyan,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _playing ? 'LIVE · PLAYING' : 'LIVE · TAP TO PLAY',
                      style: const TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, letterSpacing: 0.7, color: AppColors.cyan),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
