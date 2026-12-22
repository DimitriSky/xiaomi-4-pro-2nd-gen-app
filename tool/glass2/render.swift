// Path traces the cast-glass scooter for the Glass 2 theme.
//   swiftc -O tool/glass2/render.swift -o /tmp/render && /tmp/render out.raw 1248 1536 900
// Every light is accumulated separately, so the app can relight the picture.
// Output: 12 floats per pixel, see `Sum` in the kernel.
import Foundation
import Metal

let args = CommandLine.arguments
let width = Int(args[2])!, height = Int(args[3])!, samples = Int(args[4])!

let source = """
#include <metal_stdlib>
using namespace metal;
struct Args { uint w, h, pass, count; };

static uint next(thread uint &s) { s = s * 747796405u + 2891336453u;
  uint v = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u; return (v >> 22u) ^ v; }
static float rnd(thread uint &s) { return float(next(s) >> 8) / 16777216.0; }

static float smin(float a, float b, float k) {
  float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * .25; }
static float cap(float3 p, float3 a, float3 b, float r) {
  float3 pa = p - a, ba = b - a;
  float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0); return length(pa - ba * h) - r; }
static float2 seg(float3 p, float3 a, float3 b) {
  float3 pa = p - a, ba = b - a;
  float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0); return float2(length(pa - ba * h), h); }
static float torus(float3 q, float R, float r) { return length(float2(length(q.xy) - R, q.z)) - r; }
static float disc(float3 q, float R, float h, float r) {
  float2 d = float2(length(q.xy) - R + r, abs(q.z) - h + r);
  return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - r; }
// Mudguard: a wide curved ribbon over the wheel between two angles.
static float guard_(float3 q, float R, float mid, float span) {
  float a = atan2(q.y, q.x) - mid; a = clamp(a, -span, span) + mid;
  float2 c = float2(cos(a), sin(a)) * R;
  float2 n = float2(cos(a), sin(a));
  float2 e = q.xy - c; float u = dot(e, n), v = dot(e, float2(-n.y, n.x));
  float3 d = abs(float3(u, v, q.z)) - float3(.0015, .0, .024);
  return length(max(d, 0.0)) + min(max(d.x, max(d.y, d.z)), 0.0) - .0065; }

constant float3 rear = float3(-.47, .131, 0), front = float3(.47, .131, 0);
constant float3 crown = float3(.378, .335, 0), top = float3(.212, 1.118, 0);
constant float3 tail = float3(-.619, .206, 0), lamp = float3(.262, 1.012, 0);
constant float3 d0 = float3(-.33, .142, 0), d1 = float3(.19, .142, 0), nc = float3(.315, .142, 0);

static float3 bez(float t) { float u = 1 - t; return d1 * u * u + nc * 2 * u * t + crown * t * t; }

// Distance to the light path and arc position 0…1 from tail to handlebar.
static float2 spine(float3 p) {
  const float A = .52, B = .285, C = .72, L = A + B + C;
  float2 s = seg(p, d0, d1); float2 best = float2(s.x, s.y * A / L);
  float3 a = d1;
  for (int i = 1; i <= 7; i++) { float3 b = bez(i / 7.0); s = seg(p, a, b);
    if (s.x < best.x) best = float2(s.x, (A + B * (i - 1 + s.y) / 7.0) / L); a = b; }
  s = seg(p, crown, mix(crown, top, .92));
  if (s.x < best.x) best = float2(s.x, (A + B + C * s.y) / L);
  return best; }

static float glass(float3 p) {
  float3 m = float3(p.xy, abs(p.z));
  float g = 1e3;
  for (int i = 0; i < 2; i++) { float3 q = p - (i ? front : rear);
    float r = length(q);
    if (r > .30) { g = min(g, r - .20); continue; }
    g = min(g, torus(q, .104, .027));
    g = smin(g, disc(q, .1, .006, .005), .014);
    g = smin(g, disc(q, .036, .026, .012), .02);
  }
  float3 b = abs(p - float3(-.07, .142, 0)) - float3(.262, .004, .052);
  float body = length(max(b, 0.0)) + min(max(b.x, max(b.y, b.z)), 0.0) - .0205;
  float3 a = d1; float neck = 1e3;
  for (int i = 1; i <= 7; i++) { float3 e = bez(i / 7.0); neck = min(neck, cap(p, a, e, .026)); a = e; }
  body = smin(body, neck, .045);
  float2 s = seg(p, crown, top);
  body = smin(body, s.x - mix(.0265, .0205, s.y), .03);
  float arm = cap(m, float3(-.33, .142, .046), float3(-.47, .131, .046), .0115);
  body = smin(body, arm, .03);
  float fork = min(cap(m, float3(.386, .318, 0), float3(.386, .318, .046), .0135),
                   cap(m, float3(.386, .318, .046), float3(.47, .131, .046), .0115));
  body = smin(body, fork, .03);
  float bar = cap(m, top, top + float3(-.012, .004, .235), .0105);
  bar = smin(bar, cap(m, top + float3(-.007, .003, .135), top + float3(-.012, .004, .232), .0165), .012);
  bar = smin(bar, cap(p, top + float3(-.03, .012, 0), top + float3(.022, .002, 0), .021), .03);
  bar = smin(bar, cap(m, top + float3(.018, -.008, .105), top + float3(.045, -.028, .2), .0045), .012);
  body = smin(body, bar, .02);
  body = smin(body, cap(p, lamp - float3(.03, 0, 0), lamp, .0235), .02);
  g = min(g, body);
  g = min(g, guard_(p - rear, .158, 1.72, .95));
  g = smin(g, cap(p, tail, tail + float3(.006, .016, 0), .0135), .012);
  g = min(g, guard_(p - front, .158, 1.35, .62));
  return g; }

// Emitters live inside the glass. x: distance, y: kind, z: path position.
static float3 core(float3 p) {
  float2 s = spine(p); float3 r = float3(s.x - .0044, 0, s.y);
  float w = min(torus(p - rear, .104, .0027), torus(p - front, .104, .0027));
  if (w < r.x) r = float3(w, 1, 0);
  float h = length(p - lamp + float3(.004, 0, 0)) - .0135;
  if (h < r.x) r = float3(h, 2, 0);
  float t = length(p - tail) - .0075;
  if (t < r.x) r = float3(t, 3, 0);
  return r; }

static float3 normal(float3 p) { const float e = .0004; const float2 k = float2(1, -1);
  return normalize(k.xyy * glass(p + k.xyy * e) + k.yyx * glass(p + k.yyx * e)
                 + k.yxy * glass(p + k.yxy * e) + k.xxx * glass(p + k.xxx * e)); }
static float3 corenormal(float3 p) { const float e = .0004; const float2 k = float2(1, -1);
  return normalize(k.xyy * core(p + k.xyy * e).x + k.yyx * core(p + k.yyx * e).x
                 + k.yxy * core(p + k.yxy * e).x + k.xxx * core(p + k.xxx * e).x); }

static float box(float x, float a, float b, float s) { return smoothstep(a - s, a + s, x) * (1 - smoothstep(b - s, b + s, x)); }
static float key(float3 d) {   // one large softbox above, one tall strip in front
  float over = d.y > .05 ? box(d.x / d.y, -.95, .35, .07) * box(d.z / d.y, -.15, .75, .07) : 0;
  float az = atan2(d.x, d.z);
  float strip = box(az, .62, .84, .03) * box(d.y, -.05, .75, .05);
  return over + strip * .8; }
static float rim(float3 d) { return exp(-pow((d.y - .05) / .17, 2)) * smoothstep(.35, -.5, d.z); }
static float day(float3 d) {
  float v = mix(.72, 1.0, smoothstep(-.2, .5, d.y));
  float az = abs(atan2(d.x, d.z));
  v *= 1 - .86 * box(az, 1.05, 1.85, .16) * (1 - smoothstep(.55, .8, d.y));
  return v + .25 * key(d); }

kernel void trace(device float *sum [[buffer(0)]], constant Args &a [[buffer(1)]],
                  uint2 id [[thread_position_in_grid]]) {
  uint seed = (id.x * 1973u + id.y * 9277u) ^ (a.pass * 26699u) ^ 0x5bd1e995u; next(seed);
  float out[12] = {0};
  const float yaw = .40, pitch = .115, dist = 5.2;
  float3 back = float3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch));
  float3 right = normalize(cross(float3(0, 1, 0), back)), up = cross(back, right);
  float3 aim = float3(.0, .535, 0), eye = aim + back * dist;
  for (uint n = 0; n < a.count; n++) {
    float2 uv = (float2(id) + float2(rnd(seed), rnd(seed)) - .5 * float2(a.w, a.h)) / a.w * 1.30;
    float3 o = eye, d = normalize(aim + right * uv.x - up * uv.y - eye);
    float w = 1, spill = 1; bool inside = false, first = true, floorFirst = false, touched = false;
    o += d * (dist - 1.6);
    for (int bounce = 0; bounce < 18; bounce++) {
      float t = 0; int hit = 0; float3 c = 0;
      float ground = d.y < -1e-5 ? -o.y / d.y : 1e9;
      if (!inside) {
        for (int i = 0; i < 110; i++) { float s = glass(o + d * t);
          if (s < .00025) { hit = 1; break; } t += s * .92; if (t > ground || t > 4.5) break; }
        if (!hit && ground < 40) { t = ground; hit = 2; }
      } else {
        for (int i = 0; i < 110; i++) { float3 p = o + d * t; float s = -glass(p); c = core(p);
          if (c.x < .0003) { hit = 3; break; } if (s < .00025) { hit = 1; break; }
          t += min(s, c.x) * .92; if (t > 3) break; }
      }
      if (!hit) {
        if (inside) break;
        if (first) { out[5] += 1; out[9] += 1; break; }
        float cw = min(w, 4.0);
        if (floorFirst && !touched) { out[5] += cw; out[9] += cw; out[3] += 0; break; }
        out[3] += cw * key(d); out[4] += cw * rim(d);
        out[5] += cw * (d.z < .2 ? 1.0 : .25);
        out[9] += cw * (floorFirst ? 1.0 : day(d)); break;
      }
      float3 p = o + d * t;
      if (inside) w *= exp(-t * .9);
      if (hit == 3) {
        int kind = int(c.y);
        if (kind == 0) { float e = spill * w; out[0] += e; out[1] += e * c.z; out[2] += e * c.z * c.z; }
        if (kind == 1) out[6] += spill * w;
        if (kind == 2) out[7] += spill * w * (.25 + 5 * pow(max(-d.x, 0.0), 5.0));
        if (kind == 3) out[8] += spill * w * (.5 + 2 * pow(max(d.x, 0.0), 3.0));
        // Unlit, the filament is a pale ceramic thread. Keep tracing for that look.
        w *= .8; float3 nn = corenormal(p);
        float z = 1 - 2 * rnd(seed), ph = 6.2831853 * rnd(seed), r = sqrt(max(0.0, 1 - z * z));
        d = normalize(nn + float3(r * cos(ph), r * sin(ph), z)); o = p + nn * .0012; first = false; spill *= .2; continue;
      }
      if (hit == 2) {
        if (first) { floorFirst = true; out[10] += 1; }
        first = false; p.y = 0;
        float f = .05 + .62 * pow(1 - abs(d.y), 5.0);
        if (rnd(seed) < f) {
          float3 r = reflect(d, float3(0, 1, 0));
          float z = 1 - 2 * rnd(seed), ph = 6.2831853 * rnd(seed), q = sqrt(max(0.0, 1 - z * z));
          d = normalize(r + .035 * pow(rnd(seed), .7) * float3(q * cos(ph), q * sin(ph), z)); d.y = abs(d.y);
        } else {
          float u = rnd(seed), ph = 6.2831853 * rnd(seed);
          d = float3(sqrt(u) * cos(ph), sqrt(1 - u) + 1e-4, sqrt(u) * sin(ph));
          if (floorFirst && !touched) spill *= 3.2; else spill *= .5;
          if (!floorFirst) w *= .9;
        }
        o = p + float3(0, .0008, 0); continue;
      }
      touched = true; first = false;
      float3 nn = normal(p); float eta = 1 / 1.47;
      if (inside) { nn = -nn; eta = 1.47; }
      float cosi = min(-dot(d, nn), 1.0);
      if (cosi < 0) { o = p + d * .0012; inside = !inside; continue; }
      float k = 1 - eta * eta * (1 - cosi * cosi), F = 1;
      if (k > 0) { float ct = sqrt(k), n1 = inside ? 1.47 : 1, n2 = inside ? 1 : 1.47;
        float rs = (n1 * cosi - n2 * ct) / (n1 * cosi + n2 * ct), rp = (n1 * ct - n2 * cosi) / (n1 * ct + n2 * cosi);
        F = .5 * (rs * rs + rp * rp); }
      if (rnd(seed) < F) { d = reflect(d, nn); o = p + nn * .0008; }
      else { d = normalize(eta * d + (eta * cosi - sqrt(k)) * nn); o = p - nn * .0008; inside = !inside; }
    }
  }
  uint at = (id.y * a.w + id.x) * 12;
  for (int i = 0; i < 12; i++) sum[at + i] += min(out[i], 14.0 * a.count);
}
"""

struct Args { var w, h, pass, count: UInt32 }
let device = MTLCreateSystemDefaultDevice()!
let library = try device.makeLibrary(source: source, options: nil)
let pipeline = try device.makeComputePipelineState(function: library.makeFunction(name: "trace")!)
let queue = device.makeCommandQueue()!
let bytes = width * height * 48
let buffer = device.makeBuffer(length: bytes, options: .storageModeShared)!
memset(buffer.contents(), 0, bytes)
let began = Date()
for pass in 0..<samples {
  let command = queue.makeCommandBuffer()!, encoder = command.makeComputeCommandEncoder()!
  var a = Args(w: UInt32(width), h: UInt32(height), pass: UInt32(pass), count: 1)
  encoder.setComputePipelineState(pipeline)
  encoder.setBuffer(buffer, offset: 0, index: 0)
  encoder.setBytes(&a, length: MemoryLayout<Args>.stride, index: 1)
  encoder.dispatchThreads(MTLSize(width: width, height: height, depth: 1),
                          threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
  encoder.endEncoding(); command.commit(); command.waitUntilCompleted()
  if let e = command.error { fatalError("\(e)") }
}
let n = width * height * 12
let p = buffer.contents().bindMemory(to: Float.self, capacity: n)
for i in 0..<n { p[i] /= Float(samples) }
try Data(bytes: p, count: bytes).write(to: URL(fileURLWithPath: args[1]))
print(String(format: "%dx%d, %d samples, %.1f s", width, height, samples, -began.timeIntervalSinceNow))
