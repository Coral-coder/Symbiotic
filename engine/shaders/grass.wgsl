// Grass, generated entirely in the vertex shader: each instance is one blade on a hashed grid around Bubble.
// A near ring of fine blades and a far ring of broad tufts cross-fade by density; blades sway in the wind and
// part around Bubble's body and feet. Lighting is done per vertex so the fragment shader is nearly free.
override RING: u32 = 0u;
override GN: u32 = 160u;
override SEG: u32 = 3u;

struct GO { @builtin(position) pos: vec4f, @location(0) col: vec3f }

fn dead() -> GO { var o: GO; o.pos = vec4f(-4., -4., .5, 1.); o.col = vec3f(0.); return o; }

@vertex fn vs(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> GO {
  let sp = select(g.misc.z, g.misc.w, RING == 1u);
  let ci = ii % GN; let cj = ii / GN;
  let centre = floor(g.focus.xy / sp) * sp;
  let cell = centre + (vec2f(f32(ci), f32(cj)) - f32(GN) * .5) * sp;
  let hs = h22(cell * 1.731 + f32(RING) * 17.3);
  let xz = cell + (hs - .5) * sp * 1.15;
  let r = distance(xz, g.focus.xy);
  let rn = g.focus.z; let rf = g.focus.w;
  var dens = 1. - ss(rn * .72, rn * .97, r);
  if (RING == 1u) { dens = (1. - dens) * (1. - ss(rf * .78, rf, r)); }
  let t = terr(xz);
  let rnd = h21(cell * 3.71 + 1.3 + f32(RING) * 5.1);
  if (rnd > t.w * dens) { return dead(); }
  let base = vec3f(xz.x, t.x - .02, xz.y);
  // frustum cull on the blade's root
  let cb = g.vp * vec4f(base + vec3f(0., .15, 0.), 1.);
  if (cb.w < .05 || abs(cb.x) > cb.w * 1.15 || abs(cb.y) > cb.w * 1.2) { return dead(); }

  let n = terr_n(t);
  let r2 = h22(cell * 5.13 + 2.7);
  var hgt = (.22 + .26 * r2.x) * (.55 + .45 * t.w);
  var wid = .04 + .018 * r2.y;
  if (RING == 1u) { hgt *= 1.05; wid = .11 + .05 * r2.y; }
  let dist = distance(base, g.cam.xyz);
  // blades thin into the ground with distance so the far edge melts into the meadow colour
  hgt *= 1. - ss(rf * .8, rf, r) * f32(RING);
  // facing: random for near blades, toward the camera for the far tufts
  var ang = r2.x * 6.2831 + r2.y * 3.;
  var right = vec3f(cos(ang), 0., sin(ang));
  if (RING == 1u) { let v = normalize(g.cam.xyz - base); right = normalize(vec3f(v.z, 0., -v.x)); }
  // lean: its own droop, the wind, and a push away from Bubble
  let lean0 = (h22(cell * 9.1) - .5) * .5;
  let w = wind_at(xz, g.cam.w) * .32;
  var push = vec2f(0.);
  var flat = 0.;
  for (var k = 0; k < 5; k++) {
    let s = g.sph[k];
    if (s.w <= 0.) { continue; }
    let d = xz - s.xz; let l = length(d);
    let reach = s.w * select(1.9, 2.6, k == 0);
    if (l < reach && base.y > s.y - 1.2) {
      let f = ss(reach, 0., l);
      push += d / max(l, .01) * f * .9;
      flat = max(flat, f);
    }
  }
  let bend = lean0 + w + push;
  let k = vi / 2u; let side = f32(vi % 2u) * 2. - 1.;
  let s = f32(k) / f32(SEG);
  let tipv = select(0., 1., k == SEG);
  let width = wid * pow(1. - s, .9) * (1. - tipv);
  let blen = length(bend);
  let droop = 1. - min(blen * blen, .7) * .45 - flat * .55;
  var p = base + right * side * width * .5;
  p.y += s * hgt * droop;
  p += vec3f(bend.x, 0., bend.y) * s * s * hgt;

  // per-vertex light
  let fwdn = normalize(cross(right, vec3f(bend.x, 1., bend.y)));
  var nn = normalize(mix(fwdn * sign(dot(fwdn, g.cam.xyz - p) + 1e-4), n, .55));
  let mc = meadow(xz, max(log2(dist * .3), 0.));
  let dry = ss(.82, .98, r2.y) * .6;
  let root = mc * .42;
  var tip = mix(mc * 1.45 + vec3f(.02, .03, 0.), vec3f(.32, .3, .1), dry);
  var col = mix(root, tip, pow(s, .8));
  // light
  var sh = 1.;
  if (g.sun.w > 0.) { sh = shadow_at(p, n) ; }
  sh *= dyn_shadow(p, n);
  var c = shade(col, nn, sh, mix(.55, 1., s));
  let v = normalize(g.cam.xyz - p);
  let back = pow(max(dot(-v, g.sun.xyz), 0.), 3.) * s;
  c += g.sun_col.rgb * g.sun.w * back * sh * .35 * col * 3.;
  c = haze(c, p);
  var o: GO;
  o.pos = g.vp * vec4f(p, 1.);
  o.col = c;
  return o;
}
@fragment fn fs(i: GO) -> @location(0) vec4f { return vec4f(i.col, 1.); }
