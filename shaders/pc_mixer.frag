#version 460 core
#include <flutter/runtime_effect.glsl>

// Live desktop preview shader: tone-curve LUT + 8-channel HSL mixer.
// Runs on the GPU (CanvasKit / Skia) so dragging the Color Mixer sliders
// repaints at display refresh rate instead of re-processing pixels on the
// CPU. Exports still use the full-resolution pure-Dart pipeline.

uniform vec2 uSize;
uniform float uCurveOn;
uniform float uHslOn;
uniform float uH0;
uniform float uH1;
uniform float uH2;
uniform float uH3;
uniform float uH4;
uniform float uH5;
uniform float uH6;
uniform float uH7;
uniform float uH8;
uniform float uH9;
uniform float uH10;
uniform float uH11;
uniform float uH12;
uniform float uH13;
uniform float uH14;
uniform float uH15;
uniform float uH16;
uniform float uH17;
uniform float uH18;
uniform float uH19;
uniform float uH20;
uniform float uH21;
uniform float uH22;
uniform float uH23;
uniform float uTexture;
uniform float uClarity;
uniform float uDehaze;
uniform float uGradingOn;
uniform float uG0;
uniform float uG1;
uniform float uG2;
uniform float uG3;
uniform float uG4;
uniform float uG5;
uniform float uG6;
uniform float uG7;
uniform float uG8;
uniform float uG9;
uniform float uG10;
uniform float uG11;
uniform float uGradingBw;
uniform float uVignette;
uniform float uVigMid;
uniform float uVigRound;
uniform float uVigFeather;
uniform float uVigHigh;
uniform float uVigStyle;
uniform sampler2D uImage;
uniform sampler2D uLut;

out vec4 fragColor;

const vec3 kLuma = vec3(0.2126, 0.7152, 0.0722);

vec3 hsvToRgb(float h, float s, float v) {
  float hh = mod(h, 1.0) * 6.0;
  float i = floor(hh);
  float f = hh - i;
  float p = v * (1.0 - s);
  float q = v * (1.0 - s * f);
  float t = v * (1.0 - s * (1.0 - f));
  if (i < 1.0) return vec3(v, t, p);
  if (i < 2.0) return vec3(q, v, p);
  if (i < 3.0) return vec3(p, v, t);
  if (i < 4.0) return vec3(p, q, v);
  if (i < 5.0) return vec3(t, p, v);
  return vec3(v, p, q);
}

float lumOf(vec3 c) {
  return dot(c, kLuma);
}

// Applies one grading wheel (hue 0..360, sat 0..100, lum -100..100) with the
// given tonal weight; returns the additive tint and brightness offset.
void gradingZone(float hue, float sat, float lum, float weight, inout vec3 tint, inout float lumAdd) {
  if (weight <= 0.0 || (abs(sat) < 0.001 && abs(lum) < 0.001 && abs(hue) < 0.001)) return;
  float s = sat / 100.0;
  if (abs(s) > 0.001) {
    vec3 rgb = hsvToRgb(hue / 360.0, 1.0, 1.0);
    tint += (rgb - vec3(0.5)) * s * weight;
  }
  lumAdd += lum / 100.0 * weight;
}

vec3 applyGrading(vec3 col) {
  if (uGradingBw > 0.5) col = vec3(lumOf(col));
  float l = clamp(lumOf(col), 0.0, 1.0);
  float ws = 1.0 - smoothstep(0.0, 0.55, l);
  float wm = 1.0 - smoothstep(0.0, 0.45, abs(l - 0.5));
  float wh = smoothstep(0.45, 1.0, l);
  vec3 tint = vec3(0.0);
  float lumAdd = 0.0;
  gradingZone(uG0, uG1, uG2, ws, tint, lumAdd);
  gradingZone(uG3, uG4, uG5, wm, tint, lumAdd);
  gradingZone(uG6, uG7, uG8, wh, tint, lumAdd);
  gradingZone(uG9, uG10, uG11, 1.0, tint, lumAdd);
  return col + tint * 0.35 + vec3(lumAdd * 0.18);
}

void acc(float h, float center, float halfW, float a0, float a1, float a2, inout vec3 sum) {
  float dist = abs(h - center);
  if (dist > 180.0) dist = 360.0 - dist;
  float w = 1.0 - dist / halfW;
  if (w > 0.0) {
    sum.x += w * a0;
    sum.y += w * a1;
    sum.z += w * a2;
  }
}

vec3 applyHsl(vec3 c) {
  float maxC = max(c.r, max(c.g, c.b));
  float minC = min(c.r, min(c.g, c.b));
  float l = (maxC + minC) * 0.5;
  float h = 0.0;
  float s = 0.0;
  float d = maxC - minC;
  if (d > 0.000001) {
    s = l > 0.5 ? d / (2.0 - maxC - minC) : d / (maxC + minC);
    if (maxC == c.r) {
      h = (c.g - c.b) / d + (c.g < c.b ? 6.0 : 0.0);
    } else if (maxC == c.g) {
      h = (c.b - c.r) / d + 2.0;
    } else {
      h = (c.r - c.g) / d + 4.0;
    }
    h *= 60.0;
  }

  // Channel centres: 0, 30, 60, 120, 180, 220, 275, 320
  // Half widths:   28, 26, 34, 50, 34, 34, 36, 40
  vec3 sum = vec3(0.0);
  acc(h, 0.0, 28.0, uH0, uH1, uH2, sum);
  acc(h, 30.0, 26.0, uH3, uH4, uH5, sum);
  acc(h, 60.0, 34.0, uH6, uH7, uH8, sum);
  acc(h, 120.0, 50.0, uH9, uH10, uH11, sum);
  acc(h, 180.0, 34.0, uH12, uH13, uH14, sum);
  acc(h, 220.0, 34.0, uH15, uH16, uH17, sum);
  acc(h, 275.0, 36.0, uH18, uH19, uH20, sum);
  acc(h, 320.0, 40.0, uH21, uH22, uH23, sum);

  if (abs(sum.x) < 0.01 && abs(sum.y) < 0.01 && abs(sum.z) < 0.01) {
    return c;
  }

  h = mod(h + sum.x * 0.38, 360.0);
  s = clamp(s * (1.0 + sum.y * 0.009), 0.0, 1.0);
  l = clamp(l + sum.z * 0.0024, 0.0, 1.0);

  float cc = (1.0 - abs(2.0 * l - 1.0)) * s;
  float x = cc * (1.0 - abs(mod(h / 60.0, 2.0) - 1.0));
  float m = l - cc * 0.5;
  vec3 rgb = vec3(0.0);
  if (h < 60.0) {
    rgb = vec3(cc, x, 0.0);
  } else if (h < 120.0) {
    rgb = vec3(x, cc, 0.0);
  } else if (h < 180.0) {
    rgb = vec3(0.0, cc, x);
  } else if (h < 240.0) {
    rgb = vec3(0.0, x, cc);
  } else if (h < 300.0) {
    rgb = vec3(x, 0.0, cc);
  } else {
    rgb = vec3(cc, 0.0, x);
  }
  return rgb + vec3(m);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec3 raw = texture(uImage, uv).rgb;
  vec3 col = raw;
  if (uCurveOn > 0.5) {
    col.r = texture(uLut, vec2((col.r * 255.0 + 0.5) / 256.0, 0.5)).r;
    col.g = texture(uLut, vec2((col.g * 255.0 + 0.5) / 256.0, 0.5)).r;
    col.b = texture(uLut, vec2((col.b * 255.0 + 0.5) / 256.0, 0.5)).r;
  }
  if (uHslOn > 0.5) {
    col = applyHsl(clamp(col, 0.0, 1.0));
  }
  if (uGradingOn > 0.5) {
    col = applyGrading(col);
  }

  // Lightroom-style Texture (fine detail) and Clarity (larger midtone local
  // contrast): single-pass high-pass filters sampled from the source texels.
  if (abs(uTexture) > 0.001 || abs(uClarity) > 0.001) {
    vec2 px = 1.0 / uSize;
    vec3 blur3 = (raw
      + texture(uImage, uv + px * vec2(-1.0, -1.0)).rgb
      + texture(uImage, uv + px * vec2(1.0, -1.0)).rgb
      + texture(uImage, uv + px * vec2(-1.0, 1.0)).rgb
      + texture(uImage, uv + px * vec2(1.0, 1.0)).rgb) / 5.0;
    vec2 r2 = px * 2.0;
    vec3 blur9 = (raw
      + texture(uImage, uv + vec2(r2.x, 0.0)).rgb
      + texture(uImage, uv - vec2(r2.x, 0.0)).rgb
      + texture(uImage, uv + vec2(0.0, r2.y)).rgb
      + texture(uImage, uv - vec2(0.0, r2.y)).rgb
      + texture(uImage, uv + r2).rgb
      + texture(uImage, uv - r2).rgb
      + texture(uImage, uv + vec2(r2.x, -r2.y)).rgb
      + texture(uImage, uv + vec2(-r2.x, r2.y)).rgb) / 9.0;
    float d3 = lumOf(raw - blur3);
    float d9 = lumOf(raw - blur9);
    float l = clamp(lumOf(col), 0.0, 1.0);
    float midMask = 1.0 - abs(2.0 * l - 1.0);
    col += vec3(d3 * uTexture * 0.009 + d9 * uClarity * 0.007 * midMask);
  }

  if (abs(uDehaze) > 0.001) {
    float d = uDehaze / 100.0;
    col = (col - vec3(0.5)) * (1.0 + d * 0.45) + vec3(0.5);
    float l = lumOf(col);
    col = vec3(l) + (col - vec3(l)) * (1.0 + d * 0.35);
  }

  // Lightroom-style vignette matching the CPU exporter: midpoint, roundness,
  // feather, highlight protection and the three style modes (highlight
  // priority / colour priority / paint overlay), positive and negative.
  if (abs(uVignette) > 0.0001) {
    vec2 vuv = FlutterFragCoord().xy / uSize;
    float dx = vuv.x * 2.0 - 1.0;
    float dy = vuv.y * 2.0 - 1.0;
    float radial = sqrt(dx * dx + dy * dy);
    float square = max(abs(dx), abs(dy));
    float roundness = clamp(uVigRound / 100.0, 0.0, 1.0);
    float shape = mix(radial, square, roundness);
    float inner = 0.12 + clamp(uVigMid / 100.0, 0.0, 1.0) * 0.62;
    float feather = 0.05 + clamp(uVigFeather / 100.0, 0.0, 1.0) * 0.75;
    float t = clamp((shape - inner) / feather, 0.0, 1.0);
    t = t * t * (3.0 - 2.0 * t);
    float amt = uVignette / 100.0;
    float strength = t * amt * 0.9;
    float l = clamp(lumOf(col), 0.0, 1.0);
    if (uVigStyle > 1.5) {
      if (strength > 0.0) {
        col *= (1.0 - strength);
      } else {
        col += (vec3(1.0) - col) * (-strength);
      }
    } else {
      if (uVigHigh > 0.001) {
        strength *= (1.0 - l * clamp(uVigHigh / 100.0, 0.0, 1.0) * 0.85);
      }
      if (uVigStyle > 0.5) {
        float k = 1.0 - strength;
        float newL = l * k;
        float chroma = 0.55 + 0.45 * k;
        col = vec3(newL) + (col - vec3(l)) * chroma;
      } else {
        col *= (1.0 - strength);
      }
    }
  }
  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
