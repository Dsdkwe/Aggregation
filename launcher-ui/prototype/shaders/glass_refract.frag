#version 460 core

#include <flutter/runtime_effect.glsl>

// ---------------------------------------------------------------------------
// Liquid Glass refraction prototype (Aggregation UI).
//
// Flutter contract for ui.ImageFilter.shader:
//   * the FIRST uniform must be a vec2 -> the engine fills it with the
//     size (in pixels) of the filter input texture;
//   * the FIRST sampler2D uniform is filled by the engine with the filter
//     input image.
//   => Dart must NOT assign uImageSize nor uBackdrop.
//
// Everything else is a plain presentation parameter owned by the Dart side.
// No business logic, no time/state, deterministic per bitmap size.
// ---------------------------------------------------------------------------

uniform vec2 uImageSize;      // engine-filled: input texture size (px)
uniform vec2 uBoxSize;        // size of the glass box (px, device pixels)
uniform float uRadius;        // corner radius (px, device pixels)
uniform float uRefract;       // edge refraction strength (px)
uniform float uDispersion;    // chromatic dispersion 0..1
uniform vec4 uRimColor;       // rgb = rim tint, a = rim strength
uniform sampler2D uBackdrop;  // engine-filled: filter input image

out vec4 fragColor;

float sdRoundBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + r;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

vec4 sampleBackdrop(vec2 p) {
  vec2 size = max(uImageSize, vec2(1.0));
  vec2 uv = p / size;
#ifdef IMPELLER_TARGET_OPENGLES
  // Impeller's GLES backend has a reversed y axis.
  uv.y = 1.0 - uv.y;
#endif
  uv = clamp(uv, vec2(0.0), vec2(1.0));
  return texture(uBackdrop, uv);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 halfBox = max(uBoxSize * 0.5, vec2(1.0));
  float radius = clamp(uRadius, 0.0, min(halfBox.x, halfBox.y));

  // Signed distance to the rounded box: 0 on the edge, negative inside.
  float dist = sdRoundBox(p - halfBox, halfBox - vec2(1.0), radius);

  // inside: 1 in the flat core, 0 at the edge. edge: the opposite.
  float inside = clamp(-dist / max(radius, 1.0), 0.0, 1.0);
  float edge = 1.0 - inside;
  float falloff = edge * edge;

  // Push the sample position outward near the border -> lens-like bending.
  vec2 dir = normalize(halfBox - p + vec2(1.0e-5));
  float amount = uRefract * falloff;
  vec2 basePoint = p - dir * amount;

  // Per-channel offset = chromatic dispersion on the rim.
  float shift = uDispersion * amount;
  vec4 sampleR = sampleBackdrop(basePoint - dir * shift);
  vec4 sampleG = sampleBackdrop(basePoint);
  vec4 sampleB = sampleBackdrop(basePoint + dir * shift);

  vec3 color = vec3(sampleR.r, sampleG.g, sampleB.b);

  // Inner rim highlight.
  float rim = clamp(pow(edge, 5.0) * uRimColor.a, 0.0, 1.0);
  color = mix(color, uRimColor.rgb, rim);

  fragColor = vec4(color, 1.0);
}
