// The island's ground: grid vertices read their height from the terrain texture; the colour is worked out per
// pixel from height, slope, grass amount and noise (meadow, worn dirt, beach, wet sand, rock, pond mud, sea floor).
struct VO { @builtin(position) pos: vec4f, @location(0) wp: vec3f, @location(1) n: vec3f, @location(2) gr: f32 }

fn grid_pos(vi: u32) -> vec2u { return vec2u(vi % 256u, vi / 256u); }

@vertex fn vs(@builtin(vertex_index) vi: u32) -> VO {
  let ij = grid_pos(vi);
  let t = textureLoad(t_terr, vec2i(ij), 0);
  let wp = vec3f(-HALF + f32(ij.x) * CELL, t.x, -HALF + f32(ij.y) * CELL);
  var o: VO;
  o.pos = g.vp * vec4f(wp, 1.);
  o.wp = wp; o.n = terr_n(t); o.gr = t.w;
  return o;
}
@vertex fn vs_shadow(@builtin(vertex_index) vi: u32) -> @builtin(position) vec4f {
  let ij = grid_pos(vi);
  let t = textureLoad(t_terr, vec2i(ij), 0);
  return g.shadow_vp * vec4f(-HALF + f32(ij.x) * CELL, t.x, -HALF + f32(ij.y) * CELL, 1.);
}

@fragment fn fs(i: VO) -> @location(0) vec4f {
  let p = i.wp; let n = normalize(i.n);
  let dist = distance(p, g.cam.xyz);
  let lod = lod_for(.35, dist);
  let nd = nzl(p.xz * .35, lod);
  let fine = nzl(p.xz * 1.7, lod_for(1.7, dist));
  let pond_d = distance(p.xz, g.water.zw);
  let in_pond = pond_d < g.misc.x * 1.5 && p.y < g.water.y + .3;
  let wl = select(g.water.x, g.water.y, in_pond);
  let depth = wl - p.y;
  // base materials
  let grass = meadow(p.xz, lod) * (.5 + .2 * fine.b);
  let dirt = vec3f(.2, .135, .075) * (.75 + .5 * nd.g) * (.85 + .3 * fine.b);
  var sand = vec3f(.58, .49, .34) * (.88 + .18 * nd.b + .1 * fine.a);
  let rock = vec3f(.3, .29, .27) * (.7 + .5 * nd.b);
  let mud = vec3f(.12, .095, .06) * (.8 + .3 * nd.g);
  // grass where the mask says, dirt where it is worn
  let gm = ss(.1, .75, i.gr + (nd.g - .5) * .3);
  var c = mix(dirt, grass, gm);
  // beach and wet sand above the sea
  let beach = ss(1.05, .55, p.y + (nd.r - .5) * .5) * select(1., 0., in_pond);
  let wet = ss(.32, 0., p.y - g.water.x + sin(g.cam.w * .6 + p.x * .05) * .05);
  sand = mix(sand, sand * vec3f(.55, .5, .45), wet);
  c = mix(c, sand, beach);
  // pond bank mud
  let bank = ss(.25, 0., p.y - g.water.y) * select(0., 1., pond_d < g.misc.x * 1.6);
  c = mix(c, mud, bank * .85);
  // steep ground is rock
  c = mix(c, rock, ss(.82, .7, n.y));
  // the sea floor: sand fading to dark
  if (depth > 0.) {
    let bed = mix(sand * .8, vec3f(.16, .2, .18), ss(0., 5., depth));
    c = mix(c, select(bed, mud * 1.2, in_pond), ss(0., .25, depth));
  }
  var sh = 1.;
  if (g.sun.w > 0.) { sh = shadow_at(p, n) * dyn_shadow(p, n); } else { sh = dyn_shadow(p, n); }
  let ao = mix(.7, 1., gm * .3 + .7 * ss(0., 1., n.y));
  var col = shade(c, n, sh, ao);
  // dappled caustics on the sea floor and pond bed
  if (depth > 0.) {
    let t = g.cam.w;
    let ca = nzl(p.xz * .45 + vec2f(t * .03, t * .02), 0.).g; let cb = nzl(p.xz * .38 - vec2f(t * .025, -t * .03), 0.).g;
    let caus = pow(sat(1. - abs(ca - cb) * 2.2), 10.) * ss(3.5, .1, depth) * ss(0., .15, depth);
    col += g.sun_col.rgb * vec3f(.8, 1., .85) * g.sun.w * caus * select(.35, .1, in_pond) * sh;
  }
  col = haze(col, p);
  return vec4f(col, 1.);
}
