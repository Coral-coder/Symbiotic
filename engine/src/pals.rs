//! Other creatures on the island with the main blob: a partner, babies, eggs, family members and visitors met over
//! Bluetooth. Each is the same kind of jelly as the main blob (drawn by the same shader) with a simpler mind: it
//! follows the main blob, wanders near it, sleeps beside the nest when the main blob sleeps, kicks the ball back,
//! and can be petted. The app fills the slots (see sym_engine_set_pal).
use crate::game::*;
use crate::math::*;
use crate::world::World;

pub const MAX_PALS: usize = 4;

pub const PAL_NONE: u32 = 0;
pub const PAL_PARTNER: u32 = 1;
pub const PAL_BABY: u32 = 2;
pub const PAL_VISITOR: u32 = 3;
pub const PAL_EGG: u32 = 4;
pub const PAL_FAMILY: u32 = 5;

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum PalMode { Idle, Wander, Follow, Sleep, Arrive, Leave, Cuddle, Ball }

#[derive(Clone)]
pub struct Pal {
    pub kind: u32,
    pub hues: [f32; 3], pub size: f32, pub plump: f32, pub form: [f32; 4], pub pattern: [f32; 2],
    pub pos: V3, pub yaw: f32, pub vel: V3, pub speed: f32,
    pub feet: [Foot; 4], last_pair: usize,
    /// tilt with the hill, like the main blob: the ground's up (smoothed) and the body tilt it gives
    pub ground_up: V3, pub slope_tilt: [f32; 2],
    pub sq: f32, sq_v: f32, pub body_h: f32, body_hv: f32, pub hop_y: f32, hop_v: f32,
    pub nub: V3, nub_v: V3, prev_vel: V3, pub wob: f32, pub wob_ph: f32, pub wob_dir: V3,
    pub blink: f32, next_blink: f32, pub look: [f32; 2], pub look_target: V3,
    pub happy: f32, pub smile: f32, pub blush: f32, pub mouth: f32, pub sleep_k: f32, pub surprise: f32,
    pub mode: PalMode, mode_t: f32, target: V3, has_target: bool,
    pub pet_t: f32, heart_t: f32,
    /// eggs: how close to hatching (0..1, set by the app), which makes it wobble
    pub hatch: f32,
    /// where this one rests: its spot beside the nest, and its place beside the main blob when following
    side: f32,
    /// a visitor that has walked off the island: the slot can be cleared
    pub gone: bool,
}

impl Pal {
    pub fn new(kind: u32, at: V3, yaw: f32, side: f32) -> Pal {
        Pal {
            kind, hues: [20.0, 350.0, 190.0], size: 0.9, plump: 0.0, form: [0.0; 4], pattern: [0.0; 2],
            pos: at, yaw, vel: [0.0; 3], speed: 0.0, feet: [Foot::default(); 4], last_pair: 0,
            ground_up: [0.0, 1.0, 0.0], slope_tilt: [0.0; 2],
            sq: 1.0, sq_v: 0.0, body_h: stand(0.9, 0.0), body_hv: 0.0, hop_y: 0.0, hop_v: 0.0,
            nub: [0.0; 3], nub_v: [0.0; 3], prev_vel: [0.0; 3], wob: 0.0, wob_ph: 0.0, wob_dir: [0.0, 1.0, 0.0],
            blink: 0.0, next_blink: 1.5, look: [0.0; 2], look_target: add(at, [0.0, 0.4, 2.0]),
            happy: 0.0, smile: 0.6, blush: 0.3, mouth: 0.0, sleep_k: 0.0, surprise: 0.0,
            mode: PalMode::Idle, mode_t: 1.0, target: at, has_target: false,
            pet_t: 0.0, heart_t: 0.0, hatch: 0.0, side, gone: false,
        }
    }

    pub fn is_egg(&self) -> bool { self.kind == PAL_EGG }
    pub fn fwd(&self) -> V3 { [self.yaw.sin(), 0.0, self.yaw.cos()] }
    pub fn right(&self) -> V3 { [self.yaw.cos(), 0.0, -self.yaw.sin()] }
    pub fn radii(&self) -> V3 {
        if self.is_egg() { let s = self.size; return [0.13 * s, 0.17 * s, 0.13 * s]; }
        radii(self.size, self.plump)
    }
    pub fn hip(&self, k: usize) -> V3 { hip(k, self.size, self.plump) }
    pub fn body_center(&self) -> V3 { add(self.pos, [0.0, self.body_h + self.hop_y, 0.0]) }
    pub fn body_q(&self) -> Q {
        if self.is_egg() {
            // an egg about to hatch rocks from side to side
            let rock = (self.wob_ph * 0.55).sin() * 0.22 * self.hatch * self.hatch;
            return q_mul(q_yaw(self.yaw), q_axis([0.0, 0.0, 1.0], rock));
        }
        tilt_q(self.yaw, self.slope_tilt)
    }
    fn ideal_foot(&self, w: &World, k: usize, lead: f32) -> V3 {
        let hp = self.hip(k);
        // legs straight out of the tilted body, square to the slope, so none of them stretches downhill
        let off = q_rot(tilt_q(self.yaw, self.slope_tilt), [hp[0] * 1.45, -stand(self.size, self.plump), hp[2] * 1.35]);
        let mut p = add(add(self.pos, [off[0], 0.0, off[2]]), mul(self.vel, lead));
        p[1] = w.floor(p[0], p[2]).max(w.water_at(p[0], p[2]).unwrap_or(-99.0));
        p
    }
    pub fn reset_feet(&mut self, w: &World) {
        if !self.is_egg() && self.mode != PalMode::Sleep { self.ground_up = ground_up(w, self.pos[0], self.pos[2], 0.3 * self.size.max(0.5)); self.slope_tilt = tilt_to(self.ground_up, self.yaw); }
        for k in 0..4 { let f = self.ideal_foot(w, k, 0.0); self.feet[k] = Foot { pos: f, from: f, to: f, t: 1.0, swing: false, dur: 0.2 }; }
        self.body_h = if self.is_egg() { self.radii()[1] * 0.92 } else { stand(self.size, self.plump) };
    }
    /// everything the renderer needs to draw this one
    pub fn pose(&self, t: f32) -> Pose {
        Pose {
            c: self.body_center(), q: self.body_q(), t, sq: if self.is_egg() { 1.0 } else { self.sq }, sleep_k: self.sleep_k,
            feet: [self.feet[0].pos, self.feet[1].pos, self.feet[2].pos, self.feet[3].pos], air: sstep(0.0, 0.08, self.hop_y),
            nub: self.nub, wob: self.wob, wob_ph: self.wob_ph, wob_dir: self.wob_dir,
            blink: self.blink, happy_eyes: self.happy, mouth_open: self.mouth, smile: self.smile, blush: self.blush, look: self.look,
            surprise: self.surprise, sad: 0.0, eager: 0.0, sour: 0.0, chew: 0.0, accessory: 0,
            size: self.size, plump: self.plump, form: self.form, pattern: self.pattern, egg: self.is_egg(), hues: self.hues, glow: 0.55,
        }
    }
    fn hop(&mut self, v: f32) { if self.hop_y <= 0.001 && !self.is_egg() { self.hop_v = v; self.sq_v -= 3.0; } }
    fn set_mode(&mut self, m: PalMode, t: f32) { self.mode = m; self.mode_t = t; }
}

/// a spot beside the nest for a pal to sleep or rest at
pub fn nest_side(w: &World, side: f32) -> V3 {
    let a = side * 1.9 + 0.6;
    // beside the cave's walls when that is his home
    let r = if w.cave { crate::world::CAVE_RO + 0.5 } else { 1.25 };
    let mut p = [w.nest[0] + a.cos() * r, 0.0, w.nest[2] + a.sin() * r];
    if !w.walkable(p[0], p[2]) { p = [w.nest[0] - a.cos() * r, 0.0, w.nest[2] - a.sin() * r]; }
    p[1] = w.height(p[0], p[2]);
    p
}

/// a spot for an egg: in a soft hollow just outside the nest's rim (with the cave, inside it beside the bed, away
/// from the doorway)
pub fn egg_spot(w: &World, k: usize) -> V3 {
    if w.cave {
        let d = w.cave_door; let back = d[2].atan2(d[0]) + PI;
        let a = back + (k as f32 - 1.0) * 0.75;
        let p = [w.nest[0] + a.cos() * 0.92, 0.0, w.nest[2] + a.sin() * 0.92];
        return [p[0], w.floor(p[0], p[2]), p[2]];
    }
    for t in 0..8 {
        let a = 2.4 + k as f32 * 0.55 + t as f32 * 0.8;
        let p = [w.nest[0] + a.cos() * 1.05, 0.0, w.nest[2] + a.sin() * 1.05];
        if w.walkable(p[0], p[2]) { return [p[0], w.floor(p[0], p[2]), p[2]]; }
    }
    [w.nest[0] + 1.05, w.floor(w.nest[0] + 1.05, w.nest[2]), w.nest[2]]
}

impl Game {
    /// fills a slot (kind 0 empties it). A new creature is placed beside the main blob, a visitor at the island's
    /// edge walking in, an egg beside the nest.
    pub fn set_pal(&mut self, w: &World, slot: usize, kind: u32, hues: [f32; 3], size: f32, plump: f32, form: [f32; 4], pattern: [f32; 2]) {
        if slot >= MAX_PALS { return; }
        if kind == PAL_NONE { self.pals[slot] = None; return; }
        let fresh = match &self.pals[slot] { Some(p) => p.kind != kind && !(p.kind == PAL_EGG && kind == PAL_BABY), None => true };
        if fresh {
            let side = [0.8f32, -0.9, 1.6, -1.7][slot];
            let (at, yaw, mode) = match kind {
                PAL_EGG => (egg_spot(w, slot), self.rng.r(0.0, TAU), PalMode::Idle),
                PAL_VISITOR => {
                    // somewhere walkable a few steps away, so they walk in to say hello
                    let mut at = self.pos;
                    for t in 0..40 {
                        let a = self.rng.r(0.0, TAU); let d = 5.0 + (t as f32) * 0.1;
                        let p = [self.pos[0] + a.cos() * d, 0.0, self.pos[2] + a.sin() * d];
                        if w.walkable(p[0], p[2]) { at = [p[0], w.height(p[0], p[2]), p[2]]; break; }
                    }
                    let yaw = (self.pos[0] - at[0]).atan2(self.pos[2] - at[2]);
                    (at, yaw, PalMode::Arrive)
                }
                _ => {
                    let mut at = add(self.pos, add(mul(self.right(), side * 0.9), mul(self.fwd(), -0.6)));
                    if !w.walkable(at[0], at[2]) { at = add(self.pos, mul(self.fwd(), 1.1)); }
                    at[1] = w.height(at[0], at[2]);
                    (at, self.yaw, PalMode::Follow)
                }
            };
            let mut p = Pal::new(kind, at, yaw, side);
            p.mode = mode; p.mode_t = 1.0;
            self.pals[slot] = Some(p);
        }
        let p = self.pals[slot].as_mut().unwrap();
        let was_egg = p.kind == PAL_EGG;
        p.kind = kind; p.hues = hues; p.size = size.clamp(0.4, 1.3); p.plump = sat(plump); p.form = form.map(sat); p.pattern = [pattern[0].clamp(0.0, 4.0), sat(pattern[1])];
        if fresh || was_egg != (kind == PAL_EGG) {
            let pal = self.pals[slot].as_mut().unwrap();
            pal.reset_feet(w);
            if was_egg && kind == PAL_BABY {
                // hatched: a pop of shell and sparkles, and the baby hops up
                let c = pal.body_center();
                pal.hop(3.6); pal.surprise = 1.0; pal.happy = 1.0; pal.set_mode(PalMode::Idle, 1.5);
                for _ in 0..12 { let a = self.rng.r(0.0, TAU); self.spawn_pub(P_SPARK, add(c, [0.0, 0.1, 0.0]), [a.cos() * 1.2, self.rng.r(1.0, 2.2), a.sin() * 1.2], 0.9, 0.08, [1.0, 0.96, 0.85]); }
                for _ in 0..3 { self.spawn_pub(P_HEART, add(c, [0.0, 0.3, 0.0]), [self.rng.r(-0.2, 0.2), 0.6, self.rng.r(-0.2, 0.2)], 1.6, 0.14, [1.0, 0.4, 0.55]); }
                self.events |= EV_HATCHED;
            }
        }
    }

    /// what the app asks of a pal: 1 cuddle with the main blob (they make an egg), 2 leave (a visitor walks off),
    /// 3 say hello (a happy hop and hearts)
    pub fn pal_action(&mut self, slot: usize, action: i32) {
        if slot >= MAX_PALS { return; }
        let Some(p) = self.pals[slot].as_mut() else { return };
        match action {
            1 if !p.is_egg() => { p.set_mode(PalMode::Cuddle, 14.0); if self.mode == Mode::Sleep { self.wake_pub(); } }
            2 => { p.set_mode(PalMode::Leave, 12.0); }
            3 => { p.hop(3.4); p.happy = 1.0; p.heart_t = 1.2; }
            _ => {}
        }
    }

    /// a tap on a pal: it is poked, hops and shows hearts. Returns true if one was hit.
    pub fn tap_pal(&mut self, x: f32, y: f32) -> bool {
        let (ro, rd) = self.ray(x, y);
        let mut best: Option<(usize, f32)> = None;
        for (k, p) in self.pals.iter().enumerate() {
            let Some(p) = p else { continue };
            let c = p.body_center(); let r = p.radii()[0] * 1.35;
            let oc = sub(ro, c); let b = dot(oc, rd); let cc = dot(oc, oc) - r * r;
            if b * b - cc > 0.0 { let t = -b - (b * b - cc).sqrt(); if t > 0.0 && best.map_or(true, |(_, bt)| t < bt) { best = Some((k, t)); } }
        }
        let Some((k, _)) = best else { return false };
        let p = self.pals[k].as_mut().unwrap();
        p.surprise = 1.0; p.wob = 0.9; p.wob_dir = rd; p.sq_v -= 4.0; p.pet_t = 1.2; p.heart_t = 1.0;
        if p.mode != PalMode::Sleep { p.hop(3.8); }
        self.pal_touched = k as i32;
        self.events |= EV_PAL_PETTED;
        true
    }

    /// moves and animates every pal
    pub fn step_pals(&mut self, w: &World, dt: f32) {
        let mut pals = std::mem::take(&mut self.pals);
        let lead = self.pos; let lead_c = self.body_center(); let lead_r = self.radii()[0];
        let leader_sleeps = self.mode == Mode::Sleep || self.mode == Mode::ToBed;
        let ball = self.ball.map(|b| b.0);
        let ball_game = self.mode == Mode::Ball;
        for k in 0..MAX_PALS {
            let Some(p) = pals[k].as_mut() else { continue };
            p.wob *= (-dt * 2.2).exp(); p.wob_ph += dt * 16.0;
            if p.is_egg() {
                // an egg sits still and rocks more as it gets close to hatching
                if self.rng.chance(dt * 1.5 * p.hatch * p.hatch) { p.wob = 0.35; p.wob_dir = [self.rng.r(-1.0, 1.0), 0.3, self.rng.r(-1.0, 1.0)]; }
                p.body_h = p.radii()[1] * 0.92 + (w.floor(p.pos[0], p.pos[2]) - p.pos[1]);
                continue;
            }
            think(self, w, p, k, dt, lead, lead_c, leader_sleeps, ball, ball_game);
            walk(w, p, dt);
            feet(w, p, dt);
            springs(w, p, dt);
            face(self, p, dt, lead_c);
            // hearts while petted or greeting
            if p.heart_t > 0.0 {
                p.heart_t -= dt;
                if self.rng.chance(dt * 4.0) {
                    let c = p.body_center();
                    self.spawn_pub(P_HEART, add(c, [self.rng.r(-0.2, 0.2), 0.4 * p.size, self.rng.r(-0.2, 0.2)]), [self.rng.r(-0.15, 0.15), 0.55, self.rng.r(-0.15, 0.15)], 1.5, 0.13, [1.0, 0.35, 0.5]);
                }
            }
            if p.mode == PalMode::Sleep && self.rng.chance(dt * 0.5) {
                let c = p.body_center();
                self.spawn_pub(P_Z, add(c, [0.12, 0.3 * p.size, 0.0]), [0.1, 0.32, 0.0], 2.2, 0.11, [0.85, 0.9, 1.0]);
            }
            // keep out of the main blob and each other: soft pushes
            let min_d = (lead_r + p.radii()[0]) * 1.05;
            let d = [p.pos[0] - lead[0], 0.0, p.pos[2] - lead[2]];
            let dl = len(d);
            if dl < min_d && dl > 1e-4 { let push = mul(d, (min_d - dl) / dl); let np = add(p.pos, push); if w.walkable(np[0], np[2]) { p.pos = [np[0], w.height(np[0], np[2]), np[2]]; } }
        }
        for a in 0..MAX_PALS { for b in (a + 1)..MAX_PALS {
            let (pa, pb) = { let (l, r) = pals.split_at_mut(b); (l[a].as_mut(), r[0].as_mut()) };
            let (Some(pa), Some(pb)) = (pa, pb) else { continue };
            let min_d = (pa.radii()[0] + pb.radii()[0]) * 1.02;
            let d = [pa.pos[0] - pb.pos[0], 0.0, pa.pos[2] - pb.pos[2]];
            let dl = len(d);
            if dl < min_d && dl > 1e-4 {
                let push = mul(d, (min_d - dl) / dl * 0.5);
                if !pa.is_egg() { let np = add(pa.pos, push); if w.walkable(np[0], np[2]) { pa.pos = [np[0], w.height(np[0], np[2]), np[2]]; } }
                if !pb.is_egg() { let np = sub(pb.pos, push); if w.walkable(np[0], np[2]) { pb.pos = [np[0], w.height(np[0], np[2]), np[2]]; } }
            }
        } }
        // a visitor that walked away is gone
        for k in 0..MAX_PALS { if pals[k].as_ref().map_or(false, |p| p.gone) { pals[k] = None; self.events |= EV_PAL_LEFT; self.pal_touched = k as i32; } }
        self.pals = pals;
    }
}

fn think(g: &mut Game, w: &World, p: &mut Pal, k: usize, dt: f32, lead: V3, lead_c: V3, leader_sleeps: bool, ball: Option<V3>, ball_game: bool) {
    p.mode_t -= dt;
    p.pet_t = (p.pet_t - dt).max(0.0);
    let to_lead = len2(lead[0] - p.pos[0], lead[2] - p.pos[2]);
    let keep = 0.75 + 0.5 * p.size + 0.25 * (k as f32);
    match p.mode {
        PalMode::Arrive => {
            p.target = lead; p.has_target = true; p.look_target = lead_c;
            if to_lead < keep + 0.2 || p.mode_t <= -20.0 {
                p.has_target = false; p.hop(3.6); p.heart_t = 1.6; p.happy = 1.0;
                g.greet_pub(); g.events |= EV_PAL_ARRIVED; g.pal_touched = k as i32;
                p.set_mode(PalMode::Idle, 2.0);
            }
        }
        PalMode::Leave => {
            // walk away from the main blob until out of sight
            if !p.has_target {
                for _ in 0..30 {
                    let a = g.rng.r(0.0, TAU); let d = 7.0;
                    let t = [p.pos[0] + a.cos() * d, 0.0, p.pos[2] + a.sin() * d];
                    if w.walkable(t[0], t[2]) && len2(t[0] - lead[0], t[2] - lead[2]) > 6.0 { p.target = [t[0], w.height(t[0], t[2]), t[2]]; p.has_target = true; break; }
                }
            }
            p.look_target = add(p.target, [0.0, 0.4, 0.0]);
            if p.mode_t <= 0.0 || len2(p.target[0] - p.pos[0], p.target[2] - p.pos[2]) < 0.4 { p.gone = true; }
        }
        PalMode::Cuddle => {
            // walk up to the main blob, snuggle with hearts, then both celebrate
            p.target = lead; p.has_target = to_lead > keep * 0.7; p.look_target = lead_c;
            g.look_at_pub(p.body_center());
            if to_lead < keep * 0.8 {
                p.heart_t = p.heart_t.max(0.3); p.happy = 1.0; p.blush = 1.0;
                if p.mode_t < 10.0 && p.mode_t + dt >= 10.0 { g.greet_pub(); }
                if p.mode_t <= 6.0 {
                    p.hop(3.8); g.events |= EV_CUDDLED; g.pal_touched = k as i32; g.celebrate_pub();
                    p.set_mode(PalMode::Idle, 2.5);
                }
            } else if p.mode_t <= 0.0 { p.set_mode(PalMode::Follow, 1.0); }
        }
        PalMode::Sleep => {
            p.has_target = false;
            if !leader_sleeps { p.set_mode(PalMode::Idle, 1.2); p.hop(2.6); }
        }
        PalMode::Ball => {
            match ball {
                Some(bp) if ball_game => {
                    p.look_target = bp; p.target = [bp[0], 0.0, bp[2]]; p.has_target = true;
                    if len2(bp[0] - p.pos[0], bp[2] - p.pos[2]) < 0.45 + 0.2 * p.size && bp[1] - w.height(bp[0], bp[2]) < 0.45 {
                        // kick it back toward the main blob
                        let dir = norm([lead[0] - bp[0], 0.0, lead[2] - bp[2]]);
                        g.kick_ball_pub(add(mul(dir, g.rng.r(2.2, 3.4)), [0.0, g.rng.r(1.5, 2.6), 0.0]));
                        p.hop(2.4); p.happy = 1.0;
                        p.set_mode(PalMode::Follow, g.rng.r(1.5, 3.0));
                    }
                    if p.mode_t <= 0.0 { p.set_mode(PalMode::Follow, 1.0); }
                }
                _ => p.set_mode(PalMode::Follow, 1.0),
            }
        }
        PalMode::Idle | PalMode::Wander | PalMode::Follow => {
            if leader_sleeps && p.kind != PAL_VISITOR {
                // bedtime: curl up beside the nest
                let spot = nest_side(w, p.side);
                p.target = spot; p.has_target = len2(spot[0] - p.pos[0], spot[2] - p.pos[2]) > 0.2;
                p.look_target = add(w.nest, [0.0, 0.3, 0.0]);
                if !p.has_target { p.set_mode(PalMode::Sleep, 0.0); }
                return;
            }
            if ball_game && ball.is_some() && p.kind != PAL_EGG && g.rng.chance(dt * 0.25) && p.mode != PalMode::Ball {
                let bp = ball.unwrap();
                if len2(bp[0] - p.pos[0], bp[2] - p.pos[2]) < 5.0 { p.set_mode(PalMode::Ball, 8.0); return; }
            }
            // babies stay close, the others roam a little further
            let far = if p.kind == PAL_BABY { keep + 0.6 } else { keep + 2.2 };
            if to_lead > far || (p.mode == PalMode::Follow && to_lead > keep + 0.3) {
                let off = add(mul([lead[0] - p.pos[0], 0.0, lead[2] - p.pos[2]], -keep / to_lead.max(0.01)), lead);
                p.target = [off[0], 0.0, off[2]]; p.has_target = true;
                if p.mode != PalMode::Follow { p.set_mode(PalMode::Follow, 6.0); }
                p.look_target = lead_c;
            } else if p.mode == PalMode::Follow {
                p.has_target = false; p.set_mode(PalMode::Idle, g.rng.r(1.0, 3.5));
            } else if p.mode == PalMode::Wander {
                if !p.has_target || p.mode_t <= 0.0 || len2(p.target[0] - p.pos[0], p.target[2] - p.pos[2]) < 0.3 { p.has_target = false; p.set_mode(PalMode::Idle, g.rng.r(1.5, 4.0)); }
            } else if p.mode_t <= 0.0 {
                let r = g.rng.f();
                if r < 0.15 { p.hop(3.2); p.mode_t = 1.2; }
                else if r < 0.6 {
                    // a few steps somewhere near the main blob
                    for _ in 0..12 {
                        let a = g.rng.r(0.0, TAU); let d = g.rng.r(0.8, far);
                        let t = [lead[0] + a.cos() * d, 0.0, lead[2] + a.sin() * d];
                        if w.walkable(t[0], t[2]) { p.target = [t[0], w.height(t[0], t[2]), t[2]]; p.has_target = true; p.set_mode(PalMode::Wander, 8.0); break; }
                    }
                    p.look_target = add(p.target, [0.0, 0.3, 0.0]);
                } else { p.mode_t = g.rng.r(1.5, 4.0); p.look_target = if g.rng.chance(0.6) { lead_c } else { g.cam.eye }; }
            }
        }
    }
}

fn walk(w: &World, p: &mut Pal, dt: f32) {
    let base = match p.mode { PalMode::Ball => 1.9, PalMode::Arrive | PalMode::Cuddle => 1.1, PalMode::Leave => 1.0, PalMode::Follow => 1.15, _ => 0.8 } * (0.75 + 0.25 * p.size);
    let mut want = [0.0f32; 3];
    if p.has_target && p.mode != PalMode::Sleep {
        let to = [p.target[0] - p.pos[0], 0.0, p.target[2] - p.pos[2]];
        let d = len(to);
        if d > 0.05 {
            let mut dir = mul(to, 1.0 / d);
            for o in &w.obstacles {
                let rel = [o[0] - p.pos[0], 0.0, o[1] - p.pos[2]];
                let dist = len(rel); let clear = o[2] + p.radii()[0] + 0.12;
                if dist < clear + 1.0 && dot(rel, dir) > -0.2 * dist {
                    let side = cross(rel, [0.0, 1.0, 0.0]);
                    let s = if dot(side, dir) > 0.0 { 1.0 } else { -1.0 };
                    dir = norm(add(dir, mul(norm(side), s * sat((clear + 1.0 - dist) / 1.0) * 1.6)));
                }
            }
            want = mul(dir, base * sstep(0.0, 0.7, d));
        }
    }
    let ahead = add(p.pos, mul(want, 0.5));
    if len(want) > 0.01 && !w.ground_ok(ahead[0], ahead[2]) { want = [0.0; 3]; if p.mode == PalMode::Wander { p.has_target = false; } }
    let old_v = p.vel;
    p.vel = lerp3(p.vel, want, damp(3.5, dt));
    p.speed = len(p.vel);
    let mut np = add(p.pos, mul(p.vel, dt));
    if !(w.ground_ok(np[0], np[2]) || !w.ground_ok(p.pos[0], p.pos[2])) { np = p.pos; p.vel = [0.0; 3]; }
    if !p.is_egg() {
        let (cx, cz) = w.collide(np[0], np[2], p.radii()[0] * 0.95);
        if cx != 0.0 || cz != 0.0 {
            np[0] += cx; np[2] += cz;
            let nn = norm([cx, 0.0, cz]); let into = dot(p.vel, nn);
            if into < 0.0 { p.vel = sub(p.vel, mul(nn, into)); }
        }
    }
    p.pos = np; p.speed = len(p.vel);
    p.pos[1] = w.height(p.pos[0], p.pos[2]);
    let face = if p.speed > 0.08 { p.vel[0].atan2(p.vel[2]) } else {
        let lt = sub(p.look_target, p.pos);
        if len2(lt[0], lt[2]) > 0.4 && p.mode != PalMode::Sleep { lt[0].atan2(lt[2]) } else { p.yaw }
    };
    p.yaw += ang_diff(p.yaw, face) * damp(if p.speed > 0.08 { 6.0 } else { 1.8 }, dt);
    let _ = old_v;
}

fn feet(w: &World, p: &mut Pal, dt: f32) {
    const PAIR: [usize; 4] = [0, 1, 1, 0];
    if p.mode == PalMode::Sleep { return; }
    let swinging = |f: &[Foot; 4], q: usize| (0..4).any(|k| PAIR[k] == q && f[k].swing);
    let progress = |f: &[Foot; 4], q: usize| (0..4).filter(|&k| PAIR[k] == q).map(|k| if f[k].swing { f[k].t } else { 1.0 }).fold(1.0f32, f32::min);
    let thresh = (if p.speed > 0.05 { 0.13 + p.speed * 0.08 } else { 0.09 }) * p.size.max(0.6);
    let dur = clamp(0.24 - p.speed * 0.045, 0.13, 0.24);
    for q in [1 - p.last_pair, p.last_pair] {
        if swinging(&p.feet, q) || progress(&p.feet, 1 - q) < 0.55 || p.hop_y > 0.02 { continue; }
        let mut need = 0.0f32;
        for k in 0..4 { if PAIR[k] == q { let id = p.ideal_foot(w, k, 0.0); need = need.max(len2(id[0] - p.feet[k].pos[0], id[2] - p.feet[k].pos[2])); } }
        if need > thresh {
            for k in 0..4 { if PAIR[k] == q { let to = p.ideal_foot(w, k, dur * 1.6); let f = &mut p.feet[k]; *f = Foot { pos: f.pos, from: f.pos, to, t: 0.0, swing: true, dur }; } }
            p.last_pair = q;
            break;
        }
    }
    for k in 0..4 {
        let sp = p.speed;
        let f = &mut p.feet[k];
        if f.swing {
            f.t = (f.t + dt / f.dur).min(1.0);
            let s = f.t * f.t * (3.0 - 2.0 * f.t);
            let mut q = lerp3(f.from, f.to, s);
            q[1] += (f.t * PI).sin() * (0.05 + 0.03 * sp.min(2.0)) * p.size;
            f.pos = q;
            if f.t >= 1.0 { f.swing = false; f.pos = f.to; p.sq_v -= 0.6 + 0.4 * sp; p.body_hv -= 0.25 * sp; }
        }
    }
    for k in 0..4 {
        let hip = add(p.body_center(), q_rot(p.body_q(), p.hip(k)));
        if len(sub(p.feet[k].pos, hip)) > 0.62 * p.size {
            let id = p.ideal_foot(w, k, 0.1);
            let f = &mut p.feet[k];
            *f = Foot { pos: f.pos, from: f.pos, to: id, t: 0.0, swing: true, dur: 0.12 };
        }
    }
}

fn springs(w: &World, p: &mut Pal, dt: f32) {
    let st = stand(p.size, p.plump);
    let (mut rest, mut stnd) = (1.0, st);
    if p.mode == PalMode::Sleep { rest = 0.72; stnd = 0.24 * p.size; }
    if p.pet_t > 0.0 && p.mode != PalMode::Sleep { rest = 0.9; stnd = st - 0.04 * p.size; }
    rest += (p.wob_ph * if p.mode == PalMode::Sleep { 0.08 } else { 0.14 }).sin() * 0.018;
    p.sq_v += ((rest - p.sq) * 180.0 - p.sq_v * 9.0) * dt;
    p.sq += p.sq_v * dt; p.sq = clamp(p.sq, 0.55, 1.5);
    // tilt with the hill (eggs and sleepers stay level)
    let gn = if p.is_egg() || p.mode == PalMode::Sleep { [0.0, 1.0, 0.0] } else { ground_up(w, p.pos[0], p.pos[2], 0.3 * p.size.max(0.5)) };
    p.ground_up = norm(lerp3(p.ground_up, gn, damp(6.0, dt)));
    p.slope_tilt = tilt_to(p.ground_up, p.yaw);
    let up = q_rot(tilt_q(p.yaw, p.slope_tilt), [0.0, 1.0, 0.0]);
    let planted: Vec<V3> = if p.mode == PalMode::Sleep { Vec::new() } else { p.feet.iter().filter(|f| !f.swing).map(|f| f.pos).collect() };
    let under = w.floor(p.pos[0], p.pos[2]);
    let bob = if p.speed > 0.05 { (p.wob_ph * 0.75 * p.speed.min(2.0)).sin().abs() * 0.025 * p.speed.min(1.5) } else { 0.0 };
    let reach = stnd * (0.5 + 0.5 * p.sq) + bob;
    let target_h = centre_over_feet(&planted, up, p.pos[0], p.pos[2], under, reach).max(under - 0.03 + reach) - p.pos[1];
    p.body_hv += ((target_h - p.body_h) * 120.0 - p.body_hv * 14.0) * dt;
    p.body_h += p.body_hv * dt;
    if p.hop_v > 0.0 || p.hop_y > 0.0 {
        p.hop_v -= 14.0 * dt; p.hop_y += p.hop_v * dt;
        if p.hop_y <= 0.0 { p.hop_y = 0.0; if p.hop_v < -1.0 { p.sq_v -= p.hop_v.abs() * 1.2; } p.hop_v = 0.0; }
    }
    let acc = mul(sub(p.vel, p.prev_vel), 1.0 / dt.max(1e-3));
    p.prev_vel = p.vel;
    let acc = [clamp(acc[0], -40.0, 40.0), clamp(p.body_hv * 4.0 + p.hop_v * 2.0, -40.0, 40.0) * 0.3, clamp(acc[2], -40.0, 40.0)];
    for i in 0..3 {
        p.nub_v[i] += (-p.nub[i] * 90.0 - p.nub_v[i] * 5.0 - acc[i] * 1.2) * dt;
        p.nub[i] += p.nub_v[i] * dt;
        p.nub[i] = clamp(p.nub[i], -0.12, 0.12);
    }
}

fn face(g: &Game, p: &mut Pal, dt: f32, lead_c: V3) {
    p.next_blink -= dt;
    if p.next_blink <= 0.0 { p.blink = 1.0; p.next_blink = g.rng.r(2.0, 5.5); }
    p.blink = (p.blink - dt * 7.0).max(0.0);
    let sleep = if p.mode == PalMode::Sleep { 1.0 } else { 0.0 };
    p.sleep_k += (sleep - p.sleep_k) * damp(3.0, dt);
    let happy = if p.pet_t > 0.0 || p.heart_t > 0.0 || p.hop_y > 0.02 { 1.0 } else { 0.0 };
    p.happy += (happy - p.happy) * damp(6.0, dt);
    p.mouth += ((if p.hop_y > 0.05 || p.surprise > 0.3 { 0.35 } else { 0.0 }) - p.mouth) * damp(10.0, dt);
    p.smile += (0.7 - p.smile) * damp(2.0, dt);
    let bl = if p.pet_t > 0.0 || p.mode == PalMode::Cuddle { 1.0 } else { 0.35 };
    p.blush += (bl - p.blush) * damp(3.0, dt);
    p.surprise = (p.surprise - dt * 1.5).max(0.0);
    let c = p.body_center();
    let tgt = if p.pet_t > 0.0 { g.cam.eye } else { p.look_target };
    let tgt = if len(sub(tgt, c)) < 0.05 { lead_c } else { tgt };
    let d = norm(sub(tgt, c));
    p.look[0] += (clamp(dot(d, p.right()), -0.8, 0.8) - p.look[0]) * damp(10.0, dt);
    p.look[1] += (clamp(d[1], -0.6, 0.6) - p.look[1]) * damp(10.0, dt);
}
