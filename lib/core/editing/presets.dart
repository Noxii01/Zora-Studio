import 'package:flutter/painting.dart';

import 'tone_adjustments.dart';

class PresetDef {
  final String name;
  final String category;
  final String description;
  final ToneAdjustments adj;
  const PresetDef(this.name, this.category, this.description, this.adj);
}

const List<String> presetCategories = [
  'Golden Hour',
  'Blue Hour',
  'Autumn',
  'Alpine',
  'Coastal',
  'Film Emulation',
  'Monochrome',
];

/// Builds a 24-value HSL mixer array from (channel, hue, sat, lum) tweaks.
List<double> _hsl(List<List<double>> tweaks) {
  final l = List<double>.filled(24, 0);
  for (final t in tweaks) {
    final i = t[0].toInt();
    l[i * 3] = t[1];
    l[i * 3 + 1] = t[2];
    l[i * 3 + 2] = t[3];
  }
  return l;
}

List<Offset> _curve(List<List<double>> pts) =>
    [for (final p in pts) Offset(p[0], p[1])];

ToneAdjustments _a({
  double exposure = 0,
  double contrast = 0,
  double highlights = 0,
  double shadows = 0,
  double whites = 0,
  double blacks = 0,
  double temp = 0,
  double tint = 0,
  double vibrance = 0,
  double saturation = 0,
  double clarity = 0,
  double sharpness = 0,
  double vignette = 0,
  double grain = 0,
  List<double>? hsl,
  List<List<double>>? curve,
}) {
  return ToneAdjustments(
    exposure: exposure,
    contrast: contrast,
    highlights: highlights,
    shadows: shadows,
    whites: whites,
    blacks: blacks,
    temp: temp,
    tint: tint,
    vibrance: vibrance,
    saturation: saturation,
    clarity: clarity,
    sharpness: sharpness,
    vignette: vignette,
    grain: grain,
    hsl: hsl ?? identityHsl,
    curve: curve == null ? identityCurvePoints : _curve(curve),
  );
}

/// 49 carefully curated built-in color grading presets.
final List<PresetDef> builtInPresets = [
  // ------------------------------------------------------------------ Golden Hour (8)
  PresetDef('Golden Hour Classic', 'Golden Hour', 'Warm, airy and naturally sun-kissed',
      _a(temp: 28, exposure: 0.15, highlights: -20, shadows: 15, vibrance: 20, contrast: 8, saturation: 5)),
  PresetDef('Sunset Ember', 'Golden Hour', 'Deep, glowing reds with a soft vignette',
      _a(temp: 42, contrast: 18, highlights: -30, shadows: 10, vibrance: 30, vignette: 20)),
  PresetDef('Honey Glow', 'Golden Hour', 'Creamy highlights and golden mids',
      _a(temp: 32, exposure: 0.2, contrast: -8, highlights: -25, shadows: 25, saturation: 10, clarity: -10)),
  PresetDef('Amber Dusk', 'Golden Hour', 'Moody late sun with rich shadows',
      _a(temp: 38, exposure: -0.1, contrast: 14, blacks: -15, highlights: -20, saturation: 8, vibrance: 15, vignette: 25)),
  PresetDef('Golden Haze', 'Golden Hour', 'Dreamy low-contrast sunset haze',
      _a(temp: 22, exposure: 0.25, contrast: -15, highlights: -35, shadows: 30, clarity: -18, vibrance: 18)),
  PresetDef('Last Light', 'Golden Hour', 'Punchy orange hour with deeper blacks',
      _a(temp: 35, exposure: -0.15, contrast: 22, highlights: -25, shadows: 5, blacks: -20, saturation: 12, vignette: 30,
          hsl: _hsl([[1, 0, 15, 0], [2, 0, 10, 0]]))),
  PresetDef('Sunflare Pop', 'Golden Hour', 'Crisp, vivid and full of energy',
      _a(temp: 25, contrast: 12, vibrance: 35, saturation: 10, clarity: 14, highlights: -15, shadows: 12)),
  PresetDef('Desert Gold', 'Golden Hour', 'Dusty warm tones with soft yellow light',
      _a(temp: 30, tint: 8, contrast: 16, highlights: -22, shadows: 18, saturation: -5, vibrance: 25, vignette: 18,
          hsl: _hsl([[1, 0, 0, 8], [2, -10, 0, 0]]))),

  // ------------------------------------------------------------------ Blue Hour (7)
  PresetDef('Blue Hour Classic', 'Blue Hour', 'Cool twilight with lifted shadows',
      _a(temp: -25, exposure: -0.15, contrast: 10, highlights: -20, shadows: 15, vibrance: 22, saturation: -5, vignette: 20)),
  PresetDef('Twilight Steel', 'Blue Hour', 'Desaturated cinematic cool grade',
      _a(temp: -35, tint: 6, contrast: 18, highlights: -25, shadows: 10, saturation: -20, vibrance: 12, clarity: 12, blacks: -12)),
  PresetDef('Cyan Drift', 'Blue Hour', 'Aqua and cyan lift for water & sky',
      _a(temp: -30, exposure: 0.1, contrast: 8, highlights: -15, shadows: 20, vibrance: 25, vignette: 15,
          hsl: _hsl([[4, 0, 25, 0], [5, 0, 20, 0]]))),
  PresetDef('Midnight Velvet', 'Blue Hour', 'Dark, velvety night mood',
      _a(temp: -22, exposure: -0.3, contrast: 14, highlights: -30, shadows: -10, blacks: -18, vibrance: 10, vignette: 35, clarity: 10)),
  PresetDef('Arctic Dusk', 'Blue Hour', 'Pale, frosty and luminous',
      _a(temp: -40, exposure: 0.15, contrast: -6, highlights: -25, shadows: 28, whites: 8, saturation: -8, vibrance: 18, clarity: -8)),
  PresetDef('Cobalt Hour', 'Blue Hour', 'Deep cobalt blue pop',
      _a(temp: -28, tint: -6, contrast: 16, highlights: -20, shadows: 8, vibrance: 28, saturation: 5, vignette: 22,
          hsl: _hsl([[5, 0, 22, -8], [4, 0, 15, 0]]))),
  PresetDef('Afterglow Cool', 'Blue Hour', 'Soft magenta afterglow against blue',
      _a(temp: -18, contrast: 12, highlights: -18, shadows: 16, vibrance: 20, saturation: -4, vignette: 14,
          hsl: _hsl([[7, 0, 12, 0], [5, 0, 0, 6]]))),

  // ------------------------------------------------------------------ Autumn (7)
  PresetDef('Autumn Warmth', 'Autumn', 'Cozy amber leaves and softened greens',
      _a(temp: 22, contrast: 10, highlights: -15, shadows: 10, vibrance: 25, saturation: 8,
          hsl: _hsl([[0, 0, 15, 0], [1, 0, 20, 0], [2, 0, 12, 0], [3, 0, -20, -10]]))),
  PresetDef('Maple Punch', 'Autumn', 'Bold reds and oranges, punchy contrast',
      _a(temp: 18, contrast: 20, highlights: -18, shadows: 5, vibrance: 30, saturation: 10,
          hsl: _hsl([[0, 0, 25, 0], [1, 0, 25, 0], [3, -15, -25, 0]]))),
  PresetDef('Muted Fall', 'Autumn', 'Quiet matte film look',
      _a(temp: 12, contrast: 6, highlights: -15, shadows: 18, saturation: -18, vibrance: 12, clarity: -8, grain: 15,
          hsl: _hsl([[1, 0, 10, 0], [3, 0, -30, -8]]))),
  PresetDef('Rust & Lichen', 'Autumn', 'Earthy orange with olive greens',
      _a(temp: 15, tint: -8, contrast: 14, highlights: -20, shadows: 14, saturation: -6, vibrance: 22, vignette: 18,
          hsl: _hsl([[1, -8, 0, 0], [2, -12, 0, 0], [3, 0, -18, -12]]))),
  PresetDef('Harvest Film', 'Autumn', 'Warm nostalgic film with grain',
      _a(temp: 20, exposure: 0.1, contrast: 12, highlights: -30, shadows: 20, saturation: -10, vibrance: 18, grain: 25, vignette: 22, clarity: -12)),
  PresetDef('Cinnamon Crunch', 'Autumn', 'Spiced, vivid and crisp',
      _a(temp: 28, contrast: 24, highlights: -15, shadows: 0, blacks: -15, vibrance: 25, clarity: 15, vignette: 26,
          hsl: _hsl([[0, 0, 20, 0], [1, 0, 18, 0]]))),
  PresetDef('Soft Amber', 'Autumn', 'Gentle glow with warm softness',
      _a(temp: 16, exposure: 0.15, contrast: -8, highlights: -25, shadows: 26, vibrance: 20, saturation: -5, clarity: -14, grain: 10)),

  // ------------------------------------------------------------------ Alpine (7)
  PresetDef('Alpine Crisp', 'Alpine', 'Clean, sharp mountain air',
      _a(temp: -6, exposure: 0.05, contrast: 14, highlights: -22, shadows: 20, clarity: 26, vibrance: 18, sharpness: 30, blacks: -8)),
  PresetDef('Glacier Blue', 'Alpine', 'Icy blues with defined detail',
      _a(temp: -18, contrast: 12, highlights: -20, shadows: 15, clarity: 18, vibrance: 22,
          hsl: _hsl([[4, 0, 20, 0], [5, 0, 15, 0], [3, 0, -10, 0]]))),
  PresetDef('Summit Clarity', 'Alpine', 'Maximum micro-contrast, snow-friendly',
      _a(exposure: 0.1, contrast: 18, highlights: -35, shadows: 25, whites: 10, clarity: 34, vibrance: 12, sharpness: 40, saturation: -4)),
  PresetDef('Pine Forest', 'Alpine', 'Lush greens with deep woods mood',
      _a(temp: -8, tint: 6, contrast: 10, highlights: -20, shadows: 18, vibrance: 16, vignette: 20, clarity: 14,
          hsl: _hsl([[3, 10, 25, -8], [4, 0, 10, 0]]))),
  PresetDef('Snow White', 'Alpine', 'Bright high-key whites with open shadows',
      _a(exposure: 0.25, contrast: 6, highlights: -40, shadows: 30, whites: 14, clarity: 20, vibrance: 8, saturation: -6, temp: -5)),
  PresetDef('Mountain Air', 'Alpine', 'Balanced cool clarity with blue sky pop',
      _a(temp: -4, contrast: 10, highlights: -25, shadows: 16, clarity: 22, vibrance: 20, grain: 8, sharpness: 25,
          hsl: _hsl([[5, 0, 18, -4], [3, 0, 10, 0]]))),
  PresetDef('Highland Mood', 'Alpine', 'Moody, misty and desaturated',
      _a(temp: 6, exposure: -0.1, contrast: 16, highlights: -28, shadows: 10, saturation: -14, vibrance: 14, clarity: 12, grain: 22, vignette: 28)),

  // ------------------------------------------------------------------ Coastal (7)
  PresetDef('Coastal Bright', 'Coastal', 'Fresh, sunny seaside tones',
      _a(exposure: 0.2, temp: -4, contrast: 8, highlights: -25, shadows: 22, vibrance: 24, clarity: 10,
          hsl: _hsl([[4, 0, 18, 0], [5, 0, 12, 0]]))),
  PresetDef('Turquoise Water', 'Coastal', 'Show-stopping teal lagoon',
      _a(temp: -12, exposure: 0.1, contrast: 12, highlights: -20, shadows: 10, vibrance: 30, saturation: 6, vignette: 10,
          hsl: _hsl([[4, -8, 30, 6], [5, -5, 18, 0]]))),
  PresetDef('Salt & Sun', 'Coastal', 'Sun-bleached warmth and soft blues',
      _a(temp: 14, exposure: 0.15, contrast: 14, highlights: -30, shadows: 16, vibrance: 22, saturation: -4, whites: 10, clarity: 12,
          hsl: _hsl([[2, 0, 10, 0], [5, 0, 12, 0]]))),
  PresetDef('Tropic Punch', 'Coastal', 'Vivid saturated vacation energy',
      _a(temp: 8, contrast: 18, highlights: -20, shadows: 8, vibrance: 40, saturation: 12, clarity: 14, vignette: 16,
          hsl: _hsl([[4, 0, 28, 0], [3, 8, 18, 0], [5, 0, 15, 0]]))),
  PresetDef('Breezy Pastel', 'Coastal', 'Airy pastel with gentle contrast',
      _a(temp: 4, exposure: 0.3, contrast: -14, highlights: -30, shadows: 30, vibrance: 10, saturation: -12, clarity: -10, whites: 8,
          hsl: _hsl([[4, 0, 0, 10], [5, 0, 0, 8]]))),
  PresetDef('Boardwalk Film', 'Coastal', 'Faded analog seaside memory',
      _a(temp: 16, exposure: 0.05, contrast: 10, highlights: -28, shadows: 22, vibrance: 16, saturation: -8, grain: 22, vignette: 24, clarity: -8,
          hsl: _hsl([[5, -8, -10, 0], [2, 0, 12, 0]]))),
  PresetDef('Harbor Dusk', 'Coastal', 'Cool water against warm harbor lights',
      _a(temp: -10, exposure: 0.1, contrast: 12, highlights: -22, shadows: 18, vibrance: 26, saturation: 0, vignette: 18,
          hsl: _hsl([[1, 0, 15, 0], [5, 0, 22, -6]]))),

  // ------------------------------------------------------------------ Film Emulation (7)
  PresetDef('Kodak Portra 400', 'Film Emulation', 'Warm skin tones, soft contrast, lifted blacks',
      _a(temp: 10, exposure: 0.1, contrast: -10, highlights: -20, shadows: 22, saturation: -8, vibrance: 14, grain: 18,
          curve: [[0, 0.04], [0.25, 0.26], [0.5, 0.52], [0.75, 0.77], [1, 0.97]])),
  PresetDef('Fuji Velvia 50', 'Film Emulation', 'Hyper-saturated landscape slide film',
      _a(temp: 2, contrast: 22, highlights: -15, shadows: 6, saturation: 20, vibrance: 22, clarity: 12, vignette: 14,
          hsl: _hsl([[3, 8, 18, 0], [5, 0, 15, 0], [0, 0, 12, 0]]))),
  PresetDef('Kodachrome 64', 'Film Emulation', 'Rich reds, deep blues, documentary contrast',
      _a(temp: 8, contrast: 18, highlights: -18, shadows: 8, saturation: 6, vibrance: 20, clarity: 14, blacks: -12, vignette: 18,
          hsl: _hsl([[0, 0, 22, 0], [1, 0, 12, 0], [5, 0, 10, -5]]))),
  PresetDef('CineStill 800T', 'Film Emulation', 'Tungsten cinema film with cool cast and halation',
      _a(temp: -20, tint: 6, exposure: 0.1, contrast: 8, highlights: -28, shadows: 20, saturation: -4, vibrance: 16, grain: 26, vignette: 22,
          hsl: _hsl([[0, 0, 18, 0], [5, 0, 14, 0], [1, 6, 0, 0]]))),
  PresetDef('Fuji Superia 400', 'Film Emulation', 'Everyday film with green-leaning shadows',
      _a(temp: 4, exposure: 0.08, contrast: 10, highlights: -22, shadows: 18, saturation: 4, vibrance: 18, grain: 22, vignette: 16,
          hsl: _hsl([[3, 12, 15, 0], [4, 0, 12, 0]]))),
  PresetDef('Agfa Vista 200', 'Film Emulation', 'Jaunty consumer film, bright reds & yellows',
      _a(temp: 12, contrast: 8, highlights: -20, shadows: 20, saturation: 12, vibrance: 16, grain: 18,
          hsl: _hsl([[0, 0, 18, 0], [2, 0, 14, 0], [5, 0, 10, 0]]),
          curve: [[0, 0.03], [0.3, 0.31], [0.7, 0.73], [1, 0.98]])),
  PresetDef('Lomography X-Pro', 'Film Emulation', 'Cross-processed color shifts and heavy vignette',
      _a(temp: -8, contrast: 26, highlights: -10, shadows: -6, saturation: 22, vibrance: 26, clarity: 10, grain: 24, vignette: 40,
          hsl: _hsl([[3, 25, 20, 0], [5, -20, 20, 0], [7, 0, 15, 0]]))),

  // ------------------------------------------------------------------ Monochrome (6)
  PresetDef('Tri-X 400', 'Monochrome', 'Classic gritty street black & white',
      _a(saturation: -100, contrast: 22, highlights: -15, shadows: 12, grain: 32, clarity: 14, vignette: 22,
          curve: [[0, 0], [0.22, 0.18], [0.5, 0.52], [0.78, 0.84], [1, 1]])),
  PresetDef('Ilford HP5 Plus', 'Monochrome', 'Forgiving tones with lifted blacks and grain',
      _a(saturation: -100, contrast: 14, highlights: -20, shadows: 18, grain: 38, clarity: 8, vignette: 26,
          curve: [[0, 0.05], [0.3, 0.31], [0.6, 0.62], [1, 0.95]])),
  PresetDef('Fuji Acros 100', 'Monochrome', 'Fine-grain, deep-shadow black & white',
      _a(saturation: -100, contrast: 18, highlights: -10, shadows: 10, grain: 14, clarity: 18, vignette: 14,
          curve: [[0, 0.02], [0.25, 0.22], [0.5, 0.52], [0.75, 0.8], [1, 0.98]])),
  PresetDef('Silver Gelatin', 'Monochrome', 'Warm-toned darkroom print',
      _a(saturation: -100, contrast: 10, highlights: -15, shadows: 20, grain: 22, clarity: 20, temp: 6, tint: -4, vignette: 30,
          curve: [[0, 0.04], [0.3, 0.3], [0.65, 0.68], [1, 0.98]])),
  PresetDef('Infrared Dream', 'Monochrome', 'Glowing whites and dramatic skies',
      _a(saturation: -100, exposure: 0.25, contrast: 28, highlights: -35, shadows: 5, clarity: 24, grain: 16, vignette: 34,
          curve: [[0, 0.06], [0.35, 0.22], [0.6, 0.62], [0.8, 0.92], [1, 1]])),
  PresetDef('Noir Contrast', 'Monochrome', 'Hard-boiled high contrast noir',
      _a(saturation: -100, contrast: 42, highlights: -25, shadows: -10, blacks: -25, whites: 15, clarity: 22, grain: 20, vignette: 38)),
];
