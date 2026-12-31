import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'pc_settings.dart';
import 'pc_theme.dart';
import 'pc_widgets.dart';

/// Default playback time of one captured Live Photo motion frame.
const int kPcLiveDefaultDurationMs = 160;
const int kPcLiveMinDurationMs = 40;
const int kPcLiveMaxDurationMs = 800;

/// One frame of a Live Photo timeline: [source] indexes the photo's original
/// motion frames, [durationMs] is how long it stays on screen and [enabled]
/// marks whether it survived trimming.
class PcLiveFrame {
  final int source;
  final int durationMs;
  final bool enabled;

  const PcLiveFrame({
    required this.source,
    this.durationMs = kPcLiveDefaultDurationMs,
    this.enabled = true,
  });

  PcLiveFrame copyWith({int? source, int? durationMs, bool? enabled}) => PcLiveFrame(
        source: source ?? this.source,
        durationMs: durationMs ?? this.durationMs,
        enabled: enabled ?? this.enabled,
      );
}

/// Non-destructive timeline of a Live Photo: frame order, trim (which frames
/// are included), per-frame duration and the cover (key) frame. It never
/// touches the captured JPEG frames themselves and round-trips through the
/// project draft JSON.
class PcLiveTimeline {
  final List<PcLiveFrame> frames;
  final int keySource;

  const PcLiveTimeline({required this.frames, required this.keySource});

  factory PcLiveTimeline.initial(int frameCount) {
    final n = frameCount < 0 ? 0 : frameCount;
    return PcLiveTimeline(
      frames: List<PcLiveFrame>.unmodifiable([
        for (var i = 0; i < n; i++) PcLiveFrame(source: i),
      ]),
      keySource: n ~/ 2,
    );
  }

  /// Restores a timeline saved with a draft. When [frameCount] is known every
  /// captured frame stays reachable (missing/removed ones are appended in
  /// original order); a corrupt or empty payload falls back to the default.
  factory PcLiveTimeline.fromJson(Object? raw, {int? frameCount}) {
    if (raw is! Map) return PcLiveTimeline.initial(frameCount ?? 0);
    final listRaw = raw['frames'];
    final keyRaw = (raw['key'] as num?)?.toInt();
    final parsed = <PcLiveFrame>[];
    final seen = <int>{};
    if (listRaw is List) {
      for (final e in listRaw) {
        int? s;
        int? d;
        bool? en;
        if (e is Map) {
          s = (e['s'] as num?)?.toInt();
          d = (e['d'] as num?)?.toInt();
          final ev = e['e'];
          if (ev is bool) en = ev;
          if (ev is num) en = ev != 0;
        } else if (e is List && e.isNotEmpty) {
          s = (e[0] as num?)?.toInt();
          d = e.length > 1 ? (e[1] as num?)?.toInt() : null;
          if (e.length > 2) en = e[2] == true || e[2] == 1;
        }
        if (s == null || s < 0) continue;
        if (frameCount != null && s >= frameCount) continue;
        if (!seen.add(s)) continue;
        parsed.add(PcLiveFrame(
          source: s,
          durationMs: (d ?? kPcLiveDefaultDurationMs).clamp(kPcLiveMinDurationMs, kPcLiveMaxDurationMs),
          enabled: en ?? true,
        ));
      }
    }
    var total = frameCount ?? 0;
    if (frameCount == null) {
      for (final f in parsed) {
        if (f.source + 1 > total) total = f.source + 1;
      }
    }
    if (total <= 0) return PcLiveTimeline.initial(0);
    for (var i = 0; i < total; i++) {
      if (!seen.contains(i)) parsed.add(PcLiveFrame(source: i));
    }
    var key = keyRaw ?? total ~/ 2;
    if (key < 0 || key >= total) key = total ~/ 2;
    final out = PcLiveTimeline(frames: List<PcLiveFrame>.unmodifiable(parsed), keySource: key);
    if (out.activeCount == 0) return PcLiveTimeline.initial(total);
    return out;
  }

  List<PcLiveFrame> get activeFrames {
    final out = <PcLiveFrame>[];
    for (final f in frames) {
      if (f.enabled) out.add(f);
    }
    return out;
  }

  int get activeCount {
    var n = 0;
    for (final f in frames) {
      if (f.enabled) n++;
    }
    return n;
  }

  int get totalMs {
    var ms = 0;
    for (final f in frames) {
      if (f.enabled) ms += f.durationMs;
    }
    return ms;
  }

  /// Cover frame actually used for playback: the chosen key frame when it is
  /// still included, otherwise the first included frame.
  int get keyEffective {
    final k = frameOf(keySource);
    if (k != null && k.enabled) return keySource;
    for (final f in frames) {
      if (f.enabled) return f.source;
    }
    return frames.isEmpty ? -1 : frames.first.source;
  }

  /// Included frames in playback order, starting at the cover frame and
  /// wrapping around once (used by preview playback and animated GIF export).
  List<PcLiveFrame> get playbackOrder {
    final act = activeFrames;
    if (act.isEmpty) return const <PcLiveFrame>[];
    final i = act.indexWhere((f) => f.source == keyEffective);
    if (i <= 0) return act;
    return [...act.sublist(i), ...act.sublist(0, i)];
  }

  PcLiveFrame? frameOf(int source) {
    for (final f in frames) {
      if (f.source == source) return f;
    }
    return null;
  }

  int indexOfSource(int source) {
    for (var i = 0; i < frames.length; i++) {
      if (frames[i].source == source) return i;
    }
    return -1;
  }

  bool get isDefault {
    final n = frames.length;
    if (n == 0) return true;
    if (keySource != n ~/ 2) return false;
    for (var i = 0; i < n; i++) {
      final f = frames[i];
      if (f.source != i || f.durationMs != kPcLiveDefaultDurationMs || !f.enabled) return false;
    }
    return true;
  }

  /// Short deterministic fingerprint used by the workspace memoisation.
  String get signature {
    final b = StringBuffer('$keySource|');
    for (final f in frames) {
      b.write('${f.source}:${f.durationMs}:${f.enabled ? 1 : 0},');
    }
    return b.toString();
  }

  Map<String, dynamic> toJson() => {
        'key': keySource,
        'frames': [
          for (final f in frames) [f.source, f.durationMs, f.enabled ? 1 : 0],
        ],
      };

  PcLiveTimeline _copy(List<PcLiveFrame> next, {int? key}) =>
      PcLiveTimeline(frames: List<PcLiveFrame>.unmodifiable(next), keySource: key ?? keySource);

  /// Includes or trims a frame. The last included frame can never be trimmed.
  PcLiveTimeline setEnabled(int source, bool enabled) {
    final i = indexOfSource(source);
    if (i < 0) return this;
    if (frames[i].enabled == enabled) return this;
    if (!enabled && activeCount <= 1) return this;
    final next = [...frames];
    next[i] = next[i].copyWith(enabled: enabled);
    return _copy(next);
  }

  PcLiveTimeline setDuration(int source, int ms) {
    final i = indexOfSource(source);
    if (i < 0) return this;
    final d = ms.clamp(kPcLiveMinDurationMs, kPcLiveMaxDurationMs);
    if (frames[i].durationMs == d) return this;
    final next = [...frames];
    next[i] = next[i].copyWith(durationMs: d);
    return _copy(next);
  }

  PcLiveTimeline move(int source, int delta) {
    final i = indexOfSource(source);
    final j = i + delta;
    if (i < 0 || delta == 0 || j < 0 || j >= frames.length) return this;
    final next = [...frames];
    final f = next.removeAt(i);
    next.insert(j, f);
    return _copy(next);
  }

  PcLiveTimeline setKey(int source) {
    if (indexOfSource(source) < 0 || keySource == source) return this;
    return _copy(frames, key: source);
  }

  PcLiveTimeline reset() => PcLiveTimeline.initial(frames.length);
}

/// The Live Photo timeline editor shown inside the develop panel (desktop)
/// and in the dedicated touch panel on phones. Purely presentational: the
/// workspace owns playback and mutation of the [timeline].
class PcLiveTimelinePanel extends StatelessWidget {
  final List<Uint8List> frames;
  final PcLiveTimeline timeline;
  final int selectedSource;
  final bool playing;

  /// True while the canvas shows the original still instead of a motion frame.
  final bool showingStill;
  final ValueChanged<int> onSelect;
  final VoidCallback onTogglePlay;
  final VoidCallback onShowStill;
  final ValueChanged<int> onToggleEnabled;
  final void Function(int source, int delta) onMove;
  final void Function(int source, int durationMs) onDuration;
  final ValueChanged<int> onSetKey;
  final VoidCallback onReset;

  const PcLiveTimelinePanel({
    super.key,
    required this.frames,
    required this.timeline,
    required this.selectedSource,
    required this.playing,
    this.showingStill = false,
    required this.onSelect,
    required this.onTogglePlay,
    required this.onShowStill,
    required this.onToggleEnabled,
    required this.onMove,
    required this.onDuration,
    required this.onSetKey,
    required this.onReset,
  });

  int get _selected {
    final t = timeline.frameOf(selectedSource) ?? timeline.frameOf(timeline.keyEffective);
    return t?.source ?? 0;
  }

  int get _selectedIndex {
    final i = timeline.indexOfSource(_selected);
    return i < 0 ? 0 : i;
  }

  int _positionMs(List<PcLiveFrame> order) {
    if (order.isEmpty) return 0;
    var acc = 0;
    for (final f in order) {
      if (f.source == _selected) return acc.clamp(0, math.max(0, timeline.totalMs - 1));
      acc += f.durationMs;
    }
    final total = timeline.totalMs;
    final idx = timeline.indexOfSource(_selected);
    if (idx < 0 || timeline.frames.isEmpty) return 0;
    return (total * idx / timeline.frames.length).round().clamp(0, math.max(0, total - 1));
  }

  void _scrubTo(double value, List<PcLiveFrame> order) {
    if (order.isEmpty) return;
    final total = timeline.totalMs;
    if (total <= 0) return;
    final target = value.round().clamp(0, total - 1);
    var acc = 0;
    for (var i = 0; i < order.length; i++) {
      final f = order[i];
      if (target < acc + f.durationMs || i == order.length - 1) {
        onSelect(f.source);
        return;
      }
      acc += f.durationMs;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (frames.isEmpty) return const SizedBox.shrink();
    final order = timeline.playbackOrder;
    final total = timeline.totalMs;
    final pos = _positionMs(order);
    final sel = _selected;
    final selFrame = timeline.frameOf(sel);
    final selIdx = _selectedIndex;
    final isKey = sel == timeline.keySource;
    final enabled = selFrame?.enabled ?? true;
    final durationMs = selFrame?.durationMs ?? kPcLiveDefaultDurationMs;
    final keySource = timeline.keySource;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Frame strip -----------------------------------------------------
        SizedBox(
          height: 76,
          child: SingleChildScrollView(
            key: const ValueKey<String>('pc-live-strip'),
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < timeline.frames.length; i++)
                  _frameTile(i, timeline.frames[i], keySource),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        // Transport row ---------------------------------------------------
        Row(
          children: [
            _LiveActionButton(
              key: const ValueKey<String>('pc-live-play'),
              icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              label: playing ? pcT('Pause') : pcT('Play'),
              primary: true,
              onTap: onTogglePlay,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${(pos / 1000).toStringAsFixed(2)} / ${(total / 1000).toStringAsFixed(2)} s',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: PcColors.textDim,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            _LiveActionButton(
              key: const ValueKey<String>('pc-live-reset'),
              icon: Icons.restart_alt_rounded,
              label: pcT('Reset'),
              onTap: timeline.isDefault ? null : onReset,
            ),
          ],
        ),
        const SizedBox(height: 4),
        PcSlider(
          key: const ValueKey<String>('pc-live-scrub'),
          label: pcT('Scrub'),
          value: pos.toDouble(),
          min: 0,
          max: math.max(1, total).toDouble(),
          defaultValue: 0,
          step: 1,
          format: (v) => '${(v / 1000).toStringAsFixed(2)} s',
          onChangeStart: () {},
          onChanged: (v) => _scrubTo(v, order),
        ),
        const SizedBox(height: 4),
        // Selected frame --------------------------------------------------
        Row(
          children: [
            Text(
              '${pcT('Frame')} ${selIdx + 1} / ${timeline.frames.length}',
              style: const TextStyle(fontSize: 10.6, fontWeight: FontWeight.w700, color: PcColors.text),
            ),
            const SizedBox(width: 6),
            if (isKey)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: PcColors.accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(3),
                  border: Border.all(color: PcColors.accent.withValues(alpha: 0.5), width: 0.7),
                ),
                child: Text(
                  pcT('Cover').toUpperCase(),
                  style: const TextStyle(fontSize: 7.8, fontWeight: FontWeight.w900, letterSpacing: 0.6, color: PcColors.accentHi),
                ),
              ),
            const Spacer(),
            Text(
              '${(durationMs / 1000).toStringAsFixed(2)} s',
              style: const TextStyle(
                fontSize: 10.2,
                fontWeight: FontWeight.w700,
                color: PcColors.textDim,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            _LivePill(
              key: const ValueKey<String>('pc-live-still'),
              icon: Icons.photo_outlined,
              label: pcT('Still image'),
              active: showingStill,
              onTap: showingStill ? null : onShowStill,
            ),
            _LivePill(
              key: const ValueKey<String>('pc-live-toggle-enabled'),
              icon: enabled ? Icons.visibility_rounded : Icons.visibility_off_rounded,
              label: enabled ? pcT('Included') : pcT('Trimmed'),
              active: enabled,
              onTap: () => onToggleEnabled(sel),
            ),
            _LivePill(
              key: const ValueKey<String>('pc-live-cover'),
              icon: Icons.star_rounded,
              label: isKey ? pcT('Cover') : pcT('Set cover'),
              active: isKey,
              onTap: isKey ? null : () => onSetKey(sel),
            ),
            _LivePill(
              key: const ValueKey<String>('pc-live-move-left'),
              icon: Icons.chevron_left_rounded,
              label: pcT('Move left'),
              onTap: selIdx > 0 ? () => onMove(sel, -1) : null,
            ),
            _LivePill(
              key: const ValueKey<String>('pc-live-move-right'),
              icon: Icons.chevron_right_rounded,
              label: pcT('Move right'),
              onTap: selIdx < timeline.frames.length - 1 ? () => onMove(sel, 1) : null,
            ),
          ],
        ),
        const SizedBox(height: 4),
        PcSlider(
          key: const ValueKey<String>('pc-live-duration'),
          label: pcT('Frame duration'),
          value: durationMs.toDouble(),
          min: kPcLiveMinDurationMs.toDouble(),
          max: kPcLiveMaxDurationMs.toDouble(),
          defaultValue: kPcLiveDefaultDurationMs.toDouble(),
          step: 10,
          format: (v) => '${v.round()} ms',
          onChangeStart: () {},
          onChanged: (v) => onDuration(sel, v.round()),
        ),
        const SizedBox(height: 2),
        Text(
          '${timeline.activeCount} / ${timeline.frames.length} ${pcT('frames included')} · ${(total / 1000).toStringAsFixed(2)} s',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 9.8, height: 1.35, color: PcColors.muted),
        ),
        const SizedBox(height: 4),
        Text(
          pcT('Trim, reorder and set how long each frame plays. Export → GIF saves the edited motion.'),
          style: const TextStyle(fontSize: 9.6, height: 1.4, color: PcColors.faint),
        ),
      ],
    );
  }

  Widget _frameTile(int index, PcLiveFrame f, int keySource) {
    final selected = f.source == _selected;
    final isKey = f.source == keySource;
    final img = f.source >= 0 && f.source < frames.length ? frames[f.source] : null;
    final borderColor = selected
        ? PcColors.accent
        : (isKey ? PcColors.red.withValues(alpha: 0.75) : PcColors.borderSoft);
    return GestureDetector(
      key: ValueKey<String>('pc-live-frame-${f.source}'),
      behavior: HitTestBehavior.opaque,
      onTap: () => onSelect(f.source),
      child: Container(
        width: 58,
        margin: EdgeInsets.only(right: index == timeline.frames.length - 1 ? 0 : 6),
        decoration: BoxDecoration(
          color: PcColors.inset,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: borderColor, width: selected ? 1.6 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (img != null)
                    Opacity(
                      opacity: f.enabled ? 1 : 0.3,
                      child: Image.memory(
                        img,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        cacheWidth: 120,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (context, error, stack) => const ColoredBox(
                          color: PcColors.inset,
                          child: Icon(Icons.broken_image_outlined, size: 14, color: PcColors.faint),
                        ),
                      ),
                    ),
                  Positioned(
                    left: 3,
                    top: 2,
                    child: Text(
                      '${index + 1}',
                      style: const TextStyle(
                        fontSize: 8.6,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        shadows: [Shadow(color: Colors.black, blurRadius: 3)],
                      ),
                    ),
                  ),
                  if (isKey)
                    const Positioned(
                      right: 2,
                      top: 2,
                      child: Icon(Icons.star_rounded, size: 11, color: PcColors.accent),
                    ),
                  if (!f.enabled)
                    const Positioned(
                      right: 2,
                      bottom: 2,
                      child: Icon(Icons.visibility_off_rounded, size: 10, color: Colors.white70),
                    ),
                ],
              ),
            ),
            Container(
              height: 15,
              alignment: Alignment.center,
              color: selected ? PcColors.accent.withValues(alpha: 0.16) : PcColors.panelAlt,
              child: Text(
                '${(f.durationMs / 1000).toStringAsFixed(2)}s',
                style: TextStyle(
                  fontSize: 8.2,
                  fontWeight: FontWeight.w700,
                  color: f.enabled ? PcColors.textDim : PcColors.faint,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool primary;

  const _LiveActionButton({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.primary = false,
  });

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
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(
              color: primary
                  ? (hover ? PcColors.accentHi : PcColors.accent)
                  : (hover && enabled ? Colors.white.withValues(alpha: 0.06) : PcColors.inset),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: primary ? PcColors.accent : PcColors.borderSoft),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: primary ? PcColors.accentInk : PcColors.textDim),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10.4,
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

class _LivePill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;

  const _LivePill({
    super.key,
    required this.icon,
    required this.label,
    this.active = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return PcHover(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      builder: (context, hover) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Opacity(
          opacity: enabled ? 1 : 0.4,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
            decoration: BoxDecoration(
              color: active
                  ? PcColors.accent.withValues(alpha: 0.18)
                  : (hover && enabled ? Colors.white.withValues(alpha: 0.05) : PcColors.inset),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: active ? PcColors.accent : PcColors.borderSoft),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 12, color: active ? PcColors.accentHi : PcColors.muted),
                const SizedBox(width: 3),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 9.6,
                    fontWeight: FontWeight.w700,
                    color: active ? PcColors.accentHi : PcColors.textDim,
                    height: 1.1,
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
