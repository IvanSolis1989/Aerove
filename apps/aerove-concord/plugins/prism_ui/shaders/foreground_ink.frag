#version 460 core
#include <flutter/runtime_effect.glsl>
precision highp float;
uniform vec2 uFieldSize;
uniform vec2 uOrigin;
uniform vec2 uAxisX;
uniform vec2 uAxisY;
uniform float uStrength;
uniform float uDark;
uniform float uContrast;
uniform float uAlpha;
uniform vec3 uSource;
uniform float uUltra;
uniform float uSubtle;
uniform vec4 uContrastBackground;
uniform sampler2D uField;
out vec4 fragColor;

float luminance(vec3 c) {
  vec3 low = c / 12.92;
  vec3 high = pow((c + 0.055) / 1.055, vec3(2.4));
  return dot(mix(low, high, step(vec3(0.04045), c)),
             vec3(0.2126, 0.7152, 0.0722));
}
float contrastOn(vec3 ink, float backgroundLuminance) {
  float x = luminance(ink);
  return (max(x, backgroundLuminance) + 0.05) /
         (min(x, backgroundLuminance) + 0.05);
}
vec3 vivid(vec3 c, out vec3 hue) {
  float hi = max(c.r, max(c.g, c.b));
  float lo = min(c.r, min(c.g, c.b));
  float span = hi - lo;
  hue = (c - lo) / max(span, 0.001);
  if (span < 0.001) hue = vec3(0.0, 0.72, 1.0);
  float saturation = min(mix(0.91, 0.92, uUltra),
      span / max(hi, 0.001) * mix(2.65, 2.70, uUltra) + mix(0.17, 0.175, uUltra));
  float peak = mix(0.94, 0.95, uUltra);
  if (uDark < 0.5) {
    hue = pow(hue, vec3(mix(1.20, 1.22, uUltra)));
    saturation = min(mix(0.98, 0.99, uUltra),
        span / max(hi, 0.001) * mix(3.3, 3.45, uUltra) + mix(0.24, 0.26, uUltra));
    peak = mix(0.985, 1.0, uUltra);
  }
  return mix(vec3(peak), hue * peak, saturation);
}
vec3 readable(vec3 ink, vec3 hue, vec3 background, float alpha, float contrast) {
  float backgroundLuminance = luminance(background);
  // Leave room for 8-bit rounding of light text and its sampled backdrop.
  float target = contrast + (uDark < 0.5 && contrast >= 4.7 ? 0.10 : 0.0);
  if (contrastOn(mix(background, ink, alpha), backgroundLuminance) >= target) return ink;
  float blackContrast = (backgroundLuminance + 0.05) / 0.05;
  float whiteContrast = 1.05 / (backgroundLuminance + 0.05);
  float room = max(0.0, 1.0 - 4.60 / max(blackContrast, whiteContrast));
  float tint = 0.010 + 0.38 * room;
  vec3 pole = blackContrast > whiteContrast ? hue * tint : 1.0 - (1.0 - hue) * tint;
  if (contrastOn(mix(background, pole, alpha), backgroundLuminance) <= target) return pole;
  float low = 0.0, high = 1.0;
  for (int i = 0; i < 8; i++) {
    float mid = (low + high) * 0.5;
    vec3 testInk = mix(ink, pole, mid);
    if (contrastOn(mix(background, testInk, alpha), backgroundLuminance) >= target) high = mid;
    else low = mid;
  }
  return mix(ink, pole, high);
}
void main() {
  vec2 local = FlutterFragCoord().xy;
  vec2 position = uOrigin + uAxisX * local.x + uAxisY * local.y;
  vec3 field = texture(uField, clamp(position / uFieldSize, 0.0, 1.0)).rgb;
  vec3 background = mix(field, uContrastBackground.rgb, uContrastBackground.a);
  vec3 hue;
  vec3 colored = vivid(field, hue);
  float strength = uStrength;
  if (strength < 0.0) {
    // The mark and its opaque control fill sample the same field coordinates.
    background = readable(colored, hue, uSource, 1.0, 4.8);
    strength = 1.0;
  } else if (uDark < 0.5) {
    strength = mix(strength, 1.0, mix(0.14, 0.18, uUltra));
  }
  vec3 ink = mix(uSource, colored, strength);
  if (uSubtle > 0.5) {
    float neutral = dot(ink, vec3(0.2126, 0.7152, 0.0722));
    ink = mix(vec3(neutral), ink, 0.52) * mix(1.0, 0.84, uDark);
  }
  ink = readable(ink, hue, background, uAlpha, uContrast);
  fragColor = vec4(ink, 1.0);
}
