// The sea around the island and the pond: gentle waves, sky reflections, sun glints, depth colour from the
// terrain texture (so the shallows glow over sand), foam lapping on the beach, and ripples where you tap.
struct VI { @location(0) p: vec4f }
struct VO { @builtin(position) pos: vec4f, @location(0) wp: vec3f, @location(1) @interpolate(flat) kind: f32 }

fn waves(xz: vec2f, t: f32) -> f32 {
  return sin(dot(xz, vec2f(.21, .13)) + t * .9) * .5 + sin(dot(xz, vec2f(-.11, .27)) + t * 1.15) * .35 + sin(dot(xz, vec2f(.37, -.29)) + t * 1.7) * .15;
}

@vertex fn vs(i: VI) -> VO {
  var p = i.p.xyz;
  let kind = i.p.w;
  if (kind < .5) {
    let depth = g.water.x - terr(p.xz).x;
    let amp = mix(.02, .13, ss(.5, 6., depth));
    p.y += waves(p.xz, g.cam.w) * amp;
  }
  var o: VO;
  o.pos = g.vp * vec4f(p, 1.);
  o.wp = p; o.kind = kind;
  return o;
}

@fragment fn fs(i: VO) -> @location(0) vec4f {
  let p = i.wp; let pond = i.kind > .5;
  let t = g.cam.w;
  let dist = distance(p, g.cam.xyz);
  let v = normalize(g.cam.xyz - p);
  let tr = terr(p.xz);
  let level = select(g.water.x, g.water.y, pond);
  let depth = max(level - tr.x, 0.);
  // surface normal: two drifting noise layers (calmer on the pond), plus ripples
  let lod = lod_for(.15, dist);
  let calm = select(1., .35, pond);
  let a = nzl(p.xz * .06 + vec2f(t * .011, t * .007), lod * .6).rg - .5;
  let b = nzl(p.xz * .17 - vec2f(t * .009, -t * .012), lod).gb - .5;
  let c = nzl(p.xz * .55 + vec2f(-t * .02, t * .015), lod + 1.).ba - .5;
  var n = normalize(vec3f((a.x * .9 + b.x * .7 + c.x * .4) * calm, 1., (a.y * .9 + b.y * .7 + c.y * .4) * calm));
  let e = .05;
  let r0 = ripple_h(p.xz);
  let rx = ripple_h(p.xz + vec2f(e, 0.)).x; let rz = ripple_h(p.xz + vec2f(0., e)).x;
  n = normalize(n + vec3f(-(rx - r0.x) / e, 0., -(rz - r0.x) / e));
  // fade the bumps with distance so the far sea is a smooth mirror
  n = normalize(mix(n, vec3f(0., 1., 0.), ss(30., 220., dist) * .8));
  let ndv = max(dot(n, v), 0.);
  let fres = .02 + .98 * pow(1. - ndv, 5.);
  let rd = reflect(-v, n);
  var refl = sky_base(vec3f(rd.x, abs(rd.y), rd.z));
  // sun or moon glint
  let l = g.sun.xyz;
  let sp = pow(max(dot(rd, l), 0.), 900.) * 60. + pow(max(dot(rd, l), 0.), 90.) * .6;
  refl += g.sun_col.rgb * g.sun.w * sp;
  // the water's own colour: teal over sand in the shallows, deep blue offshore, green-brown in the pond
  let deep = select(vec3f(.006, .04, .065), vec3f(.012, .035, .022), pond);
  let shallow = select(vec3f(.06, .3, .28), vec3f(.07, .14, .07), pond);
  let body = mix(shallow, deep, ss(.2, select(6., 2.2, pond), depth));
  let lit = (g.sun_col.rgb * g.sun.w * max(l.y, 0.) * .6 + g.zen.rgb * .5);
  let trans = exp(-depth * select(1.1, 4.5, pond));
  var col = body * lit;
  var alpha = 1. - trans;
  // foam where the sea laps the beach
  if (!pond) {
    let fn_ = nzl(p.xz * .4 + vec2f(t * .02, 0.), lod).b;
    let lap = sin(t * 1.3 - depth * 9. + fn_ * 5.) * .5 + .5;
    let foam = ss(.35, .0, depth) * ss(.35, .8, lap * fn_ + .3) + ss(.08, 0., depth) * .6;
    col = mix(col, vec3f(.95) * lit * 1.3, sat(foam) * .8);
    alpha = max(alpha, sat(foam) * .8);
  }
  // ripple rings catch the light
  col += lit * r0.y * .6;
  alpha = max(alpha, r0.y * .5);
  // combine: reflection on top, see-through below
  let outc = refl * fres + col * (1. - fres);
  let outa = sat(fres + alpha * (1. - fres));
  var cc = outc / max(outa, .001);
  // soft edge where the water meets the shore, so there is no hard line
  let edge = ss(0., .06, depth);
  cc = haze(cc, p);
  return vec4f(cc, outa * edge);
}
