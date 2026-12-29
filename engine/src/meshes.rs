//! Every prop mesh on the island is generated here at load: trees, bushes, rocks, flowers, reeds, lily pads,
//! mushrooms, logs, ferns, Bubble's nest, the berry and the ball. No model files.
use crate::math::*;

/// material ids, stored in the vertex colour's alpha (id * 32)
pub mod mat {
    pub const PLAIN: u8 = 0;
    pub const TINT: u8 = 1;
    pub const FOLIAGE: u8 = 2;
    pub const ROCK: u8 = 3;
    pub const BALL: u8 = 4;
    pub const PAD: u8 = 5;
    pub const GLOSS: u8 = 6;
    pub const BARK: u8 = 7;
    pub const EMISSIVE: u8 = 8;
}

#[derive(Clone, Copy)]
pub struct Vt { pub p: V3, pub n: V3, pub c: V3, pub m: u8, pub w: f32 }

/// GPU vertex: position, normal (snorm8, w = wind weight), colour (unorm8, a = material * 32)
#[repr(C)]
#[derive(Clone, Copy, bytemuck::Pod, bytemuck::Zeroable)]
pub struct GpuVert { pub p: [f32; 3], pub n: [i8; 4], pub c: [u8; 4] }

pub struct MeshB { pub v: Vec<Vt>, pub i: Vec<u32> }

fn to_srgb8(c: f32) -> u8 {
    let c = sat(c);
    let s = if c <= 0.0031308 { c * 12.92 } else { 1.055 * c.powf(1.0 / 2.4) - 0.055 };
    (s * 255.0 + 0.5) as u8
}

impl MeshB {
    pub fn new() -> MeshB { MeshB { v: vec![], i: vec![] } }
    pub fn vert(&mut self, p: V3, n: V3, c: V3, m: u8, w: f32) -> u32 { self.v.push(Vt { p, n, c, m, w }); (self.v.len() - 1) as u32 }
    pub fn tri(&mut self, a: u32, b: u32, c: u32) { self.i.extend_from_slice(&[a, b, c]); }
    pub fn quad(&mut self, a: u32, b: u32, c: u32, d: u32) { self.tri(a, b, c); self.tri(a, c, d); }
    /// recompute smooth normals for vertices from v0, using the triangles from i0
    pub fn smooth(&mut self, v0: usize, i0: usize) {
        for k in v0..self.v.len() { self.v[k].n = [0.0; 3]; }
        for t in self.i[i0..].chunks(3) {
            let (a, b, c) = (t[0] as usize, t[1] as usize, t[2] as usize);
            if a < v0 || b < v0 || c < v0 { continue; }
            let n = cross(sub(self.v[b].p, self.v[a].p), sub(self.v[c].p, self.v[a].p));
            for k in [a, b, c] { self.v[k].n = add(self.v[k].n, n); }
        }
        for k in v0..self.v.len() { self.v[k].n = norm(self.v[k].n); }
    }
    pub fn gpu(&self) -> Vec<GpuVert> {
        self.v.iter().map(|v| {
            let n = norm(v.n);
            GpuVert {
                p: v.p,
                n: [(n[0] * 127.0) as i8, (n[1] * 127.0) as i8, (n[2] * 127.0) as i8, (sat(v.w) * 127.0) as i8],
                c: [to_srgb8(v.c[0]), to_srgb8(v.c[1]), to_srgb8(v.c[2]), v.m.saturating_mul(32)],
            }
        }).collect()
    }
}

/// unit icosphere: positions and triangle indices
pub fn icosphere(sub: u32) -> (Vec<V3>, Vec<[u32; 3]>) {
    let t = (1.0 + 5f32.sqrt()) / 2.0;
    let mut p: Vec<V3> = [[-1., t, 0.], [1., t, 0.], [-1., -t, 0.], [1., -t, 0.], [0., -1., t], [0., 1., t], [0., -1., -t], [0., 1., -t], [t, 0., -1.], [t, 0., 1.], [-t, 0., -1.], [-t, 0., 1.]]
        .iter().map(|v| norm(*v)).collect();
    let mut f: Vec<[u32; 3]> = vec![[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]];
    for _ in 0..sub {
        let mut cache = std::collections::HashMap::new();
        let mut mid = |a: u32, b: u32, p: &mut Vec<V3>| -> u32 {
            let k = if a < b { (a, b) } else { (b, a) };
            if let Some(&i) = cache.get(&k) { return i; }
            p.push(norm(lerp3(p[a as usize], p[b as usize], 0.5)));
            let i = (p.len() - 1) as u32; cache.insert(k, i); i
        };
        let mut nf = Vec::with_capacity(f.len() * 4);
        for t in &f {
            let a = mid(t[0], t[1], &mut p); let b = mid(t[1], t[2], &mut p); let c = mid(t[2], t[0], &mut p);
            nf.push([t[0], a, c]); nf.push([t[1], b, a]); nf.push([t[2], c, b]); nf.push([a, b, c]);
        }
        f = nf;
    }
    (p, f)
}

/// a lumpy blob: a displaced icosphere. disp(unit dir) -> radius factor, col(world p, unit dir) -> colour, wind(world p) -> weight
pub fn blob(m: &mut MeshB, sub: u32, c: V3, r: V3, mt: u8, disp: &dyn Fn(V3) -> f32, col: &dyn Fn(V3, V3) -> V3, wind: &dyn Fn(V3) -> f32) {
    let (p, f) = icosphere(sub);
    let v0 = m.v.len(); let i0 = m.i.len();
    for d in &p {
        let k = disp(*d);
        let w = add(c, [d[0] * r[0] * k, d[1] * r[1] * k, d[2] * r[2] * k]);
        m.vert(w, *d, col(w, *d), mt, wind(w));
    }
    for t in &f { m.tri(v0 as u32 + t[0], v0 as u32 + t[1], v0 as u32 + t[2]); }
    m.smooth(v0, i0);
}

/// a tube along a path: points with radii, `seg` sides; col(world p, t along) and wind(world p)
pub fn tube(m: &mut MeshB, path: &[(V3, f32)], seg: usize, mt: u8, cap: bool, col: &dyn Fn(V3, f32) -> V3, wind: &dyn Fn(V3) -> f32) {
    let n = path.len();
    let v0 = m.v.len() as u32;
    let mut prev_side = [1.0, 0.0, 0.0];
    for (k, (p, r)) in path.iter().enumerate() {
        let dir = if k + 1 < n { norm(sub(path[k + 1].0, *p)) } else { norm(sub(*p, path[k - 1].0)) };
        // a frame that turns smoothly along the path
        let mut side = norm(sub(prev_side, mul(dir, dot(prev_side, dir))));
        if len(cross(dir, side)) < 0.1 { side = norm(cross(dir, [0.0, 0.0, 1.0])); }
        prev_side = side;
        let up = cross(side, dir);
        for s in 0..=seg {
            let a = s as f32 / seg as f32 * TAU;
            let nrm = add(mul(side, a.cos()), mul(up, a.sin()));
            let w = add(*p, mul(nrm, *r));
            m.vert(w, nrm, col(w, k as f32 / (n - 1) as f32), mt, wind(w));
        }
    }
    let row = (seg + 1) as u32;
    for k in 0..(n - 1) as u32 { for s in 0..seg as u32 {
        let a = v0 + k * row + s; let b = a + 1; let c = a + row + 1; let d = a + row;
        m.quad(a, d, c, b);
    } }
    if cap {
        let (p, _) = path[n - 1];
        let ctr = m.vert(p, norm(sub(p, path[n - 2].0)), col(p, 1.0), mt, wind(p));
        let last = v0 + (n as u32 - 1) * row;
        for s in 0..seg as u32 { m.tri(last + s + 1, last + s, ctr); }
    }
}

fn green(rng: &mut Rng, base: V3, var: f32) -> V3 {
    let k = rng.r(1.0 - var, 1.0 + var); let y = rng.r(-var, var);
    [base[0] * k * (1.0 + y), base[1] * k, base[2] * k * (1.0 - y * 0.5)]
}

/// broadleaf tree: trunk with root flare, a few branches, a crown of leafy clumps
pub fn oak(m: &mut MeshB, rng: &mut Rng, big: f32) {
    let h = rng.r(3.0, 4.2) * big;
    let lean = [rng.r(-0.25, 0.25), 0.0, rng.r(-0.25, 0.25)];
    let mut path = vec![];
    for k in 0..9 {
        let t = k as f32 / 8.0;
        let y = -0.3 + t * (h + 0.3);
        let bend = (t * 2.5).sin() * 0.15;
        let p = [lean[0] * t * t + bend, y, lean[2] * t * t - bend * 0.5];
        let r = (0.3 - 0.13 * t) * big.sqrt() * (1.0 + 0.7 * sstep(0.35, 0.0, t + 0.05));
        path.push((p, r));
    }
    let bark = |p: V3, _t: f32| { let n = fbm3(p[0] * 3.0, p[1] * 1.2, p[2] * 3.0, 2, 7); let k = 0.75 + 0.5 * n; [0.16 * k, 0.11 * k, 0.07 * k] };
    let windw = move |p: V3| sat(p[1] / (h + 2.5)) * 0.9;
    tube(m, &path, 10, mat::BARK, false, &bark, &windw);
    let top = path[8].0;
    let crown_c = [top[0], h + 1.0 * big, top[2]];
    let nb = 8 + rng.i(5);
    let base_g = [[0.09, 0.26, 0.05], [0.13, 0.30, 0.06], [0.07, 0.22, 0.06], [0.15, 0.28, 0.04]][rng.i(4)];
    for k in 0..nb {
        let a = k as f32 / nb as f32 * TAU + rng.r(-0.3, 0.3);
        let rr = rng.r(0.9, 2.1) * big;
        let up = rng.r(-0.5, 1.1) * big;
        let c = [crown_c[0] + a.cos() * rr, crown_c[1] + up, crown_c[2] + a.sin() * rr];
        // branch from the trunk into the clump
        let from = lerp3(path[5].0, top, rng.f());
        let mid = [lerp3(from, c, 0.5)[0], lerp3(from, c, 0.5)[1] + 0.3, lerp3(from, c, 0.5)[2]];
        tube(m, &[(from, 0.11 * big), (mid, 0.08 * big), (lerp3(c, mid, 0.3), 0.05 * big)], 6, mat::BARK, false, &bark, &windw);
        let rad = rng.r(0.95, 1.4) * big;
        let col = green(rng, base_g, 0.2);
        let seed = rng.next_u32();
        let cc = crown_c;
        blob(m, 3, c, [rad, rad * 0.78, rad], mat::FOLIAGE,
            &|d| 0.8 + 0.3 * fbm3(d[0] * 2.2, d[1] * 2.2, d[2] * 2.2, 3, seed) + 0.14 * fbm3(d[0] * 7.0, d[1] * 7.0, d[2] * 7.0, 2, seed ^ 99),
            &|w, d| { let up = sat(0.55 + 0.45 * d[1]); let inner = sat(len(sub(w, cc)) / (2.6 * big)); let k = 0.45 + 0.55 * up * (0.5 + 0.5 * inner); mul(col, k) },
            &windw);
    }
    // one clump on top
    let rad = rng.r(1.3, 1.7) * big; let col = green(rng, base_g, 0.12); let seed = rng.next_u32();
    blob(m, 3, [crown_c[0], crown_c[1] + 0.9 * big, crown_c[2]], [rad, rad * 0.8, rad], mat::FOLIAGE,
        &|d| 0.8 + 0.3 * fbm3(d[0] * 2.2, d[1] * 2.2, d[2] * 2.2, 3, seed) + 0.14 * fbm3(d[0] * 7.0, d[1] * 7.0, d[2] * 7.0, 2, seed ^ 99),
        &|_, d| mul(col, 0.5 + 0.5 * sat(0.6 + 0.5 * d[1])), &windw);
}

/// conifer: tall trunk with stacked, jagged, drooping tiers
pub fn pine(m: &mut MeshB, rng: &mut Rng) {
    let h = rng.r(5.5, 8.0);
    let path: Vec<(V3, f32)> = (0..6).map(|k| { let t = k as f32 / 5.0; ([0.0, -0.3 + t * (h + 0.3), 0.0], 0.24 - 0.2 * t) }).collect();
    let bark = |p: V3, _t: f32| { let k = 0.7 + 0.5 * fbm3(p[0] * 4.0, p[1] * 2.0, p[2] * 4.0, 2, 3); [0.13 * k, 0.08 * k, 0.05 * k] };
    let windw = move |p: V3| sat(p[1] / h) * 0.6;
    tube(m, &path, 8, mat::BARK, false, &bark, &windw);
    let tiers = 9 + rng.i(4);
    let col0 = green(rng, [0.04, 0.14, 0.08], 0.15);
    for k in 0..tiers {
        let t = k as f32 / tiers as f32;
        // the lowest tier starts high enough that its drooping frond tips clear a grown blob walking under it
        let y0 = 1.6 + t * (h - 2.0);
        let r = mix(2.2, 0.35, t.powf(0.9)) * rng.r(0.9, 1.1);
        let th = mix(1.3, 0.8, t);
        let seg = 28; let v0 = m.v.len(); let i0 = m.i.len();
        let spikes = (rng.r(9.0, 13.0)).round(); let ph = rng.r(0.0, TAU);
        let tint = rng.r(0.85, 1.12);
        let c = mul(col0, tint);
        let tip = m.vert([0.0, y0 + th, 0.0], [0.0, 1.0, 0.0], mul(c, 1.25), mat::FOLIAGE, windw([0.0, y0 + th, 0.0]));
        let ring0 = m.v.len() as u32;
        for s in 0..=seg {
            let a = s as f32 / seg as f32 * TAU;
            // each frond pokes out and droops at its tip; a second, finer ripple breaks the edge
            let fr = (a * spikes * 0.5 + ph).sin().abs().powf(0.6);
            let j = 0.8 + 0.32 * fr + 0.06 * (a * spikes * 2.3 + ph * 1.7).sin();
            let p = [a.cos() * r * j, y0 - 0.12 - 0.35 * fr * (1.0 - t * 0.5), a.sin() * r * j];
            let mid = [a.cos() * r * 0.6 * j, y0 + th * 0.36 - 0.05 * fr, a.sin() * r * 0.6 * j];
            m.vert(mid, [a.cos(), 0.7, a.sin()], mul(c, 0.95 + 0.1 * fr), mat::FOLIAGE, windw(mid));
            m.vert(p, [a.cos(), 0.25, a.sin()], mul(c, 0.55 + 0.25 * fr), mat::FOLIAGE, windw(p));
        }
        for s in 0..seg as u32 {
            let a = ring0 + s * 2; let b = a + 2;
            m.tri(tip, b, a);
            m.quad(a, b, b + 1, a + 1);
        }
        // underside
        let under = m.vert([0.0, y0 - 0.02, 0.0], [0.0, -1.0, 0.0], mul(c, 0.3), mat::FOLIAGE, windw([0.0, y0, 0.0]));
        for s in 0..seg as u32 { let a = ring0 + s * 2 + 1; m.tri(under, a, a + 2); }
        m.smooth(v0, i0);
    }
    // a few bare twigs poking out low on the trunk
    for _ in 0..4 {
        let a = rng.r(0.0, TAU); let y = rng.r(1.2, 1.6);
        let from = [0.0, y, 0.0]; let to = [a.cos() * rng.r(0.4, 0.8), y + rng.r(-0.1, 0.2), a.sin() * rng.r(0.4, 0.8)];
        tube(m, &[(from, 0.035), (to, 0.012)], 4, mat::BARK, false, &bark, &windw);
    }
}

/// birch: slim white trunk with dark marks and a loose light crown
pub fn birch(m: &mut MeshB, rng: &mut Rng) {
    let h = rng.r(4.5, 6.0);
    let lean = rng.r(-0.4, 0.4); let lz = rng.r(-0.4, 0.4);
    let path: Vec<(V3, f32)> = (0..10).map(|k| { let t = k as f32 / 9.0; ([lean * t * t, -0.3 + t * (h + 0.3), lz * t * t], 0.13 - 0.07 * t) }).collect();
    let windw = move |p: V3| sat(p[1] / (h + 1.0)) * 0.9;
    let s = rng.next_u32();
    tube(m, &path, 8, mat::PLAIN, false, &move |p, _| {
        let mark = sstep(0.62, 0.7, vnoise2(p[1] * 7.0, (p[0] + p[2]) * 9.0, s));
        let base = [0.78, 0.76, 0.70];
        lerp3(base, [0.06, 0.05, 0.05], mark * 0.9)
    }, &windw);
    let n = 4 + rng.i(3);
    let col = green(rng, [0.20, 0.36, 0.08], 0.12);
    for k in 0..n {
        let t = k as f32 / n as f32;
        let a = t * TAU * 1.7 + rng.r(0.0, 1.0);
        let c = [lean + a.cos() * rng.r(0.3, 0.9), h * 0.62 + t * h * 0.42, lz + a.sin() * rng.r(0.3, 0.9)];
        let rr = rng.r(0.75, 1.1);
        let seed = rng.next_u32();
        blob(m, 3, c, [rr, rr * 1.15, rr], mat::FOLIAGE, &|d| 0.78 + 0.36 * fbm3(d[0] * 2.8, d[1] * 2.8, d[2] * 2.8, 3, seed) + 0.12 * fbm3(d[0] * 8.0, d[1] * 8.0, d[2] * 8.0, 2, seed ^ 51),
            &|_, d| mul(col, 0.5 + 0.5 * sat(0.6 + 0.5 * d[1])), &windw);
    }
}

/// round bush; with berries if `berries` is a colour
pub fn bush(m: &mut MeshB, rng: &mut Rng, berries: Option<V3>) {
    let n = 3 + rng.i(3);
    let col = green(rng, [0.08, 0.22, 0.05], 0.2);
    let mut clumps = vec![];
    for k in 0..n {
        let a = k as f32 / n as f32 * TAU + rng.r(0.0, 1.0);
        let r = rng.r(0.45, 0.75);
        let c = [a.cos() * rng.r(0.2, 0.55), r * 0.6, a.sin() * rng.r(0.2, 0.55)];
        clumps.push((c, r));
        let seed = rng.next_u32();
        blob(m, 2, c, [r, r * 0.85, r], mat::FOLIAGE, &|d| 0.8 + 0.4 * fbm3(d[0] * 3.0, d[1] * 3.0, d[2] * 3.0, 3, seed),
            &|_, d| mul(col, 0.42 + 0.58 * sat(0.55 + 0.5 * d[1])), &|p| sat(p[1] / 1.2) * 0.5);
    }
    if let Some(bc) = berries {
        for _ in 0..26 {
            let (c, r) = clumps[rng.i(clumps.len())];
            let d = norm([rng.r(-1.0, 1.0), rng.r(-0.2, 1.0), rng.r(-1.0, 1.0)]);
            let p = add(c, mul(d, r * 0.92));
            let br = rng.r(0.045, 0.065);
            blob(m, 1, p, [br, br, br], mat::GLOSS, &|_| 1.0, &|_, d| mul(bc, 0.7 + 0.3 * d[1].max(0.0)), &|q| sat(q[1] / 1.2) * 0.5);
        }
    }
}

/// a boulder: ridged, flattened, sunk into the ground
pub fn rock(m: &mut MeshB, rng: &mut Rng, flat: f32) {
    let seed = rng.next_u32();
    let base = [[0.30, 0.29, 0.27], [0.33, 0.30, 0.26], [0.26, 0.27, 0.28]][rng.i(3)];
    let sq = [rng.r(0.9, 1.25), rng.r(0.55, 0.8) * flat, rng.r(0.8, 1.1)];
    blob(m, 3, [0.0, 0.1, 0.0], sq, mat::ROCK,
        &|d| { let r = fbm3(d[0] * 1.6, d[1] * 1.6, d[2] * 1.6, 4, seed); let ridge = 1.0 - (2.0 * vnoise3(d[0] * 3.5, d[1] * 3.5, d[2] * 3.5, seed + 9) - 1.0).abs(); 0.72 + 0.45 * r + 0.08 * ridge },
        &|w, _| { let n = fbm3(w[0] * 3.0, w[1] * 3.0, w[2] * 3.0, 3, seed + 3); mul(base, 0.75 + 0.5 * n) }, &|_| 0.0);
}

/// flower kinds: 0 daisy, 1 buttercup, 2 bell, 3 cosmos
pub fn flower(m: &mut MeshB, rng: &mut Rng, kind: u32) {
    let h = rng.r(0.22, 0.38) * if kind == 2 { 1.2 } else { 1.0 };
    let bend = [rng.r(-0.05, 0.05), 0.0, rng.r(-0.05, 0.05)];
    let stem_c = [0.08, 0.2, 0.04];
    let path: Vec<(V3, f32)> = (0..4).map(|k| { let t = k as f32 / 3.0; ([bend[0] * t * t, t * h, bend[2] * t * t], 0.011) }).collect();
    let windw = move |p: V3| sat(p[1] / h);
    tube(m, &path, 4, mat::PLAIN, false, &|_, _| stem_c, &windw);
    // two leaves
    for s in [1.0f32, -1.0] {
        let y = h * rng.r(0.15, 0.4); let a = rng.r(0.0, TAU);
        let dir = [a.cos() * s, 0.0, a.sin() * s];
        let side = [-dir[2], 0.0, dir[0]];
        let b = m.vert([0.0, y, 0.0], [0.0, 1.0, 0.0], stem_c, mat::PLAIN, windw([0.0, y, 0.0]));
        let mid = [dir[0] * 0.05, y + 0.03, dir[2] * 0.05];
        let l = m.vert(add(mid, mul(side, 0.018)), [0.0, 1.0, 0.0], mul(stem_c, 1.2), mat::PLAIN, windw(mid));
        let r = m.vert(sub(mid, mul(side, 0.018)), [0.0, 1.0, 0.0], mul(stem_c, 1.2), mat::PLAIN, windw(mid));
        let tp = [dir[0] * 0.1, y + 0.02, dir[2] * 0.1];
        let t = m.vert(tp, [0.0, 1.0, 0.0], mul(stem_c, 1.3), mat::PLAIN, windw(tp));
        m.tri(b, l, t); m.tri(b, t, r);
    }
    let top = [bend[0], h, bend[2]];
    let (np, plen, pw, cup) = match kind { 0 => (11, 0.055, 0.012, 0.15), 1 => (5, 0.035, 0.022, 0.6), 2 => (6, 0.045, 0.02, 1.4), _ => (8, 0.06, 0.022, 0.1) };
    let petal_c = [1.0, 1.0, 1.0];
    for k in 0..np {
        let a = k as f32 / np as f32 * TAU + rng.r(-0.1, 0.1);
        let d = [a.cos(), 0.0, a.sin()]; let side = [-d[2], 0.0, d[0]];
        let lift = cup * plen;
        let base = add(top, mul(d, 0.008));
        let mid = add(add(top, mul(d, plen * 0.55)), [0.0, lift * 0.45, 0.0]);
        let tip = add(add(top, mul(d, plen)), [0.0, lift + if kind == 2 { -0.01 } else { 0.0 }, 0.0]);
        let nn = norm([-d[0] * cup * 0.5, 1.0, -d[2] * cup * 0.5]);
        let b = m.vert(base, nn, mul(petal_c, 0.8), mat::TINT, windw(base));
        let l = m.vert(add(mid, mul(side, pw)), nn, petal_c, mat::TINT, windw(mid));
        let r = m.vert(sub(mid, mul(side, pw)), nn, petal_c, mat::TINT, windw(mid));
        let t = m.vert(tip, nn, petal_c, mat::TINT, windw(tip));
        m.tri(b, l, t); m.tri(b, t, r);
    }
    if kind != 2 {
        let cc = if kind == 1 { [0.9, 0.55, 0.05] } else { [0.95, 0.62, 0.03] };
        let cr = if kind == 0 { 0.016 } else { 0.012 };
        blob(m, 1, add(top, [0.0, 0.006, 0.0]), [cr, cr * 0.6, cr], mat::PLAIN, &|_| 1.0, &|_, _| cc, &windw);
    }
}

pub fn mushroom(m: &mut MeshB, rng: &mut Rng, red: bool) {
    let h = rng.r(0.08, 0.17); let r = rng.r(0.06, 0.12) * if red { 1.0 } else { 0.8 };
    tube(m, &[([0.0, -0.02, 0.0], r * 0.32), ([0.0, h * 0.5, 0.0], r * 0.28), ([0.0, h, 0.0], r * 0.3)], 8, mat::PLAIN, false, &|_, _| [0.85, 0.82, 0.74], &|_| 0.0);
    let cap = if red { [0.62, 0.04, 0.02] } else { [0.36, 0.2, 0.09] };
    let seed = rng.next_u32();
    let v0 = m.v.len(); let i0 = m.i.len();
    let seg = 14; let rings = 5;
    let mut ids = vec![];
    for j in 0..=rings {
        let t = j as f32 / rings as f32; let a = t * PI * 0.5;
        for s in 0..=seg {
            let b = s as f32 / seg as f32 * TAU;
            let rr = r * a.cos() * if j == 0 { 1.05 } else { 1.0 };
            let p = [b.cos() * rr, h + r * 0.75 * a.sin() - if j == 0 { 0.015 } else { 0.0 }, b.sin() * rr];
            let dot_ = red && j > 0 && j < rings && hash3(j as i32, s as i32, 0, seed) > 0.72;
            let c = if dot_ { [0.92, 0.9, 0.85] } else { cap };
            ids.push(m.vert(p, [0.0, 1.0, 0.0], c, mat::GLOSS, 0.0));
        }
    }
    let row = seg + 1;
    for j in 0..rings { for s in 0..seg { let a = ids[j * row + s]; m.quad(a, ids[(j + 1) * row + s], ids[(j + 1) * row + s + 1], ids[j * row + s + 1]); } }
    // gills underneath
    let c = m.vert([0.0, h - 0.005, 0.0], [0.0, -1.0, 0.0], [0.7, 0.62, 0.5], mat::PLAIN, 0.0);
    for s in 0..seg { m.tri(ids[s], ids[s + 1], c); }
    m.smooth(v0, i0);
}

/// reed clump with a couple of cattails
pub fn reeds(m: &mut MeshB, rng: &mut Rng) {
    let n = 6 + rng.i(5);
    for _ in 0..n {
        let a = rng.r(0.0, TAU); let h = rng.r(0.7, 1.4);
        let lean = rng.r(0.05, 0.35); let w = rng.r(0.018, 0.03);
        let d = [a.cos(), 0.0, a.sin()]; let side = [-d[2], 0.0, d[0]];
        let off = [rng.r(-0.12, 0.12), 0.0, rng.r(-0.12, 0.12)];
        let col = [rng.r(0.12, 0.2), rng.r(0.26, 0.34), rng.r(0.06, 0.1)];
        let mut prev: Option<(u32, u32)> = None;
        for k in 0..=4 {
            let t = k as f32 / 4.0;
            let c = add(off, add(mul(d, lean * t * t * h), [0.0, t * h, 0.0]));
            let ww = w * (1.0 - t * 0.85);
            let nn = norm(add(d, [0.0, 0.3, 0.0]));
            let a1 = m.vert(add(c, mul(side, ww)), nn, mul(col, 0.6 + 0.5 * t), mat::PLAIN, t * 0.9);
            let b1 = m.vert(sub(c, mul(side, ww)), nn, mul(col, 0.6 + 0.5 * t), mat::PLAIN, t * 0.9);
            if let Some((a0, b0)) = prev { m.quad(a0, b0, b1, a1); }
            prev = Some((a1, b1));
        }
    }
    for _ in 0..(1 + rng.i(3)) {
        let h = rng.r(1.0, 1.5); let o = [rng.r(-0.1, 0.1), 0.0, rng.r(-0.1, 0.1)];
        tube(m, &[(o, 0.008), (add(o, [0.0, h, 0.0]), 0.007)], 4, mat::PLAIN, false, &|_, _| [0.16, 0.24, 0.08], &move |p| sat(p[1] / h) * 0.8);
        tube(m, &[(add(o, [0.0, h - 0.25, 0.0]), 0.025), (add(o, [0.0, h - 0.13, 0.0]), 0.03), (add(o, [0.0, h - 0.02, 0.0]), 0.025)], 6, mat::PLAIN, true, &|_, _| [0.2, 0.1, 0.04], &move |p| sat(p[1] / h) * 0.8);
    }
}

/// lily pad (notched disc); with a water lily if `bloom`
pub fn lily(m: &mut MeshB, rng: &mut Rng, bloom: bool) {
    let r = rng.r(0.22, 0.38); let seg = 18; let notch = 0.45;
    let c = m.vert([0.0, 0.012, 0.0], [0.0, 1.0, 0.0], [0.1, 0.25, 0.06], mat::PAD, 0.0);
    let mut ring = vec![];
    for s in 0..=seg {
        let a = notch * 0.5 + s as f32 / seg as f32 * (TAU - notch);
        let vein = if s % 3 == 0 { 0.8 } else { 1.0 };
        ring.push(m.vert([a.cos() * r, 0.02, a.sin() * r], [0.0, 1.0, 0.0], mul([0.12, 0.3, 0.07], vein), mat::PAD, 0.0));
    }
    for s in 0..seg { m.tri(c, ring[s + 1], ring[s]); }
    if bloom {
        let pc = [[0.95, 0.6, 0.72], [0.98, 0.95, 0.92]][rng.i(2)];
        for layer in 0..2 {
            let np = 8; let len_ = 0.09 - layer as f32 * 0.025; let up = 0.04 + layer as f32 * 0.03;
            for k in 0..np {
                let a = (k as f32 + 0.5 * layer as f32) / np as f32 * TAU;
                let d = [a.cos(), 0.0, a.sin()]; let side = [-d[2], 0.0, d[0]];
                let b = m.vert([0.0, 0.03, 0.0], [0.0, 1.0, 0.0], mul(pc, 0.8), mat::PLAIN, 0.0);
                let mid = add(mul(d, len_ * 0.55), [0.0, 0.03 + up * 0.5, 0.0]);
                let l = m.vert(add(mid, mul(side, 0.022)), [0.0, 1.0, 0.0], pc, mat::PLAIN, 0.0);
                let rr = m.vert(sub(mid, mul(side, 0.022)), [0.0, 1.0, 0.0], pc, mat::PLAIN, 0.0);
                let t = m.vert(add(mul(d, len_), [0.0, 0.03 + up, 0.0]), [0.0, 1.0, 0.0], pc, mat::PLAIN, 0.0);
                m.tri(b, l, t); m.tri(b, t, rr);
            }
        }
        blob(m, 1, [0.0, 0.045, 0.0], [0.018, 0.012, 0.018], mat::PLAIN, &|_| 1.0, &|_, _| [0.95, 0.7, 0.1], &|_| 0.0);
    }
}

pub fn log(m: &mut MeshB, rng: &mut Rng) {
    let l = rng.r(2.2, 3.4); let r = rng.r(0.22, 0.32);
    let path: Vec<(V3, f32)> = (0..6).map(|k| { let t = k as f32 / 5.0; ([-l * 0.5 + t * l, r * 0.8 + (t * 3.0).sin() * 0.04, (t * 2.0).sin() * 0.1], r * (1.0 - 0.15 * t)) }).collect();
    let seed = rng.next_u32();
    let v0 = m.v.len() as u32;
    tube(m, &path, 12, mat::BARK, true, &move |p, _| {
        let moss = sstep(0.5, 0.65, fbm3(p[0] * 2.0, p[1] * 3.0, p[2] * 2.0, 3, seed)) * sstep(r * 0.6, r * 1.4, p[1]);
        lerp3([0.15, 0.1, 0.06], [0.12, 0.25, 0.05], moss)
    }, &|_| 0.0);
    // the first cap: cut wood
    let p0 = path[0].0; let c = m.vert(p0, [-1.0, 0.0, 0.0], [0.45, 0.32, 0.18], mat::PLAIN, 0.0);
    for s in 0..12u32 { m.tri(c, v0 + s, v0 + s + 1); }
}

pub fn fern(m: &mut MeshB, rng: &mut Rng) {
    let n = 7 + rng.i(4);
    let col = green(rng, [0.07, 0.24, 0.05], 0.15);
    for k in 0..n {
        let a = k as f32 / n as f32 * TAU + rng.r(-0.2, 0.2);
        let d = [a.cos(), 0.0, a.sin()]; let side = [-d[2], 0.0, d[0]];
        let l = rng.r(0.45, 0.75);
        let mut prev: Option<(u32, u32, u32)> = None;
        for j in 0..=8 {
            let t = j as f32 / 8.0;
            let c = add(mul(d, t * l), [0.0, (t * PI).sin() * l * 0.45 + 0.02 - t * t * 0.15, 0.0]);
            let w = (0.09 * (1.0 - t) + 0.01) * (0.7 + 0.3 * (t * 20.0).sin().abs());
            let nn = norm([-d[0] * 0.3, 1.0, -d[2] * 0.3]);
            let cc = mul(col, 0.65 + 0.5 * t);
            let a1 = m.vert(add(c, mul(side, w)), nn, cc, mat::FOLIAGE, t * 0.7);
            let m1 = m.vert(add(c, [0.0, 0.015, 0.0]), nn, mul(cc, 1.1), mat::FOLIAGE, t * 0.7);
            let b1 = m.vert(sub(c, mul(side, w)), nn, cc, mat::FOLIAGE, t * 0.7);
            if let Some((a0, m0, b0)) = prev { m.quad(a0, m0, m1, a1); m.quad(m0, b0, b1, m1); }
            prev = Some((a1, m1, b1));
        }
    }
}

/// Bubble's bed: a ring of woven twigs around a mossy hollow
pub fn nest(m: &mut MeshB, rng: &mut Rng) {
    let seed = rng.next_u32();
    let (big_r, tube_r) = (0.78, 0.24);
    let (segu, segv) = (36usize, 10usize);
    let v0 = m.v.len(); let i0 = m.i.len();
    for u in 0..=segu { for v in 0..=segv {
        let a = u as f32 / segu as f32 * TAU; let b = v as f32 / segv as f32 * TAU;
        let wob = 1.0 + 0.25 * (fbm3(a.cos() * 3.0, a.sin() * 3.0, b, 3, seed) - 0.5);
        let rr = big_r + tube_r * wob * b.cos();
        let p = [a.cos() * rr, 0.16 + tube_r * 0.75 * wob * b.sin(), a.sin() * rr];
        let streak = vnoise2(a * 30.0 + b * 3.0, b * 2.0, seed);
        let c = lerp3([0.08, 0.05, 0.028], [0.22, 0.15, 0.08], streak);
        m.vert(p, [0.0, 1.0, 0.0], c, mat::PLAIN, 0.0);
    } }
    let row = (segv + 1) as u32;
    for u in 0..segu as u32 { for v in 0..segv as u32 { let a = v0 as u32 + u * row + v; m.quad(a, a + 1, a + row + 1, a + row); } }
    m.smooth(v0, i0);
    // woven twigs wrapped over the ring, each crossing the rim at its own angle
    let mut tr = Rng::new(seed as u64 ^ 0x7155);
    for _ in 0..56 {
        let a0 = tr.r(0.0, TAU); let span = tr.r(0.5, 1.1);
        let b0 = tr.r(0.0, TAU); let turns = tr.r(-1.2, 1.2);
        let thick = tr.r(0.012, 0.022);
        let tone = tr.r(0.0, 1.0);
        let col = lerp3([0.11, 0.07, 0.035], [0.34, 0.25, 0.14], tone);
        let pts: Vec<(V3, f32)> = (0..=6).map(|k| {
            let t = k as f32 / 6.0;
            let a = a0 + span * t; let b = b0 + turns * t;
            let rr = big_r + (tube_r + thick * 0.6) * b.cos();
            ([a.cos() * rr, 0.16 + (tube_r * 0.75 + thick * 0.6) * b.sin().max(-0.4), a.sin() * rr], thick * (1.0 - 0.4 * t))
        }).collect();
        tube(m, &pts, 4, mat::PLAIN, false, &|_, _| col, &|_| 0.0);
    }
    // moss bed
    let v1 = m.v.len(); let i1 = m.i.len();
    let c = m.vert([0.0, 0.1, 0.0], [0.0, 1.0, 0.0], [0.1, 0.24, 0.06], mat::FOLIAGE, 0.0);
    let ring: Vec<u32> = (0..=24).map(|s| { let a = s as f32 / 24.0 * TAU; m.vert([a.cos() * 0.72, 0.16, a.sin() * 0.72], [0.0, 1.0, 0.0], [0.08, 0.2, 0.05], mat::FOLIAGE, 0.0) }).collect();
    for s in 0..24 { m.tri(c, ring[s + 1], ring[s]); }
    m.smooth(v1, i1);
}

/// Bubble's cave: a small mossy dome of rock with an arched doorway (local +z) framed by boulders, over a moss bed.
/// Sizes match the walls in world.rs (CAVE_RI, CAVE_RO, CAVE_DH, CAVE_DOOR_H).
pub fn cave(m: &mut MeshB, rng: &mut Rng) {
    use crate::world::{CAVE_DH, CAVE_DOOR_H, CAVE_RI, CAVE_RO};
    let seed = rng.next_u32();
    let base = [0.31, 0.29, 0.26];
    let moss = [0.14, 0.26, 0.08];
    // the doorway: an arch, as high as CAVE_DOOR_H in the middle, down to the ground at the posts
    let arch = |a: f32| { let k = a / CAVE_DH; if k.abs() >= 1.0 { 0.0 } else { CAVE_DOOR_H * (1.0 - k * k).sqrt() } };
    let (segu, segv) = (56usize, 14usize);
    // two shells: the outside (rough, mossy on top) and the inside (smoother, darker)
    for (rr, hh, inside) in [(CAVE_RO, 1.35f32, false), (CAVE_RI, 1.12, true)] {
        let v0 = m.v.len(); let i0 = m.i.len();
        let pos = |u: usize, v: usize| -> V3 {
            let a = u as f32 / segu as f32 * TAU - PI; let b = v as f32 / segv as f32 * (PI * 0.5);
            let n = fbm3(a.cos() * 2.2, a.sin() * 2.2, b * 2.0, 4, seed + if inside { 7 } else { 0 }) - 0.5;
            // the base flares a little into the ground; the top is a lumpy dome
            let k = 1.0 + if inside { 0.06 } else { 0.14 } * n * (b.cos() * 0.6 + 0.4);
            let flare = if inside { 1.0 } else { 1.0 + 0.08 * (1.0 - b / (PI * 0.5)).powi(3) };
            [a.sin() * b.cos() * rr * k * flare, b.sin() * hh * k - 0.06, a.cos() * b.cos() * rr * k * flare]
        };
        for u in 0..=segu { for v in 0..=segv {
            let p = pos(u, v);
            let up = sat((p[1] / hh - 0.45) * 2.5);
            let n = fbm3(p[0] * 3.0, p[1] * 3.0, p[2] * 3.0, 3, seed + 3);
            let c = if inside { mul(base, 0.42 + 0.25 * n) } else { lerp3(mul(base, 0.75 + 0.5 * n), mul(moss, 0.8 + 0.5 * n), up * sstep(0.45, 0.6, n)) };
            m.vert(p, [0.0, 1.0, 0.0], c, mat::ROCK, 0.0);
        } }
        let row = (segv + 1) as u32;
        for u in 0..segu { for v in 0..segv {
            // leave the doorway open
            let a = (u as f32 + 0.5) / segu as f32 * TAU - PI;
            let pc = pos(u, v); let pt = pos(u, v + 1);
            if a.abs() < CAVE_DH && (pc[1] + pt[1]) * 0.5 < arch(a) + 0.05 { continue; }
            let q = v0 as u32 + u as u32 * row + v as u32;
            // normals out of the rock: outward on the outside shell, inward on the inside one
            if inside { m.quad(q, q + 1, q + row + 1, q + row); } else { m.quad(q, q + row, q + row + 1, q + 1); }
        } }
        m.smooth(v0, i0);
    }
    // boulders framing the doorway (they also cover the cut edge of the two shells)
    let rm = (CAVE_RI + CAVE_RO) * 0.5;
    let mut br = Rng::new(seed as u64 ^ 0xCA7E);
    for t in 0..=10 {
        let a = -CAVE_DH * 1.06 + t as f32 / 10.0 * CAVE_DH * 2.12;
        let k = a / (CAVE_DH * 1.06);
        let y = CAVE_DOOR_H * 1.04 * (1.0 - k * k).max(0.0).sqrt();
        let big = if t == 0 || t == 10 { 1.35 } else { 1.0 };
        let c = [a.sin() * rm, y + if big > 1.0 { 0.12 } else { 0.0 }, a.cos() * rm];
        let rad = [br.r(0.17, 0.23) * big, br.r(0.14, 0.2) * big, br.r(0.17, 0.24) * big];
        let s2 = br.next_u32();
        let tone = br.r(0.8, 1.1);
        blob(m, 2, c, rad, mat::ROCK, &|d| 0.85 + 0.3 * fbm3(d[0] * 2.0, d[1] * 2.0, d[2] * 2.0, 3, s2),
            &|w, d| { let n = fbm3(w[0] * 4.0, w[1] * 4.0, w[2] * 4.0, 3, s2 + 1); if d[1] > 0.55 && n > 0.5 { mul(moss, 0.9 + 0.4 * n) } else { mul(base, tone * (0.7 + 0.5 * n)) } }, &|_| 0.0);
    }
    // the moss bed inside
    let v1 = m.v.len(); let i1 = m.i.len();
    let c = m.vert([0.0, 0.11, 0.0], [0.0, 1.0, 0.0], [0.1, 0.24, 0.06], mat::FOLIAGE, 0.0);
    let ring: Vec<u32> = (0..=24).map(|s| { let a = s as f32 / 24.0 * TAU; m.vert([a.cos() * 0.72, 0.17, a.sin() * 0.72], [0.0, 1.0, 0.0], [0.08, 0.2, 0.05], mat::FOLIAGE, 0.0) }).collect();
    for s in 0..24 { m.tri(c, ring[s + 1], ring[s]); }
    let rim: Vec<u32> = (0..=24).map(|s| { let a = s as f32 / 24.0 * TAU; m.vert([a.cos() * 0.84, 0.06, a.sin() * 0.84], [0.0, 1.0, 0.0], [0.07, 0.16, 0.04], mat::FOLIAGE, 0.0) }).collect();
    for s in 0..24 { m.quad(ring[s], ring[s + 1], rim[s + 1], rim[s]); }
    m.smooth(v1, i1);
}

/// a berry: 0 a ripe red one, 1 a shiny golden one, 2 a sour green-purple one with pale speckles
pub fn berry(m: &mut MeshB, variant: u32) {
    let (lo, hi): (V3, V3) = match variant { 1 => ([0.7, 0.32, 0.0], [1.0, 0.72, 0.04]), 2 => ([0.14, 0.02, 0.2], [0.36, 0.08, 0.42]), _ => ([0.45, 0.02, 0.1], [0.85, 0.08, 0.18]) };
    let speck = variant == 2;
    blob(m, 2, [0.0, 0.1, 0.0], [0.1, 0.095, 0.1], mat::GLOSS, &|d| 1.0 - 0.08 * d[1].max(0.0).powi(4) - if speck { 0.04 * ((d[0] * 23.0).sin() * (d[2] * 19.0).sin()).max(0.0) } else { 0.0 },
        &|_, d| { let c = lerp3(lo, hi, 0.5 + 0.5 * d[1]); if speck && ((d[0] * 31.0).sin() * (d[1] * 27.0).sin() * (d[2] * 29.0).sin()) > 0.35 { [0.35, 0.7, 0.1] } else { c } }, &|_| 0.0);
    let leaf = if variant == 2 { [0.25, 0.22, 0.08] } else { [0.15, 0.4, 0.07] };
    let s = m.vert([0.0, 0.19, 0.0], [0.0, 1.0, 0.0], [0.1, 0.3, 0.05], mat::PLAIN, 0.0);
    let a = m.vert([0.07, 0.22, 0.02], [0.0, 1.0, 0.0], leaf, mat::PLAIN, 0.0);
    let b = m.vert([0.04, 0.2, -0.04], [0.0, 1.0, 0.0], leaf, mat::PLAIN, 0.0);
    m.tri(s, a, b); m.tri(s, b, a);
    let c = m.vert([-0.06, 0.21, 0.03], [0.0, 1.0, 0.0], leaf, mat::PLAIN, 0.0);
    m.tri(s, c, a); m.tri(s, a, c);
}

pub fn ball(m: &mut MeshB) {
    blob(m, 3, [0.0, 0.0, 0.0], [0.17, 0.17, 0.17], mat::BALL, &|_| 1.0, &|_, _| [1.0, 1.0, 1.0], &|_| 0.0);
}

/// cozy campfire: stone ring, crossed firewood logs, glowing warm flames
pub fn campfire(m: &mut MeshB, rng: &mut Rng) {
    let wood = [0.16, 0.09, 0.05];
    for k in 0..9 {
        let a = k as f32 / 9.0 * TAU + rng.r(-0.1, 0.1);
        let r = rng.r(0.55, 0.65);
        let sr = rng.r(0.11, 0.17);
        let seed = rng.next_u32();
        blob(m, 1, [a.cos() * r, sr * 0.45, a.sin() * r], [sr * 1.15, sr * 0.72, sr], mat::ROCK,
            &|d| 0.85 + 0.25 * fbm3(d[0] * 2.0, d[1] * 2.0, d[2] * 2.0, 2, seed),
            &|_, _| [0.32, 0.30, 0.28], &|_| 0.0);
    }
    for k in 0..4 {
        let a = k as f32 / 4.0 * TAU + 0.35;
        let p0 = [a.cos() * 0.44, 0.07, a.sin() * 0.44];
        let p1 = [-a.cos() * 0.16, 0.22, -a.sin() * 0.16];
        tube(m, &[(p0, 0.065), (p1, 0.055)], 6, mat::BARK, true, &|_, _| wood, &|_| 0.0);
    }
    blob(m, 1, [0.0, 0.1, 0.0], [0.28, 0.08, 0.28], mat::EMISSIVE, &|_| 1.0, &|_, _| [1.0, 0.32, 0.06], &|_| 0.0);
    blob(m, 2, [0.0, 0.36, 0.0], [0.18, 0.32, 0.18], mat::EMISSIVE,
        &|d| 1.0 - 0.55 * d[1].max(0.0),
        &|_, d| lerp3([1.0, 0.38, 0.05], [1.0, 0.92, 0.35], sat(d[1] * 0.6 + 0.4)),
        &|p| sat(p[1] * 1.4) * 0.45);
    for k in 0..3 {
        let a = k as f32 / 3.0 * TAU + 0.5;
        blob(m, 1, [a.cos() * 0.12, 0.26, a.sin() * 0.12], [0.1, 0.2, 0.1], mat::EMISSIVE,
            &|d| 1.0 - 0.5 * d[1].max(0.0), &|_, _| [1.0, 0.62, 0.12], &|p| sat(p[1] * 1.5) * 0.5);
    }
}

/// cozy garden lantern post with a warm glowing amber globe
pub fn lantern(m: &mut MeshB, _rng: &mut Rng) {
    let wood = [0.22, 0.14, 0.08];
    let iron = [0.14, 0.13, 0.15];
    let path = [
        ([0.0, -0.05, 0.0], 0.055),
        ([0.0, 0.85, 0.0], 0.045),
        ([0.03, 1.32, 0.0], 0.038),
        ([0.16, 1.46, 0.0], 0.03),
        ([0.32, 1.42, 0.0], 0.025),
    ];
    tube(m, &path, 7, mat::BARK, true, &|_, _| wood, &|_| 0.0);
    tube(m, &[([0.32, 1.42, 0.0], 0.012), ([0.32, 1.24, 0.0], 0.012)], 5, mat::PLAIN, false, &|_, _| iron, &|_| 0.0);
    blob(m, 1, [0.32, 1.22, 0.0], [0.13, 0.05, 0.13], mat::PLAIN, &|d| 1.0 - 0.4 * d[1].max(0.0), &|_, _| iron, &|_| 0.0);
    blob(m, 2, [0.32, 1.08, 0.0], [0.095, 0.12, 0.095], mat::EMISSIVE, &|_| 1.0, &|_, d| lerp3([1.0, 0.64, 0.18], [1.0, 0.94, 0.65], sat(d[1] * 0.5 + 0.5)), &|_| 0.0);
    blob(m, 1, [0.32, 0.95, 0.0], [0.08, 0.03, 0.08], mat::PLAIN, &|_| 1.0, &|_, _| iron, &|_| 0.0);
}

/// weathered wooden pond dock with pilings and planks
pub fn dock(m: &mut MeshB, rng: &mut Rng) {
    let plank_col = [0.34, 0.23, 0.14];
    let post_col = [0.22, 0.14, 0.08];
    let mut add_box = |c: V3, h: V3, col: V3, mt: u8| {
        let cs = [
            [c[0]-h[0], c[1]-h[1], c[2]-h[2]], [c[0]+h[0], c[1]-h[1], c[2]-h[2]],
            [c[0]+h[0], c[1]+h[1], c[2]-h[2]], [c[0]-h[0], c[1]+h[1], c[2]-h[2]],
            [c[0]-h[0], c[1]-h[1], c[2]+h[2]], [c[0]+h[0], c[1]-h[1], c[2]+h[2]],
            [c[0]+h[0], c[1]+h[1], c[2]+h[2]], [c[0]-h[0], c[1]+h[1], c[2]+h[2]],
        ];
        let faces: [([usize; 4], V3); 6] = [
            ([3, 2, 6, 7], [0.0, 1.0, 0.0]), ([0, 4, 5, 1], [0.0, -1.0, 0.0]),
            ([4, 7, 6, 5], [0.0, 0.0, 1.0]), ([0, 1, 2, 3], [0.0, 0.0, -1.0]),
            ([1, 5, 6, 2], [1.0, 0.0, 0.0]), ([0, 3, 7, 4], [-1.0, 0.0, 0.0]),
        ];
        for (f, n) in faces {
            let v0 = m.vert(cs[f[0]], n, col, mt, 0.0);
            let v1 = m.vert(cs[f[1]], n, col, mt, 0.0);
            let v2 = m.vert(cs[f[2]], n, col, mt, 0.0);
            let v3 = m.vert(cs[f[3]], n, col, mt, 0.0);
            m.quad(v0, v1, v2, v3);
        }
    };
    for sx in [-0.58f32, 0.58] {
        add_box([sx, 0.16, 1.3], [0.06, 0.05, 1.3], post_col, mat::BARK);
    }
    for k in 0..10 {
        let z = 0.14 + k as f32 * 0.255;
        let kcol = mul(plank_col, rng.r(0.86, 1.12));
        add_box([0.0, 0.23, z], [0.78, 0.035, 0.105], kcol, mat::BARK);
    }
    for &(px, pz, top) in &[(-0.66, 0.35, 0.34), (0.66, 0.35, 0.34), (-0.66, 2.35, 0.72), (0.66, 2.35, 0.72)] {
        tube(m, &[([px, -0.9, pz], 0.09), ([px, top, pz], 0.085)], 7, mat::BARK, true, &|_, _| post_col, &|_| 0.0);
    }
    blob(m, 1, [-0.66, 0.80, 2.35], [0.07, 0.085, 0.07], mat::EMISSIVE, &|_| 1.0, &|_, _| [1.0, 0.78, 0.32], &|_| 0.0);
}

/// whimsical pastel flower archway
pub fn arch(m: &mut MeshB, rng: &mut Rng) {
    let wood = [0.24, 0.16, 0.09];
    let mut path = vec![];
    for k in 0..=16 {
        let t = k as f32 / 16.0;
        let a = t * PI;
        let x = a.cos() * 1.35;
        let y = if t < 0.18 || t > 0.82 {
            let s = if t < 0.5 { t / 0.18 } else { (1.0 - t) / 0.18 };
            -0.1 + s * 1.15
        } else {
            1.05 + a.sin() * 1.2
        };
        let x = if t < 0.18 { 1.35 } else if t > 0.82 { -1.35 } else { x };
        path.push(([x, y, 0.0], 0.10));
    }
    tube(m, &path, 8, mat::BARK, false, &|_, _| wood, &|_| 0.0);
    let blossoms = [[1.0, 0.62, 0.76], [1.0, 0.88, 0.92], [0.98, 0.82, 0.42], [0.76, 0.68, 1.0]];
    for k in 2..15 {
        let p = path[k].0;
        let seed = rng.next_u32();
        blob(m, 2, add(p, [rng.r(-0.1, 0.1), rng.r(-0.08, 0.12), rng.r(-0.14, 0.14)]), [0.28, 0.24, 0.28], mat::FOLIAGE,
            &|d| 0.82 + 0.28 * fbm3(d[0] * 3.0, d[1] * 3.0, d[2] * 3.0, 2, seed),
            &|_, _| [0.13, 0.34, 0.09], &|q| sat(q[1] / 2.4) * 0.4);
        for _ in 0..3 {
            let bc = blossoms[rng.i(blossoms.len())];
            let fp = add(p, [rng.r(-0.24, 0.24), rng.r(-0.18, 0.22), rng.r(-0.22, 0.22)]);
            blob(m, 1, fp, [0.085, 0.075, 0.085], mat::GLOSS, &|_| 1.0, &|_, _| bc, &|q| sat(q[1] / 2.4) * 0.45);
        }
    }
}

/// cozy starry leaf canopy & fairy lights over Bubble's nest
pub fn canopy(m: &mut MeshB, rng: &mut Rng) {
    let wood = [0.26, 0.17, 0.10];
    let posts = [[-0.92, -0.92], [0.92, -0.92], [0.92, 0.92], [-0.92, 0.92]];
    for [px, pz] in posts {
        tube(m, &[([px, -0.1, pz], 0.055), ([px * 0.92, 1.38, pz * 0.92], 0.042)], 6, mat::BARK, true, &|_, _| wood, &|_| 0.0);
    }
    let seed = rng.next_u32();
    blob(m, 2, [0.0, 1.48, 0.0], [1.28, 0.36, 1.28], mat::FOLIAGE,
        &|d| if d[1] < -0.1 { 0.8 } else { 0.9 + 0.18 * fbm3(d[0] * 2.5, d[1] * 2.5, d[2] * 2.5, 2, seed) },
        &|_, d| lerp3([0.14, 0.34, 0.10], [0.24, 0.44, 0.14], sat(d[1] * 0.5 + 0.5)),
        &|p| sat((p[1] - 1.1) * 0.5) * 0.35);
    for k in 0..8 {
        let a = k as f32 / 8.0 * TAU + 0.2;
        let r = 1.02;
        let col = if k % 2 == 0 { [1.0, 0.84, 0.42] } else { [1.0, 0.65, 0.82] };
        blob(m, 1, [a.cos() * r, 1.26 - (k % 2) as f32 * 0.06, a.sin() * r], [0.055, 0.065, 0.055], mat::EMISSIVE, &|_| 1.0, &|_, _| col, &|_| 0.15);
    }
}

/// shimmering meadow wind chimes / music stand
pub fn chimes(m: &mut MeshB, _rng: &mut Rng) {
    let wood = [0.30, 0.20, 0.11];
    let gold = [1.0, 0.80, 0.28];
    tube(m, &[([-0.55, -0.05, 0.0], 0.045), ([-0.48, 1.42, 0.0], 0.036)], 6, mat::BARK, true, &|_, _| wood, &|_| 0.0);
    tube(m, &[([0.55, -0.05, 0.0], 0.045), ([0.48, 1.42, 0.0], 0.036)], 6, mat::BARK, true, &|_, _| wood, &|_| 0.0);
    tube(m, &[([-0.58, 1.38, 0.0], 0.04), ([0.58, 1.38, 0.0], 0.04)], 6, mat::BARK, true, &|_, _| wood, &|_| 0.0);
    for k in 0..5 {
        let x = (k as f32 - 2.0) * 0.18;
        let len_ = 0.42 + (2.0 - (k as f32 - 2.0).abs()) * 0.14;
        tube(m, &[([x, 1.32, 0.0], 0.022), ([x, 1.32 - len_, 0.0], 0.022)], 7, mat::GLOSS, true, &|_, _| gold, &|p| sat((1.35 - p[1]) * 1.1) * 0.4);
    }
    blob(m, 1, [0.0, 0.56, 0.0], [0.06, 0.09, 0.06], mat::EMISSIVE, &|_| 1.0, &|_, _| [0.65, 0.92, 1.0], &|_| 0.45);
}

/// island forageables & buried treasures:
/// 0 pearly seashell, 1 glowing mushroom, 2 star clover blossom, 3 golden acorn, 4 buried treasure mound
pub fn forage(m: &mut MeshB, rng: &mut Rng, kind: u32) {
    match kind {
        0 => {
            blob(m, 2, [0.0, 0.09, 0.0], [0.16, 0.09, 0.14], mat::GLOSS,
                &|d| 0.85 + 0.15 * (d[0].atan2(d[2]) * 7.0).sin().abs(),
                &|_, d| lerp3([0.98, 0.72, 0.78], [1.0, 0.96, 0.92], sat(d[1] * 0.5 + 0.5)), &|_| 0.0);
            blob(m, 1, [0.0, 0.16, 0.02], [0.045, 0.045, 0.045], mat::EMISSIVE, &|_| 1.0, &|_, _| [1.0, 0.95, 0.85], &|_| 0.0);
        }
        1 => {
            tube(m, &[([0.0, -0.02, 0.0], 0.04), ([0.0, 0.16, 0.0], 0.032)], 7, mat::PLAIN, false, &|_, _| [0.85, 0.95, 0.92], &|_| 0.0);
            blob(m, 2, [0.0, 0.19, 0.0], [0.15, 0.09, 0.15], mat::EMISSIVE,
                &|d| if d[1] < -0.15 { 0.65 } else { 1.0 },
                &|_, d| lerp3([0.16, 0.78, 0.82], [0.65, 1.0, 0.88], sat(d[1] * 0.5 + 0.5)), &|_| 0.0);
        }
        2 => {
            for k in 0..4 {
                let a = k as f32 / 4.0 * TAU + 0.4;
                blob(m, 1, [a.cos() * 0.1, 0.07, a.sin() * 0.1], [0.085, 0.03, 0.085], mat::GLOSS, &|_| 1.0, &|_, _| [0.22, 0.78, 0.34], &|_| 0.15);
            }
            blob(m, 1, [0.0, 0.13, 0.0], [0.065, 0.065, 0.065], mat::EMISSIVE, &|_| 1.0, &|_, _| [1.0, 0.88, 0.35], &|_| 0.2);
        }
        3 => {
            blob(m, 2, [0.0, 0.11, 0.0], [0.10, 0.12, 0.10], mat::GLOSS, &|_| 1.0, &|_, _| [0.95, 0.72, 0.18], &|_| 0.0);
            blob(m, 2, [0.0, 0.18, 0.0], [0.12, 0.065, 0.12], mat::BARK, &|_| 1.0, &|_, _| [0.32, 0.20, 0.09], &|_| 0.0);
            blob(m, 1, [0.0, 0.25, 0.0], [0.025, 0.04, 0.025], mat::EMISSIVE, &|_| 1.0, &|_, _| [1.0, 0.9, 0.4], &|_| 0.0);
        }
        _ => {
            let seed = rng.next_u32();
            blob(m, 2, [0.0, 0.04, 0.0], [0.34, 0.13, 0.34], mat::PLAIN,
                &|d| 0.88 + 0.2 * fbm3(d[0] * 3.0, d[1] * 3.0, d[2] * 3.0, 2, seed),
                &|_, _| [0.34, 0.23, 0.14], &|_| 0.0);
            blob(m, 1, [0.04, 0.15, 0.02], [0.09, 0.07, 0.09], mat::EMISSIVE, &|_| 1.0, &|_, _| [1.0, 0.82, 0.25], &|_| 0.0);
        }
    }
}

/// cute red-and-white pond fishing bobber
pub fn bobber(m: &mut MeshB) {
    blob(m, 2, [0.0, 0.0, 0.0], [0.10, 0.10, 0.10], mat::GLOSS, &|_| 1.0,
        &|_, d| if d[1] > 0.0 { [0.95, 0.22, 0.26] } else { [0.98, 0.96, 0.92] }, &|_| 0.0);
    tube(m, &[([0.0, 0.08, 0.0], 0.016), ([0.0, 0.24, 0.0], 0.012)], 6, mat::PLAIN, true, &|_, _| [0.98, 0.95, 0.9], &|_| 0.0);
    blob(m, 1, [0.0, 0.25, 0.0], [0.032, 0.032, 0.032], mat::EMISSIVE, &|_| 1.0, &|_, _| [1.0, 0.86, 0.28], &|_| 0.0);
}
