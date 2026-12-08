// Bubble: one soft jelly body. The blob and its four legs are a single distance field, smoothly melted together,
// so the legs push out of the body like flubber and can never come apart from it. The feet are planted on the
// ground by the game and the legs stretch from the hips to them. Drawn by raymarching inside a box around it.
struct B {
  q: vec4f,         // body rotation, local to world
  c: vec4f,         // body centre (world), time
  bmin: vec4f,      // local bounding box min, jiggle amount
  bmax: vec4f,      // local bounding box max, jiggle phase
  feet: array<vec4f, 4>, // local foot centres, foot radius
  hips: array<vec4f, 4>, // local hip points, leg radius at the hip
  nub: vec4f,       // local lag offset of the top (jelly follow-through)
  shape: vec4f,     // body radii x, y, z, leg blend
  col1: vec4f,      // top colour, night glow
  col2: vec4f,      // bottom colour, gloss
  col3: vec4f,      // accent (nub, feet), unused
  face: vec4f,      // blink, happy eyes, asleep, mouth open
  face2: vec4f,     // smile, blush, look x, look y
  wob: vec4f,       // jiggle direction (local), surprise
}
@group(1) @binding(0) var<uniform> b: B;

fn qrot(q: vec4f, v: vec3f) -> vec3f { let t = 2. * cross(q.xyz, v); return v + q.w * t + cross(q.xyz, t); }
fn qinv(q: vec4f) -> vec4f { return vec4f(-q.xyz, q.w); }

struct VO { @builtin(position) pos: vec4f, @location(0) wp: vec3f }

@vertex fn vs(@builtin(vertex_index) vi: u32) -> VO {
  // 36 vertices of a cube, wound so the far faces are kept (cull front): the ray starts at the box entry
  let face = vi / 6u; let k = vi % 6u;
  let quad = array<vec2f, 6>(vec2f(0., 0.), vec2f(1., 0.), vec2f(1., 1.), vec2f(0., 0.), vec2f(1., 1.), vec2f(0., 1.));
  let uv = quad[k];
  var c = vec3f(0.);
  let axis = face % 3u; let hi = face >= 3u;
  let s = select(0., 1., hi);
  if (axis == 0u) { c = vec3f(s, select(uv.y, uv.x, hi), select(uv.x, uv.y, hi)); }
  else if (axis == 1u) { c = vec3f(select(uv.x, uv.y, hi), s, select(uv.y, uv.x, hi)); }
  else { c = vec3f(select(uv.y, uv.x, hi), select(uv.x, uv.y, hi), s); }
  let lp = mix(b.bmin.xyz, b.bmax.xyz, c);
  let wp = b.c.xyz + qrot(b.q, lp);
  var o: VO;
  o.pos = g.vp * vec4f(wp, 1.);
  o.wp = wp;
  return o;
}

fn smin(a: f32, c: f32, k: f32) -> f32 { let h = max(k - abs(a - c), 0.) / k; return min(a, c) - h * h * k * .25; }
fn sd_ell(p: vec3f, r: vec3f) -> f32 { let k0 = length(p / r); let k1 = length(p / (r * r)); return k0 * (k0 - 1.) / max(k1, 1e-4); }
fn sd_leg(p: vec3f, a: vec3f, c: vec3f, ra: f32, rc: f32) -> f32 {
  let pa = p - a; let ba = c - a;
  let h = sat(dot(pa, ba) / max(dot(ba, ba), 1e-5));
  return length(pa - ba * h) - mix(ra, rc, h);
}

// returns (distance, how much of this point is leg or foot)
fn body_sd(p: vec3f) -> f32 {
  // a soft pear: a little wider toward the bottom, with a slow jiggle running over the surface
  // the top lags behind the body like jelly (nub.xyz is the lag offset), but stays a round dome
  let up = sat(p.y / b.shape.y + .3);
  var q = p - vec3f(b.nub.x, 0., b.nub.z) * up * up;
  q = vec3f(q.x * (1. + .05 * q.y / b.shape.y), q.y, q.z * (1. + .05 * q.y / b.shape.y));
  var d = sd_ell(q, b.shape.xyz);
  let jig = sin(dot(p, b.wob.xyz) * 13. + b.bmax.w) * b.bmin.w;
  d -= jig * .03;
  return d;
}
fn legs_sd(p: vec3f) -> f32 {
  var d = 1e3;
  for (var i = 0; i < 4; i++) {
    let f = b.feet[i]; let h = b.hips[i];
    var l = sd_leg(p, h.xyz, f.xyz, h.w, f.w * .78);
    let fp = p - f.xyz;
    // a round, slightly flat foot
    l = smin(l, sd_ell(fp, vec3f(f.w, f.w * .72, f.w * 1.12)), .035);
    d = smin(d, l, .04);
  }
  return d;
}
fn sdf(p: vec3f) -> f32 { return smin(body_sd(p), legs_sd(p), b.shape.w); }

fn calc_n(p: vec3f) -> vec3f {
  let e = vec2f(.0015, -.0015);
  return normalize(e.xyy * sdf(p + e.xyy) + e.yyx * sdf(p + e.yyx) + e.yxy * sdf(p + e.yxy) + e.xxx * sdf(p + e.xxx));
}

// coordinates of direction d on the body surface around a feature direction e (x across, y up)
fn feat(d: vec3f, e: vec3f) -> vec3f {
  let u = normalize(cross(vec3f(0., 1., 0.), e)); let v = cross(e, u);
  return vec3f(dot(d, u), dot(d, v), dot(d, e));
}
fn sdisc(q: vec2f, r: vec2f) -> f32 { return (length(q / r) - 1.) * min(r.x, r.y); }

struct Face { col: vec3f, k: f32, gloss: f32 }

fn paint_face(lp: vec3f) -> Face {
  var f: Face; f.col = vec3f(0.); f.k = 0.; f.gloss = 0.;
  let d = normalize(lp - vec3f(0., .02, -.02));
  if (d.z < .3) { return f; }
  let aa = .006;
  let blink = b.face.x; let happy = b.face.y; let asleep = b.face.z; let mopen = b.face.w;
  let smile = b.face2.x; let blush = b.face2.y; let lk = b.face2.zw;
  let open = (1. - blink) * (1. - asleep) * (1. - happy);
  // blush: two soft rosy cheeks
  for (var s = -1.; s < 2.; s += 2.) {
    let c = feat(d, normalize(vec3f(s * .62, -.06, .78)));
    let bl = ss(.12, .0, length(c.xy)) * blush * step(.5, c.z);
    f.col = mix(f.col, vec3f(1., .32, .4), bl * .55); f.k = max(f.k, bl * .55);
  }
  // eyes
  for (var s = -1.; s < 2.; s += 2.) {
    let e = normalize(vec3f(s * .34 + lk.x * .22, .2 + lk.y * .22, 1.));
    let c = feat(d, e);
    if (c.z < .8) { continue; }
    let q = c.xy;
    // open eye: a tall glossy oval, squashed by blinks
    let oy = max(open, .07);
    let de = sdisc(q - vec2f(0., (1. - oy) * -.03), vec2f(.1, .135 * oy));
    var ink = ss(aa, -aa, de);
    // happy eyes are upturned arcs, sleeping eyes are downturned arcs
    let arc_h = abs(length(q - vec2f(0., -.055)) - .085) - .017;
    ink = max(ink, ss(aa, -aa, arc_h) * step(-.04, q.y) * happy * (1. - asleep));
    let arc_s = abs(length(q - vec2f(0., .07)) - .085) - .015;
    ink = max(ink, ss(aa, -aa, arc_s) * step(q.y, .045) * asleep);
    // closed eyes from blinking draw as a short line
    let line = abs(q.y + .03) - .014;
    ink = max(ink, ss(aa, -aa, max(line, abs(q.x) - .09)) * sat(blink * 1.3 - .3) * (1. - asleep) * (1. - happy));
    var col = vec3f(.012, .01, .02);
    // highlights in open eyes
    let hl = ss(aa, -aa, length(q - vec2f(-.035 * s * .4 - .025, .055 * oy)) - .032 * oy) + ss(aa, -aa, length(q - vec2f(.03, -.045 * oy)) - .015 * oy) * .8;
    col = mix(col, vec3f(1.2), sat(hl) * open);
    if (ink > f.k * .99) { f.col = mix(f.col, col, ink); }
    f.k = max(f.k, ink);
    f.gloss = max(f.gloss, ink);
  }
  // mouth: a little curve that smiles or frowns, or an open oval
  let c = feat(d, normalize(vec3f(lk.x * .15, -.1 + lk.y * .1, 1.)));
  if (c.z > .85) {
    let q = c.xy;
    let curve = smile * 4.5 * q.x * q.x - .012 * smile;
    let ml = max(abs(q.y - curve) - .011, abs(q.x) - .065);
    var mk = ss(aa, -aa, ml) * (1. - sat(mopen * 3.));
    let mo = sdisc(q + vec2f(0., .01), vec2f(.06, .07 * mopen + .002));
    let mko = ss(aa, -aa, mo) * sat(mopen * 3.);
    let tongue = ss(aa, -aa, length(q - vec2f(0., -.045 * mopen - .01)) - .035 * mopen);
    let mcol = mix(vec3f(.08, .01, .03), vec3f(.75, .16, .22), tongue);
    f.col = mix(f.col, vec3f(.03, .005, .02), mk);
    f.col = mix(f.col, mcol, mko);
    f.k = max(f.k, max(mk, mko));
  }
  return f;
}

struct FO { @location(0) col: vec4f, @builtin(frag_depth) depth: f32 }

@fragment fn fs(i: VO) -> FO {
  let qi = qinv(b.q);
  let ro = qrot(qi, g.cam.xyz - b.c.xyz);
  let rd = qrot(qi, normalize(i.wp - g.cam.xyz));
  // ray against the local box
  let inv = 1. / rd;
  let t0 = (b.bmin.xyz - ro) * inv; let t1 = (b.bmax.xyz - ro) * inv;
  let tn = min(t0, t1); let tf = max(t0, t1);
  var t = max(max(max(tn.x, tn.y), tn.z), 0.);
  let tend = min(min(tf.x, tf.y), tf.z);
  var hit = false;
  for (var s = 0; s < 64; s++) {
    let d = sdf(ro + rd * t);
    if (d < .0008 * (1. + t * .3)) { hit = true; break; }
    t += d * .9;
    if (t > tend) { break; }
  }
  if (!hit) { discard; }
  let lp = ro + rd * t;
  let ln = calc_n(lp);
  let wp = b.c.xyz + qrot(b.q, lp);
  let n = qrot(b.q, ln);
  let v = -qrot(b.q, rd);

  // colour: a top to bottom gradient, accent on the legs and feet
  let db = body_sd(lp); let dl = legs_sd(lp);
  let legk = ss(-.015, .05, db - dl);
  var alb = mix(b.col2.rgb, b.col1.rgb, ss(-b.shape.y * .9, b.shape.y * .8, lp.y));
  alb = mix(alb, b.col3.rgb, legk * .55);
  let face = paint_face(lp);
  alb = mix(alb, face.col, face.k);

  // light
  let l = g.sun.xyz;
  let ndl = dot(n, l);
  var sh = shadow_at(wp, n);
  for (var k = 2; k < 7; k++) { let sp = g.sph[k]; if (sp.w > 0.) { sh = min(sh, sph_shadow(wp + n * .01, l, sp, 6.)); } }
  let wrap = max((ndl + .5) / 1.5, 0.);
  // occlusion: underside and where the legs tuck in
  let occ = sat(sdf(lp + ln * .08) / .08);
  let ao = mix(.35, 1., occ) * mix(.55, 1., ss(-b.shape.y * 1.4, b.shape.y * .2, lp.y));
  let sky = g.zen.rgb * .55 + g.hor.rgb * .45;
  let hemi = mix(g.amb.rgb * 1.2, sky, n.y * .5 + .5);
  let key = g.sun_col.rgb * g.sun.w;
  var col = alb * (key * wrap * mix(.25, 1., sh) + hemi * ao);
  // light scattering through the jelly: brightest where it is thin and backlit
  let inner = -sdf(lp - ln * .1);
  let thin = sat(1. - inner / .1);
  let back = pow(sat(dot(v, -l) * .6 + .4), 3.);
  let tint = b.col1.rgb * (b.col1.rgb + .25);
  col += tint * key * back * (.35 + .65 * thin) * .9 * (1. - face.k);
  col += tint * hemi * .25 * thin * (1. - face.k);
  // glossy clear coat and rim
  let hv = normalize(l + v);
  let ndh = max(dot(n, hv), 0.);
  let spec = pow(ndh, 140.) * 3. + pow(ndh, 24.) * .12;
  col += key * spec * sh * (1. + face.gloss);
  let fres = .04 + .96 * pow(1. - max(dot(n, v), 0.), 5.);
  let rr = reflect(-v, n);
  col += sky_base(rr) * fres * .45 * mix(.5, 1., occ);
  col += b.col1.rgb * fres * .35 * (sky + key * .2);
  // a soft glow at night, stronger when happy
  col += b.col1.rgb * b.col1.w * g.sun_col.w * (.25 + .75 * thin) * (1. - face.k);
  col = haze(col, wp);

  var o: FO;
  o.col = vec4f(col, 1.);
  let clip = g.vp * vec4f(wp, 1.);
  o.depth = clip.z / clip.w;
  return o;
}
