#version 460 core
// One day of the weekly painting, brushed in (tools/painting_layers README §4).
// Output is a transmittance image: draw it with BlendMode.multiply over the
// paper and the days already painted.
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uProgress; // 0 → 1 + EDGE over the animation
uniform sampler2D uLayer; // layer_k (transmittance, white = no paint)
uniform sampler2D uTime;  // time_k (0 = painted first)

out vec4 fragColor;

const float EDGE = 0.05;

float hash(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  // A little grain on the front so it doesn't advance like a clean wipe.
  float t = texture(uTime, uv).r + (hash(floor(FlutterFragCoord().xy)) - 0.5) * 0.012;
  float a = clamp((uProgress - t) / EDGE, 0.0, 1.0);
  // Wet edge: pigment pools at the moving front, then settles to its final density.
  float wet = a * (1.0 - a) * 4.0;
  vec3 layer = texture(uLayer, uv).rgb;
  // Partial paint = partial density: T^a == exp(-D * a).
  fragColor = vec4(pow(max(layer, vec3(0.001)), vec3(a + 0.45 * wet)), 1.0);
}
