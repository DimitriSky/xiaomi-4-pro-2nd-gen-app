#include <flutter/runtime_effect.glsl>
precision highp float;

uniform float pitch;
out vec4 fragColor;

// One fixed matrix across the whole panel. The electrodes have a brighter
// centre and the same slight variation in reflectance from frame to frame.
void main() {
  vec2 cell = FlutterFragCoord().xy / pitch;
  vec2 d = abs(fract(cell) - 0.5);
  vec2 hash = fract(floor(cell) * vec2(0.1031, 0.1137));
  hash += dot(hash, hash.yx + 19.19);
  float grain = fract(hash.x * hash.y);
  float gap = smoothstep(0.21, 0.54, max(d.x, d.y));
  float light = (1.0 - smoothstep(0.0, 0.21, dot(d, d))) * (0.10 + grain * 0.145);
  float shade = 0.085 * gap + 0.026 * grain;
  vec3 reflection = vec3(1.0, 1.0, 0.87) * light * 0.32;
  fragColor = vec4(vec3(0.28, 0.48, 0.30) * shade + reflection, shade + light * 0.32);
}
