#include <flutter/runtime_effect.glsl>
precision highp float;

// A thick rounded slab. Light enters the lip that faces the lamp, runs through
// the body and leaves as a caustic on the far lip, like a real cast edge.
uniform vec2 size;
uniform float radius;
uniform float day;
uniform vec2 lamp;     // main light in local coordinates
uniform vec3 tint;
uniform float energy;
uniform vec2 touch;
uniform float power;   // finger highlight
uniform float raised;  // 1 for buttons
out vec4 fragColor;

float sdf(vec2 p, vec2 b, float r) { vec2 q = abs(p) - b + r; return min(max(q.x, q.y), 0.) + length(max(q, 0.)) - r; }

void main() {
  vec2 p = FlutterFragCoord().xy, c = size * .5, q = p - c;
  float r = min(radius, min(c.x, c.y));
  float d = sdf(q, c - .5, r);
  float cover = clamp(.5 - d, 0., 1.);
  vec2 e = vec2(.6, 0.);
  vec2 n = normalize(vec2(sdf(q + e.xy, c - .5, r) - sdf(q - e.xy, c - .5, r),
                          sdf(q + e.yx, c - .5, r) - sdf(q - e.yx, c - .5, r)) + 1e-5);
  vec2 toLamp = lamp - p;
  vec2 L = toLamp / max(length(toLamp), 1.);
  float reach = 1. / (1. + dot(toLamp, toLamp) / 90000.);
  float face = dot(n, L), into = max(face, 0.), away = max(-face, 0.);
  float sky = max(-n.y * .85 - n.x * .3, 0.);          // cold studio light
  float hair = exp(-abs(d + .9) * 1.5);
  float bevel = exp(d / 5.), depth = exp(d / 17.);

  vec3 lightCol = mix(tint, vec3(1.), .18);
  vec3 add; float a;
  if (day < .5) {
    add = vec3(.80, .90, .93) * (hair * (sky * .52 + .11) + bevel * sky * .07);
    add += lightCol * energy * reach * (hair * (into * 1.15 + away * .55) + bevel * into * .30 + depth * (into * .10 + away * .13));
    add += vec3(.62, .74, .78) * mix(.050, .085, raised) * mix(1.25, .7, p.y / size.y);
    a = mix(.16, .24, raised);
  } else {
    add = vec3(1.) * (hair * (.55 + sky * .45) + bevel * sky * .35 + mix(.34, .52, raised));
    float under = hair * max(n.y, 0.) * .16 + bevel * max(n.y, 0.) * .07;
    add -= under * vec3(1., .82, .74);
    add += (lightCol - .55) * energy * reach * (depth * away * .30 + bevel * into * .35);
    a = clamp(mix(.40, .60, raised) + hair * .5, 0., .96);
    add = min(add, vec3(a));
  }
  float t = length(p - touch);
  add += mix(vec3(.75, .88, .92), vec3(1.), day) * power * (exp(-t * t / 5200.) * mix(.10, .22, day) + hair * exp(-t * t / 2600.) * .75);
  add = clamp(add, 0., 1.);
  a = max(a, max(add.r, max(add.g, add.b)));
  if (day > .5) a = max(a, .3);
  fragColor = vec4(add, a) * cover;
}
