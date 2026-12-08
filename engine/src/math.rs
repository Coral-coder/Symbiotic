//! Small vector, matrix, random and noise helpers. Everything is f32 and column-major (like WGSL).
#![allow(dead_code)]

pub const PI: f32 = std::f32::consts::PI;
pub const TAU: f32 = PI * 2.0;

pub type V3 = [f32; 3];
pub type V4 = [f32; 4];
pub type M4 = [f32; 16];
pub type Q = [f32; 4];

pub fn v3(x: f32, y: f32, z: f32) -> V3 { [x, y, z] }
pub fn add(a: V3, b: V3) -> V3 { [a[0] + b[0], a[1] + b[1], a[2] + b[2]] }
pub fn sub(a: V3, b: V3) -> V3 { [a[0] - b[0], a[1] - b[1], a[2] - b[2]] }
pub fn mul(a: V3, s: f32) -> V3 { [a[0] * s, a[1] * s, a[2] * s] }
pub fn mulv(a: V3, b: V3) -> V3 { [a[0] * b[0], a[1] * b[1], a[2] * b[2]] }
pub fn dot(a: V3, b: V3) -> f32 { a[0] * b[0] + a[1] * b[1] + a[2] * b[2] }
pub fn cross(a: V3, b: V3) -> V3 { [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]] }
pub fn len(a: V3) -> f32 { dot(a, a).sqrt() }
pub fn norm(a: V3) -> V3 { let l = len(a); if l < 1e-9 { [0.0, 1.0, 0.0] } else { mul(a, 1.0 / l) } }
pub fn lerp3(a: V3, b: V3, t: f32) -> V3 { [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t] }
pub fn len2(x: f32, z: f32) -> f32 { (x * x + z * z).sqrt() }
pub fn clamp(x: f32, a: f32, b: f32) -> f32 { if x < a { a } else if x > b { b } else { x } }
pub fn sat(x: f32) -> f32 { clamp(x, 0.0, 1.0) }
pub fn mix(a: f32, b: f32, t: f32) -> f32 { a + (b - a) * t }
pub fn sstep(a: f32, b: f32, x: f32) -> f32 { let t = sat((x - a) / (b - a)); t * t * (3.0 - 2.0 * t) }
pub fn fract(x: f32) -> f32 { x - x.floor() }
/// frame-rate independent approach factor for "move a fraction k per second" smoothing
pub fn damp(rate: f32, dt: f32) -> f32 { 1.0 - (-rate * dt).exp() }
/// shortest signed angle from a to b
pub fn ang_diff(a: f32, b: f32) -> f32 { let mut d = (b - a) % TAU; if d > PI { d -= TAU; } if d < -PI { d += TAU; } d }

// ---------- random ----------
/// small, fast, deterministic generator (splitmix-style)
#[derive(Clone)]
pub struct Rng(pub u64);
impl Rng {
    pub fn new(seed: u64) -> Rng { Rng(seed.wrapping_mul(0x9E3779B97F4A7C15).wrapping_add(0x632BE59BD9B4E019)) }
    pub fn next_u32(&mut self) -> u32 {
        self.0 = self.0.wrapping_add(0x9E3779B97F4A7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D049BB133111EB);
        ((z ^ (z >> 31)) >> 32) as u32
    }
    pub fn f(&mut self) -> f32 { self.next_u32() as f32 / 4294967296.0 }
    pub fn r(&mut self, a: f32, b: f32) -> f32 { a + (b - a) * self.f() }
    pub fn i(&mut self, n: usize) -> usize { (self.next_u32() as usize) % n.max(1) }
    pub fn chance(&mut self, p: f32) -> bool { self.f() < p }
}

pub fn hash2(x: i32, y: i32, s: u32) -> f32 {
    let mut h = (x as u32).wrapping_mul(374761393) ^ (y as u32).wrapping_mul(668265263) ^ s.wrapping_mul(2246822519);
    h = (h ^ (h >> 13)).wrapping_mul(1274126177);
    ((h ^ (h >> 16)) as f32) / 4294967296.0
}
pub fn hash3(x: i32, y: i32, z: i32, s: u32) -> f32 {
    let mut h = (x as u32).wrapping_mul(374761393) ^ (y as u32).wrapping_mul(668265263) ^ (z as u32).wrapping_mul(1274126177) ^ s.wrapping_mul(2246822519);
    h = (h ^ (h >> 13)).wrapping_mul(1274126177);
    ((h ^ (h >> 16)) as f32) / 4294967296.0
}
/// 2D value noise, 0..1
pub fn vnoise2(x: f32, y: f32, s: u32) -> f32 {
    let (fx, fy) = (x.floor(), y.floor());
    let (ix, iy) = (fx as i32, fy as i32);
    let (mut u, mut v) = (x - fx, y - fy);
    u = u * u * (3.0 - 2.0 * u); v = v * v * (3.0 - 2.0 * v);
    mix(mix(hash2(ix, iy, s), hash2(ix + 1, iy, s), u), mix(hash2(ix, iy + 1, s), hash2(ix + 1, iy + 1, s), u), v)
}
/// 3D value noise, 0..1
pub fn vnoise3(x: f32, y: f32, z: f32, s: u32) -> f32 {
    let (fx, fy, fz) = (x.floor(), y.floor(), z.floor());
    let (ix, iy, iz) = (fx as i32, fy as i32, fz as i32);
    let (mut u, mut v, mut w) = (x - fx, y - fy, z - fz);
    u = u * u * (3.0 - 2.0 * u); v = v * v * (3.0 - 2.0 * v); w = w * w * (3.0 - 2.0 * w);
    let a = mix(mix(hash3(ix, iy, iz, s), hash3(ix + 1, iy, iz, s), u), mix(hash3(ix, iy + 1, iz, s), hash3(ix + 1, iy + 1, iz, s), u), v);
    let b = mix(mix(hash3(ix, iy, iz + 1, s), hash3(ix + 1, iy, iz + 1, s), u), mix(hash3(ix, iy + 1, iz + 1, s), hash3(ix + 1, iy + 1, iz + 1, s), u), v);
    mix(a, b, w)
}
/// 2D fbm, roughly 0..1
pub fn fbm2(mut x: f32, mut y: f32, oct: u32, s: u32) -> f32 {
    let (mut a, mut sum, mut tot) = (0.5, 0.0, 0.0);
    for i in 0..oct { sum += a * vnoise2(x, y, s.wrapping_add(i * 101)); tot += a; x = x * 2.03 + 17.1; y = y * 2.03 + 31.7; a *= 0.5; }
    sum / tot
}
pub fn fbm3(mut x: f32, mut y: f32, mut z: f32, oct: u32, s: u32) -> f32 {
    let (mut a, mut sum, mut tot) = (0.5, 0.0, 0.0);
    for i in 0..oct { sum += a * vnoise3(x, y, z, s.wrapping_add(i * 101)); tot += a; x = x * 2.03 + 17.1; y = y * 2.03 + 31.7; z = z * 2.03 + 5.3; a *= 0.5; }
    sum / tot
}

// ---------- quaternions ----------
pub fn q_axis(axis: V3, a: f32) -> Q { let n = norm(axis); let s = (a * 0.5).sin(); [n[0] * s, n[1] * s, n[2] * s, (a * 0.5).cos()] }
pub fn q_yaw(a: f32) -> Q { q_axis([0.0, 1.0, 0.0], a) }
pub fn q_mul(a: Q, b: Q) -> Q {
    [a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1],
     a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
     a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3],
     a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2]]
}
pub fn q_rot(q: Q, v: V3) -> V3 {
    let u = [q[0], q[1], q[2]];
    let t = mul(cross(u, v), 2.0);
    add(add(v, mul(t, q[3])), cross(u, t))
}
pub fn q_norm(q: Q) -> Q { let l = (q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]).sqrt().max(1e-9); [q[0] / l, q[1] / l, q[2] / l, q[3] / l] }

// ---------- matrices (column-major) ----------
pub fn m_mul(a: &M4, b: &M4) -> M4 {
    let mut o = [0.0; 16];
    for c in 0..4 { for r in 0..4 { let mut s = 0.0; for k in 0..4 { s += a[k * 4 + r] * b[c * 4 + k]; } o[c * 4 + r] = s; } }
    o
}
pub fn m_look_at(eye: V3, at: V3, up: V3) -> M4 {
    let f = norm(sub(at, eye)); let s = norm(cross(f, up)); let u = cross(s, f);
    [s[0], u[0], -f[0], 0.0, s[1], u[1], -f[1], 0.0, s[2], u[2], -f[2], 0.0, -dot(s, eye), -dot(u, eye), dot(f, eye), 1.0]
}
/// reversed-Z infinite perspective: near maps to 1, infinity to 0
pub fn m_persp_rev_inf(fovy: f32, aspect: f32, near: f32) -> M4 {
    let f = 1.0 / (fovy * 0.5).tan();
    [f / aspect, 0.0, 0.0, 0.0, 0.0, f, 0.0, 0.0, 0.0, 0.0, 0.0, -1.0, 0.0, 0.0, near, 0.0]
}
/// orthographic, z mapped to 0..1 over [near, far] along -Z of the view
pub fn m_ortho(l: f32, r: f32, b: f32, t: f32, n: f32, f: f32) -> M4 {
    [2.0 / (r - l), 0.0, 0.0, 0.0, 0.0, 2.0 / (t - b), 0.0, 0.0, 0.0, 0.0, -1.0 / (f - n), 0.0,
     -(r + l) / (r - l), -(t + b) / (t - b), -n / (f - n), 1.0]
}
pub fn m_inverse(m: &M4) -> M4 {
    let a = m; let mut inv = [0.0f32; 16];
    inv[0] = a[5] * a[10] * a[15] - a[5] * a[11] * a[14] - a[9] * a[6] * a[15] + a[9] * a[7] * a[14] + a[13] * a[6] * a[11] - a[13] * a[7] * a[10];
    inv[4] = -a[4] * a[10] * a[15] + a[4] * a[11] * a[14] + a[8] * a[6] * a[15] - a[8] * a[7] * a[14] - a[12] * a[6] * a[11] + a[12] * a[7] * a[10];
    inv[8] = a[4] * a[9] * a[15] - a[4] * a[11] * a[13] - a[8] * a[5] * a[15] + a[8] * a[7] * a[13] + a[12] * a[5] * a[11] - a[12] * a[7] * a[9];
    inv[12] = -a[4] * a[9] * a[14] + a[4] * a[10] * a[13] + a[8] * a[5] * a[14] - a[8] * a[6] * a[13] - a[12] * a[5] * a[10] + a[12] * a[6] * a[9];
    inv[1] = -a[1] * a[10] * a[15] + a[1] * a[11] * a[14] + a[9] * a[2] * a[15] - a[9] * a[3] * a[14] - a[13] * a[2] * a[11] + a[13] * a[3] * a[10];
    inv[5] = a[0] * a[10] * a[15] - a[0] * a[11] * a[14] - a[8] * a[2] * a[15] + a[8] * a[3] * a[14] + a[12] * a[2] * a[11] - a[12] * a[3] * a[10];
    inv[9] = -a[0] * a[9] * a[15] + a[0] * a[11] * a[13] + a[8] * a[1] * a[15] - a[8] * a[3] * a[13] - a[12] * a[1] * a[11] + a[12] * a[3] * a[9];
    inv[13] = a[0] * a[9] * a[14] - a[0] * a[10] * a[13] - a[8] * a[1] * a[14] + a[8] * a[2] * a[13] + a[12] * a[1] * a[10] - a[12] * a[2] * a[9];
    inv[2] = a[1] * a[6] * a[15] - a[1] * a[7] * a[14] - a[5] * a[2] * a[15] + a[5] * a[3] * a[14] + a[13] * a[2] * a[7] - a[13] * a[3] * a[6];
    inv[6] = -a[0] * a[6] * a[15] + a[0] * a[7] * a[14] + a[4] * a[2] * a[15] - a[4] * a[3] * a[14] - a[12] * a[2] * a[7] + a[12] * a[3] * a[6];
    inv[10] = a[0] * a[5] * a[15] - a[0] * a[7] * a[13] - a[4] * a[1] * a[15] + a[4] * a[3] * a[13] + a[12] * a[1] * a[7] - a[12] * a[3] * a[5];
    inv[14] = -a[0] * a[5] * a[14] + a[0] * a[6] * a[13] + a[4] * a[1] * a[14] - a[4] * a[2] * a[13] - a[12] * a[1] * a[6] + a[12] * a[2] * a[5];
    inv[3] = -a[1] * a[6] * a[11] + a[1] * a[7] * a[10] + a[5] * a[2] * a[11] - a[5] * a[3] * a[10] - a[9] * a[2] * a[7] + a[9] * a[3] * a[6];
    inv[7] = a[0] * a[6] * a[11] - a[0] * a[7] * a[10] - a[4] * a[2] * a[11] + a[4] * a[3] * a[10] + a[8] * a[2] * a[7] - a[8] * a[3] * a[6];
    inv[11] = -a[0] * a[5] * a[11] + a[0] * a[7] * a[9] + a[4] * a[1] * a[11] - a[4] * a[3] * a[9] - a[8] * a[1] * a[7] + a[8] * a[3] * a[5];
    inv[15] = a[0] * a[5] * a[10] - a[0] * a[6] * a[9] - a[4] * a[1] * a[10] + a[4] * a[2] * a[9] + a[8] * a[1] * a[6] - a[8] * a[2] * a[5];
    let det = a[0] * inv[0] + a[1] * inv[4] + a[2] * inv[8] + a[3] * inv[12];
    let d = if det.abs() < 1e-20 { 0.0 } else { 1.0 / det };
    for v in inv.iter_mut() { *v *= d; }
    inv
}
pub fn m_xform(m: &M4, p: V3) -> V4 {
    [m[0] * p[0] + m[4] * p[1] + m[8] * p[2] + m[12], m[1] * p[0] + m[5] * p[1] + m[9] * p[2] + m[13],
     m[2] * p[0] + m[6] * p[1] + m[10] * p[2] + m[14], m[3] * p[0] + m[7] * p[1] + m[11] * p[2] + m[15]]
}

/// HSV-ish pastel colour from a hue in degrees (linear RGB)
pub fn hue_rgb(h_deg: f32, s: f32, v: f32) -> V3 {
    let h = ((h_deg % 360.0) + 360.0) % 360.0 / 60.0;
    let c = v * s; let x = c * (1.0 - ((h % 2.0) - 1.0).abs()); let m = v - c;
    let (r, g, b) = match h as i32 { 0 => (c, x, 0.0), 1 => (x, c, 0.0), 2 => (0.0, c, x), 3 => (0.0, x, c), 4 => (x, 0.0, c), _ => (c, 0.0, x) };
    let srgb = [r + m, g + m, b + m];
    [srgb_to_lin(srgb[0]), srgb_to_lin(srgb[1]), srgb_to_lin(srgb[2])]
}
pub fn srgb_to_lin(c: f32) -> f32 { if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) } }
pub fn rgb(r: u8, g: u8, b: u8) -> V3 { [srgb_to_lin(r as f32 / 255.0), srgb_to_lin(g as f32 / 255.0), srgb_to_lin(b as f32 / 255.0)] }

/// the same generator behind a Cell, so it can be drawn from while another part of the owner is borrowed
pub struct CRng(pub std::cell::Cell<u64>);
impl CRng {
    pub fn new(r: Rng) -> CRng { CRng(std::cell::Cell::new(r.0)) }
    pub fn next_u32(&self) -> u32 { let mut r = Rng(self.0.get()); let v = r.next_u32(); self.0.set(r.0); v }
    pub fn f(&self) -> f32 { self.next_u32() as f32 / 4294967296.0 }
    pub fn r(&self, a: f32, b: f32) -> f32 { a + (b - a) * self.f() }
    pub fn i(&self, n: usize) -> usize { (self.next_u32() as usize) % n.max(1) }
    pub fn chance(&self, p: f32) -> bool { self.f() < p }
}
