//! The island: a heightfield generated from noise (hills, beaches, a pond), the grass mask, and where every
//! tree, rock, bush, flower, reed and lily pad stands. Deterministic from the world seed.
use crate::math::*;

/// heightfield resolution and extent (metres); the island sits in the middle, the rest is sea floor
pub const N: usize = 256;
pub const HALF: f32 = 64.0;
pub const CELL: f32 = 2.0 * HALF / (N as f32 - 1.0);
pub const SEA: f32 = 0.0;

/// prop meshes, in a fixed order the renderer builds them in
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Mk {
    Oak, Pine, Birch, Bush, BerryBush, Rock, FlatRock, Flower(u32), Mushroom(bool), Reeds, Lily(bool), Log, Fern, Nest, Berry, Ball, Cave,
    Campfire, Lantern, Dock, Arch, Canopy, Chimes, Forage(u32), Bobber,
}
pub struct MeshDef { pub kind: Mk, pub variant: u32, pub casts: bool }
pub fn mesh_defs() -> Vec<MeshDef> {
    let mut v = vec![];
    let mut add = |kind: Mk, n: u32, casts: bool| for k in 0..n { v.push(MeshDef { kind, variant: k, casts }); };
    add(Mk::Oak, 3, true); add(Mk::Pine, 2, true); add(Mk::Birch, 2, true); add(Mk::Bush, 2, true); add(Mk::BerryBush, 2, true);
    add(Mk::Rock, 3, true); add(Mk::FlatRock, 1, true);
    for k in 0..4 { add(Mk::Flower(k), 1, false); }
    add(Mk::Mushroom(true), 1, false); add(Mk::Mushroom(false), 1, false);
    add(Mk::Reeds, 2, false); add(Mk::Lily(false), 1, false); add(Mk::Lily(true), 1, false);
    add(Mk::Log, 1, true); add(Mk::Fern, 2, false); add(Mk::Nest, 1, true);
    add(Mk::Berry, 3, false); add(Mk::Ball, 1, false);
    // added last so every other mesh keeps its index (and the seed it is built from)
    add(Mk::Cave, 1, true);
    add(Mk::Campfire, 1, true); add(Mk::Lantern, 1, true); add(Mk::Dock, 1, true);
    add(Mk::Arch, 1, true); add(Mk::Canopy, 1, true); add(Mk::Chimes, 1, true);
    for k in 0..5 { add(Mk::Forage(k), 1, false); }
    add(Mk::Bobber, 1, false);
    v
}
pub fn mesh_index(kind: Mk, variant: u32) -> usize {
    mesh_defs().iter().position(|d| d.kind == kind && d.variant == variant).unwrap_or(0)
}

#[derive(Clone, Copy)]
pub struct Inst { pub p: V3, pub s: f32, pub q: Q, pub tint: V3, pub ph: f32 }

pub struct World {
    pub seed: u32,
    pub h: Vec<f32>,
    pub grass: Vec<f32>,
    pub pond_c: [f32; 2], pub pond_r: f32, pub pond_level: f32,
    pub nest: V3, pub spawn: V3,
    /// circles Bubble walks around: x, z, radius
    pub obstacles: Vec<[f32; 3]>,
    /// instances per mesh (same order as mesh_defs)
    pub insts: Vec<Vec<Inst>>,
    /// berry bushes Bubble can pick from
    pub berry_bushes: Vec<V3>,
    /// things big enough for Bubble to hide behind: (x, z, radius)
    pub hides: Vec<[f32; 3]>,
    /// flower patches (centre, radius) for butterflies
    pub patches: Vec<(V3, f32)>,
    /// his home is a little cave instead of the nest (a setting); the cave stands over the nest's spot with its
    /// doorway facing the pond
    pub cave: bool, pub cave_door: V3,
    /// scenic buildable landmark & fishing spots (computed deterministically without altering existing prop RNG)
    pub campfire_pos: V3,
    pub lantern_spots: Vec<(V3, f32)>,
    pub dock_pos: V3, pub dock_yaw: f32,
    pub arch_pos: V3, pub arch_yaw: f32,
    pub chimes_pos: V3, pub chimes_yaw: f32,
    pub fish_stand: V3, pub fish_water: V3,
}

/// the cave: inner and outer wall radius, half the doorway's angle, and the doorway's height
pub const CAVE_RI: f32 = 1.2;
pub const CAVE_RO: f32 = 1.5;
pub const CAVE_DH: f32 = 0.55;
pub const CAVE_DOOR_H: f32 = 0.95;

fn idx(i: usize, j: usize) -> usize { j * N + i }
pub fn to_grid(x: f32) -> f32 { (x + HALF) / CELL }

impl World {
    pub fn new(seed: u32, quality: u32) -> World {
        let s = seed.wrapping_mul(2654435761) ^ 0x5bd1e995;
        let mut rng = Rng::new(seed as u64 ^ 0xA11CE);
        // island shape parameters
        let hill_a = rng.r(0.0, TAU);
        let hill = [hill_a.cos() * rng.r(14.0, 22.0), hill_a.sin() * rng.r(14.0, 22.0)];
        let pond_a = hill_a + PI + rng.r(-0.9, 0.9);
        let pond_c = [pond_a.cos() * rng.r(9.0, 13.0), pond_a.sin() * rng.r(9.0, 13.0)];
        let pond_r = rng.r(5.5, 7.0);
        let nest_a = pond_a + rng.r(1.6, 2.4) * if rng.chance(0.5) { 1.0 } else { -1.0 };
        let nest_xz = [nest_a.cos() * rng.r(6.0, 9.0), nest_a.sin() * rng.r(6.0, 9.0)];

        let land_h = |x: f32, z: f32| -> f32 {
            let wx = x + (fbm2(x * 0.025 + 3.1, z * 0.025, 3, s) - 0.5) * 16.0;
            let wz = z + (fbm2(x * 0.025, z * 0.025 - 7.7, 3, s + 1) - 0.5) * 16.0;
            let r = len2(wx, wz);
            let a = wz.atan2(wx);
            let coast = 39.0 + (fbm2(a.cos() * 1.4 + 5.0, a.sin() * 1.4 + 2.0, 3, s + 2) - 0.5) * 18.0;
            let soft = mix(7.0, 16.0, fbm2(a.cos() * 2.0 + 9.0, a.sin() * 2.0, 2, s + 3));
            let land = 1.0 - sstep(coast - soft, coast + 4.0, r);
            let rolling = fbm2(x * 0.045, z * 0.045, 4, s + 4);
            let bumps = fbm2(x * 0.16, z * 0.16, 3, s + 5);
            let dh = len2(x - hill[0], z - hill[1]);
            let big = 5.5 * (-dh * dh / (2.0 * 10.0 * 10.0)).exp();
            let top = 1.25 + (rolling - 0.4) * 3.2 + (bumps - 0.5) * 0.35 + big;
            let lt = land.powf(0.8);
            mix(-6.5 + (fbm2(x * 0.05, z * 0.05, 2, s + 6) - 0.5) * 2.0, top, lt)
        };

        let mut h = vec![0.0f32; N * N];
        for j in 0..N { for i in 0..N {
            let x = -HALF + i as f32 * CELL; let z = -HALF + j as f32 * CELL;
            h[idx(i, j)] = land_h(x, z);
        } }
        // the pond: level just below the ground at its middle, a soft bank around it
        let gc = (to_grid(pond_c[0]).round() as usize, to_grid(pond_c[1]).round() as usize);
        let mut ground = 0.0; let mut cnt = 0.0;
        for dj in -6i32..=6 { for di in -6i32..=6 { ground += h[idx((gc.0 as i32 + di) as usize, (gc.1 as i32 + dj) as usize)]; cnt += 1.0; } }
        let pond_level = (ground / cnt).max(0.9) - 0.15;
        for j in 0..N { for i in 0..N {
            let x = -HALF + i as f32 * CELL; let z = -HALF + j as f32 * CELL;
            let a = (z - pond_c[1]).atan2(x - pond_c[0]);
            let rr = pond_r * (1.0 + 0.22 * (fbm2(a.cos() * 1.5 + 4.0, a.sin() * 1.5, 3, s + 7) - 0.5) * 2.0);
            let d = len2(x - pond_c[0], z - pond_c[1]);
            let k = idx(i, j);
            if d < rr {
                let t = 1.0 - d / rr;
                h[k] = pond_level - 0.06 - 1.6 * sstep(0.0, 0.7, t) + (fbm2(x * 0.4, z * 0.4, 2, s + 8) - 0.5) * 0.2;
            } else if d < rr + 5.0 {
                let bank = pond_level + 0.12 + (d - rr) * 0.05;
                h[k] = mix(bank, h[k].max(bank), sstep(rr, rr + 5.0, d));
            }
        } }
        // a gentle flat spot for the nest
        for j in 0..N { for i in 0..N {
            let x = -HALF + i as f32 * CELL; let z = -HALF + j as f32 * CELL;
            let d = len2(x - nest_xz[0], z - nest_xz[1]);
            if d < 5.0 {
                let k = idx(i, j); let c = h[idx(to_grid(nest_xz[0]).round() as usize, to_grid(nest_xz[1]).round() as usize)].max(1.0);
                h[k] = mix(c, h[k], sstep(2.0, 5.0, d));
            }
        } }
        // smooth once to take off sharp noise
        let src = h.clone();
        for j in 1..N - 1 { for i in 1..N - 1 {
            let k = idx(i, j);
            h[k] = src[k] * 0.5 + (src[k - 1] + src[k + 1] + src[k - N] + src[k + N]) * 0.125;
        } }

        let mut w = World {
            seed, h, grass: vec![0.0; N * N], pond_c, pond_r, pond_level, nest: [0.0; 3], spawn: [0.0; 3],
            obstacles: vec![], insts: mesh_defs().iter().map(|_| vec![]).collect(), berry_bushes: vec![], hides: vec![], patches: vec![],
            cave: false, cave_door: [0.0, 0.0, 1.0],
            campfire_pos: [0.0; 3], lantern_spots: vec![],
            dock_pos: [0.0; 3], dock_yaw: 0.0,
            arch_pos: [0.0; 3], arch_yaw: 0.0,
            chimes_pos: [0.0; 3], chimes_yaw: 0.0,
            fish_stand: [0.0; 3], fish_water: [0.0; 3],
        };
        w.nest = [nest_xz[0], w.height(nest_xz[0], nest_xz[1]), nest_xz[1]];
        let sp = [nest_xz[0] + (pond_c[0] - nest_xz[0]) * 0.3, nest_xz[1] + (pond_c[1] - nest_xz[1]) * 0.3];
        w.spawn = [sp[0], w.height(sp[0], sp[1]), sp[1]];

        // grass: above the beach, on gentle ground, around the pond up to the water, with a worn path from nest to pond
        let pond_edge = [pond_c[0] + (nest_xz[0] - pond_c[0]) * pond_r / len2(nest_xz[0] - pond_c[0], nest_xz[1] - pond_c[1]),
                         pond_c[1] + (nest_xz[1] - pond_c[1]) * pond_r / len2(nest_xz[0] - pond_c[0], nest_xz[1] - pond_c[1])];
        for j in 0..N { for i in 0..N {
            let x = -HALF + i as f32 * CELL; let z = -HALF + j as f32 * CELL;
            let hh = w.h[idx(i, j)];
            let n = w.normal(x, z);
            let mut g = sstep(0.55, 1.15, hh) * sstep(0.72, 0.86, n[1]);
            let dp = len2(x - pond_c[0], z - pond_c[1]);
            if dp < pond_r + 6.0 { g *= sstep(pond_level + 0.02, pond_level + 0.14, hh); }
            g *= 0.35 + 0.65 * sstep(0.28, 0.42, fbm2(x * 0.09, z * 0.09, 3, s + 9));
            // path, wiggled
            let wig = (fbm2(x * 0.15, z * 0.15, 2, s + 10) - 0.5) * 1.6;
            let dpath = seg_dist([x, z], [nest_xz[0], nest_xz[1]], pond_edge) + wig;
            g *= sstep(0.45, 1.1, dpath);
            w.grass[idx(i, j)] = g;
        } }

        w.place(&mut rng, quality);
        w
    }

    // ---------- queries ----------
    pub fn h_at(&self, i: i32, j: i32) -> f32 { self.h[idx(i.clamp(0, N as i32 - 1) as usize, j.clamp(0, N as i32 - 1) as usize)] }
    pub fn height(&self, x: f32, z: f32) -> f32 {
        let gx = clamp(to_grid(x), 0.0, N as f32 - 1.001); let gz = clamp(to_grid(z), 0.0, N as f32 - 1.001);
        let (i, j) = (gx.floor() as i32, gz.floor() as i32); let (u, v) = (gx - i as f32, gz - j as f32);
        mix(mix(self.h_at(i, j), self.h_at(i + 1, j), u), mix(self.h_at(i, j + 1), self.h_at(i + 1, j + 1), u), v)
    }
    /// what Bubble stands on: the ground, plus his nest (the moss bed inside and the twig rim around it), so he
    /// climbs over the rim and settles on the bed instead of passing through it
    pub fn floor(&self, x: f32, z: f32) -> f32 {
        let g = self.height(x, z);
        let d = len2(x - self.nest[0], z - self.nest[2]);
        if d > 1.1 { return g; }
        // in the cave there is only the moss bed (no twig rim)
        if self.cave { return if d < 0.72 { g.max(self.nest[1] - 0.05 + 0.1 + 0.06 * d / 0.72) } else { g }; }
        // the nest mesh sits 0.05 below the ground it was placed on: bed 0.1 at the middle to 0.16 at r 0.72,
        // rim a tube of radius 0.24 (flattened to 0.75) around r 0.78 with its centre 0.16 up
        let base = self.nest[1] - 0.05;
        let bed = base + 0.1 + 0.06 * (d / 0.72).min(1.0);
        let k = ((d - 0.78) / 0.24).abs();
        let rim = if k < 1.0 { base + 0.16 + 0.18 * (1.0 - k * k).sqrt() } else { -99.0 };
        let top = if d < 0.72 { bed.max(rim) } else { rim };
        g.max(top)
    }
    pub fn grass_at(&self, x: f32, z: f32) -> f32 {
        let i = to_grid(x).round() as i32; let j = to_grid(z).round() as i32;
        if i < 0 || j < 0 || i >= N as i32 || j >= N as i32 { return 0.0; }
        self.grass[idx(i as usize, j as usize)]
    }
    pub fn normal(&self, x: f32, z: f32) -> V3 {
        let e = CELL;
        norm([self.height(x - e, z) - self.height(x + e, z), 2.0 * e, self.height(x, z - e) - self.height(x, z + e)])
    }
    pub fn in_pond(&self, x: f32, z: f32) -> bool { len2(x - self.pond_c[0], z - self.pond_c[1]) < self.pond_r * 1.4 && self.height(x, z) < self.pond_level }
    /// water surface over (x, z), if any
    pub fn water_at(&self, x: f32, z: f32) -> Option<f32> {
        let h = self.height(x, z);
        if self.in_pond(x, z) { Some(self.pond_level) } else if h < SEA { Some(SEA) } else { None }
    }
    pub fn walkable(&self, x: f32, z: f32) -> bool {
        if x.abs() > HALF - 2.0 || z.abs() > HALF - 2.0 { return false; }
        let h = self.height(x, z);
        if h < SEA + 0.12 { return false; }
        if len2(x - self.pond_c[0], z - self.pond_c[1]) < self.pond_r * 1.4 && h < self.pond_level + 0.04 { return false; }
        if self.normal(x, z)[1] < 0.64 { return false; }
        if self.cave && len2(x - self.nest[0], z - self.nest[2]) < CAVE_RO + 0.35 { return false; }
        self.clear(x, z, 0.3)
    }
    /// ground a body can stand on, ignoring trunks and rocks (those are handled by collision): dry, on the island, not a cliff
    pub fn ground_ok(&self, x: f32, z: f32) -> bool {
        if x.abs() > HALF - 2.0 || z.abs() > HALF - 2.0 { return false; }
        let h = self.height(x, z);
        if h < SEA + 0.12 { return false; }
        if len2(x - self.pond_c[0], z - self.pond_c[1]) < self.pond_r * 1.4 && h < self.pond_level + 0.04 { return false; }
        self.normal(x, z)[1] >= 0.64
    }
    /// is a round body of radius r at (x, z) clear of every trunk, rock and bush?
    pub fn clear(&self, x: f32, z: f32, r: f32) -> bool {
        !self.obstacles.iter().any(|o| len2(x - o[0], z - o[1]) < o[2] + r)
    }
    /// slide a round body of radius r out of anything solid it overlaps; returns the push (x, z)
    pub fn collide(&self, x: f32, z: f32, r: f32) -> (f32, f32) {
        let (mut px, mut pz) = (x, z);
        for _ in 0..3 {
            let mut moved = false;
            for o in &self.obstacles {
                let (dx, dz) = (px - o[0], pz - o[1]);
                let d = len2(dx, dz); let min = o[2] + r;
                if d < min {
                    let (nx, nz) = if d > 1e-4 { (dx / d, dz / d) } else { (1.0, 0.0) };
                    px = o[0] + nx * min; pz = o[1] + nz * min; moved = true;
                }
            }
            let (cx, cz) = self.cave_push(px, pz, r);
            if cx != 0.0 || cz != 0.0 { px += cx; pz += cz; moved = true; }
            if !moved { break; }
        }
        (px - x, pz - z)
    }
    /// the cave's walls: push a round body of radius r out of the rock ring (inward or outward, whichever is
    /// nearer), leaving the doorway open; the two door posts are solid too
    pub fn cave_push(&self, x: f32, z: f32, r: f32) -> (f32, f32) {
        if !self.cave { return (0.0, 0.0); }
        let (dx, dz) = (x - self.nest[0], z - self.nest[2]);
        let d = len2(dx, dz);
        if d > CAVE_RO + r || d < 1e-4 { return (0.0, 0.0); }
        let dr = self.cave_door;
        let ang = ((dx * dr[2] - dz * dr[0]).atan2(dx * dr[0] + dz * dr[2])).abs();
        let rm = (CAVE_RI + CAVE_RO) * 0.5; let post = (CAVE_RO - CAVE_RI) * 0.5 + 0.05;
        if ang > CAVE_DH {
            if d > CAVE_RI - r {
                let (nx, nz) = (dx / d, dz / d);
                let to = if d - (CAVE_RI - r) < (CAVE_RO + r) - d { CAVE_RI - r } else { CAVE_RO + r };
                return (nx * (to - d), nz * (to - d));
            }
            return (0.0, 0.0);
        }
        // in the doorway's angle: only the posts at its sides
        let side = [-dr[2], 0.0, dr[0]];
        for s in [1.0f32, -1.0] {
            let (ca, sa) = (CAVE_DH.cos(), CAVE_DH.sin() * s);
            let (px, pz) = (self.nest[0] + (dr[0] * ca + side[0] * sa) * rm, self.nest[2] + (dr[2] * ca + side[2] * sa) * rm);
            let (ex, ez) = (x - px, z - pz); let e = len2(ex, ez);
            if e < post + r && e > 1e-4 { let k = (post + r - e) / e; return (ex * k, ez * k); }
        }
        (0.0, 0.0)
    }
    /// the way to a target past the cave's walls: through the doorway when going in or out, and round the outside
    /// of the cave (in steps along a ring just outside it, toward the doorway or the target) when it is in the way
    pub fn cave_route(&self, from: V3, to: V3) -> V3 {
        if !self.cave { return to; }
        let c = self.nest; let dr = self.cave_door;
        let rf = [from[0] - c[0], 0.0, from[2] - c[2]]; let rt = [to[0] - c[0], 0.0, to[2] - c[2]];
        let (inf, intg) = (len(rf) < CAVE_RI + 0.05, len(rt) < CAVE_RI + 0.05);
        let ring = CAVE_RO + 0.9;
        let outer = [c[0] + dr[0] * ring, to[1], c[2] + dr[2] * ring];
        let ang = |v: V3| v[0].atan2(v[2]);
        // one step round the ring from where he is toward angle `goal`, the other way if that step is blocked
        let orbit = |goal: f32| -> V3 {
            let a0 = ang(rf); let diff = ang_diff(a0, goal);
            for s in [diff.signum(), -diff.signum()] {
                let a = a0 + s * diff.abs().min(0.8).max(0.5);
                let p = [c[0] + a.sin() * ring, to[1], c[2] + a.cos() * ring];
                if self.clear(p[0], p[2], 0.45) && self.ground_ok(p[0], p[2]) { return p; }
            }
            let a = a0 + diff.signum() * 0.8;
            [c[0] + a.sin() * ring, to[1], c[2] + a.cos() * ring]
        };
        if inf && intg { return to; }
        if !inf && !intg {
            // outside to outside: go round only if the straight way passes through the cave
            let d = sub(rt, rf); let l2 = dot(d, d).max(1e-6);
            let t = sat(-dot(rf, d) / l2);
            let near = add(rf, mul(d, t));
            return if len(near) < CAVE_RO + 0.35 { orbit(ang(rt)) } else { to };
        }
        if intg {
            // outside, going in: straight in once in front of the doorway, otherwise round to its front first
            let lf = len(rf).max(1e-4);
            if dot(rf, dr) / lf > (CAVE_DH * 0.7).cos() { to } else if lf > ring + 0.6 && dot(rf, dr) / lf > 0.0 { outer } else { orbit(ang(dr)) }
        } else {
            // inside, going out: to the middle of the doorway first, then out in front of it
            if dot(rf, dr) < CAVE_RI * 0.45 { [c[0] + dr[0] * CAVE_RI * 0.55, to[1], c[2] + dr[2] * CAVE_RI * 0.55] } else { outer }
        }
    }
    /// a short walk around whatever is in the way (used for the cave, whose doorway local steering can't find from
    /// behind): A* on a quarter-metre grid over the ground between the two points (plus a margin), keeping a body of
    /// radius r clear of trunks, rocks, bushes, water, cliffs and the cave's walls. Returns the turning points.
    pub fn find_path(&self, from: V3, to: V3, r: f32) -> Option<Vec<V3>> {
        let cell = 0.25f32; let margin = 3.5f32;
        let (x0, z0) = (from[0].min(to[0]) - margin, from[2].min(to[2]) - margin);
        let nx = (((from[0].max(to[0]) + margin) - x0) / cell).ceil() as i32 + 1;
        let nz = (((from[2].max(to[2]) + margin) - z0) / cell).ceil() as i32 + 1;
        if nx > 96 || nz > 96 { return None; }
        let at = |i: i32, j: i32| (x0 + i as f32 * cell, z0 + j as f32 * cell);
        let free = |x: f32, z: f32| { let (cx, cz) = self.cave_push(x, z, r); self.ground_ok(x, z) && self.clear(x, z, r) && cx == 0.0 && cz == 0.0 };
        let cellof = |x: f32, z: f32| (((x - x0) / cell).round() as i32, ((z - z0) / cell).round() as i32);
        let (si, sj) = cellof(from[0], from[2]); let (gi, gj) = cellof(to[0], to[2]);
        let n = (nx * nz) as usize; let id = |i: i32, j: i32| (j * nx + i) as usize;
        let mut ok = vec![false; n];
        for j in 0..nz { for i in 0..nx { let (x, z) = at(i, j); ok[id(i, j)] = free(x, z); } }
        ok[id(si, sj)] = true; ok[id(gi, gj)] = true;
        let h = |i: i32, j: i32| { let (dx, dz) = ((i - gi).abs() as f32, (j - gj).abs() as f32); dx.max(dz) + 0.414 * dx.min(dz) };
        let mut g = vec![f32::MAX; n]; let mut came = vec![usize::MAX; n]; let mut closed = vec![false; n];
        let mut open: std::collections::BinaryHeap<(std::cmp::Reverse<u32>, usize)> = std::collections::BinaryHeap::new();
        g[id(si, sj)] = 0.0; open.push((std::cmp::Reverse((h(si, sj) * 1000.0) as u32), id(si, sj)));
        let goal = id(gi, gj);
        while let Some((_, c)) = open.pop() {
            if closed[c] { continue; } closed[c] = true;
            if c == goal { break; }
            let (ci, cj) = ((c % nx as usize) as i32, (c / nx as usize) as i32);
            for (di, dj) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)] {
                let (ni, nj) = (ci + di, cj + dj);
                if ni < 0 || nj < 0 || ni >= nx || nj >= nz { continue; }
                let k = id(ni, nj); if !ok[k] || closed[k] { continue; }
                if di != 0 && dj != 0 && (!ok[id(ci + di, cj)] || !ok[id(ci, cj + dj)]) { continue; }
                let ng = g[c] + if di != 0 && dj != 0 { 1.414 } else { 1.0 };
                if ng < g[k] { g[k] = ng; came[k] = c; open.push((std::cmp::Reverse(((ng + h(ni, nj)) * 1000.0) as u32), k)); }
            }
        }
        if !closed[goal] { return None; }
        let mut cells = vec![goal]; let mut c = goal;
        while came[c] != usize::MAX { c = came[c]; cells.push(c); }
        cells.reverse();
        let pts: Vec<V3> = cells.iter().map(|&c| { let (x, z) = at((c % nx as usize) as i32, (c / nx as usize) as i32); [x, 0.0, z] }).collect();
        // keep only the turning points: drop any point the walk can skip in a straight, clear line
        let line_ok = |a: V3, b: V3| { let l = len2(b[0] - a[0], b[2] - a[2]); let k = (l / 0.15).ceil().max(1.0) as i32;
            (1..k).all(|s| { let t = s as f32 / k as f32; free(a[0] + (b[0] - a[0]) * t, a[2] + (b[2] - a[2]) * t) }) };
        let mut out = vec![]; let mut i = 0;
        while i + 1 < pts.len() {
            let mut j = pts.len() - 1;
            while j > i + 1 && !line_ok(pts[i], pts[j]) { j -= 1; }
            out.push(pts[j]); i = j;
        }
        if let Some(l) = out.last_mut() { *l = [to[0], 0.0, to[2]]; }
        Some(out.into_iter().map(|p| [p[0], self.height(p[0], p[2]), p[2]]).collect())
    }
    /// first hit of a ray with the ground or water: (point, is_water)
    pub fn raycast(&self, ro: V3, rd: V3) -> Option<(V3, bool)> {
        let mut t = 0.0; let mut prev = t;
        let above = |p: V3| -> f32 { let g = self.height(p[0], p[2]); let w = self.water_at(p[0], p[2]).unwrap_or(-99.0); p[1] - g.max(w) };
        if above(ro) < 0.0 { return None; }
        while t < 220.0 {
            let p = add(ro, mul(rd, t));
            if above(p) < 0.0 {
                // refine
                let (mut a, mut b) = (prev, t);
                for _ in 0..16 { let m = 0.5 * (a + b); if above(add(ro, mul(rd, m))) < 0.0 { b = m; } else { a = m; } }
                let hit = add(ro, mul(rd, b));
                let water = self.water_at(hit[0], hit[2]).is_some_and(|wl| wl >= self.height(hit[0], hit[2]) && (hit[1] - wl).abs() < 0.2);
                return Some((hit, water));
            }
            prev = t; t += 0.05 + t * 0.02;
        }
        None
    }

    // ---------- placement ----------
    fn push(&mut self, kind: Mk, variant: u32, i: Inst) { let k = mesh_index(kind, variant); self.insts[k].push(i); }
    fn free(&self, x: f32, z: f32, r: f32, taken: &[(f32, f32, f32)]) -> bool { !taken.iter().any(|t| len2(x - t.0, z - t.1) < r + t.2) }

    fn place(&mut self, rng: &mut Rng, quality: u32) {
        let s = self.seed.wrapping_mul(97) ^ 0x1234;
        let mut taken: Vec<(f32, f32, f32)> = vec![];
        let pc = self.pond_c; let pr = self.pond_r; let nest = self.nest; let spawn = self.spawn;
        let near_pond = |x: f32, z: f32| len2(x - pc[0], z - pc[1]);
        // the nest, and a big old oak sheltering it
        self.push(Mk::Nest, 0, Inst { p: [nest[0], nest[1] - 0.05, nest[2]], s: 1.0, q: q_yaw(rng.r(0.0, TAU)), tint: [1.0; 3], ph: 0.0 });
        taken.push((nest[0], nest[2], 1.4));
        let away = norm([nest[0] - pc[0], 0.0, nest[2] - pc[1]]);
        // the cave (shown instead of the nest when that setting is on) opens toward the pond; placing it draws
        // nothing from the island's random numbers, so the rest of the island is laid out exactly as before
        self.cave_door = [-away[0], 0.0, -away[2]];
        self.push(Mk::Cave, 0, Inst { p: [nest[0], nest[1] - 0.06, nest[2]], s: 1.0, q: q_yaw((-away[0]).atan2(-away[2])), tint: [1.0; 3], ph: 0.0 });
        let side = [-away[2], 0.0, away[0]];
        let ot = [nest[0] + away[0] * 2.6 + side[0] * 1.6, nest[2] + away[2] * 2.6 + side[2] * 1.6];
        self.push(Mk::Oak, 0, Inst { p: [ot[0], self.height(ot[0], ot[1]), ot[1]], s: 1.0, q: q_yaw(rng.r(0.0, TAU)), tint: [1.0; 3], ph: rng.f() });
        taken.push((ot[0], ot[1], 1.0)); self.obstacles.push([ot[0], ot[1], 0.75]);

        // trees: forest where the forest noise is high (thick near the coast and on the hill), single trees in the meadows
        let max_trees = [150, 110, 70][quality.min(2) as usize];
        let mut trees = 0; let mut tries = 0;
        while trees < max_trees && tries < 20000 {
            tries += 1;
            let x = rng.r(-HALF + 6.0, HALF - 6.0); let z = rng.r(-HALF + 6.0, HALF - 6.0);
            let h = self.height(x, z); let n = self.normal(x, z);
            if h < 1.0 || n[1] < 0.86 { continue; }
            if near_pond(x, z) < pr + 3.5 || len2(x - nest[0], z - nest[2]) < 6.0 || len2(x - spawn[0], z - spawn[2]) < 5.0 { continue; }
            let forest = fbm2(x * 0.035, z * 0.035, 3, s);
            let coast = sstep(1.0, 3.0, 4.0 - h) * 0.25;
            let p = sstep(0.45, 0.62, forest + coast) * 0.95 + 0.04;
            if !rng.chance(p) { continue; }
            if !self.free(x, z, 2.4, &taken) { continue; }
            let hill_hi = h > 4.0;
            let near_water = near_pond(x, z) < pr + 12.0;
            let r = rng.f();
            let (kind, var) = if hill_hi && r < 0.75 { (Mk::Pine, rng.i(2) as u32) } else if near_water && r < 0.55 { (Mk::Birch, rng.i(2) as u32) } else if r < 0.18 { (Mk::Pine, rng.i(2) as u32) } else if r < 0.3 { (Mk::Birch, rng.i(2) as u32) } else { (Mk::Oak, 1 + rng.i(2) as u32) };
            let sc = rng.r(0.8, 1.2);
            let tilt = q_axis([rng.r(-1.0, 1.0), 0.0, rng.r(-1.0, 1.0)], rng.r(0.0, 0.06));
            let tint = [rng.r(0.85, 1.15), rng.r(0.9, 1.1), rng.r(0.85, 1.1)];
            self.push(kind, var, Inst { p: [x, h, z], s: sc, q: q_mul(tilt, q_yaw(rng.r(0.0, TAU))), tint, ph: rng.f() });
            taken.push((x, z, 1.2 * sc));
            self.obstacles.push([x, z, 0.55 * sc]);
            trees += 1;
        }
        let tree_spots: Vec<(f32, f32)> = taken.iter().map(|t| (t.0, t.1)).collect();

        // rocks: on the shore, a few in the shallows, some on the hill, a scattering in the grass
        for k in 0..[60, 45, 30][quality.min(2) as usize] {
            let mut ok = None;
            for _ in 0..200 {
                let x = rng.r(-HALF + 4.0, HALF - 4.0); let z = rng.r(-HALF + 4.0, HALF - 4.0);
                let h = self.height(x, z);
                let want = match k % 4 { 0 | 1 => (-1.2..0.8).contains(&h), 2 => h > 3.0, _ => h > 1.0 };
                if !want || near_pond(x, z) < pr + 1.0 || len2(x - nest[0], z - nest[2]) < 4.0 || len2(x - spawn[0], z - spawn[2]) < 3.0 { continue; }
                if !self.free(x, z, 0.8, &taken) { continue; }
                ok = Some((x, z, h)); break;
            }
            let Some((x, z, h)) = ok else { continue };
            let sc = if h < 0.8 { rng.r(0.5, 2.0) } else { rng.r(0.35, 1.3) };
            let flat = rng.chance(0.25);
            let n = self.normal(x, z);
            let q = q_mul(q_axis(cross([0.0, 1.0, 0.0], n), n[1].clamp(-1.0, 1.0).acos() * 0.7), q_yaw(rng.r(0.0, TAU)));
            if flat { self.push(Mk::FlatRock, 0, Inst { p: [x, h - 0.12 * sc, z], s: sc * 1.3, q, tint: [1.0; 3], ph: 0.0 }); }
            else { self.push(Mk::Rock, rng.i(3) as u32, Inst { p: [x, h - 0.15 * sc, z], s: sc, q, tint: [1.0; 3], ph: 0.0 }); }
            taken.push((x, z, sc * 1.1));
            if h > SEA { self.obstacles.push([x, z, sc * 0.95]); }
            if h > SEA + 0.3 && !flat && sc > 0.75 { self.hides.push([x, z, sc * 0.95]); }
        }
        // a few pebble clusters around the pond
        for _ in 0..10 {
            let a = rng.r(0.0, TAU); let d = pr * rng.r(1.0, 1.4);
            let (x, z) = (pc[0] + a.cos() * d, pc[1] + a.sin() * d);
            if len2(x - nest[0], z - nest[2]) < 3.0 { continue; }
            for _ in 0..3 { let (px, pz) = (x + rng.r(-0.6, 0.6), z + rng.r(-0.6, 0.6)); let h = self.height(px, pz);
                self.push(Mk::Rock, rng.i(3) as u32, Inst { p: [px, h - 0.05, pz], s: rng.r(0.12, 0.3), q: q_yaw(rng.r(0.0, TAU)), tint: [1.0; 3], ph: 0.0 }); }
        }

        // bushes along forest edges; berry bushes where Bubble can reach them
        let nb = [56, 42, 28][quality.min(2) as usize];
        let mut placed = 0;
        for _ in 0..6000 {
            if placed >= nb { break; }
            let (tx, tz) = tree_spots[rng.i(tree_spots.len())];
            let a = rng.r(0.0, TAU); let d = rng.r(2.5, 6.0);
            let (x, z) = (tx + a.cos() * d, tz + a.sin() * d);
            let h = self.height(x, z);
            if h < 0.9 || self.normal(x, z)[1] < 0.85 || near_pond(x, z) < pr + 1.5 || len2(x - nest[0], z - nest[2]) < 3.0 || len2(x - spawn[0], z - spawn[2]) < 3.0 { continue; }
            if !self.free(x, z, 0.8, &taken) { continue; }
            let berry = placed % 3 == 0;
            let sc = rng.r(0.75, 1.25);
            if berry {
                self.push(Mk::BerryBush, rng.i(2) as u32, Inst { p: [x, h - 0.05, z], s: sc, q: q_yaw(rng.r(0.0, TAU)), tint: [1.0; 3], ph: rng.f() });
                self.berry_bushes.push([x, h, z]);
            } else {
                self.push(Mk::Bush, rng.i(2) as u32, Inst { p: [x, h - 0.05, z], s: sc, q: q_yaw(rng.r(0.0, TAU)), tint: [rng.r(0.85, 1.15), rng.r(0.9, 1.1), 1.0], ph: rng.f() });
            }
            // solid out to where its outer clumps reach at Bubble's height, so he walks around a bush instead of into it
            taken.push((x, z, 0.7 * sc)); self.obstacles.push([x, z, 1.05 * sc]); self.hides.push([x, z, 0.75 * sc]);
            placed += 1;
        }

        // flower patches in the meadows
        let palette: [[V3; 3]; 4] = [
            [[1.0, 1.0, 1.0], [1.0, 0.95, 0.9], [0.98, 0.9, 1.0]],
            [[1.0, 0.82, 0.1], [1.0, 0.7, 0.05], [1.0, 0.9, 0.25]],
            [[0.45, 0.35, 0.95], [0.6, 0.4, 0.95], [0.35, 0.5, 1.0]],
            [[1.0, 0.45, 0.65], [0.95, 0.3, 0.45], [1.0, 0.65, 0.8]],
        ];
        let nflowers = [3200, 2200, 1100][quality.min(2) as usize];
        let npatch = 36;
        let mut patches = vec![];
        for _ in 0..npatch * 20 {
            if patches.len() >= npatch { break; }
            let x = rng.r(-40.0, 40.0); let z = rng.r(-40.0, 40.0);
            if self.grass_at(x, z) < 0.7 || near_pond(x, z) < pr + 1.0 { continue; }
            patches.push(([x, self.height(x, z), z], rng.r(1.8, 4.5), rng.i(4) as u32));
        }
        if !patches.is_empty() {
            for k in 0..nflowers {
                let (c, r, kind) = patches[k % patches.len()];
                let a = rng.r(0.0, TAU); let d = r * rng.f().sqrt() * rng.r(0.3, 1.0);
                let (x, z) = (c[0] + a.cos() * d, c[2] + a.sin() * d);
                if self.grass_at(x, z) < 0.5 || !self.free(x, z, 0.0, &taken) { continue; }
                let kind = if rng.chance(0.15) { rng.i(4) as u32 } else { kind };
                let col = palette[kind as usize][rng.i(3)];
                self.push(Mk::Flower(kind), 0, Inst { p: [x, self.height(x, z) - 0.02, z], s: rng.r(0.8, 1.3), q: q_mul(q_axis([rng.r(-1.0, 1.0), 0.0, rng.r(-1.0, 1.0)], rng.r(0.0, 0.25)), q_yaw(rng.r(0.0, TAU))), tint: col, ph: rng.f() });
            }
            self.patches = patches.iter().map(|p| (p.0, p.1)).collect();
        }

        // mushrooms under trees, in little groups
        for _ in 0..[40, 30, 16][quality.min(2) as usize] {
            let (tx, tz) = tree_spots[rng.i(tree_spots.len())];
            let a = rng.r(0.0, TAU); let d = rng.r(1.0, 2.4);
            let red = rng.chance(0.4);
            for _ in 0..(2 + rng.i(4)) {
                let (x, z) = (tx + a.cos() * d + rng.r(-0.35, 0.35), tz + a.sin() * d + rng.r(-0.35, 0.35));
                let h = self.height(x, z); if h < 0.9 { continue; }
                self.push(Mk::Mushroom(red), 0, Inst { p: [x, h - 0.01, z], s: rng.r(0.7, 1.5), q: q_mul(q_axis([rng.r(-1.0, 1.0), 0.0, rng.r(-1.0, 1.0)], rng.r(0.0, 0.2)), q_yaw(rng.r(0.0, TAU))), tint: [1.0; 3], ph: 0.0 });
            }
        }
        // ferns in the forest shade
        for _ in 0..[160, 110, 60][quality.min(2) as usize] {
            let (tx, tz) = tree_spots[rng.i(tree_spots.len())];
            let a = rng.r(0.0, TAU); let d = rng.r(1.2, 3.5);
            let (x, z) = (tx + a.cos() * d, tz + a.sin() * d);
            let h = self.height(x, z);
            if h < 1.0 || near_pond(x, z) < pr + 1.0 || len2(x - nest[0], z - nest[2]) < 2.0 || !self.free(x, z, 0.3, &taken[1..]) { continue; }
            self.push(Mk::Fern, rng.i(2) as u32, Inst { p: [x, h - 0.03, z], s: rng.r(0.7, 1.3), q: q_yaw(rng.r(0.0, TAU)), tint: [rng.r(0.85, 1.1), rng.r(0.9, 1.15), 1.0], ph: rng.f() });
        }
        // fallen logs in the forest
        for _ in 0..4 {
            for _ in 0..200 {
                let (tx, tz) = tree_spots[rng.i(tree_spots.len())];
                let a = rng.r(0.0, TAU); let (x, z) = (tx + a.cos() * 3.0, tz + a.sin() * 3.0);
                let h = self.height(x, z);
                if h < 1.0 || self.normal(x, z)[1] < 0.93 || !self.free(x, z, 1.6, &taken) || near_pond(x, z) < pr + 2.0 { continue; }
                let yaw = rng.r(0.0, TAU);
                self.push(Mk::Log, 0, Inst { p: [x, h - 0.08, z], s: 1.0, q: q_yaw(yaw), tint: [1.0; 3], ph: 0.0 });
                taken.push((x, z, 1.6));
                let d = [yaw.cos(), -yaw.sin()];
                for k in -2..=2 { self.obstacles.push([x + d[0] * k as f32 * 0.6, z + d[1] * k as f32 * 0.6, 0.5]); }
                break;
            }
        }
        // reeds where the pond meets the bank
        let nreeds = [110, 80, 45][quality.min(2) as usize];
        let mut nr = 0;
        for _ in 0..4000 {
            if nr >= nreeds { break; }
            let a = rng.r(0.0, TAU); let d = pr * rng.r(0.6, 1.35);
            let (x, z) = (pc[0] + a.cos() * d, pc[1] + a.sin() * d);
            let h = self.height(x, z);
            if h < self.pond_level - 0.45 || h > self.pond_level + 0.25 || len2(x - nest[0], z - nest[2]) < 4.0 { continue; }
            // in clumps: skip spots far from the clump noise
            if fbm2(x * 0.5, z * 0.5, 2, s + 3) < 0.45 { continue; }
            self.push(Mk::Reeds, rng.i(2) as u32, Inst { p: [x, h - 0.02, z], s: rng.r(0.7, 1.2), q: q_yaw(rng.r(0.0, TAU)), tint: [1.0; 3], ph: rng.f() });
            nr += 1;
        }
        // lily pads on open water
        let mut pads: Vec<(f32, f32)> = vec![];
        for _ in 0..600 {
            if pads.len() >= 26 { break; }
            let a = rng.r(0.0, TAU); let d = pr * rng.r(0.15, 0.85);
            let (x, z) = (pc[0] + a.cos() * d, pc[1] + a.sin() * d);
            if self.pond_level - self.height(x, z) < 0.35 || pads.iter().any(|p| len2(p.0 - x, p.1 - z) < 0.75) { continue; }
            pads.push((x, z));
            let bloom = pads.len() % 4 == 0;
            self.push(Mk::Lily(bloom), 0, Inst { p: [x, self.pond_level, z], s: rng.r(0.8, 1.3), q: q_yaw(rng.r(0.0, TAU)), tint: [rng.r(0.85, 1.1), rng.r(0.9, 1.1), 1.0], ph: rng.f() * TAU });
        }
        // keep grass out from under trunks and rocks
        for o in self.obstacles.clone() {
            let (ci, cj) = (to_grid(o[0]).round() as i32, to_grid(o[1]).round() as i32);
            let rr = (o[2] / CELL).ceil() as i32 + 1;
            for dj in -rr..=rr { for di in -rr..=rr {
                let (i, j) = (ci + di, cj + dj); if i < 0 || j < 0 || i >= N as i32 || j >= N as i32 { continue; }
                let d = len2(di as f32 * CELL, dj as f32 * CELL);
                let k = idx(i as usize, j as usize); self.grass[k] *= sstep(o[2] * 0.4, o[2] * 1.1, d);
            } }
        }
        let n = self.nest;
        let (ci, cj) = (to_grid(n[0]).round() as i32, to_grid(n[2]).round() as i32);
        for dj in -4..=4 { for di in -4..=4 { let k = idx((ci + di) as usize, (cj + dj) as usize); self.grass[k] *= sstep(0.6, 1.4, len2(di as f32 * CELL, dj as f32 * CELL)); } }

        // Deterministic scenic spots for buildable cozy landmarks & Pond Fishing (uses zero draws from `rng`).
        let to_pond = norm([pc[0] - nest[0], 0.0, pc[1] - nest[2]]);
        let p_side = [-to_pond[2], 0.0, to_pond[0]];
        let pick_clear = |base_x: f32, base_z: f32| -> V3 {
            for r in [0.0f32, 0.8, 1.6, 2.4] {
                for k in 0..8 {
                    let a = k as f32 * TAU / 8.0;
                    let (x, z) = (base_x + a.cos() * r, base_z + a.sin() * r);
                    if self.ground_ok(x, z) && self.clear(x, z, 0.6) && len2(x - nest[0], z - nest[2]) > 2.2 {
                        return [x, self.height(x, z), z];
                    }
                }
            }
            [base_x, self.height(base_x, base_z), base_z]
        };
        let cf_x = nest[0] + to_pond[0] * 3.1 + p_side[0] * 2.2;
        let cf_z = nest[2] + to_pond[2] * 3.1 + p_side[2] * 2.2;
        let campfire_pos = pick_clear(cf_x, cf_z);

        let arch_mid_x = nest[0] + to_pond[0] * 3.6;
        let arch_mid_z = nest[2] + to_pond[2] * 3.6;
        let arch_pos = pick_clear(arch_mid_x, arch_mid_z);

        let ch_x = nest[0] + to_pond[0] * 2.4 - p_side[0] * 2.6;
        let ch_z = nest[2] + to_pond[2] * 2.4 - p_side[2] * 2.6;
        let chimes_pos = pick_clear(ch_x, ch_z);

        // 4 garden lanterns flanking the nest-to-pond path
        let dist_np = len2(pc[0] - nest[0], pc[1] - nest[2]);
        let path_len = (dist_np - pr - 2.0).max(3.0);
        let mut lantern_spots = Vec::with_capacity(4);
        for k in 0..4 {
            let f = 0.22 + k as f32 * 0.21;
            let side_s = if k % 2 == 0 { 1.45 } else { -1.45 };
            let lx = nest[0] + to_pond[0] * path_len * f + p_side[0] * side_s;
            let lz = nest[2] + to_pond[2] * path_len * f + p_side[2] * side_s;
            let lp = pick_clear(lx, lz);
            let lyaw = (-p_side[0] * side_s.signum()).atan2(-p_side[2] * side_s.signum());
            lantern_spots.push((lp, lyaw));
        }
        self.campfire_pos = campfire_pos;
        self.arch_pos = arch_pos;
        self.arch_yaw = to_pond[0].atan2(to_pond[2]);
        self.chimes_pos = chimes_pos;
        self.chimes_yaw = (-p_side[0]).atan2(-p_side[2]);
        self.lantern_spots = lantern_spots;

        // Pond dock & fishing spot: walk along to_pond from nest to pond edge
        let mut bank_d = (dist_np - pr).max(1.5);
        while bank_d < dist_np - 0.5 && self.height(nest[0] + to_pond[0] * bank_d, nest[2] + to_pond[2] * bank_d) > self.pond_level + 0.08 {
            bank_d += 0.25;
        }
        let dock_x = nest[0] + to_pond[0] * (bank_d - 0.6);
        let dock_z = nest[2] + to_pond[2] * (bank_d - 0.6);
        self.dock_pos = [dock_x, self.pond_level - 0.02, dock_z];
        self.dock_yaw = to_pond[0].atan2(to_pond[2]);

        let stand_x = nest[0] + to_pond[0] * (bank_d - 1.35);
        let stand_z = nest[2] + to_pond[2] * (bank_d - 1.35);
        self.fish_stand = [stand_x, self.height(stand_x, stand_z), stand_z];
        let wat_x = nest[0] + to_pond[0] * (bank_d + 2.5);
        let wat_z = nest[2] + to_pond[2] * (bank_d + 2.5);
        self.fish_water = [wat_x, self.pond_level, wat_z];
    }

    /// the terrain texture: height, normal x, normal z, grass amount (as f16 RGBA)
    pub fn texture_data(&self) -> Vec<u16> {
        let mut out = Vec::with_capacity(N * N * 4);
        for j in 0..N { for i in 0..N {
            let x = -HALF + i as f32 * CELL; let z = -HALF + j as f32 * CELL;
            let n = self.normal(x, z);
            for v in [self.h[idx(i, j)], n[0], n[2], self.grass[idx(i, j)]] { out.push(f16_bits(v)); }
        } }
        out
    }
}

fn seg_dist(p: [f32; 2], a: [f32; 2], b: [f32; 2]) -> f32 {
    let (abx, abz) = (b[0] - a[0], b[1] - a[1]);
    let t = sat(((p[0] - a[0]) * abx + (p[1] - a[1]) * abz) / (abx * abx + abz * abz).max(1e-6));
    len2(p[0] - a[0] - abx * t, p[1] - a[1] - abz * t)
}

/// f32 to IEEE half bits (round to nearest)
pub fn f16_bits(f: f32) -> u16 {
    let x = f.to_bits();
    let sign = ((x >> 16) & 0x8000) as u16;
    let e = ((x >> 23) & 0xff) as i32 - 127 + 15;
    let m = x & 0x7fffff;
    if e <= 0 { if e < -10 { return sign; } let m = (m | 0x800000) >> (1 - e); return sign | ((m + 0x1000) >> 13) as u16; }
    if e >= 31 { return sign | 0x7c00; }
    let v = ((e as u32) << 10) | (m >> 13);
    let r = if (m & 0x1000) != 0 { v + 1 } else { v };
    sign | r as u16
}
