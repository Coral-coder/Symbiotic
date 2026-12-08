// Final pass: scales the HDR scene up to the screen, adds a soft bloom from a small blurred copy, tonemaps with a
// filmic curve, lifts the colour a little, darkens the corners and dithers so gradients never band.
struct P { a: vec4f, inv: vec4f } // exposure, bloom, saturation, vignette; 1/hdr size, 1/bloom size
@group(0) @binding(0) var<uniform> pp: P;
@group(0) @binding(1) var t_hdr: texture_2d<f32>;
@group(0) @binding(2) var t_bloom: texture_2d<f32>;
@group(0) @binding(3) var s_lin: sampler;

struct VO { @builtin(position) pos: vec4f, @location(0) uv: vec2f }
@vertex fn vs(@builtin(vertex_index) vi: u32) -> VO {
  let uv = vec2f(f32((vi << 1u) & 2u), f32(vi & 2u));
  var o: VO;
  o.pos = vec4f(uv * 2. - 1., 0., 1.);
  o.uv = vec2f(uv.x, 1. - uv.y);
  return o;
}

fn aces(x: vec3f) -> vec3f {
  let a = 2.51; let b = .03; let c = 2.43; let d = .59; let e = .14;
  return clamp((x * (a * x + b)) / (x * (c * x + d) + e), vec3f(0.), vec3f(1.));
}

// one bad pixel must never smear across the screen through the bloom
fn clean(c: vec3f) -> vec3f { return select(min(max(c, vec3f(0.)), vec3f(64.)), vec3f(0.), c != c); }

@fragment fn fs(i: VO) -> @location(0) vec4f {
  var c = textureSampleLevel(t_hdr, s_lin, i.uv, 0.).rgb;
  c = clean(c);
  let bl = clean(textureSampleLevel(t_bloom, s_lin, i.uv, 0.).rgb);
  c += bl * pp.a.y;
  c *= pp.a.x;
  var m = aces(c);
  let l = dot(m, vec3f(.2126, .7152, .0722));
  m = max(mix(vec3f(l), m, pp.a.z), vec3f(0.));
  let q = i.uv - .5;
  m *= 1. - dot(q, q) * pp.a.w;
  // to sRGB by hand (the target is a plain unorm format), then dither
  var s = select(1.055 * pow(m, vec3f(1. / 2.4)) - .055, m * 12.92, m <= vec3f(.0031308));
  let n = fract(sin(dot(i.pos.xy, vec2f(12.9898, 78.233))) * 43758.5453);
  s += (n - .5) / 255.;
  return vec4f(s, 1.);
}

// bloom: downsample the bright parts of the scene into a small texture with a 13-tap filter
@fragment fn fs_bright(i: VO) -> @location(0) vec4f {
  let o = pp.inv.xy;
  var c = vec3f(0.);
  c += textureSampleLevel(t_hdr, s_lin, i.uv, 0.).rgb * .25;
  c += textureSampleLevel(t_hdr, s_lin, i.uv + vec2f(o.x, o.y) * 2., 0.).rgb * .125;
  c += textureSampleLevel(t_hdr, s_lin, i.uv + vec2f(-o.x, o.y) * 2., 0.).rgb * .125;
  c += textureSampleLevel(t_hdr, s_lin, i.uv + vec2f(o.x, -o.y) * 2., 0.).rgb * .125;
  c += textureSampleLevel(t_hdr, s_lin, i.uv + vec2f(-o.x, -o.y) * 2., 0.).rgb * .125;
  c += textureSampleLevel(t_hdr, s_lin, i.uv + vec2f(o.x * 4., 0.), 0.).rgb * .0625;
  c += textureSampleLevel(t_hdr, s_lin, i.uv - vec2f(o.x * 4., 0.), 0.).rgb * .0625;
  c += textureSampleLevel(t_hdr, s_lin, i.uv + vec2f(0., o.y * 4.), 0.).rgb * .0625;
  c += textureSampleLevel(t_hdr, s_lin, i.uv - vec2f(0., o.y * 4.), 0.).rgb * .0625;
  c = clean(c);
  let l = max(c.r, max(c.g, c.b));
  let k = ss(1.1, 3.5, l * pp.a.x);
  return vec4f(c * k, 1.);
}
// bloom blur: a wide separable-looking tent applied once on the small texture
@fragment fn fs_blur(i: VO) -> @location(0) vec4f {
  let o = pp.inv.zw;
  var c = vec3f(0.); var w = 0.;
  for (var y = -2; y <= 2; y++) { for (var x = -2; x <= 2; x++) {
    let k = exp(-f32(x * x + y * y) * .3);
    c += textureSampleLevel(t_bloom, s_lin, i.uv + vec2f(f32(x), f32(y)) * o * 1.5, 0.).rgb * k; w += k;
  } }
  return vec4f(c / w, 1.);
}
fn ss(a: f32, b: f32, x: f32) -> f32 { let t = clamp((x - a) / (b - a), 0., 1.); return t * t * (3. - 2. * t); }
