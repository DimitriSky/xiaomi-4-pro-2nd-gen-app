// Path tracer for machined parts seen straight from above. macOS, Metal.
//
//   trace in.raw out.raw WIDTH HEIGHT SCALE SAMPLES
//
// Input, per pixel, 8 floats: height in dp, albedo rgb, roughness, metal 0…1,
// glow (light given off), brushing direction in radians plus 10, or 0. Output, per pixel, 4 floats: daylight rgb and
// the light received from glowing parts.
import Foundation
import Metal

let a = CommandLine.arguments
guard a.count == 7, let w = Int(a[3]), let h = Int(a[4]), let scale = Float(a[5]),
      let samples = Int(a[6]) else { print("trace in out W H SCALE SAMPLES"); exit(64) }
let source = """
#include <metal_stdlib>
using namespace metal;
struct Args { uint w, h, pass; float scale, top; };
static uint next(thread uint &s) { s = s * 747796405u + 2891336453u;
  uint v = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u; return (v >> 22u) ^ v; }
static float rnd(thread uint &s) { return float(next(s) >> 8) / 16777216.0; }

struct Cell { float height; packed_float3 albedo; float rough, metal, glow, brush; };
static float tall(device const Cell *m, constant Args &a, float2 p) {
  p = clamp(p - .5, float2(0), float2(a.w - 1.001, a.h - 1.001));
  uint2 i = uint2(p); float2 f = p - float2(i); uint k = i.y * a.w + i.x;
  return mix(mix(m[k].height, m[k + 1].height, f.x),
             mix(m[k + a.w].height, m[k + a.w + 1].height, f.x), f.y); }
static Cell cell(device const Cell *m, constant Args &a, float2 p) {
  uint2 i = uint2(clamp(p, float2(0), float2(a.w - 1, a.h - 1))); return m[i.y * a.w + i.x]; }

// A studio by a north window: a large soft source up and to the left, a pale
// ceiling, a darker room below. Screen y points down, z towards the viewer.
static float studio(float3 d) {
  float up = -d.y, left = -d.x;
  float room = mix(.30, .95, smoothstep(-.75, .8, up * .75 + left * .35)) * (.55 + .45 * d.z);
  float2 at = float2(left, up) / max(d.z, .06);
  float2 q = abs(at - float2(.95, 1.25)) - float2(.62, .78);
  float window = 1 - smoothstep(-.05, .28, max(q.x, q.y));
  float edge = exp(-pow((up + .82) / .13, 2)) * .5;   // light bounced off the table
  return room + 2.7 * window + edge; }

kernel void trace(device float4 *sum [[buffer(0)]], device const Cell *m [[buffer(1)]],
                  constant Args &a [[buffer(2)]], uint2 id [[thread_position_in_grid]]) {
  uint seed = (id.x * 1973u + id.y * 9277u) ^ (a.pass * 26699u) ^ 0x5bd1e995u; next(seed);
  float2 at = float2(id) + float2(rnd(seed), rnd(seed));
  float3 d = float3(0, 0, -1), w = 1, light = 0; float lamp = 0;
  float z = tall(m, a, at);
  for (int bounce = 0; bounce < 5; bounce++) {
    Cell c = cell(m, a, at);
    if (c.glow > 0) { lamp += c.glow * dot(w, float3(.333)) * (bounce == 0 ? .2 : 1); if (bounce > 0) break; }
    const float e = .75;
    float gx = (tall(m, a, at + float2(e, 0)) - tall(m, a, at - float2(e, 0))) * a.scale / (2 * e);
    float gy = (tall(m, a, at + float2(0, e)) - tall(m, a, at - float2(0, e))) * a.scale / (2 * e);
    float3 n = normalize(float3(-gx, -gy, 1));
    if (dot(n, d) > 0) n = normalize(n - 1.02 * dot(n, d) * d);
    bool shiny = rnd(seed) < mix(.045 + .5 * pow(1 - max(-dot(n, d), 0.0), 5.0) * (1 - c.rough), 1.0, c.metal);
    float ph = 6.2831853 * rnd(seed), u = rnd(seed);
    float3 t = normalize(abs(n.z) < .9 ? cross(n, float3(0, 0, 1)) : cross(n, float3(1, 0, 0))), b = cross(n, t);
    if (shiny) {
      float r2 = c.rough * c.rough, cs = sqrt((1 - u) / (1 + (r2 * r2 - 1) * u)), sn = sqrt(max(0.0, 1 - cs * cs));
      float3 half_ = t * sn * cos(ph) + b * sn * sin(ph) + n * cs;
      if (c.brush > 0) {   // fine parallel scratches scatter light across, not along
        float3 g = float3(cos(c.brush - 10), sin(c.brush - 10), 0);
        g = normalize(g - n * dot(g, n)); float3 across = cross(n, g);
        float k = sqrt(u / max(1 - u, 1e-4));
        half_ = normalize(n + k * (.07 * cos(ph) * g + c.rough * sin(ph) * across)); }
      d = reflect(d, half_); w *= mix(float3(1), float3(c.albedo), c.metal);
    } else {
      d = t * sqrt(u) * cos(ph) + b * sqrt(u) * sin(ph) + n * sqrt(1 - u); w *= float3(c.albedo);
    }
    d = normalize(d);
    if (dot(d, n) <= 0) { if (c.metal > .5) { d = normalize(d - 2 * dot(d, n) * n); } else break; }
    // March over the height map until the ray is above everything.
    float3 p = float3(at, z * a.scale) + n * .35; bool hit = false;
    float limit = a.top * a.scale + .5, stride = .8;
    for (int i = 0; i < 160; i++) {
      p += d * stride; stride = min(stride * 1.06, 6.0);
      if (p.z > limit || p.x < 0 || p.y < 0 || p.x > a.w || p.y > a.h) break;
      float s = tall(m, a, p.xy) * a.scale;
      if (p.z < s) {
        float lo = 0, hi = stride; float3 q = p;
        for (int j = 0; j < 6; j++) { float mid = .5 * (lo + hi); q = p - d * mid;
          if (q.z < tall(m, a, q.xy) * a.scale) lo = mid; else hi = mid; }
        at = q.xy; z = tall(m, a, at); hit = true; break; }
    }
    if (!hit) { light += w * studio(d); break; }
  }
  sum[id.y * a.w + id.x] += float4(min(light, 9.0), min(lamp, 9.0));
}
"""
struct Args { var w: UInt32, h: UInt32, pass: UInt32 = 0, scale: Float, top: Float }
let device = MTLCreateSystemDefaultDevice()!
let library: MTLLibrary
do { library = try device.makeLibrary(source: source, options: nil) } catch { print(error); exit(65) }
let pipeline = try device.makeComputePipelineState(function: library.makeFunction(name: "trace")!)
let queue = device.makeCommandQueue()!
let input = try Data(contentsOf: URL(fileURLWithPath: a[1]))
precondition(input.count == w * h * 32, "wrong input size")
let cells = input.withUnsafeBytes { device.makeBuffer(bytes: $0.baseAddress!, length: input.count, options: .storageModeShared)! }
let raw = cells.contents().bindMemory(to: Float.self, capacity: w * h * 8)
var top: Float = 0
for i in 0..<(w * h) { top = max(top, raw[i * 8]) }
let out = device.makeBuffer(length: w * h * 16, options: .storageModeShared)!
memset(out.contents(), 0, w * h * 16)
var args = Args(w: UInt32(w), h: UInt32(h), scale: scale, top: top)
for pass in 0..<samples {
  let command = queue.makeCommandBuffer()!, encoder = command.makeComputeCommandEncoder()!
  args.pass = UInt32(pass)
  encoder.setComputePipelineState(pipeline)
  encoder.setBuffer(out, offset: 0, index: 0)
  encoder.setBuffer(cells, offset: 0, index: 1)
  encoder.setBytes(&args, length: MemoryLayout<Args>.stride, index: 2)
  encoder.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
  encoder.endEncoding(); command.commit(); command.waitUntilCompleted()
}
let values = out.contents().bindMemory(to: Float.self, capacity: w * h * 4)
for i in 0..<(w * h * 4) { values[i] /= Float(samples) }
try Data(bytes: values, count: w * h * 16).write(to: URL(fileURLWithPath: a[2]))
