import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

Widget arCameraOrFallback({required Widget fallback}) {
  return const _CameraLive(fallback: null);
}

class _CameraLive extends StatefulWidget {
  final Widget? fallback;
  const _CameraLive({this.fallback});

  @override
  State<_CameraLive> createState() => _CameraLiveState();
}

class _CameraLiveState extends State<_CameraLive> {
  CameraController? _controller;
  Future<void>? _initFuture;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initFuture = _init();
  }

  Future<void> _init() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) throw Exception('No cameras');
      final back = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cams.first,
      );
      final ctrl = CameraController(back, ResolutionPreset.medium, enableAudio: false);
      await ctrl.initialize();
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      setState(() => _controller = ctrl);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c != null && c.value.isInitialized) {
      return ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: c.value.previewSize?.height ?? 720,
            height: c.value.previewSize?.width ?? 1280,
            child: CameraPreview(c),
          ),
        ),
      );
    }
    return FutureBuilder<void>(
      future: _initFuture,
      builder: (context, snap) {
        if (_error == null && snap.connectionState != ConnectionState.done) {
          return const ColoredBox(
            color: Color(0xFF05070A),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          );
        }
        return FallbackView(message: _error ?? 'Camera unavailable');
      },
    );
  }
}

class FallbackView extends StatelessWidget {
  final String message;
  const FallbackView({super.key, required this.message});
  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF05070A),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(message, style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ),
      ),
    );
  }
}
