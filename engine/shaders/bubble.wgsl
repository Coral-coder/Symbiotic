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
  face3: vec4f,     // surprise, sad, eager, sour
  face4: vec4f,     // chew (cheeks puffed), accessory (0 none, 1 sprout, 2 flower, 3 bow, 4 party hat, 5 crown), size, plump
  form: vec4f,      // grown features, 0..1: ears, tuft, antenna, tail
  form2: vec4f,     // pattern (0 none, 1 spots, 2 stripes, 3 clouds, 4 hearts), pattern strength, egg (1: an egg, no legs or face)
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

// a point in the body's own frame: the top lags behind like jelly, and the bottom is a little wider
fn lagq(p: vec3f) -> vec3f {
  let up = sat(p.y / b.shape.y + .3);
  let q = p - vec3f(b.nub.x, 0., b.nub.z) * up * up;
  return vec3f(q.x * (1. + .05 * q.y / b.shape.y), q.y, q.z * (1. + .05 * q.y / b.shape.y));
}
fn body_sd(p: vec3f) -> f32 {
  // a soft pear: a little wider toward the bottom, with a slow jiggle running over the surface
  // the top lags behind the body like jelly (nub.xyz is the lag offset), but stays a round dome
  let q = lagq(p);
  var d = sd_ell(q, b.shape.xyz);
  // puffed cheeks while chewing
  if (b.face4.x > .01) {
    let nd = normalize(q / b.shape.xyz);
    let ck = max(ss(.36, .0, length(nd - normalize(vec3f(.55, -.16, .8)))), ss(.36, .0, length(nd - normalize(vec3f(-.55, -.16, .8)))));
    d -= b.face4.x * .036 * ck;
  }
  d = grown(q, d);
  let jig = sin(dot(p, b.wob.xyz) * 13. + b.bmax.w) * b.bmin.w;
  d -= jig * .03;
  return d;
}
// what care has grown on him, all part of the same jelly: round ears, a tuft or an antenna on top, a little tail
fn no_hat() -> f32 { return 1. - step(.5, b.face4.y); }
fn antenna_tip(q: vec3f) -> vec3f {
  let s = b.face4.z; let r = b.shape.xyz; let an = b.form.z;
  let sway = vec3f(sin(b.c.w * 1.7) * .03, 0., cos(b.c.w * 1.3) * .02) * s;
  return vec3f(.03 * s, r.y * .9 + .19 * s * an, .1 * s) + sway * an;
}
fn bulb_sd(q: vec3f) -> f32 {
  let an = b.form.z * no_hat();
  if (an < .02) { return 1e3; }
  return length(q - antenna_tip(q)) - .034 * b.face4.z * an;
}
fn grown(q: vec3f, d0: f32) -> f32 {
  var d = d0;
  let s = b.face4.z; let r = b.shape.xyz;
  let ears = b.form.x; let tuft = b.form.y * no_hat(); let an = b.form.z * no_hat(); let tail = b.form.w;
  if (ears > .02) {
    for (var k = -1.; k < 2.; k += 2.) {
      let e = vec3f(k * r.x * (.52 + .1 * ears), r.y * (.74 + .14 * ears), -r.z * .08);
      d = smin(d, sd_ell(q - e, vec3f(.07, .085, .06) * s * ears), .05 * s);
    }
  }
  if (tuft > .02) {
    let top = vec3f(0., r.y * .86, .02 * s);
    let tip = top + vec3f(.0, .15, -.06) * s * tuft;
    d = smin(d, sd_leg(q, top, tip, .055 * s * tuft, .016 * s), .045 * s);
    let curl = tip + vec3f(0., .0, .03) * s * tuft;
    d = smin(d, length(q - curl) - .022 * s * tuft, .02 * s);
  }
  if (an > .02) {
    let base = vec3f(0., r.y * .88, .08 * s);
    d = smin(d, sd_leg(q, base, antenna_tip(q), .022 * s, .011 * s), .03 * s);
    d = smin(d, bulb_sd(q), .012 * s);
  }
  if (tail > .02) {
    let a = vec3f(0., -r.y * .3, -r.z * .8);
    let c = vec3f(0., -r.y * .1 + .06 * s * tail, -r.z - .1 * s * tail);
    d = smin(d, sd_leg(q, a, c, .07 * s * tail, .03 * s * tail), .05 * s);
  }
  return d;
}

// ---------------------------------------------------------------- patterns from his genes
fn h3(p: vec3f) -> vec3f {
  var q = fract(p * vec3f(.1031, .1030, .0973));
  q += dot(q, q.yxz + 33.33);
  return fract((q.xxy + q.yxx) * q.zyx);
}
// nearest of a scatter of points over the body, in body directions (distance, its direction)
fn cells(n: vec3f, freq: f32) -> vec4f {
  let p = n * freq; let i = floor(p);
  var best = vec4f(1e3, 0., 0., 0.);
  for (var x = -1.; x < 2.; x += 1.) { for (var y = -1.; y < 2.; y += 1.) { for (var z = -1.; z < 2.; z += 1.) {
    let c = i + vec3f(x, y, z);
    let pt = c + .15 + .7 * h3(c);
    let dd = length(p - pt);
    if (dd < best.x) { best = vec4f(dd, normalize(pt)); }
  } } }
  return best;
}
fn heart2(q: vec2f) -> f32 {
  var p = vec2f(abs(q.x), q.y + .45);
  if (p.y + p.x > 1.) { return length(p - vec2f(.25, .75)) - .3536; }
  return sqrt(min(dot(p - vec2f(0., 1.), p - vec2f(0., 1.)), dot(p - .5 * max(p.x + p.y, 0.), p - .5 * max(p.x + p.y, 0.)))) * sign(p.x - p.y);
}
fn vnoise(p: vec3f) -> f32 {
  let i = floor(p); let f = fract(p); let u = f * f * (3. - 2. * f);
  let n = mix(mix(mix(h3(i).x, h3(i + vec3f(1., 0., 0.)).x, u.x), mix(h3(i + vec3f(0., 1., 0.)).x, h3(i + vec3f(1., 1., 0.)).x, u.x), u.y),
              mix(mix(h3(i + vec3f(0., 0., 1.)).x, h3(i + vec3f(1., 0., 1.)).x, u.x), mix(h3(i + vec3f(0., 1., 1.)).x, h3(i + vec3f(1., 1., 1.)).x, u.x), u.y), u.z);
  return n;
}
// how much of the pattern covers this point (0..1)
fn pattern_k(lp: vec3f) -> f32 {
  let kind = u32(b.form2.x + .5); let amt = b.form2.y;
  if (kind == 0u || amt < .01) { return 0.; }
  let n = normalize(lp / b.shape.xyz);
  var k = 0.;
  if (kind == 1u) { // spots
    let c = cells(n, 3.2);
    k = ss(.32, .24, c.x);
  } else if (kind == 2u) { // soft wavy stripes around him
    let a = atan2(n.x, n.z);
    k = ss(.45, .7, sin(a * 5. + n.y * 2.5 + sin(n.y * 6.) * .5));
    k *= ss(-.95, -.6, n.y) * ss(.98, .7, n.y);
  } else if (kind == 3u) { // clouds
    let v = vnoise(n * 2.6 + 3.) * .65 + vnoise(n * 5.7 + 9.) * .35;
    k = ss(.52, .6, v);
  } else { // little hearts
    let c = cells(n, 2.6);
    if (abs(c.z) < .97) {
      let f = feat(n, c.yzw);
      k = ss(.02, -.02, heart2(f.xy * 5.2));
    }
  }
  // keep the face clear: eyes, cheeks and mouth
  let fd = normalize(lp - vec3f(0., .02, -.02) * b.face4.z);
  let clear = ss(.5, .75, fd.z) * ss(-.55, -.3, fd.y) * ss(.6, .4, fd.y);
  return k * amt * (1. - clear);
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
fn is_egg() -> bool { return b.form2.z > .5; }
fn jelly(p: vec3f) -> f32 { if (is_egg()) { return egg_sd(p); } return smin(body_sd(p), legs_sd(p), b.shape.w); }
// an egg: rounder at the bottom, a little pointed on top
fn egg_sd(p: vec3f) -> f32 {
  let r = b.shape.xyz;
  let k = 1. - .22 * sat(p.y / r.y);
  return sd_ell(vec3f(p.x / k, p.y, p.z / k), r) * mix(1., k, .5);
}
fn sdf(p: vec3f) -> f32 { return min(jelly(p), acc(p).x); }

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
  if (is_egg()) { return f; }
  let d = normalize(lp - vec3f(0., .02, -.02));
  if (d.z < .3) { return f; }
  let aa = .006;
  let blink = b.face.x; let asleep = b.face.z; let mopen = b.face.w;
  let smile = b.face2.x; let blush = b.face2.y; let lk = b.face2.zw;
  let surprise = b.face3.x; let sad = b.face3.y; let eager = b.face3.z; let sour = b.face3.w;
  let chew = b.face4.x;
  let happy = max(b.face.y, chew * .85) * (1. - sour);
  let open = (1. - blink) * (1. - asleep) * (1. - happy) * (1. - sour);
  let ink_col = vec3f(.012, .01, .02);
  // cheeks: rosy, or a little green when something tasted sour
  for (var s = -1.; s < 2.; s += 2.) {
    let c = feat(d, normalize(vec3f(s * .62, -.06, .78)));
    let bl = ss(.12, .0, length(c.xy)) * step(.5, c.z) * max(blush, sour);
    f.col = mix(f.col, mix(vec3f(1., .32, .4), vec3f(.45, .8, .2), sour), bl * .55); f.k = max(f.k, bl * .55);
  }
  // eyes
  for (var s = -1.; s < 2.; s += 2.) {
    let e = normalize(vec3f(s * .34 + lk.x * .22, .2 + lk.y * .22, 1.));
    let c = feat(d, e);
    if (c.z < .8) { continue; }
    let q = c.xy;
    let xo = q.x * s; // positive toward the outer corner
    // open eye: a tall glossy oval, squashed by blinks; bigger when surprised or eager, rounder when surprised
    let big = 1. + .16 * surprise + .12 * eager - .08 * sad;
    let oy = max(open, .07);
    let r = vec2f(.1 * big, mix(.135, .118, surprise) * big * oy);
    let de = sdisc(q - vec2f(0., (1. - oy) * -.03), r);
    var ink = ss(aa, -aa, de);
    // sad: the upper lid droops toward the outer corner
    let lid = r.y * (1. - .3 * sad) - sad * .5 * (xo + .1) * .35;
    ink *= mix(1., ss(aa, -aa, q.y - lid), sad);
    // happy eyes are upturned arcs, sleeping eyes are downturned arcs
    let arc_h = abs(length(q - vec2f(0., -.055)) - .085) - .017;
    ink = max(ink, ss(aa, -aa, arc_h) * step(-.04, q.y) * happy * (1. - asleep));
    let arc_s = abs(length(q - vec2f(0., .07)) - .085) - .015;
    ink = max(ink, ss(aa, -aa, arc_s) * step(q.y, .045) * asleep);
    // sour: squeezed shut into > < chevrons pointing at each other
    let tip = vec2f(-s * .05, 0.);
    let chev = min(seg2(q, tip, vec2f(s * .065, .06)), seg2(q, tip, vec2f(s * .065, -.06))) - .017;
    ink = max(ink, ss(aa, -aa, chev) * sour * (1. - asleep));
    // closed eyes from blinking draw as a short line
    let line = abs(q.y + .03) - .014;
    ink = max(ink, ss(aa, -aa, max(line, abs(q.x) - .09)) * sat(blink * 1.3 - .3) * (1. - asleep) * (1. - happy) * (1. - sour));
    var col = ink_col;
    // highlights in open eyes, with an extra star of a sparkle when eager
    let hl = ss(aa, -aa, length(q - vec2f(-.035 * s * .4 - .025, .055 * oy)) - .032 * oy * big) + ss(aa, -aa, length(q - vec2f(.03, -.045 * oy)) - .015 * oy) * .8;
    let sp = q - vec2f(.035, .03 * oy);
    let star = ss(aa, -aa, min(abs(sp.x) * 3.5 + abs(sp.y), abs(sp.y) * 3.5 + abs(sp.x)) - .035) * eager;
    col = mix(col, vec3f(1.2), sat(hl + star) * open);
    if (ink > f.k * .99) { f.col = mix(f.col, col, ink); }
    f.k = max(f.k, ink);
    f.gloss = max(f.gloss, ink);
    // brows: raised when surprised, tilted up in the middle when sad, knitted down when sour
    let bw = max(max(surprise, sad), sour) * (1. - asleep);
    if (bw > .02) {
      let bq = q - vec2f(0., .2 + .05 * surprise - .02 * sour);
      let tilt = (.5 * sad - .45 * sour) * -s;
      let yl = tilt * bq.x - surprise * 4. * bq.x * bq.x;
      let bd = max(abs(bq.y - yl) - .013, abs(bq.x) - .075);
      let bk = ss(aa, -aa, bd) * sat(bw * 1.5);
      f.col = mix(f.col, ink_col, bk); f.k = max(f.k, bk);
    }
    // a tear when really sad
    let tk = ss(.55, .9, sad) * (1. - asleep);
    if (tk > .01) {
      let tq = q - vec2f(s * .085, -.13);
      let td = length(tq / vec2f(1., 1.35)) - .024;
      let tear = ss(aa, -aa, td) * tk;
      f.col = mix(f.col, vec3f(.55, .8, 1.1), tear); f.k = max(f.k, tear); f.gloss = max(f.gloss, tear);
    }
  }
  // mouth: a little curve that smiles or frowns (wavy when sour, working when chewing), or an open oval
  let c = feat(d, normalize(vec3f(lk.x * .15, -.1 + lk.y * .1, 1.)));
  if (c.z > .85) {
    let q = c.xy;
    let tt = b.c.w;
    let wave = sour * .014 * sin(q.x * 75.) + chew * .012 * sin(q.x * 55. + tt * 24.);
    let curve = smile * 4.5 * q.x * q.x - .012 * smile + wave;
    let mw = .065 * (1. - .35 * chew);
    let ml = max(abs(q.y - curve) - .011, abs(q.x) - mw);
    var mk = ss(aa, -aa, ml) * (1. - sat(mopen * 3.));
    // open: a round "o" when surprised, a wide half-moon grin when happy, an oval otherwise
    let grin = sat(smile * 1.4 - .2) * (1. - surprise);
    let rx = mix(mix(.06, .085, grin), .038, surprise);
    let ry = .07 * mopen + .002 + grin * .025 * sat(mopen * 4.);
    var mo = sdisc(q + vec2f(0., .01 + grin * .012), vec2f(rx, ry));
    mo = mix(mo, max(mo, q.y + .006), grin);
    let mko = ss(aa, -aa, mo) * sat(mopen * 3.);
    let tongue = ss(aa, -aa, length(q - vec2f(0., -.035 - .045 * mopen - grin * .02)) - .035 - .015 * grin) * (1. - surprise);
    let mcol = mix(vec3f(.08, .01, .03), vec3f(.75, .16, .22), tongue);
    f.col = mix(f.col, vec3f(.03, .005, .02), mk);
    f.col = mix(f.col, mcol, mko);
    f.k = max(f.k, max(mk, mko));
  }
  return f;
}
fn seg2(p: vec2f, a: vec2f, c: vec2f) -> f32 { let pa = p - a; let ba = c - a; let h = sat(dot(pa, ba) / dot(ba, ba)); return length(pa - ba * h); }

// ---------------------------------------------------------------- hats and things on top
// returns distance and a colour index: 0 none, 1 leaf, 2 stem, 3 petal, 4 flower centre, 5 ribbon, 6 hat, 7 stripe,
// 8 pompom, 9 gold, 10 gem
fn sd_ccone(p: vec3f, h: f32, r1: f32, r2: f32) -> f32 {
  let q = vec2f(length(p.xz), p.y);
  let k1 = vec2f(r2, h); let k2 = vec2f(r2 - r1, 2. * h);
  let ca = vec2f(q.x - min(q.x, select(r2, r1, q.y < 0.)), abs(q.y) - h);
  let cb = q - k1 + k2 * sat(dot(k1 - q, k2) / dot(k2, k2));
  let sgn = select(1., -1., cb.x < 0. && ca.y < 0.);
  return sgn * sqrt(min(dot(ca, ca), dot(cb, cb)));
}
fn rotz(p: vec3f, a: f32) -> vec3f { let c = cos(a); let s = sin(a); return vec3f(c * p.x + s * p.y, -s * p.x + c * p.y, p.z); }
fn rotx(p: vec3f, a: f32) -> vec3f { let c = cos(a); let s = sin(a); return vec3f(p.x, c * p.y + s * p.z, -s * p.y + c * p.z); }
fn acc(p: vec3f) -> vec2f {
  let kind = u32(b.face4.y + .5);
  if (kind == 0u) { return vec2f(1e3, 0.); }
  // the top of the head, following the jelly's lag and squash
  let top = vec3f(b.nub.x, b.shape.y * .97, b.nub.z);
  var a = p - top;
  var r = vec2f(1e3, 0.);
  if (kind == 1u) { // a little sprout
    let sway = sin(b.c.w * 2.) * .08 + b.nub.x * 2.;
    a = rotz(a, sway) / 1.45;
    let st = sd_leg(a, vec3f(0., -.04, 0.), vec3f(.005, .1, 0.), .013, .009) * 1.45;
    r = vec2f(st, 2.);
    let l1 = sd_ell(rotz(a - vec3f(.05, .11, 0.), -.5), vec3f(.055, .014, .03)) * 1.45;
    let l2 = sd_ell(rotz(a - vec3f(-.045, .1, 0.), .55), vec3f(.05, .013, .028)) * 1.45;
    let l = min(l1, l2);
    if (l < r.x) { r = vec2f(l, 1.); }
  } else if (kind == 2u) { // a daisy tucked over one eye
    let c = rotx(rotz(a - vec3f(.14, .02, .1), -.55), .75);
    let ang = atan2(c.z, c.x);
    let pr = .085 + .03 * cos(ang * 6.);
    let pet = max(length(c.xz) - pr, abs(c.y + .004 * length(c.xz) * 20.) - .012);
    r = vec2f(pet - .004, 3.);
    let ce = length((c - vec3f(0., .016, 0.)) / vec3f(1., .7, 1.)) * .8 - .03;
    if (ce < r.x) { r = vec2f(ce, 4.); }
  } else if (kind == 3u) { // a bow
    let c = rotz(a - vec3f(.1, .0, .06), -.45);
    let ax = vec3f(abs(c.x), c.y, c.z);
    let loop_ = sd_ell(rotz(ax - vec3f(.075, .01, 0.), .35), vec3f(.075, .05, .032));
    let knot = length(c) - .032;
    r = vec2f(smin(loop_, knot, .01), 5.);
  } else if (kind == 4u) { // a party hat with a pompom
    let c = rotz(a - vec3f(.02, .07, 0.), -.18);
    let cone = sd_ccone(c, .1, .085, .006);
    r = vec2f(cone, select(6., 7., fract(c.y * 16. + .3) < .5));
    let pom = length(c - vec3f(0., .12, 0.)) - .03;
    if (pom < r.x) { r = vec2f(pom, 8.); }
  } else if (kind == 5u) { // a little golden crown
    let c = a - vec3f(0., .015, 0.);
    let ang = atan2(c.z, c.x);
    let tri = abs(fract(ang * 5. / 6.2831853) - .5) * 2.;
    let topy = .02 + .05 * pow(1. - tri, 1.6);
    let band = max(abs(length(c.xz) - .085) - .011, max(-c.y - .03, c.y - topy));
    r = vec2f(band, 9.);
    let gem = length(c - vec3f(0., .0, .097)) - .018;
    if (gem < r.x) { r = vec2f(gem, 10.); }
  } else if (kind == 6u) { // starry wizard hat
    let c = rotz(a - vec3f(.01, .06, -.01), -.16);
    let brim = sd_ell(c + vec3f(0., .065, 0.), vec3f(.165, .016, .165));
    let bent = c - vec3f(max(c.y, 0.) * max(c.y, 0.) * .7, 0., 0.);
    let cone = sd_ccone(bent - vec3f(0., .03, 0.), .12, .105, .012);
    let band_ = max(cone - .004, abs(c.y + .04) - .018);
    r = vec2f(min(brim, cone), 11.);
    if (band_ < r.x + .001) { r = vec2f(band_, 9.); }
    let star = length(c - vec3f(.03, .145, 0.)) - .022;
    if (star < r.x) { r = vec2f(star, 8.); }
  } else if (kind == 7u) { // floating angel halo
    let bob = sin(b.c.w * 3.2) * .015;
    let c = rotx(a - vec3f(0., .13 + bob, -.01), .14);
    let q = vec2f(length(c.xz) - .115, c.y);
    r = vec2f(length(q) - .017, 12.);
  } else { // cozy toadstool beret
    let c = rotz(a - vec3f(.04, .035, .01), -.28);
    let cap = sd_ell(c, vec3f(.15, .06, .145));
    let stem = sd_ell(c - vec3f(0., .062, 0.), vec3f(.018, .025, .018));
    let dots = sin(c.x * 46.) * sin(c.z * 46.) > .55 && c.y > .0;
    r = vec2f(min(cap, stem), select(13., 7., dots));
  }
  return r;
}
fn acc_col(id: f32, lp: vec3f) -> vec3f {
  let k = u32(id + .5);
  switch (k) {
    case 1u: { return vec3f(.2, .55, .12); }
    case 2u: { return vec3f(.32, .5, .14); }
    case 3u: { return vec3f(1., .72, .85); }
    case 4u: { return vec3f(1., .75, .1); }
    case 5u: { return vec3f(.95, .2, .35); }
    case 6u: { return b.col3.rgb; }
    case 7u: { return vec3f(1., .96, .9); }
    case 8u: { return vec3f(1., .92, .6); }
    case 9u: { return vec3f(1., .72, .2); }
    case 10u: { return vec3f(.9, .08, .25); }
    case 11u: { return vec3f(.18, .15, .48); }
    case 12u: { return vec3f(1.4, 1.15, .45); }
    case 13u: { return vec3f(.86, .14, .18); }
    default: { return vec3f(.9, .08, .25); }
  }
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
  let legk = select(ss(-.015, .05, db - dl), 0., is_egg());
  var alb = mix(b.col2.rgb, b.col1.rgb, ss(-b.shape.y * .9, b.shape.y * .8, lp.y));
  alb = mix(alb, b.col3.rgb, legk * .55);
  // his pattern, in the accent colour, a little deeper than it so it reads on any palette
  let pk = pattern_k(lp) * (1. - legk);
  alb = mix(alb, mix(b.col3.rgb, b.col2.rgb * .55, .35), pk * .85);
  if (is_egg()) {
    // a pale shell with soft spots in the parents' colours
    let n = normalize(lp / b.shape.xyz);
    let c = cells(n, 2.4);
    let spot = ss(.36, .26, c.x);
    alb = mix(vec3f(1., .96, .88), mix(b.col1.rgb, b.col3.rgb, step(.5, fract(c.y * 7.))), spot * .8);
  }
  var face = paint_face(lp);
  alb = mix(alb, face.col, face.k);
  // a hat or flower: its own colour, no jelly glow through it
  let ac = acc(lp);
  let on_acc = ac.x < jelly(lp);
  var acc_glow = 0.;
  if (on_acc) {
    alb = acc_col(ac.y, lp);
    face.k = 1.;
    face.gloss = select(.3, 1.5, ac.y > 8.5);
    if (ac.y > 11.5 && ac.y < 12.5) { acc_glow = 1.4; }
  }
  let on_bulb = bulb_sd(lagq(lp)) < .004 * b.face4.z + .002;
  if (on_bulb) { alb = mix(b.col3.rgb, vec3f(1., .95, .7), .5); face.gloss = 1.2; }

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
  // combo fever or celebration golden shimmer
  let shimmer = b.form2.w;
  if (shimmer > .01) {
    let gold_rim = vec3f(1., .88, .48);
    col += gold_rim * fres * shimmer * (.8 + .25 * sin(b.c.w * 6. + lp.y * 10.)) * (1. - face.k * .7);
  }
  if (acc_glow > 0.) { col += alb * acc_glow; }
  // a soft glow at night, stronger when happy
  col += b.col1.rgb * b.col1.w * g.sun_col.w * (.25 + .75 * thin) * (1. - face.k);
  // the antenna's tip glows softly, more at night
  if (on_bulb) { col += mix(b.col3.rgb, vec3f(1., .9, .6), .5) * (.35 + 1.6 * g.sun_col.w); }
  col = haze(col, wp);

  var o: FO;
  o.col = vec4f(col, 1.);
  let clip = g.vp * vec4f(wp, 1.);
  o.depth = clip.z / clip.w;
  return o;
}
