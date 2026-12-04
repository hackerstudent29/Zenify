#version 460 core
precision highp float;

#include <flutter/runtime_effect.glsl>

// Floating artwork background:
// Uses the actual blurred, oversaturated cover image (uImg) directly — floating,
// rotating, and blending 4 smoothly-weighted artwork layers across the screen
// with the exact same contrast lift, luma shoulder, and scrim settings.

uniform vec2 uSize;     // 0,1
uniform float uPhase;   // 2   0..2pi (0 when flow is disabled)
uniform float uBeat;    // 3   0..1  (tiny 3% breathing pulse)
uniform float uScrim;   // 4   single legibility scrim applied after composition
uniform sampler2D uImg; // blurred oversaturated cover (96px, sigma=7)

out vec4 fragColor;

float gaussWeight(vec2 uv, vec2 center, vec2 aspect, float sharpness) {
  vec2 d = (uv - center) * aspect;
  return exp(-dot(d, d) * sharpness);
}

vec2 rot2(vec2 v, float a) {
  float s = sin(a);
  float c = cos(a);
  return vec2(v.x * c - v.y * s, v.x * s + v.y * c);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / max(uSize, vec2(1.0));
  vec2 aspect = vec2(uSize.x / max(uSize.y, 1.0), 1.0);
  float a = uPhase;

  // Broad organic wave warp (no tight swirls/streaks)
  vec2 q = uv + vec2(
    0.060 * sin(uv.y * 3.14159 + a),
    0.060 * cos(uv.x * 3.14159 - a)
  );

  // 4 floating spatial anchors sweeping across the screen (integer harmonics)
  vec2 p0 = vec2(0.26, 0.28) + vec2(0.26 * sin(a), 0.24 * cos(a));
  vec2 p1 = vec2(0.74, 0.44) + vec2(-0.26 * cos(a), 0.24 * sin(a));
  vec2 p2 = vec2(0.30, 0.74) + vec2(0.24 * cos(a + 1.57), -0.26 * sin(a + 1.57));
  vec2 p3 = vec2(0.72, 0.76) + vec2(-0.24 * sin(a + 2.6), 0.22 * cos(a + 2.6));

  float sharpness = 2.6 / (1.0 + 0.35 * uBeat);
  float w0 = gaussWeight(q, p0, aspect, sharpness);
  float w1 = gaussWeight(q, p1, aspect, sharpness);
  float w2 = gaussWeight(q, p2, aspect, sharpness);
  float w3 = gaussWeight(q, p3, aspect, sharpness);

  // Sample the actual blurred artwork directly along 4 floating/rotating paths
  float pulse = 1.0 - 0.12 * uBeat;
  vec2 uv0 = clamp(0.5 + (q - 0.5) * 0.90 * pulse + vec2(0.12 * sin(a), 0.12 * cos(a)), 0.06, 0.94);
  vec2 uv1 = clamp(0.5 + rot2(q - 0.5, a) * 0.84 * pulse + vec2(-0.14 * cos(a), 0.12 * sin(a)), 0.06, 0.94);
  vec2 uv2 = clamp(0.5 + rot2(q - 0.5, -a) * 0.78 * pulse + vec2(0.14 * cos(a + 1.57), -0.12 * sin(a + 1.57)), 0.06, 0.94);
  vec2 uv3 = clamp(0.5 + rot2(q - 0.5, 2.0 * a) * 0.72 * pulse + vec2(-0.12 * sin(a + 2.6), 0.12 * cos(a + 2.6)), 0.06, 0.94);

  vec3 c0 = texture(uImg, uv0).rgb;
  vec3 c1 = texture(uImg, uv1).rgb;
  vec3 c2 = texture(uImg, uv2).rgb;
  vec3 c3 = texture(uImg, uv3).rgb;

  vec3 col = (c0 * w0 + c1 * w1 + c2 * w2 + c3 * w3) / (w0 + w1 + w2 + w3 + 0.0001);

  // Apple Music fluid mesh: rich saturated color washes, smooth luma rolloff,
  // and clean IGN dithering (no harsh banding or dull grey crush).
  col = clamp((col - 0.5) * 1.10 + 0.5, 0.0, 1.0);
  float satLuma = dot(col, vec3(0.2126, 0.7152, 0.0722));
  col = clamp(mix(vec3(satLuma), col, 1.24), 0.0, 1.0);
  col *= (1.0 + 0.22 * uBeat);

  float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
  if (luma > 0.30) {
    float targetLuma = 0.30 + (luma - 0.30) * 0.25;
    col *= targetLuma / max(luma, 0.0001);
  }
  col *= (1.0 - uScrim);

  // Interleaved Gradient Noise (IGN) dither to eliminate 8-bit dark gradient banding
  float ign = fract(52.9829189 * fract(dot(FlutterFragCoord().xy, vec2(0.06711056, 0.00583715))));
  col += (ign - 0.5) / 255.0;

  fragColor = vec4(clamp(col, 0.0, 1.0), 1.0);
}
