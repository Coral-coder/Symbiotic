// Shared by every scene shader: the frame uniforms, the island textures, noise, light, shadows, sky and haze.
struct G {
  vp: mat4x4f,
  inv_vp: mat4x4f,
  shadow_vp: mat4x4f,
  cam: vec4f,      // eye, time
  sun: vec4f,      // direction toward the key light (sun or moon), intensity
  sun_col: vec4f,  // key light colour, night amount
  zen: vec4f,      // sky colour overhead, fog density
  hor: vec4f,      // sky colour at the horizon, wind strength
  amb: vec4f,      // light bounced up from the ground, exposure
  sundisc: vec4f,  // direction of the sun itself, how much of the sun disc shows
  focus: vec4f,    // grass centre x, z, near ring radius, far ring radius
  water: vec4f,    // sea level, pond level, pond centre x, z
  scr: vec4f,      // render size, 1 / size
  sph: array<vec4f, 8>, // soft shadow spheres: Bubble, feet, ball, berry (xyz, radius; radius 0 = unused)
  rip: array<vec4f, 4>, // water ripples: x, z, age, strength
  misc: vec4f,     // pond radius, quality, near grass spacing, far grass spacing
  moon: vec4f,     // moon direction, moon phase light
}
@group(0) @binding(0) var<uniform> g: G;
@group(0) @binding(1) var t_shadow: texture_depth_2d;
@group(0) @binding(2) var s_cmp: sampler_comparison;
@group(0) @binding(3) var t_terr: texture_2d<f32>;
@group(0) @binding(4) var t_noise: texture_2d<f32>;
@group(0) @binding(5) var s_rep: sampler;
@group(0) @binding(6) var s_clamp: sampler;

const HALF: f32 = 64.0;
const NT: f32 = 256.0;
const CELL: f32 = 128.0 / 255.0;
const PI: f32 = 3.14159265;

fn sat(x: f32) -> f32 { return clamp(x, 0., 1.); }
fn ss(a: f32, b: f32, x: f32) -> f32 { let t = sat((x - a) / (b - a)); return t * t * (3. - 2. * t); }
fn h21(p: vec2f) -> f32 { var q = fract(p * vec2f(.1031, .1030)); q += dot(q, q.yx + 33.33); return fract((q.x + q.y) * q.x); }
fn h22(p: vec2f) -> vec2f { var q = fract(vec3f(p.xyx) * vec3f(.1031, .1030, .0973)); q += dot(q, q.yzx + 33.33); return fract((q.xx + q.yz) * q.zy); }
fn h11(p: f32) -> f32 { var q = fract(p * .1031); q *= q + 33.33; q *= q + q; return fract(q); }

// island terrain: height, normal x, normal z, grass (bilinear)
fn terr_uv(xz: vec2f) -> vec2f { return ((xz + HALF) / CELL + .5) / NT; }
fn terr(xz: vec2f) -> vec4f { return textureSampleLevel(t_terr, s_clamp, terr_uv(xz), 0.); }
fn terr_n(t: vec4f) -> vec3f { return normalize(vec3f(t.y, sqrt(max(1. - t.y * t.y - t.z * t.z, .01)), t.z)); }
// tileable noise: r low, g mid, b high frequency fbm, a white
fn nz(p: vec2f) -> vec4f { return textureSampleLevel(t_noise, s_rep, p, 0.); }
fn nzl(p: vec2f, lod: f32) -> vec4f { return textureSampleLevel(t_noise, s_rep, p, lod); }
// mip level for noise at world frequency f (cycles per metre) seen from distance dist
fn lod_for(f: f32, dist: f32) -> f32 { return max(log2(f * dist * 256. * g.scr.w * 1.6), 0.); }

// soft shadow from a sphere along the light (iq)
fn sph_shadow(ro: vec3f, rd: vec3f, s: vec4f, k: f32) -> f32 {
  if (s.w <= 0.) { return 1.; }
  let oc = ro - s.xyz; let b = dot(oc, rd); let c = dot(oc, oc) - s.w * s.w; let h = b * b - c;
  let d = sqrt(max(0., s.w * s.w - h)) - s.w;
  let t = -b - sqrt(max(h, 0.));
  return select(1., ss(0., 1., 2.5 * k * d / t), t > 0.);
}
// contact darkening from a sphere sitting near a surface
fn sph_occ(p: vec3f, n: vec3f, s: vec4f) -> f32 {
  if (s.w <= 0.) { return 1.; }
  let di = s.xyz - p; let l = length(di); let nl = dot(n, di / l);
  return 1. - max(nl, 0.) * s.w * s.w / (l * l) * .9;
}
fn dyn_shadow(p: vec3f, n: vec3f) -> f32 {
  var s = 1.; var o = 1.;
  for (var i = 0; i < 7; i++) {
    let sp = g.sph[i];
    if (sp.w > 0. && distance(sp.xyz, p) < sp.w * 9.) { s = min(s, sph_shadow(p, g.sun.xyz, sp, 6.)); o *= sph_occ(p, n, sp); }
  }
  return s * mix(1., o, .85);
}
fn shadow_at(p: vec3f, n: vec3f) -> f32 {
  let q = g.shadow_vp * vec4f(p + n * .06, 1.);
  let uv = vec2f(q.x * .5 + .5, .5 - q.y * .5);
  if (any(uv < vec2f(.002)) || any(uv > vec2f(.998))) { return 1.; }
  let d = q.z - .0015;
  let px = 1. / f32(textureDimensions(t_shadow).x);
  var s = 0.;
  s += textureSampleCompareLevel(t_shadow, s_cmp, uv + vec2f(-.6, -.6) * px * 1.6, d);
  s += textureSampleCompareLevel(t_shadow, s_cmp, uv + vec2f(.6, -.6) * px * 1.6, d);
  s += textureSampleCompareLevel(t_shadow, s_cmp, uv + vec2f(-.6, .6) * px * 1.6, d);
  s += textureSampleCompareLevel(t_shadow, s_cmp, uv + vec2f(.6, .6) * px * 1.6, d);
  return s * .25;
}

// sky colour along a direction (no sun disc, no clouds): used for reflections, fog and ambient
fn sky_base(d: vec3f) -> vec3f {
  let y = d.y;
  let up = pow(sat(y), .45);
  var c = mix(g.hor.rgb, g.zen.rgb, up);
  // warm glow around the sun near the horizon
  let sd = max(dot(d, g.sundisc.xyz), 0.);
  let lowsun = 1. - sat(g.sundisc.y * 3.);
  c += vec3f(1., .45, .18) * pow(sd, 6.) * lowsun * .9 * g.sundisc.w;
  c += g.sun_col.rgb * pow(sd, 32.) * .25 * g.sundisc.w;
  // below the horizon: the sea's far reflection colour
  c = mix(c, g.hor.rgb * .55, ss(0., -.25, y));
  return c;
}

// light on a surface: key light (shadowed), sky light from above, bounce from below
fn shade(alb: vec3f, n: vec3f, sh: f32, ao: f32) -> vec3f {
  let l = g.sun.xyz;
  let dif = max(dot(n, l), 0.);
  let sky = g.zen.rgb * .55 + g.hor.rgb * .45;
  let hemi = mix(g.amb.rgb, sky, n.y * .5 + .5);
  return alb * (g.sun_col.rgb * g.sun.w * dif * sh + hemi * ao);
}

// aerial haze toward the horizon colour, thinner higher up
fn haze(c: vec3f, p: vec3f) -> vec3f {
  let v = p - g.cam.xyz; let dist = length(v);
  let dens = g.zen.w;
  let f = 1. - exp(-dist * dens * exp(-max(p.y, 0.) * .05));
  let d = v / dist;
  let fc = sky_base(normalize(vec3f(d.x, max(d.y, .02), d.z)));
  return mix(c, fc, sat(f));
}

// wind: a slowly moving gust field plus a fast flutter
fn wind_at(xz: vec2f, t: f32) -> vec2f {
  let gust = nz(xz * .012 + vec2f(t * .02, t * .013)).r;
  let w = g.hor.w * (.35 + 1.1 * gust);
  let dir = normalize(vec2f(1., .35));
  let flutter = sin(t * 2.3 + xz.x * .7 + xz.y * .5) * .25;
  return dir * w * (1. + flutter);
}

fn ripple_h(xz: vec2f) -> vec2f {
  // returns (height, ring brightness)
  var h = 0.; var b = 0.;
  for (var i = 0; i < 4; i++) {
    let r = g.rip[i];
    if (r.w <= 0.) { continue; }
    let age = r.z; let d = distance(xz, r.xy);
    let front = age * 1.4;
    let env = exp(-abs(d - front) * 5.) * exp(-age * 1.1) * r.w;
    h += sin((d - front) * 18.) * env * .03;
    b += env * ss(.2, 0., abs(d - front));
  }
  return vec2f(h, b);
}

// meadow colour, shared with the grass blades so the two meet without a seam
fn meadow(xz: vec2f, lod: f32) -> vec3f {
  let a = nzl(xz * .021, lod * .25).r; let b = nzl(xz * .09 + .37, lod * .5).g;
  var c = mix(vec3f(.05, .16, .035), vec3f(.1, .2, .045), ss(.35, .7, a));
  c = mix(c, vec3f(.19, .21, .075), ss(.62, .85, b) * .45); // sun-bleached patches
  c *= .85 + .3 * b;
  return c;
}

