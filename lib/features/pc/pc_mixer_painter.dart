import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/editing/tone_adjustments.dart';

/// GPU preview for the desktop develop workspace.
///
/// The pure-Dart pipeline (`renderToneImage` / `runDeepPipeline`) stays the
/// source of truth for exports and for platforms where the shader is not
/// available. On CanvasKit (Electron / Web) this painter evaluates the same
/// tone-curve LUT and 8-channel HSL mixer in a fragment shader, so dragging a
/// Color Mixer or Tone Curve slider only updates a handful of uniforms and
/// repaints on the GPU at full frame rate instead of blocking the UI thread
/// with pixel work.
class PcMixerPainter extends CustomPainter {
  final ui.FragmentShader shader;
  final ui.Image image;
  final ui.Image lut;
  final ToneAdjustments adj;

  const PcMixerPainter({
    required this.shader,
    required this.image,
    required this.lut,
    required this.adj,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // Uniform layout (float slots, samplers ignored in the index):
    // 0..1  uSize (vec2)
    // 2     uCurveOn
    // 3     uHslOn
    // 4..27  uH0..uH23 (8 channels x hue, sat, lum)
    // 28..30 uTexture, uClarity, uDehaze
    // 31     uGradingOn
    // 32..43 uG0..uG11 (4 grading zones x hue, sat, lum)
    // 44     uGradingBw
    // 45..50 uVignette, uVigMid, uVigRound, uVigFeather, uVigHigh, uVigStyle
    shader.setFloat(0, size.width);
    shader.setFloat(1, size.height);
    shader.setFloat(2, adj.hasCustomCurve ? 1 : 0);
    shader.setFloat(3, adj.hasHsl ? 1 : 0);
    final hsl = adj.hsl;
    for (var i = 0; i < 24; i++) {
      shader.setFloat(4 + i, i < hsl.length ? hsl[i] : 0.0);
    }
    shader.setFloat(28, adj.texture.clamp(-100.0, 100.0));
    shader.setFloat(29, adj.clarity.clamp(-100.0, 100.0));
    shader.setFloat(30, adj.dehaze.clamp(-100.0, 100.0));
    shader.setFloat(31, adj.hasGrading ? 1 : 0);
    final grading = adj.grading;
    for (var i = 0; i < 12; i++) {
      shader.setFloat(32 + i, i < grading.length ? grading[i] : 0.0);
    }
    shader.setFloat(44, adj.gradingBw ? 1 : 0);
    shader.setFloat(45, adj.vignette.clamp(-100.0, 100.0));
    shader.setFloat(46, adj.vignetteMidpoint.clamp(0.0, 100.0));
    shader.setFloat(47, adj.vignetteRoundness.clamp(-100.0, 100.0));
    shader.setFloat(48, adj.vignetteFeather.clamp(0.0, 100.0));
    shader.setFloat(49, adj.vignetteHighlights.clamp(0.0, 100.0));
    shader.setFloat(50, adj.vignetteStyle.clamp(0, 2).toDouble());
    shader.setImageSampler(0, image);
    shader.setImageSampler(1, lut);
    final paint = Paint()
      ..shader = shader
      ..filterQuality = FilterQuality.medium;
    canvas.drawRect(Offset.zero & size, paint);
  }

  @override
  bool shouldRepaint(covariant PcMixerPainter oldDelegate) {
    return oldDelegate.adj != adj ||
        oldDelegate.image != image ||
        oldDelegate.lut != lut ||
        oldDelegate.shader != shader;
  }
}

/// Converts a tone-curve point list into a 256x1 RGBA lookup texture sampled by
/// `shaders/pc_mixer.frag`.
Uint8List buildCurveLutRgba(bool custom, double Function(double) evaluate) {
  final out = Uint8List(256 * 4);
  for (var i = 0; i < 256; i++) {
    final v = custom ? (evaluate(i / 255.0) * 255.0).round().clamp(0, 255) : i;
    final o = i * 4;
    out[o] = v;
    out[o + 1] = v;
    out[o + 2] = v;
    out[o + 3] = 255;
  }
  return out;
}
