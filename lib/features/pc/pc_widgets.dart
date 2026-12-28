import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/editing/tone_adjustments.dart';
import '../../../core/services/image_utils.dart';
import 'pc_theme.dart';

/// Tiny hover tracker used by the chrome (buttons, rows, tiles).
class PcHover extends StatefulWidget {
  final Widget Function(BuildContext context, bool hovered) builder;
  final MouseCursor cursor;
  final VoidCallback? onEnter;
  const PcHover({super.key, required this.builder, this.cursor = SystemMouseCursors.basic, this.onEnter});

  @override
  State<PcHover> createState() => _PcHoverState();
}

class _PcHoverState extends State<PcHover> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.cursor,
      onEnter: (_) {
        if (!_hover) setState(() => _hover = true);
        widget.onEnter?.call();
      },
      onExit: (_) {
        if (_hover) setState(() => _hover = false);
      },
      child: widget.builder(context, _hover),
    );
  }
}

/// Lightroom-style parameter slider: label on the left, hairline track with a
/// centred zero tick for bipolar tools, numeric read-out on the right.
/// Click sets the value, drag scrubs it, double-click resets to default.
class PcSlider extends StatefulWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final double defaultValue;
  final double step;
  final String Function(double) format;
  final ValueChanged<double> onChanged;
  final VoidCallback? onChangeStart;
  final VoidCallback? onChangeEnd;
  final Color fillColor;
  final Color? swatch;

  const PcSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    this.defaultValue = 0,
    this.step = 1,
    required this.format,
    required this.onChanged,
    this.onChangeStart,
    this.onChangeEnd,
    this.fillColor = PcColors.accent,
    this.swatch,
  });

  @override
  State<PcSlider> createState() => _PcSliderState();
}

class _PcSliderState extends State<PcSlider> {
  bool _dragging = false;
  bool _hover = false;
  bool _focused = false;
  late final TextEditingController _valueCtrl;
  late final FocusNode _valueFocus;
  // The label and the numeric value box (a TextField whose EditableText is by
  // far the heaviest part of a slider) only change when the language, the
  // label, focus or the modified state changes. Caching the built widgets lets
  // slider drags rebuild just the track while the controller updates the text.
  Widget? _labelBox;
  String _labelKey = '';
  Widget? _valueBox;
  bool _valueFocusKey = false;
  bool _valueModifiedKey = false;

  @override
  void initState() {
    super.initState();
    _valueCtrl = TextEditingController(text: widget.format(widget.value));
    _valueFocus = FocusNode(debugLabel: 'PcSlider value');
    _valueFocus.addListener(_onValueFocusChanged);
  }

  @override
  void didUpdateWidget(covariant PcSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focused) {
      final next = widget.format(widget.value);
      if (_valueCtrl.text != next) _valueCtrl.text = next;
    }
  }

  @override
  void dispose() {
    _valueFocus.removeListener(_onValueFocusChanged);
    _valueFocus.dispose();
    _valueCtrl.dispose();
    super.dispose();
  }

  void _onValueFocusChanged() {
    final has = _valueFocus.hasFocus;
    if (has == _focused) return;
    if (has) {
      setState(() => _focused = true);
      _valueCtrl.selection = TextSelection(baseOffset: 0, extentOffset: _valueCtrl.text.length);
    } else {
      _commitTypedValue();
      if (mounted) setState(() => _focused = false);
    }
  }

  /// Applies a number typed into the read-out box (Enter, Tab or clicking
  /// away). Invalid input simply snaps back to the current value.
  void _commitTypedValue() {
    final raw = _valueCtrl.text.trim().replaceAll(',', '.');
    final parsed = double.tryParse(raw);
    if (parsed == null || parsed.isNaN || parsed.isInfinite) {
      _valueCtrl.text = widget.format(widget.value);
      return;
    }
    final next = _snap(parsed);
    if ((next - widget.value).abs() > 1e-9) {
      widget.onChangeStart?.call();
      widget.onChanged(next);
      widget.onChangeEnd?.call();
    }
    _valueCtrl.text = widget.format(next);
  }

  double _snap(double raw) {
    final c = raw.clamp(widget.min, widget.max).toDouble();
    if (widget.step <= 0) return c;
    final r = (c / widget.step).round() * widget.step;
    final clamped = r.clamp(widget.min, widget.max).toDouble();
    return (clamped * 100000).round() / 100000;
  }

  void _applyDx(double dx, double width) {
    const pad = 6.0;
    final usable = math.max(1.0, width - pad * 2);
    final t = ((dx - pad) / usable).clamp(0.0, 1.0);
    final next = _snap(widget.min + t * (widget.max - widget.min));
    if ((next - widget.value).abs() > 1e-9) widget.onChanged(next);
  }

  void _reset() {
    final d = _snap(widget.defaultValue);
    widget.onChangeStart?.call();
    if ((d - widget.value).abs() > 1e-9) widget.onChanged(d);
    widget.onChangeEnd?.call();
  }

  Widget _labelWidget(bool modified) {
    final key = '${widget.label}|${widget.swatch != null ? 1 : 0}|${modified ? 1 : 0}';
    if (_labelBox == null || _labelKey != key) {
      _labelKey = key;
      _labelBox = SizedBox(
        width: widget.swatch != null ? 86 : 94,
        child: Tooltip(
          message: 'Double-click the slider to reset',
          waitDuration: const Duration(milliseconds: 1100),
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: pcLabel.copyWith(
              color: modified ? PcColors.text : PcColors.textDim,
              fontWeight: modified ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      );
    }
    return _labelBox!;
  }

  Widget _valueBoxWidget(bool modified) {
    if (_valueBox == null || _valueFocusKey != _focused || _valueModifiedKey != modified) {
      _valueFocusKey = _focused;
      _valueModifiedKey = modified;
      _valueBox = Container(
        width: 50,
        height: 22,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: PcColors.inset,
          borderRadius: BorderRadius.circular(3),
          border: Border.all(
            color: _focused
                ? PcColors.accent
                : (modified ? const Color(0xFF3B4048) : PcColors.borderSoft),
          ),
        ),
        child: TextField(
          controller: _valueCtrl,
          focusNode: _valueFocus,
          textAlign: TextAlign.center,
          textAlignVertical: TextAlignVertical.center,
          maxLines: 1,
          keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
          textInputAction: TextInputAction.done,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9+\-.,]')),
            LengthLimitingTextInputFormatter(7),
          ],
          onSubmitted: (_) => _valueFocus.unfocus(),
          onTapOutside: (_) => _valueFocus.unfocus(),
          style: pcValue.copyWith(
            color: modified ? PcColors.accentHi : PcColors.muted,
            fontSize: 10.8,
          ),
          cursorColor: PcColors.accent,
          cursorWidth: 1.2,
          decoration: const InputDecoration(
            isDense: true,
            filled: false,
            counterText: '',
            contentPadding: EdgeInsets.zero,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
          ),
        ),
      );
    }
    return _valueBox!;
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.value;
    final modified = (v - widget.defaultValue).abs() > 1e-6;
    final bipolar = widget.min < 0 && widget.max > 0;
    final t = ((v - widget.min) / (widget.max - widget.min)).clamp(0.0, 1.0).toDouble();
    final t0 = bipolar ? ((0 - widget.min) / (widget.max - widget.min)).clamp(0.0, 1.0).toDouble() : 0.0;
    return SizedBox(
      height: 34,
      child: Row(
        children: [
          if (widget.swatch != null)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: widget.swatch, shape: BoxShape.circle),
              ),
            ),
          _labelWidget(modified),
          Expanded(
            child: LayoutBuilder(builder: (context, c) {
              final w = c.maxWidth;
              return MouseRegion(
                cursor: SystemMouseCursors.resizeLeftRight,
                onEnter: (_) => setState(() => _hover = true),
                onExit: (_) => setState(() => _hover = false),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) {
                    setState(() => _dragging = true);
                    widget.onChangeStart?.call();
                    _applyDx(d.localPosition.dx, w);
                    widget.onChangeEnd?.call();
                    setState(() => _dragging = false);
                  },
                  onDoubleTap: _reset,
                  onHorizontalDragStart: (d) {
                    setState(() => _dragging = true);
                    widget.onChangeStart?.call();
                    _applyDx(d.localPosition.dx, w);
                  },
                  onHorizontalDragUpdate: (d) => _applyDx(d.localPosition.dx, w),
                  onHorizontalDragEnd: (_) {
                    setState(() => _dragging = false);
                    widget.onChangeEnd?.call();
                  },
                  onHorizontalDragCancel: () {
                    setState(() => _dragging = false);
                    widget.onChangeEnd?.call();
                  },
                  child: CustomPaint(
                    size: Size(w, 26),
                    painter: _PcSliderPainter(
                      t: t,
                      t0: t0,
                      bipolar: bipolar,
                      fill: widget.fillColor,
                      active: _dragging || _hover,
                      dragging: _dragging,
                    ),
                  ),
                ),
              );
            }),
          ),
          const SizedBox(width: 10),
          _valueBoxWidget(modified),
        ],
      ),
    );
  }
}

class _PcSliderPainter extends CustomPainter {
  final double t, t0;
  final bool bipolar, active, dragging;
  final Color fill;
  const _PcSliderPainter({
    required this.t,
    required this.t0,
    required this.bipolar,
    required this.fill,
    required this.active,
    required this.dragging,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 6.0;
    final w = size.width - pad * 2;
    final cy = size.height / 2;
    final x0 = pad + t0 * w;
    final x = pad + t * w;
    final track = Paint()
      ..color = PcColors.track
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(pad, cy), Offset(size.width - pad, cy), track);
    if (bipolar) {
      canvas.drawLine(Offset(x0, cy - 4.5), Offset(x0, cy + 4.5), Paint()..color = const Color(0xFF555C66)..strokeWidth = 1);
    }
    final fillPaint = Paint()
      ..color = fill.withValues(alpha: active ? 0.98 : 0.86)
      ..strokeWidth = dragging ? 3.4 : 2.6
      ..strokeCap = StrokeCap.round;
    if ((x - x0).abs() > 0.6) {
      canvas.drawLine(Offset(x0, cy), Offset(x, cy), fillPaint);
    } else if (bipolar) {
      // Still show a short anchor at zero when untouched.
      canvas.drawLine(Offset(x0, cy), Offset(x0, cy), fillPaint);
    }
    // Knob with soft shadow.
    if (dragging || active) {
      canvas.drawCircle(Offset(x, cy), dragging ? 9.5 : 8.5, Paint()..color = fill.withValues(alpha: dragging ? 0.26 : 0.14));
    }
    canvas.drawCircle(Offset(x, cy + 0.6), dragging ? 5.8 : 5.0, Paint()..color = Colors.black.withValues(alpha: 0.5)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6));
    canvas.drawCircle(Offset(x, cy), dragging ? 5.4 : 4.6, Paint()..color = dragging ? PcColors.accentHi : const Color(0xFFE7E9EC));
    if (active) {
      canvas.drawCircle(
        Offset(x, cy),
        dragging ? 5.4 : 4.6,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0
          ..color = dragging ? const Color(0xFF14110B) : const Color(0xFF2A2E34),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PcSliderPainter old) =>
      old.t != t || old.t0 != t0 || old.bipolar != bipolar || old.active != active || old.dragging != dragging || old.fill != fill;
}

/// Live RGB + luminance histogram of what is actually rendered on the canvas.
class PcHistogram extends StatelessWidget {
  final HistogramData data;
  final double height;
  const PcHistogram({super.key, required this.data, this.height = 96});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: PcColors.inset,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: PcColors.borderSoft),
      ),
      clipBehavior: Clip.antiAlias,
      child: CustomPaint(painter: _PcHistogramPainter(data), size: Size.infinite),
    );
  }
}

class _PcHistogramPainter extends CustomPainter {
  final HistogramData d;
  const _PcHistogramPainter(this.d);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 4 || h <= 4) return;
    // Graticule.
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.055)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final x = w * i / 4;
      final y = h * i / 4;
      canvas.drawLine(Offset(x, 0), Offset(x, h), grid);
      canvas.drawLine(Offset(0, y), Offset(w, y), grid);
    }
    // Quarter-tone clipping bands.
    final band = Paint()..color = Colors.white.withValues(alpha: 0.03);
    canvas.drawRect(Rect.fromLTWH(0, 0, w * 0.035, h), band);
    canvas.drawRect(Rect.fromLTWH(w * 0.965, 0, w * 0.035, h), band);

    final n = d.luma.length;
    if (n == 0) return;
    final peak = math.max(1, d.peak).toDouble();
    final base = h - 2;
    final amp = h - 12;
    Path pathOf(List<int> vals) {
      final p = Path()..moveTo(0, base);
      for (var i = 0; i < n; i++) {
        final x = i / (n - 1) * w;
        final y = base - (vals[i] / peak).clamp(0.0, 1.0) * amp;
        p.lineTo(x, y);
      }
      p
        ..lineTo(w, base)
        ..close();
      return p;
    }

    // Luminance silhouette.
    final luma = pathOf(d.luma);
    canvas.drawPath(
      luma,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white.withValues(alpha: 0.22), Colors.white.withValues(alpha: 0.05)],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );
    canvas.drawPath(
      luma,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..strokeJoin = StrokeJoin.round
        ..color = Colors.white.withValues(alpha: 0.32),
    );
    // Additive R/G/B traces, like a raw histogram on a light table.
    final channels = [
      (d.r, const Color(0xFFFF6B63)),
      (d.g, const Color(0xFF67E08A)),
      (d.b, const Color(0xFF5EA8FF)),
    ];
    for (final ch in channels) {
      final p = Path()..moveTo(0, base);
      for (var i = 0; i < n; i++) {
        final x = i / (n - 1) * w;
        final y = base - (ch.$1[i] / peak).clamp(0.0, 1.0) * amp;
        p.lineTo(x, y);
      }
      canvas.drawPath(
        p,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.15
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..blendMode = BlendMode.plus
          ..color = ch.$2.withValues(alpha: 0.9),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PcHistogramPainter old) => !identical(old.d, d);
}

/// Preset shapes for the desktop tone-curve panel. Points are normalized
/// (input, output) control points sorted by input.
class PcCurvePreset {
  final String id;
  final String label;
  final List<Offset> points;
  const PcCurvePreset(this.id, this.label, this.points);
}

const List<PcCurvePreset> pcCurvePresets = [
  PcCurvePreset('s-curve', 'S-Curve', [
    Offset(0.0, 0.0),
    Offset(0.25, 0.17),
    Offset(0.5, 0.5),
    Offset(0.75, 0.83),
    Offset(1.0, 1.0),
  ]),
  PcCurvePreset('soft', 'Soft', [
    Offset(0.0, 0.0),
    Offset(0.25, 0.225),
    Offset(0.5, 0.5),
    Offset(0.75, 0.775),
    Offset(1.0, 1.0),
  ]),
  PcCurvePreset('punch', 'Punch', [
    Offset(0.0, 0.0),
    Offset(0.25, 0.12),
    Offset(0.5, 0.47),
    Offset(0.75, 0.88),
    Offset(1.0, 1.0),
  ]),
  PcCurvePreset('matte', 'Matte', [
    Offset(0.0, 0.07),
    Offset(0.25, 0.26),
    Offset(0.5, 0.52),
    Offset(0.75, 0.78),
    Offset(1.0, 0.94),
  ]),
  PcCurvePreset('lift', 'Lift', [
    Offset(0.0, 0.02),
    Offset(0.25, 0.30),
    Offset(0.5, 0.565),
    Offset(0.75, 0.80),
    Offset(1.0, 1.0),
  ]),
  PcCurvePreset('darken', 'Darken', [
    Offset(0.0, 0.0),
    Offset(0.25, 0.19),
    Offset(0.5, 0.43),
    Offset(0.75, 0.67),
    Offset(1.0, 0.98),
  ]),
  PcCurvePreset('linear', 'Linear', identityCurvePoints),
];

/// Desktop tone-curve editor. Drag a point up or down to change its output,
/// drag it sideways to move its input. Click an empty spot in the grid (or
/// double-click it) to add a point (up to [maxPoints]), double-click an
/// existing point to neutralise it, and right-click an interior point to
/// remove it. Hover or drag to read input → output in 0–255 values.
class PcCurveEditor extends StatefulWidget {
  final List<Offset> points;
  final HistogramData? histogram;
  final ValueChanged<List<Offset>> onChanged;
  final VoidCallback onChangeStart;
  final VoidCallback onChangeEnd;

  /// 0 = luma histogram backdrop, 1 = RGB channel overlay, 2 = none.
  final int histogramMode;
  final int maxPoints;

  const PcCurveEditor({
    super.key,
    required this.points,
    required this.onChanged,
    required this.onChangeStart,
    required this.onChangeEnd,
    this.histogram,
    this.histogramMode = 0,
    this.maxPoints = 16,
  });

  @override
  State<PcCurveEditor> createState() => _PcCurveEditorState();
}

class _PcCurveEditorState extends State<PcCurveEditor> {
  static const double _height = 188;
  static const double _minGap = 0.016;

  int? _active;
  Size _size = Size.zero;
  Offset _hoverLocal = const Offset(-1, -1);
  // Hover position lives in a notifier so moving the mouse over the grid only
  // repaints the canvas / readout chip instead of rebuilding the editor.
  final ValueNotifier<Offset> _hoverN = ValueNotifier<Offset>(const Offset(-1, -1));
  int? _hoverHit;
  Offset? _downLocal;
  Offset? _grabOffset;

  // Own double-click tracking on top of tap-upped pointer events. Flutter's
  // DoubleTapGestureRecognizer rejects clicks slower than 300 ms and loses
  // the arena to the parent scroll view in some setups, which made
  // double-clicking the grid feel dead on desktop. A single click on empty
  // grid adds a point immediately; the second click of a double-click that
  // lands on the freshly created point is ignored, and a second click on an
  // existing point neutralises it. Window: 650 ms / 14 px.
  final Stopwatch _clock = Stopwatch()..start();
  static const int _doubleTapMs = 650;
  static const double _doubleTapSlop = 14;
  int? _lastTapIndex;
  int? _lastTapMs;
  Offset _lastTapPos = Offset.zero;
  Offset? _freshPos;
  int? _freshMs;

  int? _hit(Offset local) => _curveHitIndex(widget.points, _size, local);

  double _snap(double v) => (v * 1000).round() / 1000;

  /// Captures the true touchdown position before the drag recogniser reports
  /// its start (which already includes the touch-slop offset). Without this a
  /// drag starting exactly on a point would miss it by the slop distance.
  void _pointerDown(PointerDownEvent e) {
    if (e.buttons != 0 && (e.buttons & kPrimaryButton) == 0) return;
    _downLocal = e.localPosition;
  }

  void _beginDrag(Offset local) {
    final down = _downLocal ?? local;
    final hit = _hit(down);
    Offset? grab;
    if (hit != null && !_size.isEmpty) {
      final p = widget.points[hit];
      grab = down - Offset(p.dx * _size.width, (1 - p.dy.clamp(0.0, 1.0)) * _size.height);
    }
    setState(() {
      _active = hit;
      _grabOffset = grab;
    });
    if (hit != null) widget.onChangeStart();
  }

  void _updateActiveY(Offset local) {
    final i = _active;
    if (i == null || _size.isEmpty || i >= widget.points.length) return;
    // Follow the pointer offset captured on touchdown so the point never jumps
    // when the recogniser only reports start after its slop distance.
    final target = local - (_grabOffset ?? Offset.zero);
    final y = _snap((1 - (target.dy / _size.height)).clamp(0.0, 1.0).toDouble());
    final next = List<Offset>.from(widget.points);
    final p = next[i];
    if ((y - p.dy).abs() < 1e-6) return;
    next[i] = Offset(p.dx, y);
    widget.onChanged(next);
  }

  void _updateActiveX(Offset local) {
    final i = _active;
    if (i == null || _size.isEmpty || i >= widget.points.length) return;
    // Endpoints stay pinned to input 0 and 1; interior points slide between
    // their neighbours so the list always remains sorted by input.
    if (i == 0 || i == widget.points.length - 1) return;
    final pts = widget.points;
    final lo = pts[i - 1].dx + _minGap;
    final hi = pts[i + 1].dx - _minGap;
    if (lo > hi) return;
    final target = local - (_grabOffset ?? Offset.zero);
    final x = _snap((target.dx / _size.width).clamp(lo, hi).toDouble());
    final next = List<Offset>.from(pts);
    final p = next[i];
    if ((x - p.dx).abs() < 1e-6) return;
    next[i] = Offset(x, p.dy);
    widget.onChanged(next);
  }

  void _endDrag() {
    // The losing axis recogniser cancels before the winning drag starts, so a
    // cancel with no active point must not touch the captured touchdown state.
    if (_active == null) return;
    widget.onChangeEnd();
    if (!mounted) return;
    setState(() {
      _active = null;
      _grabOffset = null;
    });
  }

  List<Offset>? _insertPoint(Offset local) {
    final pts = widget.points;
    if (pts.length >= widget.maxPoints || pts.length < 2 || _size.isEmpty) return null;
    final nx = (local.dx / _size.width).clamp(0.0, 1.0).toDouble();
    final ny = (1 - local.dy / _size.height).clamp(0.0, 1.0).toDouble();
    var lo = 0.0, hi = 1.0;
    for (final p in pts) {
      if (p.dx < nx && p.dx > lo) lo = p.dx;
      if (p.dx > nx && p.dx < hi) hi = p.dx;
    }
    if (hi - lo < _minGap * 2) return null;
    final x = _snap(nx.clamp(lo + _minGap, hi - _minGap).toDouble());
    return <Offset>[
      ...pts.where((p) => p.dx < x),
      Offset(x, _snap(ny)),
      ...pts.where((p) => p.dx > x),
    ];
  }

  void _onTapUp(TapUpDetails d) {
    if (_size.isEmpty) return;
    final pos = d.localPosition;
    final now = _clock.elapsedMilliseconds;
    final hit = _hit(pos);
    if (hit != null) {
      final fresh = _freshPos != null &&
          _freshMs != null &&
          now - _freshMs! <= _doubleTapMs &&
          (pos - _freshPos!).distance <= _doubleTapSlop;
      if (fresh) {
        // Second click of a double-click that just created this point: keep
        // the point exactly where the user aimed.
        _freshPos = null;
        _freshMs = null;
        _lastTapIndex = null;
        _lastTapMs = null;
        return;
      }
      _freshPos = null;
      _freshMs = null;
      final repeated = _lastTapIndex == hit &&
          _lastTapMs != null &&
          now - _lastTapMs! <= _doubleTapMs &&
          (pos - _lastTapPos).distance <= _doubleTapSlop;
      if (repeated) {
        _lastTapIndex = null;
        _lastTapMs = null;
        _neutralisePoint(hit);
      } else {
        _lastTapIndex = hit;
        _lastTapMs = now;
        _lastTapPos = pos;
      }
      return;
    }
    // Empty grid: one click adds a point right away (no fragile double-click
    // needed); double-clicking the same spot simply keeps that single point.
    _lastTapIndex = null;
    _lastTapMs = null;
    _freshPos = null;
    _freshMs = null;
    final added = _insertPoint(pos);
    if (added == null) return;
    _freshPos = pos;
    _freshMs = now;
    widget.onChangeStart();
    widget.onChanged(added);
    widget.onChangeEnd();
  }

  void _neutralisePoint(int hit) {
    if (hit < 0 || hit >= widget.points.length) return;
    final next = List<Offset>.from(widget.points);
    final p = next[hit];
    next[hit] = Offset(p.dx, p.dx);
    widget.onChangeStart();
    widget.onChanged(next);
    widget.onChangeEnd();
  }

  void _secondaryTapDown(TapDownDetails d) {
    final hit = _hit(d.localPosition);
    if (hit == null || hit <= 0 || hit >= widget.points.length - 1) return;
    if (widget.points.length <= 2) return;
    widget.onChangeStart();
    final next = List<Offset>.from(widget.points)..removeAt(hit);
    if (_active != null || hit == _active) setState(() => _active = null);
    widget.onChanged(next);
    widget.onChangeEnd();
  }

  Offset? _probeFrom(Offset local) {
    if (_size.isEmpty) return null;
    final act = _active;
    if (act != null && act < widget.points.length) return widget.points[act];
    if (local == const Offset(-1, -1)) return null;
    if (local.dx < 0 || local.dy < 0 || local.dx > _size.width || local.dy > _size.height) {
      return null;
    }
    final hit = _hit(local);
    if (hit != null) return widget.points[hit];
    final x = (local.dx / _size.width).clamp(0.0, 1.0).toDouble();
    return Offset(x, evaluateCurve(widget.points, x).clamp(0.0, 1.0).toDouble());
  }

  String? _readoutFor(Offset local) {
    final probe = _probeFrom(local);
    if (probe == null) return null;
    return '${(probe.dx.clamp(0.0, 1.0) * 255).round()} → ${(probe.dy.clamp(0.0, 1.0) * 255).round()}';
  }

  void _setHover(Offset pos) {
    if (pos == _hoverLocal) return;
    _hoverLocal = pos;
    _hoverN.value = pos;
    final nextHit = _active == null ? _hit(pos) : null;
    if (nextHit != _hoverHit) setState(() => _hoverHit = nextHit);
  }

  @override
  void dispose() {
    _hoverN.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      _size = Size(c.maxWidth, _height);
      final hoverHit = _active == null && _hoverLocal != const Offset(-1, -1) ? _hit(_hoverLocal) : null;
      _hoverHit = hoverHit;
      return MouseRegion(
        cursor: _active != null
            ? SystemMouseCursors.grabbing
            : (hoverHit != null ? SystemMouseCursors.grab : SystemMouseCursors.precise),
        onHover: (e) => _setHover(e.localPosition),
        onExit: (_) => _setHover(const Offset(-1, -1)),
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _pointerDown,
          child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Vertical drag (not pan): the curve moves points up/down, and the
          // child recogniser then wins the arena against the scrolling develop
          // panel so dragging a point never scrolls the panel. Horizontal drag
          // adjusts the point's input for interior points.
          onVerticalDragStart: (d) {
            _beginDrag(d.localPosition);
            _updateActiveY(d.localPosition);
          },
          onVerticalDragUpdate: (d) => _updateActiveY(d.localPosition),
          onVerticalDragEnd: (_) => _endDrag(),
          onVerticalDragCancel: _endDrag,
          onHorizontalDragStart: (d) {
            _beginDrag(d.localPosition);
            _updateActiveX(d.localPosition);
          },
          onHorizontalDragUpdate: (d) => _updateActiveX(d.localPosition),
          onHorizontalDragEnd: (_) => _endDrag(),
          onHorizontalDragCancel: _endDrag,
          onTapUp: _onTapUp,
          onSecondaryTapDown: _secondaryTapDown,
          child: Container(
            width: c.maxWidth,
            height: _height,
            decoration: BoxDecoration(
              color: PcColors.inset,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: PcColors.borderSoft),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: _PcCurvePainter(
                    points: widget.points,
                    hist: widget.histogram,
                    histMode: widget.histogramMode,
                    active: _active,
                    hoverLocal: _hoverN,
                  ),
                ),
                Positioned(
                  left: 7,
                  top: 6,
                  child: IgnorePointer(
                    child: ValueListenableBuilder<Offset>(
                      valueListenable: _hoverN,
                      builder: (context, hoverLocal, _) {
                        final readout = _readoutFor(hoverLocal);
                        return AnimatedOpacity(
                          opacity: readout == null ? 0 : 1,
                          duration: const Duration(milliseconds: 90),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: const Color(0xD915181B),
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(
                                color: _active != null ? PcColors.accent.withValues(alpha: 0.6) : PcColors.borderSoft,
                              ),
                            ),
                            child: Text(
                              readout ?? '0 → 0',
                              style: pcValue.copyWith(
                                fontSize: 9.2,
                                color: _active != null ? PcColors.accentHi : PcColors.textDim,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
          ),
        ),
      );
    });
  }
}

int? _curveHitIndex(List<Offset> points, Size size, Offset local) {
  if (size.isEmpty) return null;
  final w = size.width, h = size.height;
  int? best;
  var bestD = 17.0;
  for (var i = 0; i < points.length; i++) {
    final p = points[i];
    final d = (Offset(p.dx * w, (1 - p.dy.clamp(0.0, 1.0)) * h) - local).distance;
    if (d < bestD) {
      bestD = d;
      best = i;
    }
  }
  return best;
}

class _PcCurvePainter extends CustomPainter {
  final List<Offset> points;
  final HistogramData? hist;
  final int histMode;
  final int? active;
  final ValueListenable<Offset> hoverLocal;

  _PcCurvePainter({
    required this.points,
    this.hist,
    this.histMode = 0,
    this.active,
    required this.hoverLocal,
  }) : super(repaint: hoverLocal);

  void _drawHist(Canvas canvas, Size size, List<int> bins, Color color, {bool additive = false}) {
    final w = size.width, h = size.height;
    if (bins.length < 2) return;
    final peak = math.max(1, hist?.peak ?? 1).toDouble();
    final n = bins.length;
    final p = Path()..moveTo(0, h);
    for (var i = 0; i < n; i++) {
      p.lineTo(i / (n - 1) * w, h - (bins[i] / peak).clamp(0.0, 1.0) * (h - 8));
    }
    p
      ..lineTo(w, h)
      ..close();
    final paint = Paint()..color = color;
    if (additive) paint.blendMode = BlendMode.plus;
    canvas.drawPath(p, paint);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // Histogram backdrop (luma or RGB channels), anchored to the bottom.
    final hd = hist;
    if (hd != null && histMode != 2) {
      if (histMode == 1 && hd.r.length > 1 && hd.g.length > 1 && hd.b.length > 1) {
        _drawHist(canvas, size, hd.r, const Color(0x40FF5B5B), additive: true);
        _drawHist(canvas, size, hd.g, const Color(0x4057D68A), additive: true);
        _drawHist(canvas, size, hd.b, const Color(0x405B9BFF), additive: true);
      } else if (hd.luma.length > 1) {
        _drawHist(canvas, size, hd.luma, Colors.white.withValues(alpha: 0.065));
      }
    }
    // Quarter grid.
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.065)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      canvas.drawLine(Offset(w * i / 4, 0), Offset(w * i / 4, h), grid);
      canvas.drawLine(Offset(0, h * i / 4), Offset(w, h * i / 4), grid);
    }
    // Neutral diagonal (dashed).
    final diag = Paint()
      ..color = Colors.white.withValues(alpha: 0.22)
      ..strokeWidth = 1;
    const dash = 5.0, gap = 4.0;
    final diagLen = math.sqrt(w * w + h * h);
    final ux = w / diagLen, uy = -h / diagLen;
    var pos = 0.0;
    while (pos < diagLen) {
      final a = Offset(pos * ux, h + pos * uy);
      final b = Offset(math.min(pos + dash, diagLen) * ux, h + math.min(pos + dash, diagLen) * uy);
      canvas.drawLine(a, b, diag);
      pos += dash + gap;
    }
    // Curve sampled through evaluateCurve for a smooth, monotone-safe spline.
    final curve = Path();
    const steps = 72;
    for (var i = 0; i <= steps; i++) {
      final x = i / steps;
      final y = evaluateCurve(points, x).clamp(0.0, 1.0).toDouble();
      final px = x * w, py = (1 - y) * h;
      if (i == 0) {
        curve.moveTo(px, py);
      } else {
        curve.lineTo(px, py);
      }
    }
    final fill = Path.from(curve)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [PcColors.accent.withValues(alpha: 0.10), PcColors.accent.withValues(alpha: 0.0)],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );
    canvas.drawPath(
      curve,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFEDEFF2),
    );
    // Control points.
    final hover = active == null ? _curveHitIndex(points, size, hoverLocal.value) : null;
    final act = active ?? hover;
    if (act != null && act < points.length) {
      final x = points[act].dx * w;
      final y = (1 - points[act].dy.clamp(0.0, 1.0)) * h;
      canvas.drawLine(Offset(x, 0), Offset(x, h), Paint()..color = Colors.white.withValues(alpha: 0.12)..strokeWidth = 1);
      canvas.drawLine(Offset(0, y), Offset(w, y), Paint()..color = Colors.white.withValues(alpha: 0.08)..strokeWidth = 1);
    }
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final c = Offset(p.dx * w, (1 - p.dy.clamp(0.0, 1.0)) * h);
      final isActive = active == i;
      final isHover = active == null && hover == i;
      final r = isActive ? 5.2 : (isHover ? 4.8 : 4.0);
      canvas.drawCircle(c, r + 1.5, Paint()..color = Colors.black.withValues(alpha: 0.55));
      canvas.drawCircle(c, r, Paint()..color = isActive ? PcColors.accent : (isHover ? PcColors.accentHi : const Color(0xFFE9EBEE)));
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = isActive ? const Color(0xFF15120C) : const Color(0xFF1B1E22),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PcCurvePainter old) =>
      old.points != points ||
      !identical(old.hist, hist) ||
      old.histMode != histMode ||
      old.active != active ||
      old.hoverLocal != hoverLocal;
}

/// Collapsible Lightroom-style develop panel section.
class PcSection extends StatelessWidget {
  final String title;
  final bool expanded;
  final ValueChanged<bool> onToggle;
  final VoidCallback? onReset;
  final bool modified;
  final Widget child;

  const PcSection({
    super.key,
    required this.title,
    required this.expanded,
    required this.onToggle,
    required this.child,
    this.onReset,
    this.modified = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: PcColors.borderSoft)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PcHover(
            cursor: SystemMouseCursors.click,
            builder: (context, hover) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onToggle(!expanded),
              child: Container(
                height: 32,
                color: hover ? Colors.white.withValues(alpha: 0.025) : Colors.transparent,
                padding: const EdgeInsets.only(left: 8, right: 6),
                child: Row(
                  children: [
                    AnimatedRotation(
                      turns: expanded ? 0 : -0.25,
                      duration: const Duration(milliseconds: 130),
                      child: Icon(Icons.expand_more_rounded, size: 17, color: expanded ? PcColors.textDim : PcColors.muted),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      title.toUpperCase(),
                      style: pcOverline.copyWith(
                        fontSize: 10.2,
                        letterSpacing: 1.35,
                        color: expanded ? PcColors.textDim : PcColors.muted,
                      ),
                    ),
                    if (modified) ...[
                      const SizedBox(width: 7),
                      Container(width: 4.5, height: 4.5, decoration: const BoxDecoration(color: PcColors.accent, shape: BoxShape.circle)),
                    ],
                    const Spacer(),
                    if (onReset != null)
                      Tooltip(
                        message: 'Reset ${title.toLowerCase()}',
                        child: PcHover(
                          cursor: SystemMouseCursors.click,
                          builder: (context, hover) => GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: modified ? onReset : null,
                            child: SizedBox(
                              width: 24,
                              height: 24,
                              child: Icon(
                                Icons.restart_alt_rounded,
                                size: 14,
                                color: modified ? (hover ? PcColors.accentHi : PcColors.accent) : PcColors.faint,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 150),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
                    child: child,
                  )
                : const SizedBox(width: double.infinity, height: 0),
          ),
        ],
      ),
    );
  }
}

/// Compact segmented control used for sub-tabs (Hue / Saturation / Luminance)
/// and dialog option groups (JPEG / PNG, size choices).
class PcSegmented<T> extends StatelessWidget {
  final List<T> options;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onSelected;
  final bool dense;
  const PcSegmented({
    super.key,
    required this.options,
    required this.selected,
    required this.labelOf,
    required this.onSelected,
    this.dense = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: dense ? 26 : 28,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: PcColors.inset,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: PcColors.borderSoft),
      ),
      child: Row(
        children: [
          for (final o in options)
            Expanded(
              child: PcHover(
                cursor: SystemMouseCursors.click,
                builder: (context, hover) {
                  final sel = o == selected;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelected(o),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 110),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: sel ? const Color(0xFF2E3238) : (hover ? Colors.white.withValues(alpha: 0.035) : Colors.transparent),
                        borderRadius: BorderRadius.circular(3),
                        border: sel ? Border.all(color: PcColors.accent.withValues(alpha: 0.55), width: 0.8) : null,
                      ),
                      child: Text(
                        labelOf(o),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: dense ? 10.8 : 11.5,
                          fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                          color: sel ? PcColors.accentHi : (hover ? PcColors.text : PcColors.textDim),
                          height: 1.1,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}
