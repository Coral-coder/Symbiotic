// Little camera-facing sprites drawn as shapes in the fragment shader: hearts, sleepy Zs, water drops, sparkles,
// fireflies, butterflies and petals. Output is premultiplied, so glows add light and solid shapes cover.
struct VI { @location(0) p: vec4f, @location(1) c: vec4f, @location(2) k: vec4f }
struct VO {
  @builtin(position) pos: vec4f, @location(0) uv: vec2f, @location(1) c: vec4f,
  @location(2) @interpolate(flat) kind: u32, @location(3) k: vec4f, @location(4) light: vec3f,
}

@vertex fn vs(@builtin(vertex_index) vi: u32, i: VI) -> VO {
  let corners = array<vec2f, 4>(vec2f(-1., -1.), vec2f(1., -1.), vec2f(-1., 1.), vec2f(1., 1.));
  let uv = corners[vi];
  let kind = u32(i.k.x + .5);
  let to = normalize(i.p.xyz - g.cam.xyz);
  var right = normalize(cross(to, vec3f(0., 1., 0.)));
  var up = cross(right, to);
  // spin in the view plane
  let a = i.k.y; let ca = cos(a); let sa = sin(a);
  let r2 = right * ca + up * sa; let u2 = up * ca - right * sa;
  var size = i.p.w;
  var wp = i.p.xyz;
  if (kind == 7u) {
    // ring: lies flat on the ground
    wp += (vec3f(1., 0., 0.) * uv.x + vec3f(0., 0., 1.) * uv.y) * size;
  } else if (kind == 5u) {
    // butterfly: two wings that flap, oriented to its flight
    let flap = abs(sin(g.cam.w * 14. + i.k.w * 6.));
    wp += (r2 * uv.x * (.25 + .75 * flap) + u2 * uv.y) * size;
  } else {
    wp += (r2 * uv.x + u2 * uv.y) * size;
  }
  var o: VO;
  o.pos = g.vp * vec4f(wp, 1.);
  o.uv = uv; o.c = i.c; o.kind = kind; o.k = i.k;
  let sky = g.zen.rgb * .55 + g.hor.rgb * .45;
  o.light = g.sun_col.rgb * g.sun.w * .7 + sky * .8;
  return o;
}

fn heart(p: vec2f) -> f32 {
  var q = vec2f(abs(p.x), -p.y + .25);
  if (q.y + q.x > 1.) { return sqrt(dot(q - vec2f(.25, .75), q - vec2f(.25, .75))) - sqrt(2.) / 4.; }
  let a = dot(q - vec2f(0., 1.), q - vec2f(0., 1.));
  let m = .5 * max(q.x + q.y, 0.);
  let b = dot(q - vec2f(m), q - vec2f(m));
  return sqrt(min(a, b)) * sign(q.x - q.y);
}
fn seg(p: vec2f, a: vec2f, b: vec2f) -> f32 { let pa = p - a; let ba = b - a; let h = sat(dot(pa, ba) / dot(ba, ba)); return length(pa - ba * h); }

@fragment fn fs(i: VO) -> @location(0) vec4f {
  let p = i.uv; let life = i.k.z;
  let fade = ss(0., .25, life) * ss(1., .85, life);
  var a = 0.; var col = i.c.rgb; var glow = 0.;
  switch (i.kind) {
    case 0u: { // heart
      let d = heart(p * 1.25 + vec2f(0., .15));
      a = ss(.04, -.04, d);
      col = mix(col, col * 1.6 + .2, ss(.0, -.5, d) * ss(.2, .6, p.y) * .5);
      col *= i.light * .6 + .5;
    }
    case 1u: { // Z
      var d = seg(p, vec2f(-.5, .55), vec2f(.5, .55));
      d = min(d, seg(p, vec2f(.5, .55), vec2f(-.5, -.55)));
      d = min(d, seg(p, vec2f(-.5, -.55), vec2f(.5, -.55)));
      a = ss(.2, .12, d);
      col *= i.light * .5 + .6;
    }
    case 2u: { // water drop
      let d = length(p) - .7;
      a = ss(.1, -.1, d) * .75;
      col = mix(col * i.light, vec3f(1.) * i.light, ss(.3, 0., length(p - vec2f(-.25, .25))));
    }
    case 3u: { // sparkle: a soft core with four rays
      let r = length(p);
      let rays = exp(-abs(p.x) * 18.) * ss(1., 0., abs(p.y)) + exp(-abs(p.y) * 18.) * ss(1., 0., abs(p.x));
      glow = exp(-r * 6.) + rays * .6;
    }
    case 4u: { // firefly: a warm green glow, pulsing
      let pulse = .5 + .5 * sin(g.cam.w * 2.3 + i.k.w * 11.);
      let r = length(p);
      glow = (exp(-r * 7.) * 1.8 + exp(-r * 2.6) * .25) * (.25 + .75 * pulse * pulse);
    }
    case 5u: { // butterfly: two pairs of rounded wings and a thin body
      let q = vec2f(abs(p.x), p.y);
      let up_w = length((q - vec2f(.5, .3)) / vec2f(.5, .55)) - 1.;
      let lo_w = length((q - vec2f(.38, -.38)) / vec2f(.36, .38)) - 1.;
      let w = min(up_w, lo_w);
      a = ss(.08, -.08, w);
      let edge = ss(-.35, -.05, w);
      col = mix(col, col * .25, edge * .7);
      col = mix(col, vec3f(1.), ss(.12, .0, length(q - vec2f(.5, .4))) * .5);
      let bd = max(abs(p.x) - .05, abs(p.y) - .6);
      let body = ss(.03, -.03, bd);
      col = mix(col, vec3f(.05), body); a = max(a, body);
      col *= i.light;
    }
    case 7u: { // ground ring: a bright edge and a soft fill, pulsing once the berry has landed
      let r = length(p);
      let pulse = select(1., .75 + .25 * sin(g.cam.w * 10.), i.k.w > .5);
      a = (ss(.13, .04, abs(r - .82)) * .9 + ss(.85, .2, r) * .22) * pulse;
      col = col * 1.1 + .1;
      glow = ss(.2, .0, abs(r - .82)) * .25;
    }
    case 8u: { // music note
      var d = length((p - vec2f(-.22, -.5)) / vec2f(1.25, 1.)) - .26;
      d = min(d, max(abs(p.x - .08) - .07, abs(p.y - .1) - .62));
      d = min(d, seg(p, vec2f(.08, .7), vec2f(.45, .35)) - .07);
      a = ss(.05, -.05, d);
      col *= i.light * .5 + .6;
    }
    default: { // petal
      let d = length(p / vec2f(.55, 1.)) - 1.;
      a = ss(.1, -.1, d);
      col = col * i.light * (.8 + .4 * p.y);
    }
  }
  a *= fade * i.c.a;
  glow *= fade * i.c.a;
  return vec4f(col * a + i.c.rgb * glow * 2., a);
}
