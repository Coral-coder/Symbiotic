// The sky, drawn as one triangle behind everything: the day or dusk gradient, the sun with its glow, the moon,
// stars at night, two layers of drifting clouds lit from the sun's side, and faint far islands on the horizon.
struct VO { @builtin(position) pos: vec4f, @location(0) ndc: vec2f }

@vertex fn vs(@builtin(vertex_index) vi: u32) -> VO {
  let uv = vec2f(f32((vi << 1u) & 2u), f32(vi & 2u));
  let ndc = uv * 2. - 1.;
  var o: VO;
  o.pos = vec4f(ndc, 0., 1.);
  o.ndc = ndc;
  return o;
}

fn view_dir(ndc: vec2f) -> vec3f {
  let a = g.inv_vp * vec4f(ndc, 1., 1.);
  let b = g.inv_vp * vec4f(ndc, .5, 1.);
  return normalize(b.xyz / b.w - a.xyz / a.w);
}

fn clouds(d: vec3f, t: f32) -> vec2f {
  // project onto a high flat layer; returns (density, lit side)
  let h = max(d.y, .015);
  let uv = d.xz / h * .55;
  let drift = vec2f(t * .0035, t * .0012);
  let a = nz(uv * .11 + drift).r;
  let b = nz(uv * .37 + drift * 1.7 + .3).g;
  let c = nz(uv * 1.1 + drift * 2.3 + .7).b;
  let f = a * .62 + b * .28 + c * .1;
  let cover = .52;
  let den = ss(cover, cover + .22, f) * ss(.0, .12, d.y);
  // light: sample toward the sun to see how thick the cloud is in that direction
  let sh = d.xz / h * .55 + g.sundisc.xz * .9;
  let f2 = nz(sh * .11 + drift).r * .62 + nz(sh * .37 + drift * 1.7 + .3).g * .28;
  let lit = sat(1. - (f2 - f) * 5.);
  return vec2f(den, lit);
}

fn far_islands(d: vec3f) -> f32 {
  let a = atan2(d.z, d.x);
  let n = nz(vec2f(a * .55, .5)).r * .65 + nz(vec2f(a * 1.9, .2)).g * .35;
  let mask = ss(.5, .62, nz(vec2f(a * .16, .8)).r);
  let top = (n - .35) * .05 * mask;
  return ss(top, top - .002, d.y) * step(0., top);
}

@fragment fn fs(i: VO) -> @location(0) vec4f {
  let d = view_dir(i.ndc);
  let t = g.cam.w;
  var c = sky_base(d);
  let night = g.sun_col.w;
  // stars and a faint milky band
  if (night > .01 && d.y > 0.) {
    let sd = normalize(d);
    let cell = floor(sd * 220.);
    let r = fract(sin(dot(cell, vec3f(12.9898, 78.233, 37.719))) * 43758.5453);
    let r2 = fract(r * 113.7);
    let starp = (cell + .5 + (vec3f(r, r2, fract(r * 7.1)) - .5) * .7) / 220.;
    let dd = length(sd - normalize(starp)) * 220.;
    let tw = .6 + .4 * sin(t * (1.5 + r2 * 3.) + r * 40.);
    let star = step(.985, r) * ss(.9, .0, dd) * tw * (.6 + 3. * r2 * r2);
    let band = pow(sat(1. - abs(dot(sd, normalize(vec3f(.4, .5, .77))))), 6.) * nz(sd.xz / max(sd.y, .1) * .2).r;
    c += (vec3f(star) * vec3f(.9, .95, 1.1) + vec3f(.08, .09, .14) * band) * night * ss(0., .15, d.y);
  }
  // moon
  let md = g.moon.xyz;
  if (md.y > -.1) {
    let m = dot(d, md);
    let disc = ss(.99955, .9997, m);
    // phase shading: lit from the sun's side
    let local = normalize(d - md * m);
    let lit = sat(.5 + dot(local, normalize(g.sundisc.xyz - md * dot(g.sundisc.xyz, md))) * 2.5 * g.moon.w);
    let crater = .85 + .15 * nz(local.xz * 3.).g;
    c = mix(c, vec3f(1.1, 1.08, 1.) * crater * (lit * .9 + .05) * 1.6, disc * ss(-.05, .03, md.y));
    c += vec3f(.6, .7, .9) * pow(max(m, 0.), 900.) * .25 * night;
  }
  // sun disc
  let s = max(dot(d, g.sundisc.xyz), 0.);
  c += g.sun_col.rgb * ss(.99965, .99985, s) * 40. * g.sundisc.w;
  c += g.sun_col.rgb * pow(s, 400.) * 1.5 * g.sundisc.w;
  // clouds
  if (d.y > 0.) {
    let cl = clouds(d, t);
    let day = 1. - night;
    let base = mix(vec3f(.04, .05, .08), g.hor.rgb * .9 + g.zen.rgb * .2, day);
    let sunside = g.sun_col.rgb * g.sundisc.w * (.6 + .9 * pow(s, 4.));
    var cc = base * .75 + sunside * cl.y * .9;
    // silver lining near the sun
    cc += g.sun_col.rgb * pow(s, 12.) * (1. - cl.x) * 2. * g.sundisc.w;
    cc = mix(cc, c, ss(.0, .25, 1. - d.y) * .35);
    c = mix(c, cc, cl.x * .92);
  }
  // distant islands sitting on the horizon, hazy
  let fi = far_islands(d);
  c = mix(c, mix(g.hor.rgb * .62, g.zen.rgb * .5, .3), fi * .8);
  return vec4f(c, 1.);
}
