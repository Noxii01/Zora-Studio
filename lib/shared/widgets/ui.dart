import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/services/export_service.dart';
import '../../core/theme/app_theme.dart';

void showToast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(
    content: Text(message),
    duration: const Duration(milliseconds: 2200),
  ));
}

/// Elevated rounded card used for every grouped control section.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final Color? borderColor;
  final VoidCallback? onTap;
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.color,
    this.borderColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final content = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor ?? AppColors.border),
      ),
      child: child,
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: content,
      ),
    );
  }
}

/// Titled section card.
class SectionCard extends StatelessWidget {
  final String? title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? accent;
  const SectionCard({
    super.key,
    this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final a = accent ?? AppColors.amber;
    return AppCard(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: a),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title!,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.1)),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(subtitle!,
                              style: const TextStyle(fontSize: 11.5, color: AppColors.muted)),
                        ),
                    ],
                  ),
                ),
                if (trailing != null) trailing!,
              ],
            ),
            const SizedBox(height: 12),
          ],
          child,
        ],
      ),
    );
  }
}

/// Labelled slider with value readout and optional reset.
class ParamSlider extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;
  final int? divisions;
  final String? valueText;
  final Color? accent;
  final IconData? icon;
  final VoidCallback? onReset;
  final EdgeInsetsGeometry padding;
  const ParamSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.divisions,
    this.valueText,
    this.accent,
    this.icon,
    this.onReset,
    this.padding = const EdgeInsets.symmetric(vertical: 3),
  });

  @override
  Widget build(BuildContext context) {
    final a = accent ?? AppColors.amber;
    final theme = Theme.of(context);
    final txt = valueText ?? value.toStringAsFixed(0);
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: AppColors.muted),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(label,
                    style: const TextStyle(fontSize: 12.5, color: AppColors.text, fontWeight: FontWeight.w500)),
              ),
              if (onReset != null)
                GestureDetector(
                  onTap: onReset,
                  child: const Padding(
                    padding: EdgeInsets.only(right: 6),
                    child: Icon(Icons.restart_alt, size: 15, color: AppColors.muted),
                  ),
                ),
              Container(
                constraints: const BoxConstraints(minWidth: 46),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.cardAlt,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  txt,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 11.5, fontWeight: FontWeight.w700, color: a, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
            ],
          ),
          SliderTheme(
            data: theme.sliderTheme.copyWith(
              activeTrackColor: a,
              thumbColor: a,
              overlayColor: a.withValues(alpha: 0.14),
              inactiveTrackColor: AppColors.border,
            ),
            child: Slider(
              value: value.clamp(min, max).toDouble(),
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}

/// Horizontal pill selector.
class SegPills<T> extends StatelessWidget {
  final List<T> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final String Function(T)? labelOf;
  final Color? accent;
  final bool expanded;
  final double fontSize;
  const SegPills({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.labelOf,
    this.accent,
    this.expanded = false,
    this.fontSize = 12,
  });

  @override
  Widget build(BuildContext context) {
    final a = accent ?? AppColors.amber;
    final pills = options.map((o) {
      final sel = o == selected;
      return Padding(
        padding: const EdgeInsets.only(right: 6, bottom: 6),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => onSelected(o),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: sel ? a.withValues(alpha: 0.16) : AppColors.cardAlt,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: sel ? a : AppColors.border, width: sel ? 1.3 : 1),
              ),
              child: Text(
                (labelOf ?? (o) => '$o')(o),
                style: TextStyle(
                  fontSize: fontSize,
                  fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                  color: sel ? a : AppColors.muted,
                ),
              ),
            ),
          ),
        ),
      );
    }).toList();
    if (expanded) {
      return Wrap(children: pills);
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: pills),
    );
  }
}

/// Compact metric tile.
class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final String? sub;
  final Color? accent;
  final IconData? icon;
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.sub,
    this.accent,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final a = accent ?? AppColors.amber;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.cardAlt,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 12, color: a),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: Text(label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 9.5, letterSpacing: 0.7, color: AppColors.muted, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(value,
              style: TextStyle(
                  fontSize: 18,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  color: a,
                  fontFeatures: const [FontFeature.tabularFigures()])),
          if (sub != null)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(sub!,
                  style: const TextStyle(fontSize: 10.5, color: AppColors.muted, height: 1.25)),
            ),
        ],
      ),
    );
  }
}

/// Responsive 2-column (or N-column) grid of stat tiles / widgets.
class StatGrid extends StatelessWidget {
  final List<Widget> children;
  final int columns;
  final double spacing;
  const StatGrid({super.key, required this.children, this.columns = 2, this.spacing = 8});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final cols = columns;
      final w = (constraints.maxWidth - spacing * (cols - 1)) / cols;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [for (final c in children) SizedBox(width: w, child: c)],
      );
    });
  }
}

class InfoBanner extends StatelessWidget {
  final String text;
  final IconData icon;
  final Color color;
  const InfoBanner(this.text, {super.key, this.icon = Icons.info_outline, this.color = AppColors.cyan});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: TextStyle(fontSize: 11.5, color: color.withValues(alpha: 0.95), height: 1.4)),
          ),
        ],
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color? color;
  final bool small;
  const PrimaryButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.color,
    this.small = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.amber;
    final enabled = onPressed != null;
    final fg = c == AppColors.amber || c == AppColors.cyan || c == AppColors.green
        ? const Color(0xFF0A0C10)
        : Colors.white;
    return LayoutBuilder(builder: (context, constraints) {
      // Stretch across columns, but shrink-wrap when placed directly inside a
      // Row (which hands its non-flex children unbounded width).
      final stretch = !small && constraints.hasBoundedWidth;
      return Opacity(
        opacity: enabled ? 1 : 0.45,
        child: Material(
          color: c,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onPressed,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: small ? 12 : 16, vertical: small ? 9 : 13),
              child: Row(
                mainAxisSize: stretch ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: small ? 15 : 17, color: fg),
                    const SizedBox(width: 7),
                  ],
                  Flexible(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: small ? 12 : 13.5, fontWeight: FontWeight.w800, color: fg, letterSpacing: 0.1)),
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

class GhostButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Color? color;
  final bool small;
  const GhostButton({
    super.key,
    required this.label,
    this.icon,
    this.onPressed,
    this.color,
    this.small = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.text;
    return LayoutBuilder(builder: (context, constraints) {
      final stretch = !small && constraints.hasBoundedWidth;
      return Opacity(
        opacity: onPressed == null ? 0.45 : 1,
        child: Material(
          color: AppColors.cardAlt,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onPressed,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: small ? 10 : 14, vertical: small ? 8 : 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: Row(
                mainAxisSize: stretch ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: small ? 14 : 16, color: c),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: small ? 11.5 : 12.5, fontWeight: FontWeight.w700, color: c)),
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

/// Styled text input used across tools.
class AppField extends StatelessWidget {
  final String? label;
  final String? hint;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final TextInputType? keyboardType;
  final int maxLines;
  final bool dense;
  final Widget? suffix;
  const AppField({
    super.key,
    this.label,
    this.hint,
    this.controller,
    this.onChanged,
    this.keyboardType,
    this.maxLines = 1,
    this.dense = true,
    this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6, left: 2),
            child: Text(label!.toUpperCase(),
                style: const TextStyle(
                    fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
          ),
        TextField(
          controller: controller,
          onChanged: onChanged,
          keyboardType: keyboardType,
          maxLines: maxLines,
          style: const TextStyle(fontSize: 13, color: AppColors.text),
          decoration: InputDecoration(hintText: hint, suffixIcon: suffix, suffixIconConstraints: const BoxConstraints()),
        ),
      ],
    );
  }
}

/// Small colored tag.
class TinyTag extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const TinyTag(this.text, {super.key, this.color = AppColors.amber, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 10, color: color),
            const SizedBox(width: 3),
          ],
          Text(text,
              style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: color, letterSpacing: 0.4)),
        ],
      ),
    );
  }
}

/// "100% Free Forever" badge used throughout the UI.
class FreeBadge extends StatelessWidget {
  final bool compact;
  const FreeBadge({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 4 : 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [Color(0xFF173A2B), Color(0xFF10261E)]),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.green.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.verified_rounded, size: compact ? 12 : 14, color: AppColors.green),
          const SizedBox(width: 5),
          Text('100% FREE FOREVER',
              style: TextStyle(
                  fontSize: compact ? 9 : 10,
                  fontWeight: FontWeight.w800,
                  color: AppColors.green,
                  letterSpacing: 0.6)),
        ],
      ),
    );
  }
}

/// Wraps a preview in a crisp rounded frame.
class PreviewFrame extends StatelessWidget {
  final Widget child;
  final double radius;
  final Color? background;
  const PreviewFrame({super.key, required this.child, this.radius = 16, this.background = const Color(0xFF05070A)});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        color: background,
        child: child,
      ),
    );
  }
}

/// Key/value row.
class KvRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool mono;
  const KvRow(this.label, this.value, {super.key, this.valueColor, this.mono = true});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ),
          const SizedBox(width: 10),
          Flexible(
            flex: 2,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: valueColor ?? AppColors.text,
                fontFeatures: mono ? const [FontFeature.tabularFigures()] : null,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Standard tool page scaffold with title, subtitle and optional actions.
class ToolScaffold extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget child;
  final List<Widget>? actions;
  final bool scroll;
  final Widget? floating;
  final EdgeInsets padding;
  const ToolScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    this.actions,
    this.scroll = true,
    this.floating,
    this.padding = const EdgeInsets.fromLTRB(14, 4, 14, 44),
  });

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Scaffold(
      appBar: AppBar(
        leading: canPop
            ? null
            : IconButton(
                tooltip: 'Back to tools',
                onPressed: () {
                  final router = GoRouter.maybeOf(context);
                  if (router != null) {
                    router.go('/');
                  } else {
                    Navigator.of(context).maybePop();
                  }
                },
                icon: const Icon(Icons.arrow_back_rounded),
              ),
        titleSpacing: canPop ? 0 : 8,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5, color: AppColors.muted, fontWeight: FontWeight.w500)),
          ],
        ),
        actions: [
          ...?actions,
          const Padding(
            padding: EdgeInsets.only(right: 12),
            child: Center(child: FreeBadge(compact: true)),
          ),
        ],
      ),
      floatingActionButton: floating,
      body: scroll
          ? SingleChildScrollView(
              padding: padding,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: child,
                ),
              ),
            )
          : Padding(
              padding: padding,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: child,
                ),
              ),
            ),
    );
  }
}

/// Export bar: resolution pills (1080p / 2K / 4K) + save button wired to a
/// RepaintBoundary [captureKey]. On Web this triggers a browser download.
class ExportBar extends StatefulWidget {
  final GlobalKey captureKey;
  final String baseName;
  final String saveLabel;
  final bool showResolution;
  final int defaultLongEdge;
  final ValueChanged<int>? onLongEdgeChanged;
  const ExportBar({
    super.key,
    required this.captureKey,
    required this.baseName,
    this.saveLabel = 'Export PNG',
    this.showResolution = true,
    this.defaultLongEdge = 2560,
    this.onLongEdgeChanged,
  });

  @override
  State<ExportBar> createState() => _ExportBarState();
}

class _ExportBarState extends State<ExportBar> {
  late int _longEdge = widget.defaultLongEdge;
  bool _busy = false;

  Future<void> _export() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final msg = await ExportService.captureAndSave(
        widget.captureKey,
        filename: '${widget.baseName}_${_longEdge}px.png',
        targetLongEdge: _longEdge,
      );
      if (mounted) {
        HapticFeedback.lightImpact();
        showToast(context, msg);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showResolution) ...[
          Row(
            children: [
              const Expanded(
                child: Text('EXPORT RESOLUTION',
                    style: TextStyle(
                        fontSize: 10, letterSpacing: 0.8, color: AppColors.muted, fontWeight: FontWeight.w700)),
              ),
              Text('Unlocked free',
                  style: TextStyle(fontSize: 10.5, color: AppColors.green.withValues(alpha: 0.9), fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 8),
          SegPills<int>(
            options: const [1080, 2048, 3840],
            selected: _longEdge,
            labelOf: (v) => v == 3840 ? '4K Ultra' : (v == 2048 ? '2K' : '1080p'),
            accent: AppColors.cyan,
            onSelected: (v) {
              setState(() => _longEdge = v);
              widget.onLongEdgeChanged?.call(v);
            },
          ),
        ],
        const SizedBox(height: 4),
        PrimaryButton(
          label: _busy ? 'Rendering & exporting…' : widget.saveLabel,
          icon: _busy ? Icons.hourglass_top_rounded : Icons.download_rounded,
          onPressed: _busy ? null : _export,
        ),
      ],
    );
  }
}
