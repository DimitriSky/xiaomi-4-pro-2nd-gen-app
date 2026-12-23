#include <flutter/runtime_effect.glsl>
precision highp float;

// The motor latch: a recessed channel that conducts light, and a loose lens
// that slides in it. The lens bends the engraved label and the light beneath.
uniform vec2 size;     // channel
uniform vec4 lens;     // centre x, centre y, width, height
uniform float day;
uniform vec3 from;     // light already in the channel
uniform vec3 hint;     // colour of the state this control leads to
uniform float trail;   // light conducted behind the lens
uniform float origin;  // side the light enters from: 0 left, 1 right
uniform float glow;    // resting light in the lip
uniform float phase;   // travelling reflection, negative when idle
uniform float ink;     // label opacity
uniform vec2 touch;
uniform float power;
uniform float flash;
uniform float reading; // 1 when the lens magnifies the text under its middle
uniform float reach;   // where the light stops: 0 under the middle of the lens, 1 at its edge
uniform sampler2D label;
out vec4 fragColor;

float sdf(vec2 p, vec2 b, float r) { vec2 q = abs(p) - b + r; return min(max(q.x, q.y), 0.) + length(max(q, 0.)) - r; }
float mark(vec2 p) { vec2 u = p / size; return (u.x < 0. || u.x > 1. || u.y < 0. || u.y > 1.) ? 0. : texture(label, u).a * ink; }

// Light held by the channel at a point. Shared by the bed and the lens.
vec3 held(vec2 p) {
  float x = origin < .5 ? p.x : size.x - p.x;
  float y = (p.y - size.y * .5) / (size.y * .5);
  // A round lens looks best half lit, with the light meeting its middle.
  float mid = origin < .5 ? lens.x : size.x - lens.x;
  float middle = clamp(x / max(mid, 1.), 0., 1.);
  middle = smoothstep(14., -14., x - mid) * mix(.10, 1., middle * middle);
  // A wide lens is filled to its rounded leading edge.
  float r = lens.w * .5, dy = min(abs(p.y - lens.y), r);
  float nose = mid + lens.z * .5 - r;
  float head = nose + sqrt(max(r * r - dy * dy, 0.));
  float along = clamp(x / max(nose + r - lens.z * .75, r), 0., 1.);
  float loose = pow(dy / r, 6.) * 34.;
  float inside = 1. - smoothstep(-8. - loose, 2. + loose * .3, x - head);
  float tube = .34 + .66 * exp(-y * y * 3.2);
  vec3 c = from * mix(middle, inside * mix(.10, 1., along * along), reach) * trail * tube;
  if (phase >= 0.) {
    float at = mix(-.25, 1.25, phase) * size.x;
    float d = (p.x + y * 9. - at) / (size.x * .13);
    c += mix(hint, vec3(1.), .3) * exp(-d * d) * .50 * tube;
  }
  return c;
}

void main() {
  vec2 p = FlutterFragCoord().xy, c = size * .5;
  float R = c.y, d = sdf(p - c, c - .5, R);
  float cover = clamp(.5 - d, 0., 1.);
  vec2 q = p - lens.xy, b = lens.zw * .5;
  float dl = sdf(q, b, b.y);
  float y = p.y / size.y;

  // Bed: carved into the page, shadowed under the top lip.
  vec3 rgb; float a;
  vec3 fall = held(p);
  float lip = exp(d / 3.5), hair = exp(-abs(d + .8) * 1.6);
  if (day < .5) {
    rgb = vec3(.012, .020, .024) * (1. - lip * (1. - y));
    rgb += hair * vec3(.80, .92, .95) * mix(.05, .30, y * y);
    a = .78;
  } else {
    rgb = mix(vec3(.77, .82, .83), vec3(.87, .905, .91), y) * (1. - lip * (1. - y) * .28);
    rgb += hair * y * .4;
    a = .62;
    rgb *= a;
  }
  float seat = pow(max(y, 0.), 3.);
  vec3 lowlight = hint * glow * seat * (exp((d + 2.) / 9.) * .55 + hair * 1.1);
  float shadow = exp(-max(sdf(p - lens.xy - vec2(0., 5.), b, b.y), 0.) / 7.) * mix(.62, .26, day);
  rgb *= 1. - shadow;
  if (day < .5) {
    rgb += fall + lowlight;
    float text = mark(p);
    rgb = mix(rgb, vec3(.90, .95, .96) + fall * .4, text * .86);
  } else {
    float k = clamp(max(fall.r, max(fall.g, fall.b)) * 1.05, 0., .92);
    rgb = rgb * (1. - k) + from * k; a = max(a, k);
    float h = clamp(glow * seat * (exp((d + 2.) / 9.) * .5 + hair * .5), 0., .8);
    rgb = rgb * (1. - h) + hint * h; a = max(a, h);
    float text = mark(p);
    rgb = mix(rgb, vec3(.10, .15, .17), text * .88); a = max(a, text * .88);
  }

  // Lens: a flat-topped drop. Its shoulder bends hard, its centre magnifies.
  if (dl < 1.) {
    float body = clamp(.5 - dl, 0., 1.);
    vec2 axis = vec2(clamp(q.x, -(b.x - b.y), b.x - b.y), 0.);
    vec2 v = (q - axis) / b.y;
    float rr = clamp(length(v), 0., 1.);
    vec2 n = v / max(rr, 1e-3);
    float shoulder = pow(rr, 5.);
    // A reading lens scales evenly, so wide letters keep their shape.
    vec2 src = mix(lens.xy + axis + (q - axis) * mix(.80, -.55, shoulder),
                   lens.xy + q * .94 - (q - axis) * shoulder * vec2(1.15, .30), reading);
    vec2 split = n * min(shoulder, .5) * 2.4;
    vec3 under = held(src);
    // Strong light keeps its colour, and the padlock keeps a calm backdrop.
    float peak = max(under.r, max(under.g, under.b));
    under /= 1. + 1.2 * reach * (1. - day) * max(peak - .30, 0.);
    under *= 1. - .42 * reach * (1. - reading) * (1. - day) * smoothstep(.30, .75, peak) * exp(-dot(q, q) / (b.y * b.y * .45));
    // Letters shatter and fold back around the shoulder. This is the signature
    // of the latch, not an artefact. The middle belongs to the padlock.
    vec3 letters = vec3(mark(src + split), mark(src), mark(src - split)) * mix(smoothstep(.52, .80, rr), 1.15, reading) * smoothstep(.97, .86, rr);
    float rim = exp(dl / 1.3), fres = pow(rr, 3.5);
    // The studio softbox, wrapped around the shoulder.
    float win = smoothstep(.60, .74, rr) * smoothstep(.94, .84, rr) * smoothstep(.35, .95, dot(n, vec2(-.42, -.907)));
    float crescent = smoothstep(.45, .95, rr) * pow(max(n.y, 0.), 1.6);
    float up = max(-n.y * .9 - n.x * .3, 0.);
    float lit = 0.;
    vec3 lc;
    if (day < .5) {
      lc = mix(vec3(.105, .135, .148), vec3(.030, .042, .048), smoothstep(-.9, .7, v.y));
      lc += under * mix(1.25, 1.05, reach) + letters * .8;
      lc += vec3(.82, .93, .96) * (win * .34 + rim * (up * .95 + .16) + fres * up * .16);
      lc += mix(hint, from, step(.02, trail) * .6) * crescent * (.20 + .80 * glow + .5 * trail);
    } else {
      // One piece of glass in every state: a mid-tone body under a clear
      // highlight. Only the colour changes, so nothing flares when it moves.
      vec3 glass = mix(vec3(.836, .860, .868), vec3(.776, .810, .821), smoothstep(-.95, -.25, v.y));
      glass = mix(glass, vec3(.832, .861, .871), smoothstep(.1, 1., v.y));
      vec3 bright = mix(vec3(.985, .995, 1.), vec3(.86, .895, .905), smoothstep(-.9, .9, v.y));
      float k = clamp(max(under.r, max(under.g, under.b)) * .75, 0., .8);
      float ahead = (origin < .5 ? q.x : -q.x) / b.x;
      k *= mix(1., .42, reach * smoothstep(-.35, .95, ahead));
      lit = k / .8;
      lc = mix(mix(glass, bright, lit), from, k) - letters * .75;
      lc += win * mix(.130, .42, lit) + rim * up * mix(.20, .40, lit);
      lc -= rim * max(n.y, 0.) * .16;
      lc = mix(lc, hint, crescent * (.18 + .42 * glow));
    }
    float t = length(p - touch);
    lc += power * mix(1., mix(.28, 1., lit), day) * (exp(-t * t / 900.) * .16 + rim * exp(-t * t / 1500.) * .8);
    rgb = mix(rgb, clamp(lc, 0., 1.), body);
    a = mix(a, 1., body);
  }
  rgb += from * flash * (hair * .9 + lip * .35 + .10);
  rgb = clamp(rgb, 0., 1.);
  a = max(a, max(rgb.r, max(rgb.g, rgb.b)));
  fragColor = vec4(rgb, a) * cover;
}
