import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/services/photo_data.dart';
import 'camera_driver.dart';

export 'camera_driver.dart';

const Color _kAccent = Color(0xFFE0A75E);
const Color _kAccentInk = Color(0xFF1A140A);
const Color _kLive = Color(0xFFE4574C);

/// Opens the full-screen in-app camera with a live viewfinder. The user can
/// switch between a classic still photo ([CameraMode.photo]) and a Live Photo
/// ([CameraMode.live]) right above the shutter, check the framing on screen,
/// review the capture and either keep or retake it.
///
/// Returns the captured [PhotoData] (with JPEG motion frames for Live Photos),
/// or null when the camera was closed without keeping a photo. Callers file
/// the result in My Photos.
Future<PhotoData?> showInAppCamera(
  BuildContext context, {
  CameraMode initialMode = CameraMode.photo,
  String Function(String en)? translate,
  CameraDriver? driver,
}) {
  final created = driver == null;
  final d = driver ?? createInAppCameraDriver();
  return Navigator.of(context).push<PhotoData>(
    PageRouteBuilder<PhotoData>(
      opaque: true,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 180),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (context, animation, secondaryAnimation) => CameraCaptureView(
        driver: d,
        initialMode: initialMode,
        translate: translate,
        disposeDriver: created,
      ),
    ),
  );
}

/// The camera screen itself. Kept public so it can be mounted directly in
/// widget tests with a fake [CameraDriver].
class CameraCaptureView extends StatefulWidget {
  final CameraDriver driver;
  final CameraMode initialMode;
  final String Function(String en)? translate;

  /// True when this view created the driver and should dispose it on exit.
  final bool disposeDriver;

  const CameraCaptureView({
    super.key,
    required this.driver,
    this.initialMode = CameraMode.photo,
    this.translate,
    this.disposeDriver = false,
  });

  @override
  State<CameraCaptureView> createState() => _CameraCaptureViewState();
}

class _CameraCaptureViewState extends State<CameraCaptureView> with WidgetsBindingObserver {
  late CameraMode _mode;
  bool _capturing = false;
  int _frames = 0;
  PhotoData? _result;
  bool _flashOn = false;
  Timer? _flashTimer;
  String? _failure;

  String _t(String en) => widget.translate?.call(en) ?? en;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    widget.driver.addListener(_onDriver);
    WidgetsBinding.instance.addObserver(this);
    // Open after the first frame so the driver can safely notify listeners
    // (including the synchronous "starting" state) without rebuilding mid-init.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.driver.open(mode: _mode));
    });
  }

  @override
  void dispose() {
    _flashTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.driver.removeListener(_onDriver);
    final d = widget.driver;
    final dispose = widget.disposeDriver;
    unawaited(d.close().whenComplete(() {
      if (dispose) d.dispose();
    }));
    super.dispose();
  }

  void _onDriver() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      unawaited(widget.driver.suspend());
    } else if (state == AppLifecycleState.resumed && _result == null) {
      unawaited(widget.driver.resume());
    }
  }

  void _flash() {
    _flashTimer?.cancel();
    if (mounted) setState(() => _flashOn = true);
    _flashTimer = Timer(const Duration(milliseconds: 120), () {
      if (mounted) setState(() => _flashOn = false);
    });
  }

  Future<void> _startCapture() async {
    if (_capturing || _result != null) return;
    final d = widget.driver;
    if (!d.ready) return;
    setState(() {
      _capturing = true;
      _frames = 0;
      _failure = null;
    });
    PhotoData? out;
    try {
      if (_mode == CameraMode.live) {
        out = await d.captureLive(onProgress: (n) {
          if (mounted) setState(() => _frames = n);
        });
      } else {
        out = await d.captureStill();
      }
    } catch (_) {
      out = null;
    }
    if (!mounted) return;
    if (out == null || out.bytes.isEmpty) {
      setState(() {
        _capturing = false;
        _frames = 0;
        _failure = _t('Capture failed. Please try again.');
      });
      return;
    }
    _flash();
    setState(() {
      _capturing = false;
      _frames = 0;
      _result = out;
    });
  }

  Future<void> _switchMode(CameraMode mode) async {
    if (_mode == mode || _capturing) return;
    setState(() {
      _mode = mode;
      _failure = null;
    });
    try {
      await widget.driver.switchMode(mode);
    } catch (_) {}
  }

  Future<void> _flip() async {
    if (_capturing || !widget.driver.canSwitch) return;
    try {
      await widget.driver.switchCamera();
    } catch (_) {}
  }

  Future<void> _cycleFlash() async {
    if (_capturing) return;
    try {
      await widget.driver.cycleFlash();
    } catch (_) {}
  }

  void _retake() {
    setState(() {
      _result = null;
      _failure = null;
    });
    unawaited(widget.driver.resume());
  }

  void _use() {
    final r = _result;
    if (r == null) return;
    Navigator.of(context).pop(r);
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    return Scaffold(
      backgroundColor: Colors.black,
      body: result != null ? _review(context, result) : _live(context),
    );
  }

  Widget _live(BuildContext context) {
    final d = widget.driver;
    final hasError = d.error != null;
    final preview = hasError
        ? _errorView(d.error!)
        : (!d.ready ? _startingView() : _previewView());
    return Stack(
      fit: StackFit.expand,
      children: [
        preview,
        if (!hasError) ...[
          const IgnorePointer(child: _Scrim(top: true)),
          const IgnorePointer(child: _Scrim(top: false)),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(top: false, child: _bottomBar(context)),
          ),
        ],
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: SafeArea(bottom: false, child: _topBar(context)),
        ),
        if (_flashOn) const Positioned.fill(child: IgnorePointer(child: ColoredBox(color: Color(0xCCFFFFFF)))),
        if (_capturing) Positioned.fill(child: _captureOverlay()),
      ],
    );
  }

  Widget _previewView() {
    return KeyedSubtree(
      key: const ValueKey<String>('camera-viewfinder'),
      child: widget.driver.buildPreview(context),
    );
  }

  Widget _startingView() {
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 2.6, color: _kAccent)),
            const SizedBox(height: 14),
            Text(
              _t('Camera is starting…'),
              style: const TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorView(String error) {
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 70, 28, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.no_photography_outlined, size: 42, color: Colors.white54),
              const SizedBox(height: 14),
              Text(
                _t('Camera unavailable'),
                style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                _t(error),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.45),
              ),
              const SizedBox(height: 18),
              OutlinedButton.icon(
                key: const ValueKey<String>('camera-retry'),
                onPressed: () => unawaited(widget.driver.open(mode: _mode)),
                icon: const Icon(Icons.refresh_rounded, size: 17),
                label: Text(_t('Try again')),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white38),
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _topBar(BuildContext context) {
    final d = widget.driver;
    final flashIcon = d.flashMode == 0
        ? Icons.flash_off_rounded
        : (d.flashMode == 1 ? Icons.flash_auto_rounded : Icons.flash_on_rounded);
    final flashTip = d.flashMode == 0
        ? _t('Flash off')
        : (d.flashMode == 1 ? _t('Flash auto') : _t('Flash on'));
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
      child: Row(
        children: [
          _CameraRoundButton(
            key: const ValueKey<String>('camera-close'),
            icon: Icons.close_rounded,
            tooltip: _t('Close camera'),
            onTap: () => Navigator.of(context).maybePop(),
          ),
          const Spacer(),
          _CameraRoundButton(
            key: const ValueKey<String>('camera-flash'),
            icon: flashIcon,
            tooltip: flashTip,
            onTap: _capturing || d.error != null ? null : () => unawaited(_cycleFlash()),
          ),
          if (d.canSwitch) ...[
            const SizedBox(width: 8),
            _CameraRoundButton(
              key: const ValueKey<String>('camera-flip'),
              icon: Icons.flip_camera_android_rounded,
              tooltip: _t('Flip camera'),
              onTap: _capturing || d.error != null ? null : () => unawaited(_flip()),
            ),
          ],
        ],
      ),
    );
  }

  Widget _bottomBar(BuildContext context) {
    final d = widget.driver;
    final canShoot = d.ready && !_capturing;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _modeSelector(),
          const SizedBox(height: 14),
          Row(
            children: [
              const Expanded(child: SizedBox(height: 78)),
              _ShutterButton(
                key: const ValueKey<String>('camera-shutter'),
                live: _mode == CameraMode.live,
                busy: _capturing,
                onTap: canShoot ? () => unawaited(_startCapture()) : null,
              ),
              const Expanded(child: SizedBox(height: 78)),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _mode == CameraMode.live ? _t('Live Photo · short motion burst') : _t('Single still photo'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11.5, color: Colors.white70, fontWeight: FontWeight.w500),
          ),
          if (_failure != null) ...[
            const SizedBox(height: 8),
            Text(
              _failure!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Color(0xFFFFB4A6), fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
    );
  }

  Widget _modeSelector() {
    final disabled = _capturing || widget.driver.starting || widget.driver.error != null;
    Widget item(CameraMode m, String labelKey, IconData icon) {
      final selected = _mode == m;
      final id = m == CameraMode.live ? 'live' : 'photo';
      return Semantics(
        button: true,
        selected: selected,
        label: _t(labelKey),
        child: GestureDetector(
          key: ValueKey<String>('camera-mode-$id'),
          behavior: HitTestBehavior.opaque,
          onTap: disabled ? null : () => unawaited(_switchMode(m)),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: selected ? _kAccent : Colors.transparent,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: selected ? _kAccentInk : Colors.white70),
                const SizedBox(width: 6),
                Text(
                  _t(labelKey).toUpperCase(),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.0,
                    color: selected ? _kAccentInk : Colors.white70,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(21),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          item(CameraMode.photo, 'Photo', Icons.photo_camera_outlined),
          item(CameraMode.live, 'Live', Icons.motion_photos_on_rounded),
        ],
      ),
    );
  }

  Widget _captureOverlay() {
    final label = _mode == CameraMode.live ? _t('Recording Live Photo…') : _t('Taking photo…');
    return IgnorePointer(
      child: Container(
        color: Colors.black.withValues(alpha: 0.38),
        alignment: Alignment.center,
        child: Container(
          key: const ValueKey<String>('camera-progress'),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.74),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white24),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 2.6, color: _kAccent)),
              const SizedBox(height: 10),
              Text(
                label,
                style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              if (_mode == CameraMode.live) ...[
                const SizedBox(height: 4),
                Text(
                  '${_frames.clamp(0, 7)} / 7',
                  style: const TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _review(BuildContext context, PhotoData result) {
    final live = result.isLive;
    return SafeArea(
      key: const ValueKey<String>('camera-review'),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
            child: Row(
              children: [
                _CameraRoundButton(
                  key: const ValueKey<String>('camera-review-close'),
                  icon: Icons.close_rounded,
                  tooltip: _t('Close camera'),
                  onTap: () => Navigator.of(context).maybePop(),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: live ? _kLive.withValues(alpha: 0.22) : Colors.white12,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: live ? _kLive : Colors.white30),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        live ? Icons.motion_photos_on_rounded : Icons.photo_camera_outlined,
                        size: 14,
                        color: live ? const Color(0xFFFF8A80) : Colors.white,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        live
                            ? '${_t('Live Photo')} · ${result.motion.length} ${_t('frames')}'
                            : _t('Photo'),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                const SizedBox(width: 40),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Center(
                  child: Image.memory(
                    result.bytes,
                    fit: BoxFit.contain,
                    gaplessPlayback: true,
                    cacheWidth: 1600,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 14),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey<String>('camera-retake'),
                    onPressed: _retake,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(_t('Retake')),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38),
                      minimumSize: const Size(0, 48),
                      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey<String>('camera-use'),
                    onPressed: _use,
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: Text(_t('Use photo')),
                    style: FilledButton.styleFrom(
                      backgroundColor: _kAccent,
                      foregroundColor: _kAccentInk,
                      minimumSize: const Size(0, 48),
                      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CameraRoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  const _CameraRoundButton({super.key, required this.icon, required this.tooltip, this.onTap});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.black.withValues(alpha: 0.45),
              border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
            ),
            alignment: Alignment.center,
            child: Icon(icon, size: 20, color: Colors.white.withValues(alpha: enabled ? 0.95 : 0.4)),
          ),
        ),
      ),
    );
  }
}

class _ShutterButton extends StatelessWidget {
  final bool live;
  final bool busy;
  final VoidCallback? onTap;

  const _ShutterButton({super.key, required this.live, required this.busy, this.onTap});

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Semantics(
      button: true,
      label: live ? 'Capture Live Photo' : 'Take photo',
      child: Opacity(
        opacity: enabled ? 1 : 0.55,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            width: 78,
            height: 78,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: enabled ? 0.95 : 0.6), width: 4),
            ),
            alignment: Alignment.center,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: busy
                    ? Colors.white24
                    : (live ? _kLive : Colors.white),
              ),
              alignment: Alignment.center,
              child: busy
                  ? const SizedBox(
                      width: 26,
                      height: 26,
                      child: CircularProgressIndicator(strokeWidth: 2.6, color: Colors.white),
                    )
                  : (live
                      ? const Icon(Icons.motion_photos_on_rounded, color: Colors.white, size: 26)
                      : null),
            ),
          ),
        ),
      ),
    );
  }
}

class _Scrim extends StatelessWidget {
  final bool top;

  const _Scrim({required this.top});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
      child: SizedBox(
        height: 176,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: top ? Alignment.topCenter : Alignment.bottomCenter,
              end: top ? Alignment.bottomCenter : Alignment.topCenter,
              colors: [Colors.black.withValues(alpha: 0.62), Colors.transparent],
            ),
          ),
        ),
      ),
    );
  }
}
