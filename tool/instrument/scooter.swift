// The scooter of Glass v2 split into parts and seen from the side, as depth.
//
//   scooter out.raw WIDTH HEIGHT PIXELS_PER_METRE YAW
//
// Output, per pixel, 4 floats: distance towards the viewer in metres, part
// number (0 is empty), two spare. engrave.py turns it into a drawing.
import Foundation
import Metal

let a = CommandLine.arguments
guard a.count == 6, let w = Int(a[2]), let h = Int(a[3]), let ppm = Float(a[4]), let yaw = Float(a[5])
else { print("scooter out W H PPM YAW"); exit(64) }
let source = """
#include <metal_stdlib>
using namespace metal;
struct Args { uint w, h; float ppm, yaw; };
static float smin(float a, float b, float k) { float h = max(k - abs(a - b), 0.0) / k; return min(a, b) - h * h * k * .25; }
static float cap(float3 p, float3 a, float3 b, float r) { float3 pa = p - a, ba = b - a;
  return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0)) - r; }
static float torus(float3 q, float R, float r) { return length(float2(length(q.xy) - R, q.z)) - r; }
static float disc(float3 q, float R, float h, float r) { float2 d = float2(length(q.xy) - R + r, abs(q.z) - h + r);
  return min(max(d.x, d.y), 0.0) + length(max(d, 0.0)) - r; }
static float box(float3 p, float3 b, float r) { float3 q = abs(p) - b + r;
  return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r; }
static float guard_(float3 q, float R, float mid, float span) {
  float a = clamp(atan2(q.y, q.x) - mid, -span, span) + mid; float2 n = float2(cos(a), sin(a)), e = q.xy - n * R;
  float3 d = abs(float3(dot(e, n), dot(e, float2(-n.y, n.x)), q.z)) - float3(.0015, 0, .028);
  return length(max(d, 0.0)) + min(max(d.x, max(d.y, d.z)), 0.0) - .0060; }
constant float3 rear = float3(-.47, .131, 0), front = float3(.47, .131, 0);
constant float3 crown = float3(.378, .335, 0), top = float3(.212, 1.118, 0);
constant float3 tail = float3(-.619, .206, 0), lamp = float3(.262, 1.012, 0);
constant float3 d1 = float3(.19, .142, 0), nc = float3(.315, .142, 0);
static float3 bez(float t) { float u = 1 - t; return d1 * u * u + nc * 2 * u * t + crown * t * t; }

static float2 near(float2 a, float d, float id) { return d < a.x ? float2(d, id) : a; }
static float2 parts(float3 p) {
  float3 m = float3(p.xy, abs(p.z)); float2 g = float2(1e3, 0);
  for (int i = 0; i < 2; i++) { float3 c = i ? front : rear, q = p - c; float k = i * 20;
    if (length(q) > .32) { g = near(g, length(q) - .20, 0); continue; }
    float ang = atan2(q.y, q.x), R = length(q.xy);
    float tread = .0016 * smoothstep(.2, .8, sin(ang * 46 + sign(q.z) * 1.2)) * smoothstep(.108, .125, R);
    g = near(g, torus(q, .1035, .0275) + tread, 1 + k);
    g = near(g, max(torus(q, .0745, .0075), abs(q.z) - .021), 2 + k);           // rim
    g = near(g, disc(q, .070, .012, .003), 3 + k);                              // motor plate
    float bolts = 1e3;
    for (int b = 0; b < 6; b++) { float t = b * 1.0471976 + .3;
      bolts = min(bolts, disc(q - float3(cos(t) * .048, sin(t) * .048, .012), .0052, .004, .0015)); }
    g = near(g, bolts, 4 + k);
    g = near(g, disc(q, .030, .030, .006), 5 + k);                              // hub
    g = near(g, disc(q, .0125, .058, .003), 6 + k);                             // axle nut
  }
  g = near(g, guard_(p - rear, .160, 1.72, .98), 41);
  g = near(g, guard_(p - front, .160, 1.35, .66), 42);
  g = near(g, cap(p, tail, tail + float3(.006, .018, 0), .0145), 43);
  g = near(g, box(p - float3(-.075, .137, 0), float3(.285, .021, .072), .012), 44);
  g = near(g, box(p - float3(-.075, .162, 0), float3(.272, .0055, .066), .004), 45);   // rubber mat
  g = near(g, box(p - float3(-.075, .137, .070), float3(.215, .0065, .006), .003), 46); // side reflector
  float neck = 1e3; float3 a = d1;
  for (int i = 1; i <= 40; i++) { float3 e = bez(i / 40.0); neck = min(neck, cap(p, a, e, .027)); a = e; }
  g = near(g, neck, 47);
  float3 up = normalize(top - crown);
  g = near(g, cap(p, crown, top, .0225), 48);                                    // stem
  g = near(g, cap(p, crown + up * .030, crown + up * .085, .0300), 49);          // folding clamp
  g = near(g, cap(p, crown + up * .110, crown + up * .118, .0270), 50);
  g = near(g, cap(m, float3(-.34, .140, .050), float3(-.47, .131, .050), .0125), 51);
  g = near(g, smin(cap(m, float3(.386, .318, 0), float3(.386, .318, .050), .0145),
                   cap(m, float3(.386, .318, .050), float3(.47, .131, .050), .0125), .02), 52);
  g = near(g, cap(m, top, top + float3(-.008, .003, .150), .0115), 53);          // bar
  float3 g0 = top + float3(-.007, .003, .125), g1 = top + float3(-.012, .004, .240);
  float ribs = .0012 * sin(dot(m - g0, normalize(g1 - g0)) * 520);
  g = near(g, cap(m, g0, g1, .0172) + ribs, 54);                                 // grips
  g = near(g, box(p - top - float3(-.004, .010, 0), float3(.040, .016, .036), .010), 55); // display
  g = near(g, cap(m, top + float3(.018, -.010, .105), top + float3(.050, -.036, .205), .0048), 56);
  g = near(g, cap(p, lamp - float3(.03, 0, 0), lamp + float3(.004, 0, 0), .0245), 57);
  g = near(g, disc((p - lamp - float3(.022, 0, 0)).zyx, .0195, .008, .003), 58);
  float cable = 1e3; float3 c0 = top + float3(.020, -.012, .04), c3 = crown + up * .14 + float3(.020, 0, .012);
  float3 c1 = c0 + float3(.075, -.05, 0), c2 = c3 + float3(.045, .30, 0), last = c0;
  for (int i = 1; i <= 48; i++) { float t = i / 48.0, u = 1 - t;
    float3 e = c0 * u * u * u + c1 * 3 * u * u * t + c2 * 3 * u * t * t + c3 * t * t * t; cable = min(cable, cap(p, last, e, .0036)); last = e; }
  g = near(g, cable, 59);
  return g; }

kernel void depth(device float4 *out [[buffer(0)]], constant Args &a [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
  float2 uv = (float2(id) + .5 - float2(a.w, a.h) * float2(.5, 1)) / a.ppm; uv.y = -uv.y;
  float3 back = float3(sin(a.yaw), 0, cos(a.yaw)), right = float3(cos(a.yaw), 0, -sin(a.yaw));
  float3 o = right * uv.x + float3(0, uv.y, 0) + back * 1.2; float t = 0, k = 0;
  for (int i = 0; i < 220; i++) { float2 s = parts(o - back * t); if (s.x < .00012 && s.y > 0) { k = s.y; break; }
    t += max(s.x, .0001) * .85; if (t > 2.4) break; }
  out[id.y * a.w + id.x] = float4(1.2 - t, k, 0, 0); }
"""
struct Args { var w: UInt32, h: UInt32, ppm: Float, yaw: Float }
let device = MTLCreateSystemDefaultDevice()!
let library: MTLLibrary
do { library = try device.makeLibrary(source: source, options: nil) } catch { print(error); exit(65) }
let pipeline = try device.makeComputePipelineState(function: library.makeFunction(name: "depth")!)
let out = device.makeBuffer(length: w * h * 16, options: .storageModeShared)!
var args = Args(w: UInt32(w), h: UInt32(h), ppm: ppm, yaw: yaw)
let command = device.makeCommandQueue()!.makeCommandBuffer()!, encoder = command.makeComputeCommandEncoder()!
encoder.setComputePipelineState(pipeline)
encoder.setBuffer(out, offset: 0, index: 0)
encoder.setBytes(&args, length: MemoryLayout<Args>.stride, index: 1)
encoder.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
encoder.endEncoding(); command.commit(); command.waitUntilCompleted()
if let error = command.error { print("GPU error: \(error)"); exit(70) }
try Data(bytes: out.contents(), count: w * h * 16).write(to: URL(fileURLWithPath: a[1]))
