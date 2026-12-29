// Every prop on the island (trees, bushes, rocks, flowers, mushrooms, reeds, lily pads, logs, ferns, the nest,
// the berry and the ball): instanced meshes with wind sway and a handful of procedural materials.
struct VI {
  @location(0) p: vec3f, @location(1) n: vec4f, @location(2) c: vec4f,
  @location(3) ip: vec4f, @location(4) iq: vec4f, @location(5) im: vec4f,
}
struct VO {
  @builtin(position) pos: vec4f,
  @location(0) wp: vec3f, @location(1) n: vec3f, @location(2) c: vec3f,
  @location(3) @interpolate(flat) mat: u32, @location(4) tint: vec3f, @location(5) lp: vec3f, @location(6) ln: vec3f,
}

fn qrot(q: vec4f, v: vec3f) -> vec3f { let t = 2. * cross(q.xyz, v); return v + q.w * t + cross(q.xyz, t); }

fn place(i: VI) -> vec3f {
  var wp = i.ip.xyz + qrot(i.iq, i.p * i.ip.w);
  let ww = i.n.w;
  if (ww > 0.) {
    let t = g.cam.w;
    let w = wind_at(i.ip.xz, t);
    let sway = w * ww * ww * .22 * i.ip.w + w * ww * sin(t * 1.7 + i.im.w * 6.28) * .05;
    let flutter = sin(t * 5.3 + dot(i.p, vec3f(3.1, 2.3, 2.7)) + i.im.w * 9.) * .012 * ww * length(w);
    wp += vec3f(sway.x, -dot(sway, sway) * .3, sway.y) + vec3f(flutter, flutter * .6, -flutter);
  }
  // leaves and stems give way to Bubble and his friends: bend away from each body sphere, more at the tips
  if (ww > 0.) {
    var push = vec3f(0.);
    for (var k = 0; k < 8; k++) {
      let s = g.sph[k];
      if (s.w < .08) { continue; }
      let d = wp - s.xyz;
      let reach = s.w * 1.45 + .06;
      let dl = length(d);
      if (dl < reach && dl > 1e-4) {
        let hd = normalize(vec3f(d.x, 0., d.z) + vec3f(1e-4, 0., 0.));
        let k2 = (reach - dl) / reach;
        push += hd * k2 * reach * .9 + vec3f(0., -k2 * s.w * .35, 0.);
      }
    }
    wp += push * min(ww * 1.4, 1.);
  }
  let m = u32(round(i.c.w * 255. / 32.));
  if (m == 5u) { wp.y += sin(g.cam.w * 1.1 + i.im.w) * .008; }
  return wp;
}

@vertex fn vs(i: VI) -> VO {
  var o: VO;
  let wp = place(i);
  o.pos = g.vp * vec4f(wp, 1.);
  o.wp = wp;
  o.n = qrot(i.iq, i.n.xyz);
  o.c = pow(i.c.rgb, vec3f(2.2));
  o.mat = u32(round(i.c.w * 255. / 32.));
  o.tint = i.im.rgb;
  o.lp = i.p; o.ln = i.n.xyz;
  return o;
}
@vertex fn vs_shadow(i: VI) -> @builtin(position) vec4f { return g.shadow_vp * vec4f(place(i), 1.); }

@fragment fn fs(i: VO, @builtin(front_facing) ff: bool) -> @location(0) vec4f {
  var n = normalize(i.n);
  if (!ff) { n = -n; }
  let p = i.wp;
  let v = normalize(g.cam.xyz - p);
  var alb = i.c;
  var spec = 0.; var gloss = 32.; var trans = 0.;
  var ao = 1.;
  switch i.mat {
    case 1u: { alb *= i.tint; trans = .35; }
    case 2u: {
      alb *= i.tint;
      // leaf clusters: break the smooth blob into clumps of leaves
      let q = i.lp * 3.1;
      let a = nz(q.xy * .21 + q.z * .13).b; let b = nz(q.zy * .19 + q.x * .11).b;
      // and a finer layer of single leaves and needles up close
      let near = 1. - ss(14., 40., distance(p, g.cam.xyz));
      let q2 = i.lp * 11.;
      let c = nz(q2.xz * .17 + q2.y * .07).a; let e = nz(q2.zy * .15 - q2.x * .09).a;
      let leaf = a * b * mix(1., .55 + .9 * c, near);
      n = normalize(n + (vec3f(a, b, a * b) - .45) * 1.1 + (vec3f(c, e, c * e) - .45) * .8 * near);
      alb *= .65 + .8 * leaf;
      ao = .6 + .4 * ss(.1, .5, leaf);
      trans = .9; spec = .08; gloss = 12.;
    }
    case 3u: {
      // moss and lichen on upward faces
      let m = nz(p.xz * .7 + p.y * .2).g;
      let moss = ss(.45, .75, n.y + (m - .5) * .9) * ss(-.4, .4, p.y - g.water.x);
      alb = mix(alb, vec3f(.07, .16, .03) * (.7 + .6 * m), moss * .85);
      let lich = ss(.66, .86, nz(p.xz * 2.3 + p.y).b);
      alb = mix(alb, vec3f(.42, .41, .3), lich * .35 * (1. - moss));
      // wet near the waterline
      let wet = ss(.25, 0., p.y - g.water.x);
      alb *= 1. - wet * .45; spec = .05 + wet * .5; gloss = 24.;
    }
    case 4u: {
      // the ball: soft pastel bands
      let a = atan2(i.lp.z, i.lp.x);
      let band = step(.5, fract(a / 6.2831 * 3.));
      let ring = ss(.03, .02, abs(i.lp.y));
      alb = mix(vec3f(1., .45, .4), vec3f(.97, .95, .9), band);
      alb = mix(alb, vec3f(.25, .7, .85), ring);
      spec = .5; gloss = 60.;
    }
    case 5u: { alb *= i.tint; spec = .35; gloss = 40.; }
    case 6u: { spec = .9; gloss = 80.; trans = .25; }
    case 7u: {
      let ang = atan2(i.lp.z, i.lp.x);
      let groove = nz(vec2f(ang * .6, i.lp.y * .35)).b;
      alb *= .55 + .7 * ss(.25, .7, groove);
      ao = .75 + .25 * ss(0., 1.2, i.lp.y);
    }
    case 8u: {
      let pulse = .85 + .15 * sin(g.cam.w * 4.5 + p.x * 1.7 + p.z * 2.3);
      let boost = (1.6 + 1.8 * g.sun_col.w) * pulse;
      var ec = alb * i.tint * boost;
      ec = haze(ec, p);
      return vec4f(ec, 1.);
    }
    default: {}
  }
  var sh = 1.;
  if (g.sun.w > 0.) { sh = shadow_at(p, n); }
  sh *= dyn_shadow(p, n);
  var c = shade(alb, n, sh, ao);
  let l = g.sun.xyz;
  if (trans > 0.) {
    let back = pow(sat(dot(-v, l)), 2.5) * .6 + max(dot(-n, l), 0.) * .4;
    c += alb * g.sun_col.rgb * g.sun.w * back * trans * sh * 1.2;
  }
  if (spec > 0.) {
    let h = normalize(v + l);
    c += g.sun_col.rgb * g.sun.w * pow(max(dot(n, h), 0.), gloss) * spec * sh;
    let fr = pow(1. - max(dot(n, v), 0.), 5.);
    c += sky_base(reflect(-v, n)) * fr * spec * .5;
  }
  c = haze(c, p);
  return vec4f(c, 1.);
}
