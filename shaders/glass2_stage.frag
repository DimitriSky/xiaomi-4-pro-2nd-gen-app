#include <flutter/runtime_effect.glsl>
precision highp float;

// Relights the path-traced glass scooter. Every light arrives in its own
// channel. The filament also carries its position on the path, so the battery
// level, the ignition front and the charging pulse are all evaluated here.
uniform vec2 size;
uniform float day;
uniform float fill;    // battery 0…1
uniform float ignite;  // warm front travelling from tail to handlebar
uniform float power;   // verified unlock: wheels, headlamp and tail light
uniform float pulse;   // charging pulse position, negative when idle
uniform float danger;
uniform float reveal;
uniform float level;   // resting brightness, low while the battery is unknown
uniform float feather; // 1 when the page is wider than the picture
uniform sampler2D lightMap;
uniform sampler2D glassMap;
uniform sampler2D lampMap;
uniform sampler2D dayMap;
out vec4 fragColor;

vec3 lin(vec3 c) { return pow(c, vec3(2.2)); }
vec3 ramp(vec3 a, vec3 b, vec3 c, vec3 d, float t) {
  vec3 r = mix(a, b, smoothstep(0., .35, t));
  r = mix(r, c, smoothstep(.35, .72, t));
  return mix(r, d, smoothstep(.72, 1., t));
}
vec3 tone(vec3 x) {
  return pow(clamp((x * (2.51 * x + .03)) / (x * (2.43 * x + .59) + .14), 0., 1.), vec3(1. / 2.2));
}

void main() {
  vec2 uv = FlutterFragCoord().xy / size;
  vec3 a = texture(lightMap, uv).rgb;
  vec3 g = texture(glassMap, uv).rgb;
  vec3 l = texture(lampMap, uv).rgb;
  float I = a.r * a.r * 1.6, m = a.g, s = a.b * .5;
  vec3 lamps = l * l * vec3(1.6, 4., 2.);
  float soft = s * 1.15 + .010;
  float lit = 1. - smoothstep(-1., 1., (m - fill * reveal) / soft);
  // Start and end the front clear of the tail and the handlebar.
  float front = mix(-.35, 1.35, ignite / 1.18);
  float hot = 1. - smoothstep(-1., 1., (m - front) / (soft + .03));
  float moving = step(.001, ignite) * step(front, 1.1);
  float w2 = s * s + .0009;
  float spark = moving * exp(-(m - front) * (m - front) / (2. * w2)) * .03 / sqrt(w2);
  float run = pulse < 0. ? 0. : exp(-(m - pulse) * (m - pulse) / (2. * (s * s + .003))) * .055 / sqrt(s * s + .003);
  run *= lit;

  vec3 warm = ramp(lin(vec3(1., .13, .06)), lin(vec3(1., .40, .12)), lin(vec3(1., .72, .38)), lin(vec3(1., .94, .83)), m);
  vec3 cool = ramp(lin(vec3(.27, .53, .66)), lin(vec3(.42, .70, .82)), lin(vec3(.66, .87, .94)), lin(vec3(.91, .97, 1.)), m);
  vec3 alarm = lin(vec3(1., .20, .16));
  cool = mix(cool, alarm, danger);
  warm = mix(warm, alarm, danger * .7);
  vec3 aura = mix(lin(vec3(.44, .67, .76)), lin(vec3(1., .47, .20)), power);

  // Fade the picture into the page. The floor has no edge.
  float edge = smoothstep(1., .84, uv.y) * smoothstep(0., .05, uv.y);
  float side = mix(1., smoothstep(0., .13, uv.x) * smoothstep(1., .87, uv.x), feather);
  edge *= side;

  if (day < .5) {
    vec3 c = g.r * g.r * 2. * lin(vec3(.87, .94, .96)) * .52;
    c += g.g * g.g * (aura * mix(.24, .30, power) + .035);
    c += I * lit * level * mix(cool * mix(1.5, 5., danger), warm * 3.4, hot);
    c += I * spark * lin(vec3(1., .90, .76)) * 5.;
    c += I * run * mix(lin(vec3(.80, .95, 1.)), lin(vec3(1., .93, .80)), hot) * 3.4;
    c += I * .035;
    c += lamps.r * mix(lin(vec3(.44, .67, .76)) * .13, lin(vec3(1., .52, .22)) * 1.25, power);
    c += power * (lamps.g * lin(vec3(1., .95, .87)) * 6. + lamps.b * lin(vec3(1., .09, .05)) * 3.6);
    // The beam leaves the lamp and thins out with distance.
    vec2 ray = (uv - vec2(.694, .197)) * vec2(1., 480. / 390.);
    float along = dot(ray, vec2(.985, .174)), off = abs(dot(ray, vec2(-.174, .985)));
    float cone = along > 0. ? exp(-pow(off / (.012 + along * .27), 2.)) * exp(-along * 4.2) * smoothstep(0., .03, along) : 0.;
    c += power * cone * lin(vec3(1., .90, .76)) * .085;
    vec3 rgb = tone(c * .95) * edge;
    float alpha = (1. - pow(clamp(g.b, 0., 1.), 1. / 2.2)) * edge;
    fragColor = vec4(rgb, max(alpha, max(rgb.r, max(rgb.g, rgb.b)) * .35));
    return;
  }

  // By day the light becomes pigment held in the glass, and its spill a stain.
  float shade = min(texture(dayMap, uv).r * 1.1652, 1.12);
  vec3 pigment = mix(ramp(vec3(.10, .32, .41), vec3(.13, .40, .50), vec3(.24, .52, .62), vec3(.42, .67, .75), m),
                     ramp(vec3(.90, .16, .06), vec3(.98, .33, .07), vec3(1., .52, .12), vec3(1., .70, .26), m), hot);
  pigment = mix(pigment, vec3(.86, .14, .10), danger);
  float k = 1. - exp(-I * (lit * level * mix(2.9, 3.6, hot) + spark * 4.));
  float ring = 1. - exp(-lamps.r * 1.5 * power);
  float back = 1. - exp(-lamps.b * 2.6 * power);
  vec3 tint = mix(mix(pigment, vec3(.98, .42, .14), ring * (1. - k)), vec3(.88, .08, .05), back);
  k = max(max(k, ring), back) * .96;
  tint = mix(tint, vec3(1.), clamp(I * run * 1.6, 0., .75));
  float dark = clamp(1. - pow(min(shade, 1.), 1.9), 0., 1.);
  float gleam = clamp((shade - 1.) * 5., 0., 1.);
  vec3 body = mix(vec3(.15, .22, .25), vec3(1.), gleam);
  float cover = max(dark, gleam * .8);
  float alpha = cover * (1. - k) + k;
  vec3 rgb = body * cover * (1. - k) + tint * k;
  float head = clamp(lamps.g * power * .8, 0., 1.);
  rgb = rgb * (1. - head) + vec3(1., .95, .82) * head;
  alpha = alpha * (1. - head) + head;
  fragColor = vec4(rgb, alpha) * edge;
}
