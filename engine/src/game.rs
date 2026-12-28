//! Bubble's life on the island: walking with planted feet, jelly springs, moods and expressions, the berry, the
//! ball, sleeping in the nest, petting and pokes; plus the orbit camera, touches, ripples and ambient critters.
use crate::math::*;
use crate::world::World;

pub const EV_ATE: u32 = 1;
pub const EV_PETTED: u32 = 2;
pub const EV_PLAYED: u32 = 4;
pub const EV_SLEPT: u32 = 8;
pub const EV_WOKE: u32 = 16;
pub const EV_POKED: u32 = 32;
pub const EV_SPLASH: u32 = 64;
pub const EV_CAUGHT: u32 = 128;
pub const EV_SOUR: u32 = 256;
pub const EV_FOUND: u32 = 512;
pub const EV_GAME_OVER: u32 = 1024;
pub const EV_GOLD: u32 = 2048;
pub const EV_MISSED: u32 = 4096;
pub const EV_GIGGLE: u32 = 8192;
pub const EV_FORAGED: u32 = 16384;
pub const EV_CRITTER: u32 = 32768;
pub const EV_FISH_BITE: u32 = 65536;
pub const EV_FISH_CAUGHT: u32 = 131072;
pub const EV_FISH_MISS: u32 = 262144;
pub const EV_TRICK: u32 = 524288;
pub const EV_HOP: u32 = 1048576;
pub const EV_BALL_THROW: u32 = 2097152;
pub const EV_DIG: u32 = 4194304;
pub const EV_FISH_NIBBLE: u32 = 8388608;

/// the mini-game being played
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Play { None, Rush, Seek, Flutter, Fish }
pub const B_RED: u32 = 0;
pub const B_GOLD: u32 = 1;
pub const B_SOUR: u32 = 2;
/// a berry in Berry Rush: falls from the sky, waits on the ground a few seconds, then spoils
#[derive(Clone, Copy)]
pub struct RushBerry { pub p: V3, pub v: V3, pub kind: u32, pub ground_t: f32, pub landed: bool, pub spin: f32, pub ground: f32 }
pub const RUSH_TIME: f32 = 45.0;
pub const FLUTTER_TIME: f32 = 40.0;
pub const SEEK_ROUNDS: u32 = 3;
pub const FISH_ROUNDS: u32 = 5;
pub const HIDE_TIME: f32 = 3.4;
const SEEK_GIVE_UP: f32 = 50.0;
pub fn berry_life(kind: u32) -> f32 { if kind == B_GOLD { 2.8 } else { 3.8 } }
pub fn berry_col(kind: u32) -> V3 { match kind { B_GOLD => [1.0, 0.82, 0.25], B_SOUR => [0.55, 0.85, 0.25], _ => [1.0, 0.3, 0.4] } }

/// a sparkling forageable or buried treasure mound on the island
#[derive(Clone, Copy)]
pub struct ForageSpot { pub p: V3, pub mesh_kind: u32, pub item_id: u32, pub spin: f32, pub spark_t: f32 }

/// a swooping butterfly in the Butterfly Flutter mini-game
#[derive(Clone, Copy)]
pub struct FlutterBug { pub p: V3, pub home: V3, pub col: V3, pub phase: f32, pub rare: bool, pub item_id: u32, pub life: f32 }

/// leg hips in the body frame (x right, y up, z forward), relative to the body centre
pub const HIPS: [V3; 4] = [[-0.19, -0.16, 0.16], [0.19, -0.16, 0.16], [-0.19, -0.16, -0.16], [0.19, -0.16, -0.16]];
/// trot pairs: front-left with back-right, front-right with back-left
const PAIR: [usize; 4] = [0, 1, 1, 0];
pub const STAND: f32 = 0.317;

#[derive(Clone, Copy, Default)]
pub struct Foot { pub pos: V3, pub from: V3, pub to: V3, pub t: f32, pub swing: bool, pub dur: f32 }

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Mode { Idle, Wander, GoTo, Food, Eat, Ball, ToBed, Sleep, Wake, Hop }

#[derive(Clone, Copy)]
pub struct Particle { pub p: V3, pub v: V3, pub life: f32, pub max: f32, pub size: f32, pub kind: u32, pub col: V3, pub spin: f32 }
pub const P_HEART: u32 = 0;
pub const P_Z: u32 = 1;
pub const P_DROP: u32 = 2;
pub const P_SPARK: u32 = 3;
pub const P_FIREFLY: u32 = 4;
pub const P_BUTTERFLY: u32 = 5;
pub const P_PETAL: u32 = 6;
pub const P_RING: u32 = 7;
pub const P_NOTE: u32 = 8;

pub struct Critter { pub p: V3, pub v: V3, pub home: V3, pub col: V3, pub phase: f32, pub kind: u32 }

pub struct Cam { pub eye: V3, pub at: V3, pub fov: f32, pub aspect: f32, pub view: M4, pub proj: M4, pub vp: M4 }

struct Touch { id: i64, x: f32, y: f32, t: f32, moved: f32, on_bubble: bool }

pub struct Game {
    pub t: f32,
    rng: CRng,
    // Bubble
    pub pos: V3, pub yaw: f32, pub vel: V3, pub speed: f32,
    pub feet: [Foot; 4],
    last_pair: usize,
    pub mode: Mode, mode_t: f32, target: V3, has_target: bool,
    pub sq: f32, sq_v: f32,
    pub lean: [f32; 2], lean_v: [f32; 2],
    pub nub: V3, nub_v: V3, prev_vel: V3,
    pub wob: f32, pub wob_ph: f32, pub wob_dir: V3,
    pub body_h: f32, body_hv: f32,
    pub hop_y: f32, hop_v: f32,
    pub blink: f32, next_blink: f32,
    pub look: [f32; 2], look_target: V3,
    pub happy_eyes: f32, pub mouth_open: f32, pub smile: f32, pub blush: f32, pub sleep_k: f32, pub surprise: f32,
    pub chew: f32, pub sour: f32, pub eager: f32, pub sad: f32, chew_t: f32, sour_t: f32, pub celebrate_t: f32,
    pet_t: f32, pet_cool: f32, pet_hand: Option<V3>,
    // tricks & digging
    pub trick_kind: u32, pub trick_t: f32, trick_yaw0: f32, trick_note_t: f32,
    dig_t: f32, dig_spot: Option<ForageSpot>,
    // progression appearance, stats & built island decor
    pub accessory: u32,
    pub pattern: u32,
    pub stage: u32,
    pub speed_mult: f32, pub bounce_mult: f32, pub charm_mult: f32,
    pub decor_mask: u32,
    decor_fx_t: f32,
    // mini-games
    pub play: Play, pub play_t: f32, pub score: i32, pub combo: u32, pub best_combo: u32, pub caught: u32, pub last_gain: i32,
    pub last_item: u32, pub rally: u32, pub hint_proximity: f32,
    spawn_t: f32, pub rush: Vec<RushBerry>, pub arena: V3,
    pub seek_round: u32, pub seek_phase: u32, pub seek_t: f32, seek_misses: u32, hide: Option<V3>, next_hint: f32,
    pub flutter: Vec<FlutterBug>,
    pub fish_round: u32, pub fish_phase: u32, pub fish_t: f32, fish_nibbles: u32, fish_next_nibble: f32, pub bobber: Option<V3>,
    // island forageables
    pub forage: Vec<ForageSpot>,
    forage_respawn_t: f32,
    // things
    pub berry: Option<(V3, V3, f32)>,
    pub ball: Option<(V3, V3, Q, f32)>, kicks: u32,
    pub particles: Vec<Particle>,
    pub critters: Vec<Critter>,
    pub ripples: Vec<(f32, f32, f32, f32)>,
    pub tap_mark: Option<(V3, f32)>,
    // needs and clock
    pub hunger: f32, pub energy: f32, pub happiness: f32,
    pub hour: f32,
    pub events: u32,
    // camera
    pub cam_yaw: f32, pub cam_pitch: f32, pub cam_dist: f32, pub focus: V3, cam_idle: f32,
    touch: Option<Touch>,
    pub view_w: f32, pub view_h: f32,
    pub cam: Cam,
}

impl Game {
    pub fn new(w: &World, aspect: f32) -> Game {
        let mut rng = Rng::new(w.seed as u64 ^ 0xB0BB1E);
        let pos = w.spawn;
        let yaw = rng.r(0.0, TAU);
        let mut g = Game {
            t: 0.0, rng: CRng::new(rng), pos, yaw, vel: [0.0; 3], speed: 0.0, feet: [Foot::default(); 4], last_pair: 0,
            mode: Mode::Idle, mode_t: 1.5, target: pos, has_target: false,
            sq: 1.0, sq_v: 0.0, lean: [0.0; 2], lean_v: [0.0; 2], nub: [0.0; 3], nub_v: [0.0; 3], prev_vel: [0.0; 3], wob: 0.0, wob_ph: 0.0, wob_dir: [0.0, 1.0, 0.0],
            body_h: STAND, body_hv: 0.0, hop_y: 0.0, hop_v: 0.0,
            blink: 0.0, next_blink: 2.0, look: [0.0; 2], look_target: [0.0; 3],
            happy_eyes: 0.0, mouth_open: 0.0, smile: 0.6, blush: 0.0, sleep_k: 0.0, surprise: 0.0,
            chew: 0.0, sour: 0.0, eager: 0.0, sad: 0.0, chew_t: 0.0, sour_t: 0.0, celebrate_t: 0.0,
            pet_t: 0.0, pet_cool: 0.0, pet_hand: None,
            trick_kind: 0, trick_t: 0.0, trick_yaw0: yaw, trick_note_t: 0.0,
            dig_t: 0.0, dig_spot: None,
            accessory: 0, pattern: 0, stage: 0,
            speed_mult: 1.0, bounce_mult: 1.0, charm_mult: 1.0,
            decor_mask: 0, decor_fx_t: 0.0,
            play: Play::None, play_t: 0.0, score: 0, combo: 0, best_combo: 0, caught: 0, last_gain: 0,
            last_item: 0, rally: 0, hint_proximity: 0.0,
            spawn_t: 0.0, rush: vec![], arena: pos,
            seek_round: 0, seek_phase: 0, seek_t: 0.0, seek_misses: 0, hide: None, next_hint: 0.0,
            flutter: vec![],
            fish_round: 0, fish_phase: 0, fish_t: 0.0, fish_nibbles: 0, fish_next_nibble: 0.0, bobber: None,
            forage: vec![], forage_respawn_t: 3.0,
            berry: None, ball: None, kicks: 0, particles: vec![], critters: vec![], ripples: vec![], tap_mark: None,
            hunger: 0.8, energy: 0.8, happiness: 0.8, hour: 13.0, events: 0,
            cam_yaw: yaw + PI + 0.5, cam_pitch: 0.38, cam_dist: 7.0, focus: add(pos, [0.0, 0.5, 0.0]), cam_idle: 0.0,
            touch: None, view_w: 390.0, view_h: 844.0,
            cam: Cam { eye: [0.0; 3], at: [0.0; 3], fov: 0.9, aspect, view: [0.0; 16], proj: [0.0; 16], vp: [0.0; 16] },
        };
        for k in 0..4 { let f = g.ideal_foot(w, k, 0.0); g.feet[k] = Foot { pos: f, from: f, to: f, t: 1.0, swing: false, dur: 0.2 }; }
        // butterflies by day, fireflies by night
        for k in 0..7 {
            let home = if w.patches.is_empty() { w.spawn } else { w.patches[k % w.patches.len()].0 };
            let col = [[1.0, 0.75, 0.2], [0.35, 0.65, 1.0], [1.0, 1.0, 0.95], [1.0, 0.5, 0.25], [0.8, 0.55, 1.0], [1.0, 0.85, 0.3], [0.45, 0.8, 1.0]][k];
            g.critters.push(Critter { p: add(home, [0.0, 1.0, 0.0]), v: [0.0; 3], home, col, phase: k as f32 * 1.7, kind: P_BUTTERFLY });
        }
        for k in 0..36 {
            let a = k as f32 * 2.39996; let r = 3.0 + (k as f32 * 0.37).fract() * 14.0;
            let c = if k % 3 == 0 { [w.pond_c[0], 0.0, w.pond_c[1]] } else { w.spawn };
            let x = c[0] + a.cos() * r; let z = c[2] + a.sin() * r;
            let home = [x, w.height(x, z).max(w.pond_level), z];
            g.critters.push(Critter { p: add(home, [0.0, 0.8, 0.0]), v: [0.0; 3], home, col: [0.75, 1.0, 0.35], phase: k as f32 * 0.77, kind: P_FIREFLY });
        }
        // populate initial sparkling island forageables & treasure mounds
        for _ in 0..7 { g.spawn_forage(w, false); }
        g.update_cam(w, 1.0);
        g
    }

    fn body_q(&self) -> Q { q_mul(q_yaw(self.yaw), q_mul(q_axis([1.0, 0.0, 0.0], self.lean[1]), q_axis([0.0, 0.0, 1.0], -self.lean[0]))) }
    pub fn fwd(&self) -> V3 { [self.yaw.sin(), 0.0, self.yaw.cos()] }
    pub fn right(&self) -> V3 { [self.yaw.cos(), 0.0, -self.yaw.sin()] }
    pub fn body_center(&self) -> V3 { add(self.pos, [0.0, self.body_h + self.hop_y, 0.0]) }
    /// where a foot wants to stand: under its hip, splayed a little, led by the velocity
    fn ideal_foot(&self, w: &World, k: usize, lead: f32) -> V3 {
        let hp = HIPS[k];
        // feet sit right at the rim of the blob so only their tips peek out
        let splay = 1.45;
        let off = add(mul(self.right(), hp[0] * splay), mul(self.fwd(), hp[2] * 1.35));
        let mut p = add(add(self.pos, off), mul(self.vel, lead));
        p[1] = w.height(p[0], p[2]).max(w.water_at(p[0], p[2]).unwrap_or(-99.0));
        p
    }

    pub fn set_mode(&mut self, m: Mode, t: f32) { self.mode = m; self.mode_t = t; }

    // ---------- input ----------
    pub fn touch(&mut self, w: &World, phase: i32, id: i64, x: f32, y: f32, vw: f32, vh: f32) {
        self.view_w = vw.max(1.0); self.view_h = vh.max(1.0);
        match phase {
            0 => {
                let on = self.hit_bubble(x, y);
                self.touch = Some(Touch { id, x, y, t: 0.0, moved: 0.0, on_bubble: on });
                self.cam_idle = 0.0;
            }
            1 => {
                let Some(tc) = self.touch.as_mut() else { return };
                if tc.id != id { return; }
                let (dx, dy) = (x - tc.x, y - tc.y);
                tc.moved += len2(dx, dy); tc.x = x; tc.y = y;
                if tc.on_bubble && tc.moved > 6.0 {
                    // petting: the hand slides over the jelly
                    let ray = self.ray(x, y);
                    let c = self.body_center();
                    let oc = sub(ray.0, c); let b = dot(oc, ray.1); let cc = dot(oc, oc) - 0.55 * 0.55;
                    let hand = if b * b - cc > 0.0 { add(ray.0, mul(ray.1, -b - (b * b - cc).sqrt())) } else { add(c, mul(norm(sub(ray.0, c)), 0.5)) };
                    self.pet_hand = Some(hand);
                    self.pet_t = 0.35;
                    let push = norm(sub(c, hand));
                    self.nub_v = add(self.nub_v, mul([push[0], 0.0, push[2]], 0.03 * len2(dx, dy).min(30.0)));
                    self.wob = (self.wob + 0.012 * len2(dx, dy).min(25.0)).min(0.6); self.wob_dir = norm(sub(hand, c));
                } else if !tc.on_bubble {
                    self.cam_yaw -= dx * 0.008;
                    self.cam_pitch = clamp(self.cam_pitch + dy * 0.006, 0.08, 1.25);
                    self.cam_idle = 0.0;
                }
            }
            2 => {
                let Some(tc) = self.touch.take() else { return };
                if tc.id != id { return; }
                if tc.moved < 14.0 && tc.t < 0.45 { self.tap(w, x, y, tc.on_bubble); }
                self.pet_hand = None;
            }
            _ => { self.touch = None; self.pet_hand = None; }
        }
    }
    pub fn zoom(&mut self, f: f32) { if f > 0.0 { self.cam_dist = clamp(self.cam_dist / f, 3.2, 16.0); self.cam_idle = 0.0; } }

    fn tap(&mut self, w: &World, x: f32, y: f32, on_bubble: bool) {
        if self.play == Play::Fish {
            self.fish_tap();
            return;
        }
        if self.play == Play::Seek {
            if self.seek_phase != 1 { return; }
            if on_bubble { self.found(None); return; }
            // a wrong guess: a little puff where the tap landed, and the round is worth a bit less
            self.seek_misses += 1;
            let (ro, rd) = self.ray(x, y);
            if let Some((p, _)) = w.raycast(ro, rd) {
                for _ in 0..6 { self.spawn(P_SPARK, add(p, [0.0, 0.15, 0.0]), [self.rng.r(-0.5, 0.5), self.rng.r(0.3, 0.9), self.rng.r(-0.5, 0.5)], 0.5, 0.07, [0.85, 0.85, 0.9]); }
            }
            return;
        }
        if self.play == Play::Flutter {
            if on_bubble {
                self.hop(5.2 * self.bounce_mult);
                self.events |= EV_HOP;
                return;
            }
            // if player tapped near a swooping butterfly, send Bubble underneath it and hop if already close!
            let (ro, rd) = self.ray(x, y);
            let hit_bug = self.flutter.iter().find_map(|b| {
                let oc = sub(b.p, ro);
                let proj = dot(oc, rd);
                if proj > 0.0 && len(sub(oc, mul(rd, proj))) < 0.75 { Some(b.p) } else { None }
            });
            if let Some(bp) = hit_bug {
                let gx = bp[0]; let gz = bp[2];
                if w.walkable(gx, gz) {
                    self.target = [gx, w.height(gx, gz), gz];
                    self.has_target = true;
                    self.set_mode(Mode::GoTo, 12.0);
                    self.look_target = bp;
                    if len2(gx - self.pos[0], gz - self.pos[2]) < 1.35 {
                        self.hop(5.2 * self.bounce_mult);
                        self.events |= EV_HOP;
                    }
                    return;
                }
            }
            if let Some((p, water)) = w.raycast(ro, rd) {
                if !water {
                    if let Some(b) = self.nearest_walkable(w, p) {
                        self.target = b; self.has_target = true; self.set_mode(Mode::GoTo, 12.0);
                        self.tap_mark = Some((b, 0.0));
                        self.look_target = b;
                    }
                }
            }
            return;
        }
        if on_bubble {
            self.events |= EV_POKED;
            self.surprise = 1.0; self.wob = 0.9; self.wob_dir = norm(sub(self.body_center(), self.cam.eye));
            self.sq_v -= 4.0;
            if self.mode == Mode::Sleep { self.sq_v -= 2.0; return; }
            if self.mode == Mode::Idle || self.mode == Mode::Wander { self.hop(4.2 * self.bounce_mult); self.events |= EV_HOP; }
            let c = self.body_center();
            for _ in 0..5 { self.spawn(P_SPARK, add(c, [self.rng.r(-0.3, 0.3), 0.3, self.rng.r(-0.3, 0.3)]), [self.rng.r(-0.6, 0.6), self.rng.r(0.8, 1.6), self.rng.r(-0.6, 0.6)], 0.7, 0.09, [1.0, 0.95, 0.7]); }
            return;
        }
        let (ro, rd) = self.ray(x, y);
        // in free roam, check if the player tapped a nearby butterfly or firefly to befriend it!
        if self.play == Play::None && self.mode != Mode::Sleep && self.mode != Mode::ToBed {
            let day = sstep(5.5, 7.5, self.hour) * sstep(20.0, 18.0, self.hour);
            for (ci, c) in self.critters.iter().enumerate() {
                let vis = if c.kind == P_BUTTERFLY { day } else { 1.0 - day };
                if vis < 0.25 { continue; }
                let oc = sub(c.p, ro);
                let proj = dot(oc, rd);
                if proj > 0.0 && proj < 18.0 {
                    let perp = len(sub(oc, mul(rd, proj)));
                    if perp < 0.55 {
                        let cp = c.p;
                        let ccol = c.col;
                        let is_fly = c.kind == P_FIREFLY;
                        let item = if is_fly { 14 } else { 10 + (ci as u32 % 4) };
                        self.last_item = item;
                        self.events |= EV_CRITTER | EV_HOP;
                        self.look_target = cp;
                        self.hop(4.0 * self.bounce_mult);
                        self.celebrate_t = 0.7;
                        for _ in 0..10 {
                            self.spawn(P_SPARK, cp, [self.rng.r(-1.1, 1.1), self.rng.r(0.5, 1.6), self.rng.r(-1.1, 1.1)], 0.85, 0.1, ccol);
                        }
                        self.spawn(P_HEART, add(cp, [0.0, 0.2, 0.0]), [0.0, 0.6, 0.0], 1.4, 0.14, [1.0, 0.45, 0.6]);
                        // nudge the critter to flutter happily upward & away
                        self.critters[ci].v = [self.rng.r(-1.5, 1.5), 2.2, self.rng.r(-1.5, 1.5)];
                        return;
                    }
                }
            }
        }
        let Some((p, water)) = w.raycast(ro, rd) else { return };
        if water {
            self.splash(p, 1.0);
            self.events |= EV_SPLASH;
            if self.mode != Mode::Sleep && len(sub(p, self.pos)) < 12.0 { self.look_target = p; self.surprise = 0.6; }
            return;
        }
        if self.mode == Mode::Sleep || self.mode == Mode::ToBed { return; }
        // interactive Ball Fetch: when the ball is out in free roam, tapping flings the ball toward your tap!
        if self.play == Play::None {
            if let Some((bp, _, q, _)) = self.ball {
                let d_tap = len2(p[0] - bp[0], p[2] - bp[2]);
                if d_tap > 0.8 && d_tap < 22.0 && len2(p[0] - self.pos[0], p[2] - self.pos[2]) < 20.0 {
                    let dir = norm([p[0] - bp[0], 0.0, p[2] - bp[2]]);
                    let speed = clamp(d_tap * 1.15, 2.8, 7.5);
                    let vy = clamp(2.4 + d_tap * 0.28, 2.5, 5.2);
                    let nv = [dir[0] * speed, vy, dir[2] * speed];
                    self.ball = Some((add(bp, [0.0, 0.08, 0.0]), nv, q, 0.0));
                    self.set_mode(Mode::Ball, 30.0);
                    self.events |= EV_BALL_THROW;
                    self.tap_mark = Some((p, 0.0));
                    self.look_target = p;
                    return;
                }
            }
            // if tapped near a sparkling forageable / treasure mound, snap target directly onto it!
            if let Some(spot) = self.forage.iter().min_by(|a, b| {
                len2(a.p[0] - p[0], a.p[2] - p[2]).partial_cmp(&len2(b.p[0] - p[0], b.p[2] - p[2])).unwrap()
            }).copied() {
                if len2(spot.p[0] - p[0], spot.p[2] - p[2]) < 1.35 {
                    self.target = spot.p; self.has_target = true; self.set_mode(Mode::GoTo, 30.0);
                    self.tap_mark = Some((spot.p, 0.0));
                    self.look_target = spot.p;
                    return;
                }
            }
        }
        if let Some(b) = self.nearest_walkable(w, p) {
            self.target = b; self.has_target = true; self.set_mode(Mode::GoTo, 30.0);
            self.tap_mark = Some((b, 0.0));
            self.look_target = b;
        }
    }

    fn nearest_walkable(&self, w: &World, p: V3) -> Option<V3> {
        for r in [0.0f32, 0.5, 1.0, 1.6] {
            for k in 0..8 {
                let a = k as f32 * TAU / 8.0;
                let q = [p[0] + a.cos() * r, p[2] + a.sin() * r];
                if w.walkable(q[0], q[1]) { return Some([q[0], w.height(q[0], q[1]), q[1]]); }
            }
        }
        None
    }

    pub fn splash(&mut self, p: V3, k: f32) {
        self.ripples.push((p[0], p[2], self.t, k));
        if self.ripples.len() > 4 { self.ripples.remove(0); }
        for _ in 0..(10.0 * k) as usize {
            let a = self.rng.r(0.0, TAU); let s = self.rng.r(0.6, 1.8) * k;
            self.spawn(P_DROP, add(p, [0.0, 0.05, 0.0]), [a.cos() * s * 0.6, self.rng.r(1.6, 3.0) * k, a.sin() * s * 0.6], self.rng.r(0.6, 1.0), self.rng.r(0.03, 0.06), [0.8, 0.9, 1.0]);
        }
    }

    pub fn action(&mut self, w: &World, a: i32) {
        match a {
            1 => { // feed: a berry drops from the sky a little in front of Bubble, toward the camera
                if self.mode == Mode::Sleep || self.mode == Mode::ToBed || self.play != Play::None { return; }
                let to_cam = norm([self.cam.eye[0] - self.pos[0], 0.0, self.cam.eye[2] - self.pos[2]]);
                let side = [-to_cam[2], 0.0, to_cam[0]];
                let mut spot = add(self.pos, add(mul(to_cam, 1.6), mul(side, self.rng.r(-0.8, 0.8))));
                if !w.walkable(spot[0], spot[2]) { spot = add(self.pos, mul(self.fwd(), 1.2)); }
                spot[1] = w.height(spot[0], spot[2]) + 3.5;
                self.berry = Some((spot, [0.0, -1.0, 0.0], 0.0));
                self.look_target = spot; self.surprise = 0.4;
                self.set_mode(Mode::Food, 12.0);
            }
            2 => { // play: the ball bounces in from the camera side for interactive Fetch & Keepy-Uppy!
                if self.mode == Mode::Sleep || self.mode == Mode::ToBed || self.play != Play::None { return; }
                let to_cam = norm([self.cam.eye[0] - self.pos[0], 0.0, self.cam.eye[2] - self.pos[2]]);
                let side = [-to_cam[2], 0.0, to_cam[0]];
                let start = add(add(self.pos, mul(to_cam, 2.2)), [0.0, 1.8, 0.0]);
                let v = add(mul(to_cam, -2.4), add(mul(side, self.rng.r(-1.0, 1.0)), [0.0, 2.2, 0.0]));
                self.ball = Some((add(start, mul(side, 0.3)), v, [0.0, 0.0, 0.0, 1.0], 0.0));
                self.kicks = 0; self.rally = 0;
                self.set_mode(Mode::Ball, 35.0);
                self.surprise = 0.5;
                self.events |= EV_BALL_THROW;
            }
            3 => { // rest: walk home and curl up
                if self.mode == Mode::Sleep || self.play != Play::None { return; }
                self.target = w.nest; self.has_target = true; self.set_mode(Mode::ToBed, 60.0);
            }
            4 => { if self.mode == Mode::Sleep || self.mode == Mode::ToBed { self.wake(); } }
            5 => self.start_rush(w),
            6 => self.start_seek(w),
            7 => self.stop_play(),
            8 => { if self.mode != Mode::Sleep { self.celebrate_t = 2.6; } }
            9 => self.start_flutter(w),
            10 => self.start_fish(w),
            11..=15 => self.start_trick(w, (a - 10) as u32),
            _ => {}
        }
    }
    fn wake(&mut self) {
        if self.mode == Mode::Sleep { self.events |= EV_WOKE; }
        self.set_mode(Mode::Wake, 1.4); self.sq_v += 3.0;
    }
    fn hop(&mut self, v: f32) { if self.hop_y <= 0.001 { self.hop_v = v; self.sq_v -= 3.0; } }

    // ---------- tricks & foraging ----------
    fn start_trick(&mut self, w: &World, kind: u32) {
        if self.mode == Mode::Sleep || self.mode == Mode::ToBed || self.play != Play::None { return; }
        self.events |= EV_TRICK;
        self.trick_kind = kind;
        self.trick_yaw0 = self.yaw;
        self.trick_note_t = 0.0;
        let c = self.body_center();
        match kind {
            1 => { // Spin Hop
                self.trick_t = 0.95;
                self.hop(5.0 * self.bounce_mult);
                self.events |= EV_HOP;
                for _ in 0..10 {
                    let col = [[1.0, 0.85, 0.3], [0.5, 0.85, 1.0], [1.0, 0.5, 0.78]][self.rng.i(3)];
                    self.spawn(P_SPARK, add(c, [0.0, 0.25, 0.0]), [self.rng.r(-1.2, 1.2), self.rng.r(0.8, 2.0), self.rng.r(-1.2, 1.2)], 0.9, 0.1, col);
                }
            }
            2 => { // Sing a Song
                self.trick_t = 3.2;
                self.has_target = false;
                self.set_mode(Mode::Idle, 3.5);
                self.look_target = self.cam.eye;
            }
            3 => { // Sniff & Dig: guide Bubble straight to the nearest forageable or spawn a buried treasure nearby!
                self.trick_t = 0.9;
                if self.forage.iter().all(|f| len2(f.p[0] - self.pos[0], f.p[2] - self.pos[2]) > 14.0) {
                    self.spawn_forage(w, true);
                }
                if let Some(spot) = self.forage.iter().min_by(|a, b| {
                    len2(a.p[0] - self.pos[0], a.p[2] - self.pos[2]).partial_cmp(&len2(b.p[0] - self.pos[0], b.p[2] - self.pos[2])).unwrap()
                }).copied() {
                    self.target = spot.p; self.has_target = true; self.set_mode(Mode::GoTo, 25.0);
                    self.look_target = spot.p;
                    self.tap_mark = Some((spot.p, 0.0));
                    for _ in 0..8 {
                        self.spawn(P_SPARK, add(spot.p, [0.0, 0.2, 0.0]), [self.rng.r(-0.5, 0.5), self.rng.r(0.8, 1.7), self.rng.r(-0.5, 0.5)], 1.1, 0.12, [1.0, 0.86, 0.3]);
                    }
                }
            }
            4 => { // Jelly Pancake Boing
                self.trick_t = 1.25;
                self.has_target = false;
                self.sq_v -= 7.5;
                self.wob = 0.85;
            }
            _ => { // Happy Zoomies
                self.trick_t = 3.0;
                self.arena = self.pos;
                self.events |= EV_GIGGLE;
                self.set_mode(Mode::Idle, 3.4);
            }
        }
    }

    fn trick_step(&mut self, w: &World, dt: f32) {
        if self.trick_t <= 0.0 { self.trick_kind = 0; return; }
        let prev = self.trick_t;
        self.trick_t = (self.trick_t - dt).max(0.0);
        let c = self.body_center();
        match self.trick_kind {
            1 => { // Spin Hop: smooth 360 spin while airborne
                let p = 1.0 - self.trick_t / 0.95;
                self.yaw = self.trick_yaw0 + p * TAU;
            }
            2 => { // Sing a Song: rhythmic floating music notes & cheerful hops
                self.trick_note_t -= dt;
                if self.trick_note_t <= 0.0 {
                    self.trick_note_t = 0.36;
                    let col = [[1.0, 0.82, 0.35], [1.0, 0.52, 0.72], [0.52, 0.88, 1.0]][self.rng.i(3)];
                    self.spawn(P_NOTE, add(c, [self.rng.r(-0.2, 0.2), 0.42, 0.0]), [self.rng.r(-0.22, 0.22), 0.65, self.rng.r(-0.22, 0.22)], 1.6, 0.14, col);
                    self.sq_v -= 1.6;
                }
                if prev > 1.6 && self.trick_t <= 1.6 {
                    self.spawn(P_HEART, add(c, [0.0, 0.48, 0.0]), [0.0, 0.6, 0.0], 1.5, 0.15, [1.0, 0.4, 0.58]);
                }
            }
            4 => { // Jelly Pancake Boing: squash for first 0.35s, then launch super high!
                if prev > 0.9 && self.trick_t <= 0.9 {
                    self.hop(6.1 * self.bounce_mult);
                    self.events |= EV_HOP;
                    self.wob = 1.0;
                    for _ in 0..12 {
                        self.spawn(P_SPARK, add(c, [0.0, 0.1, 0.0]), [self.rng.r(-1.4, 1.4), self.rng.r(1.0, 2.3), self.rng.r(-1.4, 1.4)], 0.85, 0.1, [1.0, 0.92, 0.5]);
                    }
                }
            }
            5 => { // Happy Zoomies: playful figure-8 chase around the clearing
                let ang = (3.0 - self.trick_t) * 3.2;
                let tx = self.arena[0] + ang.sin() * 2.4;
                let tz = self.arena[2] + (ang * 2.0).sin() * 1.4;
                if w.walkable(tx, tz) {
                    self.target = [tx, w.height(tx, tz), tz];
                    self.has_target = true;
                }
                self.trick_note_t -= dt;
                if self.trick_note_t <= 0.0 {
                    self.trick_note_t = 0.28;
                    self.spawn(P_HEART, add(c, [0.0, 0.35, 0.0]), [0.0, 0.5, 0.0], 1.0, 0.11, [1.0, 0.45, 0.65]);
                }
                if self.trick_t <= 0.0 { self.has_target = false; self.hop(3.5 * self.bounce_mult); }
            }
            _ => {}
        }
    }

    fn spawn_forage(&mut self, w: &World, near_bubble: bool) {
        if self.forage.len() >= 8 { return; }
        for tries in 0..45 {
            let (x, z) = if near_bubble {
                let a = self.rng.r(0.0, TAU); let d = self.rng.r(2.8, 7.5);
                (self.pos[0] + a.cos() * d, self.pos[2] + a.sin() * d)
            } else if tries < 15 && self.forage.len() < 3 {
                // keep a few right around the spawn/path so players discover them naturally!
                let a = self.rng.r(0.0, TAU); let d = self.rng.r(3.2, 9.5);
                (w.spawn[0] + a.cos() * d, w.spawn[2] + a.sin() * d)
            } else {
                let a = self.rng.r(0.0, TAU); let d = self.rng.r(5.0, 26.0);
                (w.spawn[0] + a.cos() * d, w.spawn[2] + a.sin() * d)
            };
            if !w.walkable(x, z) { continue; }
            if len2(x - self.pos[0], z - self.pos[2]) < 2.2 { continue; }
            if self.forage.iter().any(|f| len2(f.p[0] - x, f.p[2] - z) < 3.0) { continue; }
            let h = w.height(x, z);
            // choose biome-flavored item or buried treasure mound!
            let (mesh_kind, item_id) = if near_bubble || self.rng.chance(0.32) {
                // buried treasure mound -> yields treasures 5..9
                let rare = self.rng.chance(0.14 * self.charm_mult);
                let tid = if rare { 9 } else { 5 + self.rng.i(4) as u32 };
                (4, tid)
            } else if h < 0.9 {
                (0, 0) // pearly seashell near beach
            } else if h > 2.3 {
                (if self.rng.chance(0.5) { 1 } else { 3 }, if self.rng.chance(0.5) { 1 } else { 3 }) // glowing mushroom or golden acorn
            } else {
                let r = self.rng.f();
                if r < 0.14 * self.charm_mult { (2, 4) } // rare moonpetal blossom
                else if r < 0.5 { (2, 2) } // four-leaf clover
                else if r < 0.78 { (1, 1) } // glowcap toadstool
                else { (3, 3) } // golden acorn
            };
            self.forage.push(ForageSpot {
                p: [x, h, z], mesh_kind, item_id,
                spin: self.rng.r(0.0, TAU),
                spark_t: self.rng.r(0.2, 1.4),
            });
            return;
        }
    }

    fn forage_step(&mut self, w: &World, dt: f32) {
        // active digging animation
        if self.dig_t > 0.0 {
            self.dig_t -= dt;
            self.has_target = false;
            self.sq_v -= (self.t * 28.0).sin() * 14.0 * dt;
            if self.rng.chance(dt * 12.0) {
                let c = self.pos;
                self.spawn(P_SPARK, add(c, [self.rng.r(-0.2, 0.2), 0.12, self.rng.r(-0.2, 0.2)]),
                    [self.rng.r(-0.9, 0.9), self.rng.r(0.7, 1.5), self.rng.r(-0.9, 0.9)], 0.55, 0.08, [0.7, 0.5, 0.3]);
            }
            if self.dig_t <= 0.0 {
                if let Some(spot) = self.dig_spot.take() {
                    self.complete_forage(spot);
                }
            }
            return;
        }
        if self.play != Play::None { return; }
        self.forage_respawn_t -= dt;
        if self.forage_respawn_t <= 0.0 {
            self.forage_respawn_t = 10.0;
            if self.forage.len() < 7 { self.spawn_forage(w, false); }
        }
        // gentle sparkles on forageables + pickup when Bubble gets close!
        let mut pick: Option<usize> = None;
        for i in 0..self.forage.len() {
            self.forage[i].spark_t -= dt;
            if self.forage[i].spark_t <= 0.0 {
                self.forage[i].spark_t = self.rng.r(0.9, 1.8);
                let fp = self.forage[i].p;
                let col = if self.forage[i].mesh_kind == 4 { [1.0, 0.86, 0.32] } else { [0.95, 0.98, 0.7] };
                if len2(fp[0] - self.pos[0], fp[2] - self.pos[2]) < 24.0 {
                    self.spawn(P_SPARK, add(fp, [0.0, 0.22, 0.0]), [self.rng.r(-0.15, 0.15), 0.45, self.rng.r(-0.15, 0.15)], 1.0, 0.09, col);
                }
            }
            if self.mode != Mode::Sleep && self.mode != Mode::ToBed {
                let d = len2(self.forage[i].p[0] - self.pos[0], self.forage[i].p[2] - self.pos[2]);
                if d < 0.78 { pick = Some(i); break; }
            }
        }
        if let Some(idx) = pick {
            let spot = self.forage.remove(idx);
            if spot.mesh_kind == 4 {
                self.dig_spot = Some(spot);
                self.dig_t = 0.68;
                self.events |= EV_DIG;
                self.has_target = false;
                self.look_target = spot.p;
            } else {
                self.complete_forage(spot);
            }
        }
    }

    fn complete_forage(&mut self, spot: ForageSpot) {
        self.last_item = spot.item_id;
        self.events |= EV_FORAGED | EV_HOP;
        if spot.item_id == 4 || spot.item_id == 9 { self.events |= EV_GOLD; }
        self.hop(3.9 * self.bounce_mult);
        self.surprise = 0.6;
        self.celebrate_t = 0.85;
        let col = if spot.mesh_kind == 4 { [1.0, 0.85, 0.28] } else { [0.7, 1.0, 0.8] };
        for _ in 0..12 {
            self.spawn(P_SPARK, add(spot.p, [0.0, 0.25, 0.0]), [self.rng.r(-1.2, 1.2), self.rng.r(0.8, 2.2), self.rng.r(-1.2, 1.2)], 0.95, 0.1, col);
        }
        self.spawn(P_HEART, add(self.body_center(), [0.0, 0.45, 0.0]), [0.0, 0.65, 0.0], 1.5, 0.15, [1.0, 0.45, 0.6]);
    }

    // ---------- mini-games ----------
    fn clear_play(&mut self) {
        for b in std::mem::take(&mut self.rush) { self.pop(b.p, b.kind); }
        self.flutter.clear();
        self.bobber = None;
        self.play = Play::None; self.hide = None;
        self.cam_dist = 7.0; self.cam_pitch = 0.38;
    }
    fn pop(&mut self, p: V3, kind: u32) {
        let col = berry_col(kind);
        for _ in 0..5 { self.spawn(P_SPARK, add(p, [0.0, 0.12, 0.0]), [self.rng.r(-0.6, 0.6), self.rng.r(0.4, 1.1), self.rng.r(-0.6, 0.6)], 0.5, 0.06, col); }
    }
    /// ends a game early, with no score
    fn stop_play(&mut self) {
        if self.play == Play::None { return; }
        self.clear_play();
        self.has_target = false;
        if self.mode != Mode::Sleep { self.set_mode(Mode::Idle, 2.0); }
    }
    /// a game ran its course: the score stays readable until the next game starts
    fn finish_play(&mut self) {
        self.clear_play();
        self.events |= EV_GAME_OVER;
        self.has_target = false; self.set_mode(Mode::Idle, 2.5);
        self.celebrate_t = 2.0;
    }
    fn reset_play(&mut self) {
        self.score = 0; self.combo = 0; self.best_combo = 0; self.caught = 0; self.last_gain = 0;
        self.seek_round = 0; self.seek_phase = 0; self.seek_t = 0.0; self.seek_misses = 0;
        self.fish_round = 0; self.fish_phase = 0; self.fish_t = 0.0; self.fish_nibbles = 0; self.bobber = None;
        self.flutter.clear(); self.hint_proximity = 0.0;
        self.berry = None; self.ball = None; self.pet_t = 0.0; self.trick_t = 0.0; self.dig_t = 0.0; self.dig_spot = None;
    }
    /// Berry Rush: berries rain onto the meadow for 45 seconds. Tap the ground to send Bubble after them; gold ones are
    /// worth five, sour ones cost three and break the streak, and every five in a row adds to the multiplier.
    fn start_rush(&mut self, _w: &World) {
        if self.mode == Mode::Sleep || self.mode == Mode::ToBed { self.events |= EV_WOKE; }
        self.clear_play(); self.reset_play();
        self.play = Play::Rush; self.play_t = RUSH_TIME; self.spawn_t = 1.4;
        self.arena = self.pos; self.has_target = false;
        self.set_mode(Mode::Idle, 1.0e3);
        self.cam_dist = 8.0; self.cam_pitch = 0.78; self.cam_idle = 0.0;
        self.surprise = 0.7; self.hop(3.4);
    }
    fn rush_step(&mut self, w: &World, dt: f32) {
        self.play_t -= dt;
        if self.play_t > 1.0 {
            self.spawn_t -= dt;
            if self.spawn_t <= 0.0 {
                let prog = 1.0 - self.play_t / RUSH_TIME;
                self.spawn_t = mix(1.3, 0.62, prog) * self.rng.r(0.75, 1.25);
                let r = self.rng.f();
                let kind = if r < 0.1 { B_GOLD } else if r < 0.22 + 0.14 * prog { B_SOUR } else { B_RED };
                let c = lerp3(self.arena, self.pos, 0.5);
                for _ in 0..24 {
                    let a = self.rng.r(0.0, TAU); let d = self.rng.r(1.3, 4.3);
                    let (x, z) = (c[0] + a.cos() * d, c[2] + a.sin() * d);
                    if !w.walkable(x, z) || len2(x - self.pos[0], z - self.pos[2]) < 1.2 { continue; }
                    if self.rush.iter().any(|b| len2(b.p[0] - x, b.p[2] - z) < 0.9) { continue; }
                    let g = w.height(x, z);
                    let spin = self.rng.r(0.0, TAU);
                    self.rush.push(RushBerry { p: [x, g + 5.5, z], v: [0.0, -1.5, 0.0], kind, ground_t: 0.0, landed: false, spin, ground: g });
                    break;
                }
            }
        }
        let c = self.body_center();
        let mut i = 0;
        while i < self.rush.len() {
            let mut b = self.rush[i];
            let g = b.ground;
            b.v[1] -= 9.8 * dt; b.p[1] += b.v[1] * dt;
            if b.p[1] <= g {
                b.p[1] = g;
                if !b.landed { b.landed = true; b.v[1] = 1.3; } else { b.v[1] = 0.0; }
            }
            if b.landed { b.ground_t += dt; }
            let near = len2(b.p[0] - self.pos[0], b.p[2] - self.pos[2]) < 0.55 && b.p[1] < c[1] + 0.4;
            if near { self.rush.remove(i); self.rush_catch(b); continue; }
            if b.ground_t > berry_life(b.kind) {
                self.rush.remove(i);
                self.pop(b.p, b.kind);
                if b.kind != B_SOUR { self.combo = 0; self.events |= EV_MISSED; }
                continue;
            }
            self.rush[i] = b; i += 1;
        }
        if self.play_t <= 0.0 { self.play_t = 0.0; self.finish_play(); }
    }
    fn rush_catch(&mut self, b: RushBerry) {
        let c = self.body_center();
        self.sq_v -= 3.5; self.wob = 0.55; self.wob_dir = [0.0, 1.0, 0.0]; self.chew_t = 0.75;
        if b.kind == B_SOUR {
            self.score = (self.score - 3).max(0); self.combo = 0; self.last_gain = -3;
            self.sour_t = 1.5; self.events |= EV_SOUR; self.wob = 0.9;
            for _ in 0..9 { self.spawn(P_SPARK, add(c, [self.rng.r(-0.25, 0.25), 0.2, self.rng.r(-0.25, 0.25)]), [self.rng.r(-0.7, 0.7), self.rng.r(0.3, 1.0), self.rng.r(-0.7, 0.7)], 0.8, 0.1, [0.55, 0.85, 0.25]); }
            return;
        }
        self.combo += 1; self.best_combo = self.best_combo.max(self.combo); self.caught += 1;
        let mult = (1 + self.combo / 5).min(4) as i32;
        let base = if b.kind == B_GOLD { 5 } else { 1 };
        self.last_gain = base * mult; self.score += self.last_gain;
        self.events |= EV_CAUGHT;
        let col = berry_col(b.kind);
        let n = if b.kind == B_GOLD { self.events |= EV_GOLD; 12 } else { 5 };
        for _ in 0..n { self.spawn(P_SPARK, add(c, [0.0, 0.25, 0.0]), [self.rng.r(-0.8, 0.8), self.rng.r(0.8, 1.8), self.rng.r(-0.8, 0.8)], 0.8, 0.09, col); }
        if self.combo % 5 == 0 {
            for k in 0..3 { self.spawn(P_HEART, add(c, [(k as f32 - 1.0) * 0.2, 0.45, 0.0]), [(k as f32 - 1.0) * 0.2, 0.7, 0.0], 1.3, 0.14, [1.0, 0.4, 0.55]); }
            self.hop(2.6);
        }
    }

    /// Hide and Seek: Bubble hides behind a bush or rock while the player counts, then the player looks around the
    /// island and taps him. Quicker finds score more; wrong guesses cost a little. Three rounds.
    fn start_seek(&mut self, w: &World) {
        self.clear_play(); self.reset_play();
        self.play = Play::Seek;
        self.arena = self.pos;
        self.cam_dist = 9.0; self.cam_pitch = 0.42; self.cam_idle = 0.0;
        self.begin_hide(w);
    }
    fn begin_hide(&mut self, w: &World) {
        self.seek_round += 1; self.seek_phase = 0; self.seek_t = HIDE_TIME; self.seek_misses = 0;
        self.has_target = false; self.set_mode(Mode::Idle, 1.0e3);
        let prev = self.pos;
        let spot = self.pick_hide(w, prev);
        self.hide = Some(spot);
        // he scurries off while the player's eyes are closed
        self.pos = spot; self.vel = [0.0; 3]; self.speed = 0.0;
        let fx = sub(self.arena, spot);
        self.yaw = fx[0].atan2(fx[2]);
        for k in 0..4 { let f = self.ideal_foot(w, k, 0.0); self.feet[k] = Foot { pos: f, from: f, to: f, t: 1.0, swing: false, dur: 0.2 }; }
        self.body_h = STAND; self.body_hv = 0.0; self.hop_y = 0.0; self.hop_v = 0.0;
        self.look_target = add(self.arena, [0.0, 0.5, 0.0]);
        self.next_hint = 7.0;
    }
    fn pick_hide(&mut self, w: &World, prev: V3) -> V3 {
        let eye = [self.cam.eye[0], self.cam.eye[2]];
        let a0 = self.arena;
        for tries in 0..60 {
            let Some(o) = (if w.hides.is_empty() { None } else { Some(w.hides[self.rng.i(w.hides.len())]) }) else { break };
            let d = len2(o[0] - a0[0], o[1] - a0[2]);
            let (lo, hi) = if tries < 40 { (3.5, 10.0) } else { (2.5, 14.0) };
            if d < lo || d > hi { continue; }
            // mostly somewhere in front of the player, so a look around the view finds him
            let cf = norm([self.cam.at[0] - eye[0], 0.0, self.cam.at[2] - eye[1]]);
            let ahead = (o[0] - eye[0]) * cf[0] + (o[1] - eye[1]) * cf[2];
            if tries < 30 && ahead < 3.0 { continue; }
            // behind it as the camera sees it now, or from another side (the player will look around)
            let from = if self.rng.chance(0.55) { eye } else { let a = self.rng.r(0.0, TAU); [a0[0] + a.cos() * 8.0, a0[2] + a.sin() * 8.0] };
            let away = norm([o[0] - from[0], 0.0, o[1] - from[1]]);
            let side = [-away[2], 0.0, away[0]];
            for s in [0.0f32, 0.25, -0.25] {
                let dd = o[2] + 0.5;
                let (x, z) = (o[0] + away[0] * dd + side[0] * s, o[1] + away[2] * dd + side[2] * s);
                if !w.walkable(x, z) || len2(x - prev[0], z - prev[2]) < 2.5 { continue; }
                return [x, w.height(x, z), z];
            }
        }
        // nothing to hide behind nearby: somewhere off to the side, out of view
        for _ in 0..60 {
            let a = self.rng.r(0.0, TAU); let d = self.rng.r(5.0, 9.0);
            let (x, z) = (a0[0] + a.cos() * d, a0[2] + a.sin() * d);
            if w.walkable(x, z) { return [x, w.height(x, z), z]; }
        }
        self.pos
    }
    fn found(&mut self, gain: Option<i32>) {
        let secs = self.seek_t;
        self.last_gain = gain.unwrap_or_else(|| (100 - (secs * 2.5) as i32 - 10 * self.seek_misses as i32).max(10));
        self.score += self.last_gain;
        self.events |= EV_FOUND;
        self.seek_phase = 2; self.seek_t = 2.6;
        self.surprise = 1.0; self.sq_v -= 4.0; self.wob = 0.8; self.hop(4.4);
        let c = self.body_center();
        for _ in 0..10 { self.spawn(P_SPARK, add(c, [0.0, 0.3, 0.0]), [self.rng.r(-1.0, 1.0), self.rng.r(1.0, 2.0), self.rng.r(-1.0, 1.0)], 0.9, 0.1, [1.0, 0.9, 0.5]); }
        for k in 0..3 { self.spawn(P_HEART, add(c, [(k as f32 - 1.0) * 0.25, 0.5, 0.0]), [(k as f32 - 1.0) * 0.2, 0.6, 0.0], 1.6, 0.15, [1.0, 0.4, 0.55]); }
    }
    fn seek_step(&mut self, w: &World, dt: f32) {
        match self.seek_phase {
            0 => { self.seek_t -= dt; if self.seek_t <= 0.0 { self.seek_phase = 1; self.seek_t = 0.0; } }
            1 => {
                self.seek_t += dt;
                self.has_target = false;
                // how closely the camera is facing Bubble (used to make giggles warmer/louder!)
                let cam_fwd = norm([self.cam.at[0] - self.cam.eye[0], 0.0, self.cam.at[2] - self.cam.eye[2]]);
                let to_bub = norm([self.pos[0] - self.cam.eye[0], 0.0, self.pos[2] - self.cam.eye[2]]);
                self.hint_proximity = sat(dot(cam_fwd, to_bub) * 0.5 + 0.5);
                // giggles give him away after a while, then little hops
                if self.seek_t > self.next_hint {
                    self.next_hint = self.seek_t + if self.seek_t > 22.0 { 2.5 } else { 3.8 };
                    self.events |= EV_GIGGLE;
                    let c = self.body_center();
                    for k in 0..2 { self.spawn(P_NOTE, add(c, [0.1 * k as f32, 0.45, 0.0]), [self.rng.r(-0.2, 0.2), 0.55, self.rng.r(-0.2, 0.2)], 1.8, 0.13, [1.0, 0.85, 0.4]); }
                    self.wob = 0.5; self.sq_v -= 2.0;
                    if self.seek_t > 22.0 { self.hop(3.2 * self.bounce_mult); }
                }
                if self.seek_t > SEEK_GIVE_UP { self.found(Some(5)); }
            }
            _ => {
                self.seek_t -= dt;
                if self.seek_t <= 0.0 {
                    if self.seek_round >= SEEK_ROUNDS { self.finish_play(); } else { self.arena = self.pos; self.begin_hide(w); }
                }
            }
        }
    }

    /// Butterfly Flutter: magical pastel & rare rainbow butterflies swoop around the meadow for 40s.
    /// Tap the ground to dash beneath them, and tap Bubble (or let him leap automatically) to boop & catch!
    fn start_flutter(&mut self, w: &World) {
        if self.mode == Mode::Sleep || self.mode == Mode::ToBed { self.events |= EV_WOKE; }
        self.clear_play(); self.reset_play();
        self.play = Play::Flutter; self.play_t = FLUTTER_TIME; self.spawn_t = 0.2;
        self.arena = self.pos; self.has_target = false;
        self.set_mode(Mode::Idle, 1.0e3);
        self.cam_dist = 8.4; self.cam_pitch = 0.62; self.cam_idle = 0.0;
        self.surprise = 0.7; self.hop(3.8 * self.bounce_mult); self.events |= EV_HOP;
        for _ in 0..5 { self.spawn_flutter_bug(w); }
    }
    fn spawn_flutter_bug(&mut self, w: &World) {
        if self.flutter.len() >= 6 { return; }
        let c = lerp3(self.arena, self.pos, 0.45);
        for _ in 0..24 {
            let a = self.rng.r(0.0, TAU); let d = self.rng.r(1.6, 5.2);
            let (x, z) = (c[0] + a.cos() * d, c[2] + a.sin() * d);
            if !w.walkable(x, z) { continue; }
            let g = w.height(x, z);
            let rare = self.rng.chance(0.14 * self.charm_mult);
            let palette = [[1.0, 0.72, 0.22], [0.35, 0.72, 1.0], [1.0, 0.96, 0.92], [1.0, 0.48, 0.35]];
            let pick = self.rng.i(4);
            let col = if rare { [1.0, 0.88, 0.32] } else { palette[pick] };
            let item_id = if rare { 15 } else { 10 + pick as u32 };
            let home = [x, g + self.rng.r(0.55, 1.05), z];
            self.flutter.push(FlutterBug { p: home, home, col, phase: self.rng.r(0.0, TAU), rare, item_id, life: self.rng.r(7.5, 11.5) });
            return;
        }
    }
    fn flutter_step(&mut self, w: &World, dt: f32) {
        self.play_t -= dt;
        self.spawn_t -= dt;
        if self.play_t > 1.2 && self.spawn_t <= 0.0 {
            self.spawn_t = 1.1;
            self.spawn_flutter_bug(w);
        }
        let bc = self.body_center();
        let mut i = 0;
        while i < self.flutter.len() {
            let mut b = self.flutter[i];
            b.phase += dt * if b.rare { 2.5 } else { 1.7 };
            b.life -= dt;
            let ox = b.phase.sin() * if b.rare { 1.4 } else { 1.0 };
            let oz = (b.phase * 1.6).cos() * 0.9;
            let oy = (b.phase * 2.3).sin() * 0.28;
            let gx = b.home[0] + ox; let gz = b.home[2] + oz;
            let gh = w.height(gx, gz);
            b.p = [gx, gh + 0.62 + oy.abs() * 0.65, gz];
            if b.rare && self.rng.chance(dt * 8.0) {
                self.spawn(P_SPARK, b.p, [self.rng.r(-0.3, 0.3), 0.3, self.rng.r(-0.3, 0.3)], 0.55, 0.08, [1.0, 0.88, 0.3]);
            }
            let horiz = len2(b.p[0] - self.pos[0], b.p[2] - self.pos[2]);
            // auto-hop playfully when Bubble dashes right beneath a butterfly!
            if horiz < 0.95 && self.hop_y <= 0.01 {
                self.hop(4.8 * self.bounce_mult);
                self.events |= EV_HOP;
            }
            let reach_y = (b.p[1] - bc[1]).abs();
            if horiz < 0.82 && reach_y < 0.95 {
                self.flutter.remove(i);
                self.combo += 1; self.best_combo = self.best_combo.max(self.combo); self.caught += 1;
                let mult = (1 + self.combo / 4).min(4) as i32;
                let base = if b.rare { 5 } else { 2 };
                self.last_gain = base * mult;
                self.score += self.last_gain;
                self.last_item = b.item_id;
                self.events |= EV_CAUGHT | EV_CRITTER;
                if b.rare { self.events |= EV_GOLD; }
                self.sq_v -= 3.5; self.wob = 0.65;
                let n = if b.rare { 14 } else { 8 };
                for _ in 0..n {
                    self.spawn(P_SPARK, b.p, [self.rng.r(-1.2, 1.2), self.rng.r(0.7, 1.8), self.rng.r(-1.2, 1.2)], 0.85, 0.09, b.col);
                }
                if self.combo % 4 == 0 {
                    self.spawn(P_HEART, add(bc, [0.0, 0.48, 0.0]), [0.0, 0.65, 0.0], 1.4, 0.14, [1.0, 0.42, 0.6]);
                }
                continue;
            }
            if b.life <= 0.0 {
                self.flutter.remove(i);
                continue;
            }
            self.flutter[i] = b;
            i += 1;
        }
        if self.play_t <= 0.0 { self.play_t = 0.0; self.finish_play(); }
    }

    /// Pond Fishing: cozy 5-cast timing game at the pond edge (or on the wooden dock!).
    /// Phase 0: bobber floats & nibbles. Phase 1: BITE! Tap fast! Phase 2: Caught! Phase 3: Missed.
    fn start_fish(&mut self, w: &World) {
        if self.mode == Mode::Sleep || self.mode == Mode::ToBed { self.events |= EV_WOKE; }
        self.clear_play(); self.reset_play();
        self.play = Play::Fish;
        // position Bubble right at the scenic fishing bank facing the pond
        let stand = if (self.decor_mask & 4) != 0 {
            // step slightly forward onto the built wooden dock!
            let fwd = [w.dock_yaw.sin(), 0.0, w.dock_yaw.cos()];
            let p = add(w.dock_pos, mul(fwd, 1.1));
            [p[0], w.pond_level + 0.28, p[2]]
        } else {
            w.fish_stand
        };
        self.pos = stand; self.vel = [0.0; 3]; self.speed = 0.0; self.has_target = false;
        let to_water = sub(w.fish_water, stand);
        self.yaw = to_water[0].atan2(to_water[2]);
        for k in 0..4 {
            let f = self.ideal_foot(w, k, 0.0);
            let fy = if (self.decor_mask & 4) != 0 { stand[1] } else { f[1] };
            self.feet[k] = Foot { pos: [f[0], fy, f[2]], from: [f[0], fy, f[2]], to: [f[0], fy, f[2]], t: 1.0, swing: false, dur: 0.2 };
        }
        self.set_mode(Mode::Idle, 1.0e3);
        self.look_target = w.fish_water;
        // frame Bubble and the pond water nicely from over his shoulder
        self.cam_yaw = self.yaw + PI + 0.42;
        self.cam_pitch = 0.44;
        self.cam_dist = 6.2;
        self.cam_idle = 0.0;
        self.fish_cast(w);
    }
    fn fish_cast(&mut self, w: &World) {
        self.fish_round += 1;
        self.fish_phase = 0;
        self.fish_nibbles = 1 + self.rng.i(3) as u32;
        self.fish_next_nibble = self.rng.r(1.1, 2.2);
        self.fish_t = 0.0;
        let jitter = [self.rng.r(-0.7, 0.7), 0.0, self.rng.r(-0.7, 0.7)];
        let bp = [w.fish_water[0] + jitter[0], w.pond_level, w.fish_water[2] + jitter[2]];
        self.bobber = Some(bp);
        self.splash(bp, 0.65);
        self.events |= EV_SPLASH;
        self.look_target = bp;
    }
    fn fish_tap(&mut self) {
        let Some(bp) = self.bobber else { return };
        match self.fish_phase {
            0 => {
                // too early!
                self.fish_phase = 3;
                self.fish_t = 1.5;
                self.combo = 0;
                self.last_gain = 0;
                self.events |= EV_FISH_MISS;
                self.splash(bp, 0.5);
                self.surprise = 0.5;
                self.bobber = None;
            }
            1 => {
                // CAUGHT! Score faster taps higher + Charm raises rare catch odds!
                let speed_bonus = ((1.4 - self.fish_t).max(0.0) * 45.0) as i32;
                let r = self.rng.f();
                let (item_id, base, rare) = if r < 0.14 * self.charm_mult {
                    (20, 90, true) // Golden Carp
                } else if r < 0.30 * self.charm_mult {
                    (19, 65, true) // Sunken Pearl
                } else if r < 0.55 {
                    (18, 45, false) // Lotus Frog
                } else if r < 0.80 {
                    (17, 35, false) // Bubble Koi
                } else {
                    (16, 25, false) // Pebble Minnow
                };
                self.last_gain = base + speed_bonus;
                self.score += self.last_gain;
                self.caught += 1;
                self.combo += 1;
                self.best_combo = self.best_combo.max(self.combo);
                self.last_item = item_id;
                self.fish_phase = 2;
                self.fish_t = 2.0;
                self.events |= EV_FISH_CAUGHT | EV_SPLASH;
                if rare { self.events |= EV_GOLD; }
                self.splash(bp, 1.3);
                self.hop(4.4 * self.bounce_mult);
                self.celebrate_t = 1.2;
                let c = self.body_center();
                let col = if rare { [1.0, 0.86, 0.25] } else { [0.45, 0.88, 1.0] };
                for _ in 0..14 {
                    self.spawn(P_SPARK, add(bp, [0.0, 0.25, 0.0]), [self.rng.r(-1.2, 1.2), self.rng.r(1.2, 2.4), self.rng.r(-1.2, 1.2)], 0.95, 0.11, col);
                }
                self.spawn(P_HEART, add(c, [0.0, 0.5, 0.0]), [0.0, 0.65, 0.0], 1.4, 0.15, [1.0, 0.42, 0.6]);
                self.bobber = None;
            }
            _ => {}
        }
    }
    fn fish_step(&mut self, w: &World, dt: f32) {
        self.has_target = false;
        match self.fish_phase {
            0 => {
                self.fish_t += dt;
                self.fish_next_nibble -= dt;
                if let Some(mut bp) = self.bobber {
                    bp[1] = w.pond_level + (self.t * 3.5).sin() * 0.025;
                    if self.fish_next_nibble <= 0.0 {
                        if self.fish_nibbles > 0 {
                            self.fish_nibbles -= 1;
                            self.fish_next_nibble = self.rng.r(0.85, 1.75);
                            bp[1] = w.pond_level - 0.06;
                            self.ripples.push((bp[0], bp[2], self.t, 0.55));
                            if self.ripples.len() > 4 { self.ripples.remove(0); }
                            self.events |= EV_FISH_NIBBLE;
                            self.wob = 0.25;
                        } else {
                            // BIG BITE!
                            self.fish_phase = 1;
                            self.fish_t = 0.0;
                            bp[1] = w.pond_level - 0.11;
                            self.splash(bp, 1.05);
                            self.events |= EV_FISH_BITE | EV_SPLASH;
                            self.surprise = 0.9;
                            self.sq_v -= 3.0;
                        }
                    }
                    self.bobber = Some(bp);
                }
            }
            1 => {
                self.fish_t += dt;
                if let Some(mut bp) = self.bobber {
                    bp[1] = w.pond_level - 0.09 + (self.t * 28.0).sin() * 0.03;
                    self.bobber = Some(bp);
                }
                let window = 1.35 + (self.charm_mult - 1.0) * 0.4;
                if self.fish_t > window {
                    self.fish_phase = 3;
                    self.fish_t = 1.5;
                    self.combo = 0;
                    self.last_gain = 0;
                    self.events |= EV_FISH_MISS;
                    self.bobber = None;
                }
            }
            _ => {
                self.fish_t -= dt;
                if self.fish_t <= 0.0 {
                    if self.fish_round >= FISH_ROUNDS { self.finish_play(); } else { self.fish_cast(w); }
                }
            }
        }
    }

    fn decor_ambient(&mut self, w: &World, dt: f32) {
        if self.decor_mask == 0 { return; }
        self.decor_fx_t -= dt;
        if self.decor_fx_t > 0.0 { return; }
        self.decor_fx_t = 0.22;
        // bit 0: campfire rising warm embers
        if (self.decor_mask & 1) != 0 && self.rng.chance(0.65) {
            let p = add(w.campfire_pos, [self.rng.r(-0.18, 0.18), 0.35, self.rng.r(-0.18, 0.18)]);
            self.spawn(P_SPARK, p, [self.rng.r(-0.18, 0.18), self.rng.r(0.75, 1.35), self.rng.r(-0.18, 0.18)], 1.15, 0.075, [1.0, 0.62, 0.18]);
        }
        // bit 3: blossom arch drifting pastel petals
        if (self.decor_mask & 8) != 0 && self.rng.chance(0.45) {
            let p = add(w.arch_pos, [self.rng.r(-1.2, 1.2), self.rng.r(1.6, 2.3), self.rng.r(-0.5, 0.5)]);
            self.spawn(P_PETAL, p, [self.rng.r(-0.3, 0.35), -0.35, self.rng.r(-0.2, 0.25)], 2.6, 0.065, [1.0, 0.72, 0.85]);
        }
        // bit 5: wind chimes gentle musical notes in the breeze
        if (self.decor_mask & 32) != 0 && self.rng.chance(0.18) {
            let p = add(w.chimes_pos, [self.rng.r(-0.3, 0.3), 1.15, self.rng.r(-0.2, 0.2)]);
            self.spawn(P_NOTE, p, [self.rng.r(-0.15, 0.15), 0.4, self.rng.r(-0.15, 0.15)], 1.7, 0.11, [1.0, 0.88, 0.45]);
        }
    }

    fn spawn(&mut self, kind: u32, p: V3, v: V3, life: f32, size: f32, col: V3) {
        if self.particles.len() >= 180 { return; }
        let spin = self.rng.r(-2.0, 2.0);
        self.particles.push(Particle { p, v, life, max: life, size, kind, col, spin });
    }

    // ---------- simulation ----------
    pub fn step(&mut self, w: &World, dt: f32) {
        let dt = dt.min(0.05);
        self.t += dt;
        if let Some(tc) = self.touch.as_mut() { tc.t += dt; }
        self.think(w, dt);
        self.trick_step(w, dt);
        self.forage_step(w, dt);
        match self.play {
            Play::Rush => self.rush_step(w, dt),
            Play::Seek => self.seek_step(w, dt),
            Play::Flutter => self.flutter_step(w, dt),
            Play::Fish => self.fish_step(w, dt),
            Play::None => {}
        }
        self.walk(w, dt);
        self.springs(w, dt);
        self.face(dt);
        self.things(w, dt);
        self.ambient(w, dt);
        self.decor_ambient(w, dt);
        self.update_cam(w, dt);
    }

    fn think(&mut self, w: &World, dt: f32) {
        self.mode_t -= dt;
        let sleepy = self.energy < 0.25;
        // petting overrides everything but sleep
        if self.pet_t > 0.0 {
            self.pet_t -= dt; self.pet_cool -= dt;
            if self.mode != Mode::Sleep {
                self.has_target = false;
                if self.pet_cool <= 0.0 {
                    self.events |= EV_PETTED; self.pet_cool = 0.6;
                    let c = self.body_center();
                    let p = add(c, [self.rng.r(-0.25, 0.25), 0.5, self.rng.r(-0.25, 0.25)]);
                    self.spawn(P_HEART, p, [self.rng.r(-0.15, 0.15), 0.55, self.rng.r(-0.15, 0.15)], 1.6, 0.16, [1.0, 0.35, 0.5]);
                }
            }
        }
        if self.celebrate_t > 0.0 {
            self.celebrate_t -= dt;
            if self.mode != Mode::Sleep && self.hop_y <= 0.001 && self.hop_v == 0.0 && self.celebrate_t > 0.3 {
                self.hop(3.9 * self.bounce_mult);
                let c = self.body_center();
                for _ in 0..6 { let col = [[1.0, 0.85, 0.3], [0.5, 0.8, 1.0], [1.0, 0.5, 0.7]][self.rng.i(3)]; self.spawn(P_SPARK, add(c, [0.0, 0.35, 0.0]), [self.rng.r(-1.2, 1.2), self.rng.r(1.4, 2.4), self.rng.r(-1.2, 1.2)], 1.0, 0.1, col); }
                self.spawn(P_HEART, add(c, [0.0, 0.5, 0.0]), [self.rng.r(-0.2, 0.2), 0.6, 0.0], 1.5, 0.15, [1.0, 0.4, 0.55]);
            }
        }
        match self.mode {
            Mode::Idle => {
                self.has_target = false;
                if self.mode_t <= 0.0 && self.pet_t <= 0.0 && self.play == Play::None && self.trick_t <= 0.0 && self.dig_t <= 0.0 {
                    let r = self.rng.f();
                    if self.happiness > 0.65 && r < 0.18 && !sleepy { self.set_mode(Mode::Hop, 1.2); self.hop(3.6 * self.bounce_mult); self.events |= EV_HOP; }
                    else { self.pick_wander(w); }
                }
                // glance around now and then
                if self.rng.chance(dt * 0.4) { let a = self.rng.r(0.0, TAU); self.look_target = add(self.pos, [a.cos() * 4.0, 0.6, a.sin() * 4.0]); }
            }
            Mode::Hop => { if self.mode_t <= 0.0 { self.set_mode(Mode::Idle, self.rng.r(1.0, 3.0)); } }
            Mode::Wander | Mode::GoTo => {
                if !self.has_target || self.mode_t <= 0.0 || len2(self.target[0] - self.pos[0], self.target[2] - self.pos[2]) < 0.35 {
                    self.has_target = false;
                    let rest = if sleepy { self.rng.r(3.0, 6.0) } else { self.rng.r(1.5, 5.0) };
                    self.set_mode(Mode::Idle, rest);
                }
            }
            Mode::Food => {
                match self.berry {
                    Some((p, _, age)) if age > 0.0 && p[1] - w.height(p[0], p[2]) < 0.5 => {
                        self.target = p; self.has_target = true; self.look_target = p;
                        let d = len2(p[0] - self.pos[0], p[2] - self.pos[2]);
                        if d < 0.62 { self.has_target = false; self.set_mode(Mode::Eat, 1.7); }
                    }
                    Some((p, _, _)) => { self.look_target = p; self.has_target = false; }
                    None => self.set_mode(Mode::Idle, 1.0),
                }
                if self.mode_t <= 0.0 { self.berry = None; self.set_mode(Mode::Idle, 1.0); }
            }
            Mode::Eat => {
                self.has_target = false;
                let k = 1.7 - self.mode_t;
                if k > 0.55 && self.berry.is_some() {
                    self.berry = None; self.events |= EV_ATE; self.sq_v -= 5.0; self.wob = 0.5;
                    let c = self.body_center();
                    for _ in 0..4 { self.spawn(P_SPARK, add(c, [0.0, 0.1, 0.0]), [self.rng.r(-0.5, 0.5), self.rng.r(0.6, 1.2), self.rng.r(-0.5, 0.5)], 0.8, 0.08, [1.0, 0.5, 0.6]); }
                }
                if self.mode_t <= 0.0 { self.set_mode(Mode::Hop, 1.0); self.hop(3.4 * self.bounce_mult); }
            }
            Mode::Ball => {
                if let Some((bp, bv, _, _)) = self.ball {
                    self.look_target = bp;
                    let d = len2(bp[0] - self.pos[0], bp[2] - self.pos[2]);
                    let settled = len(bv) < 3.4;
                    if settled { self.target = [bp[0], 0.0, bp[2]]; self.has_target = true; } else { self.has_target = false; }
                    if d < 0.66 && bp[1] - w.height(bp[0], bp[2]) < 0.55 {
                        // interactive Fetch: kick the ball playfully back toward the camera/player!
                        let to_cam = norm([self.cam.eye[0] - bp[0], 0.0, self.cam.eye[2] - bp[2]]);
                        let away = norm([bp[0] - self.pos[0], 0.0, bp[2] - self.pos[2]]);
                        let dir = norm(lerp3(away, to_cam, 0.65));
                        let side = [-dir[2], 0.0, dir[0]];
                        let kick = add(add(mul(dir, self.rng.r(3.0, 4.4)), mul(side, self.rng.r(-0.9, 0.9))), [0.0, self.rng.r(1.9, 3.2), 0.0]);
                        if let Some(b) = self.ball.as_mut() { b.1 = kick; b.3 = 0.0; }
                        self.kicks += 1; self.rally += 1; self.events |= EV_PLAYED; self.sq_v -= 3.0; self.wob = 0.6;
                        self.hop(2.6 * self.bounce_mult);
                        if self.rally % 3 == 0 {
                            let c = self.body_center();
                            self.spawn(P_HEART, add(c, [0.0, 0.45, 0.0]), [0.0, 0.6, 0.0], 1.4, 0.14, [1.0, 0.42, 0.6]);
                        }
                        self.mode_t = 28.0;
                    }
                }
                if self.mode_t <= 0.0 { self.set_mode(Mode::Idle, 2.0); }
            }
            Mode::ToBed => {
                self.target = w.nest; self.has_target = true; self.look_target = add(w.nest, [0.0, 0.3, 0.0]);
                if len2(w.nest[0] - self.pos[0], w.nest[2] - self.pos[2]) < 0.3 {
                    self.has_target = false; self.set_mode(Mode::Sleep, 0.0); self.events |= EV_SLEPT; self.sq_v -= 2.0;
                }
                if self.mode_t <= 0.0 {
                    // could not get home: nap where we are
                    self.has_target = false; self.set_mode(Mode::Sleep, 0.0); self.events |= EV_SLEPT;
                }
            }
            Mode::Sleep => {
                self.has_target = false;
                if self.rng.chance(dt * 0.7) {
                    let c = self.body_center();
                    self.spawn(P_Z, add(c, [0.15, 0.35, 0.0]), [0.12, 0.35, 0.0], 2.4, 0.13, [0.85, 0.9, 1.0]);
                }
                if self.energy >= 0.995 { self.wake(); }
            }
            Mode::Wake => { if self.mode_t <= 0.0 { self.set_mode(Mode::Idle, 1.5); self.hop(2.8); } }
        }
        // a ball left alone ends the game after a while
        if let Some(b) = self.ball.as_mut() { b.3 += dt; if b.3 > 45.0 && self.mode != Mode::Ball { self.ball = None; self.rally = 0; } }
    }

    fn pick_wander(&mut self, w: &World) {
        // wander somewhere interesting: campfire if built, flower patch, pond's edge, berry bush, or nearby
        for _ in 0..30 {
            let r = self.rng.f();
            let c = if (self.decor_mask & 1) != 0 && r < 0.18 { w.campfire_pos }
                else if r < 0.35 && !w.patches.is_empty() { w.patches[self.rng.i(w.patches.len())].0 }
                else if r < 0.5 { [w.pond_c[0], 0.0, w.pond_c[1]] }
                else if r < 0.6 && !w.berry_bushes.is_empty() { w.berry_bushes[self.rng.i(w.berry_bushes.len())] }
                else { self.pos };
            let a = self.rng.r(0.0, TAU); let d = if r >= 0.35 && r < 0.5 { w.pond_r + self.rng.r(1.0, 2.0) } else { self.rng.r(1.0, 4.5) };
            let p = [c[0] + a.cos() * d, 0.0, c[2] + a.sin() * d];
            if len2(p[0] - self.pos[0], p[2] - self.pos[2]) > 14.0 || len2(p[0] - self.pos[0], p[2] - self.pos[2]) < 1.5 { continue; }
            if !w.walkable(p[0], p[2]) { continue; }
            self.target = [p[0], w.height(p[0], p[2]), p[2]]; self.has_target = true;
            self.look_target = add(self.target, [0.0, 0.4, 0.0]);
            self.set_mode(Mode::Wander, 20.0);
            return;
        }
        self.set_mode(Mode::Idle, 2.0);
    }

    fn walk(&mut self, w: &World, dt: f32) {
        if self.play == Play::Fish {
            // stay planted nicely on the bank/dock while fishing
            self.vel = [0.0; 3]; self.speed = 0.0;
            return;
        }
        let sleepy = self.energy < 0.25;
        let zoom = self.trick_kind == 5 && self.trick_t > 0.0;
        let base = if self.play == Play::Rush || self.play == Play::Flutter || zoom { 2.75 } else if self.mode == Mode::Ball { 2.2 } else if self.mode == Mode::Food { 1.6 } else if sleepy { 0.55 } else { 1.0 } * self.speed_mult;
        let mut want = [0.0f32; 3];
        if self.has_target {
            let to = [self.target[0] - self.pos[0], 0.0, self.target[2] - self.pos[2]];
            let d = len(to);
            if d > 0.05 {
                let mut dir = mul(to, 1.0 / d);
                // steer around trunks and rocks
                for o in &w.obstacles {
                    let rel = [o[0] - self.pos[0], 0.0, o[1] - self.pos[2]];
                    let dist = len(rel); let clear = o[2] + 0.55;
                    if dist < clear + 1.2 && dot(rel, dir) > 0.0 {
                        let side = cross(rel, [0.0, 1.0, 0.0]);
                        let s = if dot(side, dir) > 0.0 { 1.0 } else { -1.0 };
                        let push = sat((clear + 1.2 - dist) / 1.2);
                        dir = norm(add(dir, mul(norm(side), s * push * 1.6)));
                    }
                }
                let sp = base * sstep(0.0, 0.9, d);
                want = mul(dir, sp);
            }
        }
        // keep out of water and off steep ground: look ahead
        let ahead = add(self.pos, mul(want, 0.5));
        if len(want) > 0.01 && !w.walkable(ahead[0], ahead[2]) {
            want = [0.0; 3];
            if self.mode == Mode::Wander || self.mode == Mode::GoTo { self.has_target = false; }
        }
        let acc = if self.play == Play::Rush || self.play == Play::Flutter || zoom { 7.5 } else if self.mode == Mode::Ball { 4.5 } else { 3.0 };
        let old_v = self.vel;
        let k = damp(acc, dt);
        self.vel = lerp3(self.vel, want, k);
        self.speed = len(self.vel);
        let np = add(self.pos, mul(self.vel, dt));
        if w.walkable(np[0], np[2]) || !w.walkable(self.pos[0], self.pos[2]) { self.pos = np; } else { self.vel = [0.0; 3]; self.speed = 0.0; }
        self.pos[1] = w.height(self.pos[0], self.pos[2]);
        // turn toward motion (unless doing a midair Spin Hop trick!)
        if !(self.trick_kind == 1 && self.trick_t > 0.0) {
            let face = if self.speed > 0.08 { self.vel[0].atan2(self.vel[2]) } else {
                let lt = sub(self.look_target, self.pos);
                if len2(lt[0], lt[2]) > 0.5 && self.mode != Mode::Sleep { lt[0].atan2(lt[2]) } else { self.yaw }
            };
            let turn = if self.speed > 0.08 { 6.0 } else { 1.8 };
            self.yaw += ang_diff(self.yaw, face) * damp(turn, dt);
        }
        // lean into acceleration (body frame)
        let a = mul(sub(self.vel, old_v), 1.0 / dt.max(1e-4));
        let la = [dot(a, self.right()), dot(a, self.fwd())];
        self.lean_v[0] += -la[0] * 0.012; self.lean_v[1] += la[1] * 0.012;

        // feet: diagonal pairs step when their spot drifts too far; the other pair waits
        let swinging = |f: &[Foot; 4], p: usize| (0..4).any(|k| PAIR[k] == p && f[k].swing);
        let progress = |f: &[Foot; 4], p: usize| (0..4).filter(|&k| PAIR[k] == p).map(|k| if f[k].swing { f[k].t } else { 1.0 }).fold(1.0f32, f32::min);
        let tucked = self.mode == Mode::Sleep;
        let thresh = if self.speed > 0.05 { 0.13 + self.speed * 0.08 } else { 0.09 };
        let dur = clamp(0.24 - self.speed * 0.045, 0.13, 0.24);
        for p in [1 - self.last_pair, self.last_pair] {
            if swinging(&self.feet, p) || progress(&self.feet, 1 - p) < 0.55 || self.hop_y > 0.02 { continue; }
            let mut need = 0.0f32;
            for k in 0..4 { if PAIR[k] == p { let id = self.ideal_foot(w, k, 0.0); need = need.max(len2(id[0] - self.feet[k].pos[0], id[2] - self.feet[k].pos[2])); } }
            if need > thresh {
                for k in 0..4 { if PAIR[k] == p {
                    let to = self.ideal_foot(w, k, dur * 1.6);
                    let f = &mut self.feet[k];
                    *f = Foot { pos: f.pos, from: f.pos, to, t: 0.0, swing: true, dur };
                } }
                self.last_pair = p;
                break;
            }
        }
        for k in 0..4 {
            if tucked { continue; }
            let f = &mut self.feet[k];
            if f.swing {
                f.t = (f.t + dt / f.dur).min(1.0);
                let s = f.t * f.t * (3.0 - 2.0 * f.t);
                let lift = (f.t * PI).sin() * (0.05 + 0.03 * self.speed.min(2.0));
                let mut p = lerp3(f.from, f.to, s);
                p[1] += lift;
                f.pos = p;
                if f.t >= 1.0 {
                    f.swing = false; f.pos = f.to;
                    self.sq_v -= 0.6 + 0.4 * self.speed; self.body_hv -= 0.25 * self.speed;
                }
            }
        }
        // never let a foot fall behind the body: a hard reach limit (it steps at once if it would)
        for k in 0..4 {
            let hip = add(self.body_center(), q_rot(self.body_q(), HIPS[k]));
            let d = sub(self.feet[k].pos, hip);
            let maxr = 0.62;
            if len(d) > maxr {
                let id = self.ideal_foot(w, k, 0.1);
                let f = &mut self.feet[k];
                *f = Foot { pos: f.pos, from: f.pos, to: id, t: 0.0, swing: true, dur: 0.12 };
            }
        }
    }

    fn springs(&mut self, w: &World, dt: f32) {
        // squash and stretch
        let mut rest = 1.0;
        let mut stand = STAND;
        match self.mode {
            Mode::Sleep => { rest = 0.72; stand = 0.24; }
            Mode::Eat => { let k = 1.7 - self.mode_t; let dip = (k * 3.6).sin().max(0.0); rest = 1.0 - 0.12 * dip; stand = STAND - 0.05 * dip; }
            Mode::Wake => { rest = 1.0 + 0.18 * (self.mode_t * 2.2).sin().max(0.0); }
            _ => {}
        }
        if self.pet_t > 0.0 && self.mode != Mode::Sleep { rest = 0.9; stand = STAND - 0.04; }
        if self.play == Play::Seek && self.seek_phase == 1 { rest = 0.88; stand = STAND - 0.05; }
        if self.trick_kind == 4 && self.trick_t > 0.9 { rest = 0.58; stand = 0.21; }
        if self.trick_kind == 2 && self.trick_t > 0.0 {
            self.lean[0] = (self.t * 5.2).sin() * 0.14;
            rest += (self.t * 8.0).sin() * 0.05;
        }
        if self.chew_t > 0.0 { rest -= 0.04 * (self.t * 22.0).sin().abs(); }
        if self.sour_t > 0.0 { rest -= 0.06; }
        if self.energy < 0.25 && self.mode != Mode::Sleep { stand -= 0.04; rest -= 0.04; }
        // breathing
        rest += (self.t * if self.mode == Mode::Sleep { 1.3 } else { 2.2 }).sin() * 0.018;
        let (kk, dd) = (180.0, 9.0);
        self.sq_v += ((rest - self.sq) * kk - self.sq_v * dd) * dt;
        self.sq += self.sq_v * dt; self.sq = clamp(self.sq, 0.55, 1.5);
        // body height over the feet: the average of the planted feet, so slopes and steps carry the body
        let ground = self.feet.iter().map(|f| f.pos[1]).sum::<f32>() / 4.0;
        let on_dock = self.play == Play::Fish && (self.decor_mask & 4) != 0;
        let ground = if on_dock { self.pos[1] } else { mix(ground, w.height(self.pos[0], self.pos[2]), 0.5) };
        let bob = if self.speed > 0.05 { (self.t * 12.0 * self.speed.min(2.0)).sin().abs() * 0.025 * self.speed.min(1.5) } else { 0.0 };
        let target_h = (ground - self.pos[1]) + stand * (0.5 + 0.5 * self.sq) + bob;
        self.body_hv += ((target_h - self.body_h) * 120.0 - self.body_hv * 14.0) * dt;
        self.body_h += self.body_hv * dt;
        // hop
        if self.hop_v > 0.0 || self.hop_y > 0.0 {
            self.hop_v -= 14.0 * dt; self.hop_y += self.hop_v * dt;
            if self.hop_y <= 0.0 { self.hop_y = 0.0; if self.hop_v < -1.0 { self.sq_v -= self.hop_v.abs() * 1.2; } self.hop_v = 0.0; }
        }
        // lean spring
        for i in 0..2 {
            self.lean_v[i] += (-self.lean[i] * 60.0 - self.lean_v[i] * 7.0) * dt;
            self.lean[i] += self.lean_v[i] * dt;
            self.lean[i] = clamp(self.lean[i], -0.35, 0.35);
        }
        // the top nub (world-space offset) lags behind the body's motion like jelly: it is pushed opposite to the
        // body's acceleration, including the vertical bounce, then springs back
        let acc = mul(sub(self.vel, self.prev_vel), 1.0 / dt.max(1e-3));
        self.prev_vel = self.vel;
        let acc = [clamp(acc[0], -40.0, 40.0), clamp(self.body_hv * 4.0 + self.hop_v * 2.0, -40.0, 40.0) * 0.3, clamp(acc[2], -40.0, 40.0)];
        for i in 0..3 {
            self.nub_v[i] += (-self.nub[i] * 90.0 - self.nub_v[i] * 5.0 - acc[i] * 1.2) * dt;
            self.nub[i] += self.nub_v[i] * dt;
            self.nub[i] = clamp(self.nub[i], -0.12, 0.12);
        }
        // surface ripples decay
        self.wob *= (-dt * 2.2).exp(); self.wob_ph += dt * 16.0;
    }

    fn face(&mut self, dt: f32) {
        // blinks
        self.next_blink -= dt;
        if self.next_blink <= 0.0 { self.blink = 1.0; self.next_blink = self.rng.r(2.0, 5.5); if self.rng.chance(0.2) { self.next_blink = 0.25; } }
        self.blink = (self.blink - dt * 7.0).max(0.0);
        let sleep = if self.mode == Mode::Sleep { 1.0 } else { 0.0 };
        self.sleep_k += (sleep - self.sleep_k) * damp(3.0, dt);
        self.chew_t = (self.chew_t - dt).max(0.0); self.sour_t = (self.sour_t - dt).max(0.0);
        let found = self.play == Play::Seek && self.seek_phase == 2;
        let singing = self.trick_kind == 2 && self.trick_t > 0.0;
        let happy = if self.pet_t > 0.0 || self.mode == Mode::Hop || self.celebrate_t > 0.0 || found || singing || (self.mode == Mode::Eat && self.mode_t < 1.0) { 1.0 }
            else if self.play == Play::Seek && self.seek_phase == 1 { 0.55 } else { 0.0 };
        self.happy_eyes += (happy - self.happy_eyes) * damp(8.0, dt);
        // chewing: after a bite, the cheeks puff and the mouth works
        let eat_k = 1.7 - self.mode_t;
        let chew = if self.chew_t > 0.0 || (self.mode == Mode::Eat && eat_k > 0.6 && eat_k < 1.5) { 1.0 } else { 0.0 };
        self.chew += (chew - self.chew) * damp(12.0, dt);
        let sour = if self.sour_t > 0.0 { 1.0 } else { 0.0 };
        self.sour += (sour - self.sour) * damp(14.0, dt);
        // eager: food is coming, butterflies are near, or a fish is biting!
        let mut eager = 0.0;
        if self.mode == Mode::Food && self.berry.is_some() { eager = 1.0; }
        if self.play == Play::Rush && self.rush.iter().any(|b| b.kind != B_SOUR && len2(b.p[0] - self.pos[0], b.p[2] - self.pos[2]) < 3.0) { eager = 1.0; }
        if self.play == Play::Flutter && !self.flutter.is_empty() { eager = 0.9; }
        if self.play == Play::Fish && self.fish_phase == 1 { eager = 1.0; }
        if self.mode == Mode::Ball || self.dig_t > 0.0 { eager = 0.7; }
        self.eager += (eager - self.eager) * damp(6.0, dt);
        // sad: hungry or lonely, unless something good is happening
        let low = self.hunger.min(self.happiness);
        let mut sad = sat((0.32 - low) / 0.25);
        if self.mode == Mode::Sleep || self.pet_t > 0.0 || happy > 0.0 || self.play != Play::None || eager > 0.0 { sad = 0.0; }
        self.sad += (sad - self.sad) * damp(2.5, dt);
        let mo = if singing { 0.35 + 0.55 * (self.t * 9.5).sin().abs() }
            else if self.chew > 0.5 { 0.0 }
            else if self.mode == Mode::Eat { let k = 1.7 - self.mode_t; if k < 0.6 { sstep(0.0, 0.3, k) } else { 0.25 * (k * 18.0).sin().abs() * sstep(1.7, 1.2, k) } }
            else if self.mode == Mode::Ball && self.speed > 1.0 { 0.45 } else if self.surprise > 0.3 { 0.5 } else if self.mode == Mode::Hop { 0.35 } else { 0.0 };
        self.mouth_open += (mo - self.mouth_open) * damp(10.0, dt);
        let sm = if found || self.celebrate_t > 0.0 || singing { 1.0 } else { 0.25 + 0.75 * self.happiness - 0.5 * sat(0.3 - self.hunger) * 3.0 - 0.6 * self.sour };
        self.smile += (clamp(sm, -0.6, 1.0) - self.smile) * damp(2.0, dt);
        let bl = if self.pet_t > 0.0 || singing { 1.0 } else { 0.35 * self.happiness };
        self.blush += (bl - self.blush) * damp(3.0, dt);
        self.surprise = (self.surprise - dt * 1.5).max(0.0);
        // eyes look at their target, or at the camera when nothing else is going on
        let c = self.body_center();
        let tgt = if singing || self.pet_t > 0.0 { self.cam.eye } else if self.mode == Mode::Idle && ((self.t * 0.31).sin() > 0.3) { self.cam.eye } else { self.look_target };
        let d = norm(sub(tgt, c));
        let lx = dot(d, self.right()); let ly = d[1];
        self.look[0] += (clamp(lx, -0.8, 0.8) - self.look[0]) * damp(10.0, dt);
        self.look[1] += (clamp(ly, -0.6, 0.6) - self.look[1]) * damp(10.0, dt);
    }

    fn things(&mut self, w: &World, dt: f32) {
        // berry falls, bounces, settles
        if let Some((mut p, mut v, mut age)) = self.berry {
            age += dt;
            v[1] -= 9.8 * dt; p = add(p, mul(v, dt));
            let g = w.height(p[0], p[2]);
            if p[1] < g { p[1] = g; if v[1] < -1.0 { v[1] = -v[1] * 0.35; } else { v = [0.0; 3]; } }
            if let Some(wl) = w.water_at(p[0], p[2]) { if p[1] < wl { self.splash(p, 0.6); self.berry = None; return; } }
            self.berry = Some((p, v, age));
        }
        // ball: bounces, rolls downhill, spins with its motion, floats on water
        if let Some((mut p, mut v, mut q, age)) = self.ball {
            let r = 0.17;
            v[1] -= 9.8 * dt;
            let np = add(p, mul(v, dt));
            for o in &w.obstacles {
                let rel = [np[0] - o[0], 0.0, np[2] - o[1]]; let d = len(rel);
                if d < o[2] + r && d > 1e-4 { let n = mul(rel, 1.0 / d); let vn = dot(v, n); if vn < 0.0 { v = sub(v, mul(n, 1.6 * vn)); } }
            }
            p = add(p, mul(v, dt));
            let g = w.height(p[0], p[2]);
            let wl = w.water_at(p[0], p[2]);
            if let Some(wl) = wl {
                if p[1] < wl + r * 0.4 {
                    if v[1] < -2.0 { self.splash(p, 0.7); }
                    p[1] = wl + r * 0.4; v[1] = v[1].max(0.0) * 0.2; v[0] *= 1.0 - dt * 1.5; v[2] *= 1.0 - dt * 1.5;
                    // drift back to shore
                    let home = norm(sub(self.pos, p)); v[0] += home[0] * dt * 0.6; v[2] += home[2] * dt * 0.6;
                }
            }
            if p[1] < g + r {
                p[1] = g + r;
                let n = w.normal(p[0], p[2]);
                let vn = dot(v, n);
                if vn < 0.0 { v = sub(v, mul(n, (1.0 + if vn < -1.5 { 0.55 } else { 0.0 }) * vn)); }
                // roll: downhill pull and friction
                v = add(v, mul([n[0], 0.0, n[2]], 9.8 * dt));
                let fr = 1.0 - dt * 1.1; v[0] *= fr; v[2] *= fr;
            }
            let hv = [v[0], 0.0, v[2]]; let sp = len(hv);
            if sp > 1e-3 { let axis = cross([0.0, 1.0, 0.0], mul(hv, 1.0 / sp)); q = q_norm(q_mul(q_axis(axis, sp * dt / r), q)); }
            if p[0].abs() > 60.0 || p[2].abs() > 60.0 { self.ball = None; } else { self.ball = Some((p, v, q, age)); }
        }
        // particles
        let t = self.t;
        for p in self.particles.iter_mut() {
            p.life -= dt;
            match p.kind {
                P_DROP => { p.v[1] -= 9.8 * dt; }
                P_HEART | P_Z => { p.v[0] += (t * 3.0 + p.spin).sin() * dt * 0.3; }
                P_SPARK => { p.v = mul(p.v, 1.0 - dt * 2.0); p.v[1] -= 1.0 * dt; }
                _ => {}
            }
            p.p = add(p.p, mul(p.v, dt));
        }
        self.particles.retain(|p| p.life > 0.0);
        // ripples fade
        let now = self.t; self.ripples.retain(|r| now - r.2 < 3.0);
        if let Some(m) = self.tap_mark.as_mut() { m.1 += dt; if m.1 > 0.8 { self.tap_mark = None; } }
        // Bubble splashes if it ever steps in water
        let _ = w;
    }

    fn ambient(&mut self, w: &World, dt: f32) {
        let day = sstep(5.5, 7.5, self.hour) * sstep(20.0, 18.0, self.hour);
        let t = self.t;
        let focus = self.focus;
        for c in self.critters.iter_mut() {
            c.phase += dt;
            match c.kind {
                P_BUTTERFLY => {
                    // flutter around the home patch; follow it toward Bubble's area so they are seen
                    let wander = [(c.phase * 0.37).sin() * 2.5 + (c.phase * 0.91).sin(), 0.6 + 0.5 * (c.phase * 0.53).sin().abs(), (c.phase * 0.29).cos() * 2.5 + (c.phase * 0.77).cos()];
                    let home = if len(sub(c.home, focus)) > 18.0 { lerp3(c.home, focus, 0.7) } else { c.home };
                    let mut tgt = add(home, wander);
                    tgt[1] = w.height(tgt[0], tgt[2]) + wander[1];
                    let jitter = [(t * 9.0 + c.phase).sin() * 0.6, (t * 13.0 + c.phase * 2.0).sin() * 0.8, (t * 7.0 + c.phase).cos() * 0.6];
                    c.v = lerp3(c.v, add(mul(sub(tgt, c.p), 0.8), jitter), damp(2.0, dt));
                    c.p = add(c.p, mul(c.v, dt));
                }
                _ => {
                    let drift = [(c.phase * 0.23).sin() * 1.2, 0.5 + 0.4 * (c.phase * 0.41).sin(), (c.phase * 0.19).cos() * 1.2];
                    let mut tgt = add(c.home, drift); tgt[1] = w.height(tgt[0], tgt[2]).max(w.pond_level) + drift[1];
                    c.v = lerp3(c.v, mul(sub(tgt, c.p), 0.6), damp(1.5, dt));
                    c.p = add(c.p, mul(c.v, dt));
                }
            }
        }
        let _ = day;
    }

    // ---------- camera ----------
    pub fn update_cam(&mut self, w: &World, dt: f32) {
        // while Bubble hides, the camera stays where the player is looking from; while fishing, frame Bubble + bobber!
        let hiding = self.play == Play::Seek && self.seek_phase < 2;
        let base_focus = if hiding {
            self.arena
        } else if self.play == Play::Fish {
            lerp3(self.pos, w.fish_water, 0.48)
        } else {
            self.pos
        };
        let want = add(base_focus, [0.0, 0.55, 0.0]);
        self.focus = lerp3(self.focus, want, damp(4.0, dt));
        self.cam_idle += dt;
        // when left alone a while, drift gently behind-and-beside Bubble's view
        if self.cam_idle > 8.0 && self.speed > 0.3 && self.play == Play::None {
            let behind = self.yaw + PI + 0.6;
            self.cam_yaw += ang_diff(self.cam_yaw, behind) * damp(0.15, dt);
        }
        let (cp, sp) = (self.cam_pitch.cos(), self.cam_pitch.sin());
        let dir = [self.cam_yaw.sin() * cp, sp, self.cam_yaw.cos() * cp];
        let mut eye = add(self.focus, mul(dir, self.cam_dist));
        // keep above ground and water
        let g = w.height(eye[0], eye[2]).max(SEA_CLEAR);
        if eye[1] < g + 0.6 { eye[1] = g + 0.6; }
        let aspect = self.cam.aspect;
        let fov = if aspect < 1.0 { 0.95 } else { 0.7 };
        let view = m_look_at(eye, self.focus, [0.0, 1.0, 0.0]);
        let proj = m_persp_rev_inf(fov, aspect, 0.1);
        self.cam = Cam { eye, at: self.focus, fov, aspect, view, proj, vp: m_mul(&proj, &view) };
    }
    pub fn ray(&self, x: f32, y: f32) -> (V3, V3) {
        let nx = x / self.view_w * 2.0 - 1.0; let ny = 1.0 - y / self.view_h * 2.0;
        let inv = m_inverse(&self.cam.vp);
        let far = m_xform(&inv, [nx, ny, 0.5]);
        let p = [far[0] / far[3], far[1] / far[3], far[2] / far[3]];
        (self.cam.eye, norm(sub(p, self.cam.eye)))
    }
    /// a world point on screen, in view points (x, y, in front of the camera)
    pub fn to_screen(&self, p: V3) -> (f32, f32, bool) {
        let c = m_xform(&self.cam.vp, p);
        if c[3] <= 1e-4 { return (0.0, 0.0, false); }
        let (nx, ny) = (c[0] / c[3], c[1] / c[3]);
        ((nx * 0.5 + 0.5) * self.view_w, (0.5 - ny * 0.5) * self.view_h, nx.abs() < 1.1 && ny.abs() < 1.1)
    }
    fn hit_bubble(&self, x: f32, y: f32) -> bool {
        let (ro, rd) = self.ray(x, y);
        let c = self.body_center();
        let oc = sub(ro, c); let b = dot(oc, rd); let cc = dot(oc, oc) - 0.7 * 0.7;
        b * b - cc > 0.0 && -b > 0.0
    }

    /// Bubble's body frame for the renderer
    pub fn body_frame(&self) -> (V3, Q) { (self.body_center(), self.body_q()) }
}

const SEA_CLEAR: f32 = 0.2;
