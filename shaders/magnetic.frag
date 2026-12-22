#include <flutter/runtime_effect.glsl>
precision highp float;

// Coordinates are in logical pixels. The etched plate is stationary under
// the moving lens. Only the rounded ends and top/bottom bend the light.
uniform vec2 lens;
uniform vec2 plate;
uniform float center;
uniform float day;
uniform sampler2D markings;
out vec4 fragColor;

float samplePlate(vec2 pt) {
  return texture(markings, pt / plate).a;
}

void main() {
  vec2 p = FlutterFragCoord().xy - lens * 0.5;
  float radius = 0.5 * lens.y;
  float halfRun = 0.5 * (lens.x - lens.y);
  vec2 normal = p - vec2(clamp(p.x, -halfRun, halfRun), 0.);
  float edge = pow(min(length(normal) / radius, 1.), 5.8);
  vec2 q = vec2(center, plate.y * 0.5) + p / 1.295
      - normal * edge * vec2(.355, .34);
  float separation = .024 * normal.x * edge;
  vec2 shift = vec2(separation, 0.);
  vec3 icon = vec3(samplePlate(q + shift), samplePlate(q), samplePlate(q - shift));
  float rib = abs(fract((q.x - plate.x * .5) / (plate.y * 19. / 234.) + .5) - .5);
  float stripe = (1. - smoothstep(.0, .079, rib)) * .25;
  vec3 coverage = max(vec3(stripe), icon);
  vec3 light = coverage * mix(vec3(.973, .961, .941), vec3(.157, .137, .11), day);
  fragColor = vec4(light, max(coverage.r, max(coverage.g, coverage.b)));
}
