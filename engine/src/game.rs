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
pub const EV_PAL_PETTED: u32 = 8192;
pub const EV_CUDDLED: u32 = 16384;
pub const EV_HATCHED: u32 = 32768;
pub const EV_PAL_ARRIVED: u32 = 65536;
pub const EV_PAL_LEFT: u32 = 131072;
pub const EV_GIGGLE: u32 = 262144;
pub const EV_TRICK: u32 = 524288;
pub const EV_FORAGE: u32 = 1048576;
pub const EV_DIG: u32 = 2097152;
pub const EV_BUTTERFLY: u32 = 4194304;
pub const EV_FISH_BITE: u32 = 8388608;
pub const EV_FISH_CAUGHT: u32 = 16777216;
pub const EV_FISH_MISS: u32 = 33554432;
pub const EV_FISH_CAST: u32 = 67108864;
pub const EV_RALLY: u32 = 134217728;
pub const EV_FISH_NIBBLE: u32 = 268435456;

/// the mini-game being played
#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Play { None, Rush, Seek, Flutter, Fish }
pub const B_RED: u32 = 0;
pub const B_GOLD: u32 = 1;
pub const B_SOUR: u32 = 2;
/// a berry in Berry Rush: falls from the sky, waits on the ground a few seconds, then spoils
#[derive(Clone, Copy)]
pub struct RushBerry { pub p: V3, pub v: V3, pub kind: u32, pub ground_t: f32, pub landed: bool, pub spin: f32, pub ground: f32 }
/// a forageable or buried treasure mound on the island during free roam
#[derive(Clone, Copy)]
pub struct ForageSpot { pub p: V3, pub mesh_kind: u32, pub item_id: i32, pub spin: f32, pub age: f32 }
/// a bright fluttery butterfly in the Butterfly Flutter mini-game
#[derive(Clone, Copy)]
pub struct FlutterBug { pub p: V3, pub home: V3, pub col: V3, pub rare: bool, pub phase: f32, pub life: f32, pub ground: f32 }
pub const RUSH_TIME: f32 = 45.0;
pub const FLUTTER_TIME: f32 = 38.0;
pub const SEEK_ROUNDS: u32 = 3;
pub const FISH_ROUNDS: u32 = 5;
pub const HIDE_TIME: f32 = 3.4;
const SEEK_GIVE_UP: f32 = 50.0;
pub fn berry_life(kind: u32) -> f32 { if kind == B_GOLD { 2.8 } else { 3.8 } }
pub fn berry_col(kind: u32) -> V3 { match kind { B_GOLD => [1.0, 0.82, 0.25], B_SOUR => [0.55, 0.85, 0.25], _ => [1.0, 0.3, 0.4] } }

/// leg hips in the body frame (x right, y up, z forward), relative to the body centre
pub const HIPS: [V3; 4] = [[-0.19, -0.16, 0.16], [0.19, -0.16, 0.16], [-0.19, -0.16, -0.16], [0.19, -0.16, -0.16]];
/// trot pairs: front-left with back-right, front-right with back-left
const PAIR: [usize; 4] = [0, 1, 1, 0];
pub const STAND: f32 = 0.317;
/// how far a drawn foot may sit below / above its rest spot under the body; nubs never stretch further
/// closest and farthest the camera zooms; the old farthest (16) is now about halfway out
pub const CAM_MIN: f32 = 3.2;
pub const CAM_MAX: f32 = 64.0;
/// zoomed out past this, the clear view switches off and the trees come back
pub const CLEAR_VIEW_DIST: f32 = 16.0;
pub const FOOT_DOWN: f32 = -0.25;
pub const FOOT_UP: f32 = 0.3;

/// a blob's body radii at rest, grown and rounded
pub fn radii(size: f32, plump: f32) -> V3 { [0.36 * size * (1.0 + 0.14 * plump), 0.31 * size * (1.0 - 0.04 * plump), 0.34 * size * (1.0 + 0.14 * plump)] }
/// a blob's hip, grown with the body
pub fn hip(k: usize, size: f32, plump: f32) -> V3 { let w = 1.0 + 0.1 * plump; [HIPS[k][0] * size * w, HIPS[k][1] * size, HIPS[k][2] * size * w] }
/// how high a blob's centre stands over its feet
pub fn stand(size: f32, plump: f32) -> f32 { STAND * size * (1.0 - 0.04 * plump) }
/// steepest a blob tilts with the ground (radians); the walkable limit is a little steeper than this
pub const MAX_TILT: f32 = 0.8;
/// the ground's up direction across a blob's footprint, from what its feet stand on (ground, the nest's bed and
/// rim, water), measured at about the reach of its feet so bumps smaller than it don't rock it
pub fn ground_up(w: &World, x: f32, z: f32, r: f32) -> V3 {
    let f = |x: f32, z: f32| w.floor(x, z).max(w.water_at(x, z).unwrap_or(-99.0));
    norm([f(x - r, z) - f(x + r, z), 2.0 * r, f(x, z - r) - f(x, z + r)])
}
/// the body tilt (side, nose) that stands a blob facing `yaw` with its up along `n`, exactly (not a small-angle
/// guess), limited to MAX_TILT
pub fn tilt_to(n: V3, yaw: f32) -> [f32; 2] {
    let right = [yaw.cos(), 0.0, -yaw.sin()];
    let fwd = [yaw.sin(), 0.0, yaw.cos()];
    let nr = dot(n, right).clamp(-0.99, 0.99);
    let nf = (dot(n, fwd) / (1.0 - nr * nr).sqrt()).clamp(-0.99, 0.99);
    [nr.asin().clamp(-MAX_TILT, MAX_TILT), nf.asin().clamp(-MAX_TILT, MAX_TILT)]
}
/// a blob's turn: face `yaw`, then tip the nose (t[1]) and the side (t[0]); tilt_to's angles put its up on the normal
pub fn tilt_q(yaw: f32, t: [f32; 2]) -> Q { q_mul(q_yaw(yaw), q_mul(q_axis([1.0, 0.0, 0.0], t[1]), q_axis([0.0, 0.0, 1.0], -t[0]))) }
/// how high a body centre sits over (x, z) so its own up axis reaches `reach` down to the plane its planted feet
/// stand on (tilted with the hill). The plane is pulled a little toward the lowest foot so a nub over a dip still
/// touches. With no foot down, the plane through the ground right under it.
pub fn centre_over_feet(planted: &[V3], up: V3, x: f32, z: f32, under: f32, reach: f32) -> f32 {
    let uy = up[1].max(0.3);
    let flat = under + reach / uy;
    if planted.is_empty() { return flat; }
    let n = planted.len() as f32;
    let mut c = [0.0f32; 3];
    for p in planted { c = add(c, *p); }
    c = mul(c, 1.0 / n);
    let lowest = planted.iter().map(|p| dot(sub(*p, c), up)).fold(0.0f32, f32::min);
    let c = add(c, mul(up, lowest * 0.6));
    let y = c[1] + (reach - (x - c[0]) * up[0] - (z - c[2]) * up[2]) / uy;
    mix(y, flat, 0.2)
}

/// one blob, ready to draw: the main blob or a pal
pub struct Pose {
    pub c: V3, pub q: Q, pub t: f32, pub sq: f32, pub sleep_k: f32, pub feet: [V3; 4], pub air: f32,
    pub nub: V3, pub wob: f32, pub wob_ph: f32, pub wob_dir: V3,
    pub blink: f32, pub happy_eyes: f32, pub mouth_open: f32, pub smile: f32, pub blush: f32, pub look: [f32; 2],
    pub surprise: f32, pub sad: f32, pub eager: f32, pub sour: f32, pub chew: f32, pub accessory: u32,
    pub size: f32, pub plump: f32, pub form: [f32; 4], pub pattern: [f32; 2], pub egg: bool, pub hues: [f32; 3], pub glow: f32,
}

#[derive(Clone, Copy, Default)]
pub struct Foot { pub pos: V3, pub from: V3, pub to: V3, pub t: f32, pub swing: bool, pub dur: f32 }

#[derive(Clone, Copy, PartialEq, Debug)]
pub enum Mode { Idle, Wander, GoTo, Food, Eat, Ball, ToBed, Sleep, Wake, Hop, Romp }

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
    pub rng: CRng,
    // Bubble
    pub pos: V3, pub yaw: f32, pub vel: V3, pub speed: f32,
    pub feet: [Foot; 4],
    last_pair: usize,
    pub mode: Mode, mode_t: f32, target: V3, has_target: bool,
    pub sq: f32, sq_v: f32,
    pub lean: [f32; 2], lean_v: [f32; 2],
    /// the hill's slope in his own frame (side, front): his body tilts with the ground under him, so on a
    /// hillside all four nubs reach the same short way down instead of the downhill ones stretching
    pub slope_tilt: [f32; 2],
    /// the ground's up direction under him, smoothed in world space (so turning on a hill doesn't wobble the tilt)
    pub ground_up: V3,
    /// world offset of the body over his feet (kept at zero: with the body tilted to the hill there is no shift)
    pub cog: V3,
    /// walking pace: 1 for an amble, more for a curious trot
    trot: f32,
    /// nose to the ground, sniffing something interesting
    sniff_t: f32, sniff_at: V3,
    /// how far the nose is tipped down (sniffing)
    pub nod: f32,
    pub lift: f32,
    pub nub: V3, nub_v: V3, prev_vel: V3,
    pub wob: f32, pub wob_ph: f32, pub wob_dir: V3,
    pub body_h: f32, body_hv: f32,
    pub hop_y: f32, hop_v: f32,
    pub blink: f32, next_blink: f32,
    pub look: [f32; 2], look_target: V3,
    pub happy_eyes: f32, pub mouth_open: f32, pub smile: f32, pub blush: f32, pub sleep_k: f32, pub surprise: f32,
    pub chew: f32, pub sour: f32, pub eager: f32, pub sad: f32, chew_t: f32, sour_t: f32, pub celebrate_t: f32,
    pet_t: f32, pet_cool: f32, pet_hand: Option<V3>,
    // mini-games
    pub play: Play, pub play_t: f32, pub score: i32, pub combo: u32, pub best_combo: u32, pub caught: u32, pub last_gain: i32,
    pub last_item: i32, pub rally: u32, pub hint_proximity: f32,
    spawn_t: f32, pub rush: Vec<RushBerry>, pub arena: V3,
    pub seek_round: u32, pub seek_phase: u32, pub seek_t: f32, seek_misses: u32, hide: Option<V3>, next_hint: f32,
    pub flutter: Vec<FlutterBug>,
    pub fish_round: u32, pub fish_phase: u32, pub fish_t: f32, fish_wait: f32, fish_window: f32, fish_nibble: f32,
    pub bobber: Option<V3>,
    // cozy island sandbox: forageables, tricks, landmarks & trainable stat multipliers
    pub forage: Vec<ForageSpot>, forage_t: f32,
    pub decor_mask: u32,
    pub speed_mult: f32, pub bounce_mult: f32, pub charm_mult: f32,
    spin_t: f32, sing_t: f32, sing_note_t: f32,
    pub accessory: u32,
    /// the other creatures on the island (pals.rs), and which one the last pal event was about
    pub pals: [Option<crate::pals::Pal>; crate::pals::MAX_PALS], pub pal_touched: i32,
    /// how grown he is (1 = the size of earlier builds) and how round berries have made him
    pub size: f32, pub plump: f32,
    /// how he looks: ears, tuft, antenna, tail (0..1 each), his pattern (0 none, 1 spots, 2 stripes, 3 clouds, 4 hearts) and how strong it is
    pub form: [f32; 4], pub pattern: [f32; 2],
    // things
    pub berry: Option<(V3, V3, f32)>,
    pub ball: Option<(V3, V3, Q, f32)>, kicks: u32,
    /// playing with the ball on his own (no player game): kicks then don't count as a played game
    solo_ball: bool, kick_goal: u32,
    /// a romp (zoomies): galloping about in bounds, with big leaps now and then and play bows between dashes
    romp_bow: f32, romp_jump: f32,
    /// a planned way past the cave (its turning points, the next one, what it leads to, when to plan again)
    path: Vec<V3>, path_i: usize, path_goal: V3, path_t: f32,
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
    /// free roam: how far a two-finger drag has slid the camera's look point away from Bubble (or the hide-and-seek
    /// spot), across the ground
    pub cam_pan: V3,
    /// Clear view: nothing tall is drawn between the camera and Bubble (only while zoomed in to CLEAR_VIEW_DIST)
    pub clear_view: bool,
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
            sq: 1.0, sq_v: 0.0, lean: [0.0; 2], lean_v: [0.0; 2], slope_tilt: [0.0; 2], ground_up: [0.0, 1.0, 0.0], cog: [0.0; 3], trot: 1.0, sniff_t: 0.0, sniff_at: [0.0; 3], nod: 0.0, lift: 0.0, nub: [0.0; 3], nub_v: [0.0; 3], prev_vel: [0.0; 3], wob: 0.0, wob_ph: 0.0, wob_dir: [0.0, 1.0, 0.0],
            body_h: STAND, body_hv: 0.0, hop_y: 0.0, hop_v: 0.0,
            blink: 0.0, next_blink: 2.0, look: [0.0; 2], look_target: [0.0; 3],
            happy_eyes: 0.0, mouth_open: 0.0, smile: 0.6, blush: 0.0, sleep_k: 0.0, surprise: 0.0,
            chew: 0.0, sour: 0.0, eager: 0.0, sad: 0.0, chew_t: 0.0, sour_t: 0.0, celebrate_t: 0.0,
            pet_t: 0.0, pet_cool: 0.0, pet_hand: None,
            play: Play::None, play_t: 0.0, score: 0, combo: 0, best_combo: 0, caught: 0, last_gain: 0,
            last_item: 0, rally: 0, hint_proximity: 0.0,
            spawn_t: 0.0, rush: vec![], arena: pos,
            seek_round: 0, seek_phase: 0, seek_t: 0.0, seek_misses: 0, hide: None, next_hint: 0.0,
            flutter: vec![],
            fish_round: 0, fish_phase: 0, fish_t: 0.0, fish_wait: 0.0, fish_window: 0.0, fish_nibble: 0.0,
            bobber: None,
            forage: vec![], forage_t: 2.5,
            decor_mask: 0,
            speed_mult: 1.0, bounce_mult: 1.0, charm_mult: 1.0,
            spin_t: 0.0, sing_t: 0.0, sing_note_t: 0.0,
            accessory: 0, pals: Default::default(), pal_touched: -1, size: 1.0, plump: 0.0, form: [0.0; 4], pattern: [0.0; 2],
            berry: None, ball: None, kicks: 0, solo_ball: false, kick_goal: 6, romp_bow: 0.0, romp_jump: 0.0, path: vec![], path_i: 0, path_goal: [0.0; 3], path_t: 0.0, particles: vec![], critters: vec![], ripples: vec![], tap_mark: None,
            hunger: 0.8, energy: 0.8, happiness: 0.8, hour: 13.0, events: 0,
            cam_yaw: yaw + PI + 0.5, cam_pitch: 0.38, cam_dist: 7.0, focus: add(pos, [0.0, 0.5, 0.0]), cam_idle: 0.0, cam_pan: [0.0; 3], clear_view: true,
            touch: None, view_w: 390.0, view_h: 844.0,
            cam: Cam { eye: [0.0; 3], at: [0.0; 3], fov: 0.9, aspect, view: [0.0; 16], proj: [0.0; 16], vp: [0.0; 16] },
        };
        for _ in 0..4 { g.spawn_forage(w); }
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
        g.update_cam(w, 1.0);
        g
    }

    fn body_q(&self) -> Q {
        tilt_q(self.yaw, [self.lean[0] + self.slope_tilt[0], self.lean[1] + self.slope_tilt[1] + self.nod])
    }
    pub fn fwd(&self) -> V3 { [self.yaw.sin(), 0.0, self.yaw.cos()] }
    pub fn right(&self) -> V3 { [self.yaw.cos(), 0.0, -self.yaw.sin()] }
    /// the body's radii at rest, grown and rounded
    pub fn radii(&self) -> V3 { radii(self.size, self.plump) }
    /// a hip, grown with the body
    pub fn hip(&self, k: usize) -> V3 { hip(k, self.size, self.plump) }
    pub fn stand(&self) -> f32 { stand(self.size, self.plump) }
    /// everything the renderer needs to draw him
    pub fn pose(&self, hues: [f32; 3], glow: f32) -> Pose {
        let air = sstep(0.0, 0.08, self.hop_y.max(self.lift));
        Pose {
            c: self.body_center(), q: self.body_q(), t: self.t, sq: self.sq, sleep_k: self.sleep_k,
            feet: [self.feet[0].pos, self.feet[1].pos, self.feet[2].pos, self.feet[3].pos], air,
            nub: self.nub, wob: self.wob, wob_ph: self.wob_ph, wob_dir: self.wob_dir,
            blink: self.blink, happy_eyes: self.happy_eyes, mouth_open: self.mouth_open, smile: self.smile, blush: self.blush, look: self.look,
            surprise: self.surprise, sad: self.sad, eager: self.eager, sour: self.sour, chew: self.chew, accessory: self.accessory,
            size: self.size, plump: self.plump, form: self.form, pattern: self.pattern, egg: false, hues, glow,
        }
    }
    // small doors for the pals (pals.rs)
    pub fn spawn_pub(&mut self, kind: u32, p: V3, v: V3, life: f32, size: f32, col: V3) { self.spawn(kind, p, v, life, size, col); }
    pub fn wake_pub(&mut self) { if self.mode == Mode::Sleep || self.mode == Mode::ToBed { self.wake(); } }
    pub fn greet_pub(&mut self) {
        if self.mode == Mode::Sleep || self.play != Play::None { return; }
        self.hop(3.4); self.pet_t = self.pet_t.max(0.8);
    }
    pub fn celebrate_pub(&mut self) { if self.mode != Mode::Sleep { self.celebrate_t = 2.6; } }
    pub fn look_at_pub(&mut self, p: V3) { if self.mode != Mode::Sleep { self.look_target = p; } }
    pub fn kick_ball_pub(&mut self, v: V3) { if let Some(b) = self.ball.as_mut() { b.1 = v; } }
    pub fn body_center(&self) -> V3 { add(self.pos, [self.cog[0], self.body_h + self.hop_y, self.cog[2]]) }
    /// where a foot wants to stand: under its hip, splayed a little, led by the velocity
    fn ideal_foot(&self, w: &World, k: usize, lead: f32) -> V3 {
        let hp = self.hip(k);
        // feet sit right at the rim of the blob so only their tips peek out
        let splay = 1.45;
        // the body is tilted with the hill, so each leg points straight down out of it, square to the slope,
        // and the foot lands where that leg points: all four nubs reach the same short way
        let q = tilt_q(self.yaw, self.slope_tilt);
        let off = q_rot(q, [hp[0] * splay, -self.stand(), hp[2] * 1.35]);
        let off = [off[0] + self.cog[0], 0.0, off[2] + self.cog[2]];
        let mut p = add(add(self.pos, off), mul(self.vel, lead));
        p[1] = w.floor(p[0], p[2]).max(w.water_at(p[0], p[2]).unwrap_or(-99.0));
        p
    }
    /// plant all four feet under him at once (after he is moved)
    pub fn reset_feet(&mut self, w: &World) {
        // moved: take the new ground's tilt at once so the feet plant square to it
        if self.mode != Mode::Sleep { self.ground_up = ground_up(w, self.pos[0], self.pos[2], 0.3 * self.size.max(0.5)); self.slope_tilt = tilt_to(self.ground_up, self.yaw); }
        for k in 0..4 { let f = self.ideal_foot(w, k, 0.0); self.feet[k] = Foot { pos: f, from: f, to: f, t: 1.0, swing: false, dur: 0.2 }; }
    }

    pub fn set_mode(&mut self, m: Mode, t: f32) { if m != Mode::Wander { self.trot = 1.0; } self.mode = m; self.mode_t = t; }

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
    /// two-finger drag: slide the camera across the island, the ground following the fingers
    pub fn pan(&mut self, dx: f32, dy: f32) {
        if !(dx.is_finite() && dy.is_finite()) { return; }
        // ground distance per screen point at the look point, a little more when looking across the ground
        let per = self.cam_dist * 2.0 * (self.cam.fov * 0.5).tan() / self.view_h.max(1.0);
        let (s, c) = self.cam_yaw.sin_cos();
        let right = [c, 0.0, -s]; let fwd = [-s, 0.0, -c];
        let depth = 1.0 / self.cam_pitch.sin().max(0.35);
        self.cam_pan = add(self.cam_pan, add(mul(right, -dx * per), mul(fwd, dy * per * depth)));
        self.cam_idle = 0.0;
    }
    pub fn zoom(&mut self, f: f32) { if f > 0.0 { self.cam_dist = clamp(self.cam_dist / f, CAM_MIN, CAM_MAX); self.cam_idle = 0.0; } }

    fn tap(&mut self, w: &World, x: f32, y: f32, on_bubble: bool) {
        if self.play == Play::Fish {
            self.fish_tap(w);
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
            let hit_bug = self.flutter.iter().find_map(|b| {
                let (sx, sy, vis) = self.to_screen(b.p);
                if vis && len2(sx - x, sy - y) < 58.0 { Some([b.p[0], b.ground, b.p[2]]) } else { None }
            });
            if let Some(spot) = hit_bug {
                self.target = spot; self.has_target = true; self.set_mode(Mode::GoTo, 12.0);
                self.look_target = add(spot, [0.0, 0.6, 0.0]);
                return;
            }
        }
        if self.play == Play::None && !on_bubble && self.tap_pal(x, y) { return; }
        if on_bubble {
            self.events |= EV_POKED;
            self.surprise = 1.0; self.wob = 0.9; self.wob_dir = norm(sub(self.body_center(), self.cam.eye));
            self.sq_v -= 4.0;
            if self.mode == Mode::Sleep { self.sq_v -= 2.0; return; }
            if self.mode == Mode::Idle || self.mode == Mode::Wander { self.hop(4.2); }
            let c = self.body_center();
            for _ in 0..5 { self.spawn(P_SPARK, add(c, [self.rng.r(-0.3, 0.3), 0.3, self.rng.r(-0.3, 0.3)]), [self.rng.r(-0.6, 0.6), self.rng.r(0.8, 1.6), self.rng.r(-0.6, 0.6)], 0.7, 0.09, [1.0, 0.95, 0.7]); }
            return;
        }
        // In free roam: tapping a fluttering butterfly/firefly pops sparkles & logs a critter discovery!
        if self.play == Play::None {
            let hit_critter = self.critters.iter().enumerate().find_map(|(idx, c)| {
                let (sx, sy, vis) = self.to_screen(c.p);
                if vis && len2(sx - x, sy - y) < 42.0 { Some((idx, c.p, c.col, c.kind)) } else { None }
            });
            if let Some((idx, cp, col, kind)) = hit_critter {
                self.events |= EV_BUTTERFLY;
                self.last_item = if kind == P_FIREFLY { 13 } else { 10 + (idx % 3) as i32 };
                self.look_target = cp;
                for _ in 0..8 {
                    self.spawn(P_SPARK, cp, [self.rng.r(-0.9, 0.9), self.rng.r(0.5, 1.6), self.rng.r(-0.9, 0.9)], 0.85, 0.08, col);
                }
                if self.mode != Mode::Sleep && self.mode != Mode::ToBed { self.hop(2.6); }
                return;
            }
            // Tapping a sparkling forageable or buried treasure mound sends Bubble straight to collect/dig it!
            let hit_forage = self.forage.iter().find_map(|f| {
                let (sx, sy, vis) = self.to_screen(add(f.p, [0.0, 0.12, 0.0]));
                if vis && len2(sx - x, sy - y) < 48.0 { Some(f.p) } else { None }
            });
            if let Some(fp) = hit_forage {
                if self.mode != Mode::Sleep && self.mode != Mode::ToBed {
                    self.target = fp; self.has_target = true; self.set_mode(Mode::GoTo, 18.0);
                    self.tap_mark = Some((fp, 0.0));
                    self.look_target = fp;
                }
                return;
            }
        }
        let (ro, rd) = self.ray(x, y);
        let Some((p, water)) = w.raycast(ro, rd) else { return };
        if water {
            self.splash(p, 1.0);
            self.events |= EV_SPLASH;
            if self.mode != Mode::Sleep && len(sub(p, self.pos)) < 12.0 { self.look_target = p; self.surprise = 0.6; }
            return;
        }
        if self.mode == Mode::Sleep || self.mode == Mode::ToBed { return; }
        // nearest walkable spot to the tap
        let mut best = None;
        for r in [0.0f32, 0.5, 1.0, 1.6] { for k in 0..8 {
            let a = k as f32 * TAU / 8.0;
            let q = [p[0] + a.cos() * r, p[2] + a.sin() * r];
            if w.walkable(q[0], q[1]) { best = Some([q[0], w.height(q[0], q[1]), q[1]]); break; }
        } if best.is_some() { break; } }
        if let Some(b) = best {
            self.target = b; self.has_target = true; self.set_mode(Mode::GoTo, 30.0);
            self.tap_mark = Some((b, 0.0));
            self.look_target = b;
        }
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
            2 => { // play: the ball bounces in from the camera side and rolls past Bubble (or starts a rally!)
                if self.mode == Mode::Sleep || self.mode == Mode::ToBed || self.play != Play::None { return; }
                let to_cam = norm([self.cam.eye[0] - self.pos[0], 0.0, self.cam.eye[2] - self.pos[2]]);
                let side = [-to_cam[2], 0.0, to_cam[0]];
                let start = add(add(self.pos, mul(to_cam, 2.2)), [0.0, 1.8, 0.0]);
                let v = add(mul(to_cam, -2.2), add(mul(side, self.rng.r(-1.2, 1.2)), [0.0, 2.0, 0.0]));
                self.ball = Some((add(start, mul(side, 0.3)), v, [0.0, 0.0, 0.0, 1.0], 0.0));
                self.kicks = 0; self.rally = 0; self.solo_ball = false; self.kick_goal = 6 + self.rng.i(5) as u32;
                self.set_mode(Mode::Ball, 40.0);
                self.surprise = 0.5;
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
            11..=15 => self.do_trick(w, a - 10),
            _ => {}
        }
    }
    fn do_trick(&mut self, w: &World, which: i32) {
        if self.mode == Mode::Sleep || self.mode == Mode::ToBed || self.play != Play::None { return; }
        self.events |= EV_TRICK;
        self.last_item = which;
        let c = self.body_center();
        match which {
            1 => { // Spin
                self.spin_t = 1.15;
                self.hop(3.2 * self.bounce_mult);
                self.wob = 0.7; self.happy_eyes = 1.0;
                for _ in 0..8 { self.spawn(P_SPARK, add(c, [self.rng.r(-0.3, 0.3), 0.25, self.rng.r(-0.3, 0.3)]), [self.rng.r(-1.0, 1.0), self.rng.r(0.8, 1.8), self.rng.r(-1.0, 1.0)], 0.9, 0.09, [1.0, 0.85, 0.4]); }
            }
            2 => { // Sing
                self.sing_t = 2.6; self.sing_note_t = 0.05;
                self.has_target = false; self.set_mode(Mode::Idle, 2.8);
                self.happy_eyes = 1.0; self.blush = 0.9;
            }
            3 => { // Sniff & Dig
                let a = self.yaw;
                let spot = [self.pos[0] + a.sin() * 0.65, w.height(self.pos[0] + a.sin() * 0.65, self.pos[2] + a.cos() * 0.65) + 0.05, self.pos[2] + a.cos() * 0.65];
                self.sniff_at = spot; self.sniff_t = 1.8;
                self.has_target = false; self.set_mode(Mode::Idle, 2.0);
                // If near a forage spot, collect it immediately!
                if let Some(i) = self.forage.iter().position(|f| len2(f.p[0] - self.pos[0], f.p[2] - self.pos[2]) < 2.2) {
                    let f = self.forage.remove(i);
                    self.collect_forage(f);
                } else {
                    for _ in 0..6 { self.spawn(P_SPARK, spot, [self.rng.r(-0.7, 0.7), self.rng.r(0.4, 1.1), self.rng.r(-0.7, 0.7)], 0.65, 0.07, [0.78, 0.62, 0.42]); }
                }
            }
            4 => { // Super Boing
                self.hop(5.6 * self.bounce_mult);
                self.sq_v -= 5.0; self.wob = 0.95; self.surprise = 0.8;
                for _ in 0..10 { self.spawn(P_SPARK, add(c, [0.0, 0.1, 0.0]), [self.rng.r(-1.2, 1.2), self.rng.r(0.8, 2.2), self.rng.r(-1.2, 1.2)], 0.9, 0.1, [0.55, 0.88, 1.0]); }
                self.spawn(P_HEART, add(c, [0.0, 0.55, 0.0]), [0.0, 0.7, 0.0], 1.4, 0.15, [1.0, 0.45, 0.65]);
            }
            _ => { // Zoomies (triggers the built-in Romp!)
                self.start_romp(w);
            }
        }
    }
    fn wake(&mut self) {
        if self.mode == Mode::Sleep { self.events |= EV_WOKE; }
        self.set_mode(Mode::Wake, 1.4); self.sq_v += 3.0;
    }
    fn hop(&mut self, v: f32) { if self.hop_y <= 0.001 { self.hop_v = v * self.bounce_mult.clamp(0.85, 1.35); self.sq_v -= 3.0; } }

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
        self.fish_round = 0; self.fish_phase = 0; self.fish_t = 0.0; self.fish_wait = 0.0; self.fish_window = 0.0; self.fish_nibble = 0.0;
        self.bobber = None; self.flutter.clear(); self.hint_proximity = 0.0;
        self.berry = None; self.ball = None; self.pet_t = 0.0;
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

    /// Butterfly Flutter: chase shimmering meadow butterflies for 38 seconds!
    fn start_flutter(&mut self, w: &World) {
        if self.mode == Mode::Sleep || self.mode == Mode::ToBed { self.events |= EV_WOKE; }
        self.clear_play(); self.reset_play();
        self.play = Play::Flutter; self.play_t = FLUTTER_TIME; self.spawn_t = 0.3;
        self.arena = self.pos; self.has_target = false;
        self.set_mode(Mode::Idle, 1.0e3);
        self.cam_dist = 8.4; self.cam_pitch = 0.68; self.cam_idle = 0.0;
        self.surprise = 0.7; self.hop(3.4);
        for _ in 0..3 { self.spawn_flutter_bug(w); }
    }
    fn spawn_flutter_bug(&mut self, w: &World) {
        let c = lerp3(self.arena, self.pos, 0.45);
        for _ in 0..24 {
            let a = self.rng.r(0.0, TAU); let d = self.rng.r(1.6, 5.2);
            let (x, z) = (c[0] + a.cos() * d, c[2] + a.sin() * d);
            if !w.walkable(x, z) { continue; }
            let g = w.height(x, z);
            let rare = self.rng.chance(0.18);
            let col = if rare { [1.0, 0.88, 0.28] } else {
                [[1.0, 0.52, 0.78], [0.42, 0.78, 1.0], [0.78, 0.58, 1.0], [1.0, 0.72, 0.32]][self.rng.i(4)]
            };
            let phase = self.rng.r(0.0, TAU);
            self.flutter.push(FlutterBug { p: [x, g + 0.75, z], home: [x, g, z], col, rare, phase, life: if rare { 6.0 } else { 8.5 }, ground: g });
            return;
        }
    }
    fn flutter_step(&mut self, w: &World, dt: f32) {
        self.play_t -= dt;
        self.spawn_t -= dt;
        if self.play_t > 2.0 && self.spawn_t <= 0.0 && self.flutter.len() < 6 {
            self.spawn_t = self.rng.r(1.0, 1.8);
            self.spawn_flutter_bug(w);
        }
        let mut i = 0;
        while i < self.flutter.len() {
            let mut b = self.flutter[i];
            b.life -= dt; b.phase += dt * if b.rare { 2.6 } else { 1.8 };
            let ox = (b.phase * 0.9).sin() * 0.95;
            let oz = (b.phase * 0.75 + 1.1).cos() * 0.95;
            b.p[0] = b.home[0] + ox;
            b.p[2] = b.home[2] + oz;
            b.ground = w.height(b.p[0], b.p[2]);
            b.p[1] = b.ground + 0.62 + (b.phase * 2.2).sin().abs() * 0.45;
            let near = len2(b.p[0] - self.pos[0], b.p[2] - self.pos[2]) < 0.78;
            if near {
                self.flutter.remove(i);
                self.combo += 1; self.best_combo = self.best_combo.max(self.combo); self.caught += 1;
                let mult = (1 + self.combo / 4).min(4) as i32;
                let base = if b.rare { 4 } else { 2 };
                self.last_gain = base * mult; self.score += self.last_gain;
                self.last_item = if b.rare { 12 } else { 10 + (self.caught % 2) as i32 };
                self.events |= EV_BUTTERFLY | EV_CAUGHT | if b.rare { EV_GOLD } else { 0 };
                self.hop(3.4); self.sq_v -= 3.0; self.wob = 0.6;
                for _ in 0..10 { self.spawn(P_SPARK, b.p, [self.rng.r(-1.0, 1.0), self.rng.r(0.6, 1.8), self.rng.r(-1.0, 1.0)], 0.85, 0.09, b.col); }
                continue;
            }
            if b.life <= 0.0 {
                self.flutter.remove(i);
                self.combo = 0;
                continue;
            }
            self.flutter[i] = b; i += 1;
        }
        if self.play_t <= 0.0 { self.play_t = 0.0; self.finish_play(); }
    }

    /// Pond Fishing: 5 cozy casts at the meadow pond. Wait for the splash & tap to reel in!
    fn start_fish(&mut self, w: &World) {
        if self.mode == Mode::Sleep || self.mode == Mode::ToBed { self.events |= EV_WOKE; }
        self.clear_play(); self.reset_play();
        self.play = Play::Fish;
        self.pos = w.fish_stand; self.vel = [0.0; 3]; self.speed = 0.0;
        let to_w = sub(w.fish_water, w.fish_stand);
        self.yaw = to_w[0].atan2(to_w[2]);
        self.reset_feet(w);
        self.body_h = self.stand(); self.body_hv = 0.0; self.hop_y = 0.0; self.hop_v = 0.0;
        self.has_target = false; self.set_mode(Mode::Idle, 1.0e3);
        self.look_target = w.fish_water;
        self.cam_yaw = self.yaw + PI + 0.42; self.cam_pitch = 0.36; self.cam_dist = 6.6; self.cam_idle = 0.0;
        self.begin_fish_round(w);
    }
    fn begin_fish_round(&mut self, w: &World) {
        self.fish_round += 1; self.fish_phase = 0; self.fish_t = 0.0;
        self.fish_wait = self.rng.r(2.0, 4.2);
        self.fish_window = 1.25;
        self.fish_nibble = self.rng.r(0.8, 1.6);
        self.bobber = Some(w.fish_water);
        self.splash(w.fish_water, 0.65);
        self.events |= EV_FISH_CAST;
        self.hop(2.2);
    }
    fn fish_tap(&mut self, w: &World) {
        match self.fish_phase {
            1 => { // Caught on bite!
                let react = self.fish_t;
                let perfect = react < 0.42;
                self.combo += 1; self.best_combo = self.best_combo.max(self.combo); self.caught += 1;
                let pts = if perfect { 35 } else { 20 } + (self.combo as i32 * 5).min(20);
                self.last_gain = pts; self.score += pts;
                let r = self.rng.f();
                self.last_item = if perfect && r < 0.35 { 18 } else if r < 0.35 { 14 } else if r < 0.65 { 15 } else if r < 0.88 { 16 } else { 17 };
                self.events |= EV_FISH_CAUGHT | if perfect { EV_GOLD } else { 0 };
                self.fish_phase = 2; self.fish_t = 1.85;
                self.bobber = None;
                self.splash(w.fish_water, 1.35);
                self.hop(4.4); self.sq_v -= 4.0; self.wob = 0.8; self.surprise = 0.8;
                let c = self.body_center();
                for _ in 0..12 { self.spawn(P_SPARK, add(c, [0.0, 0.35, 0.0]), [self.rng.r(-1.0, 1.0), self.rng.r(1.0, 2.2), self.rng.r(-1.0, 1.0)], 0.9, 0.1, [0.45, 0.88, 1.0]); }
                self.spawn(P_HEART, add(c, [0.0, 0.55, 0.0]), [0.0, 0.7, 0.0], 1.5, 0.15, [1.0, 0.45, 0.65]);
            }
            0 => { // Too early!
                self.combo = 0; self.last_gain = 0;
                self.events |= EV_FISH_MISS;
                self.fish_phase = 3; self.fish_t = 1.35;
                self.bobber = None; self.splash(w.fish_water, 0.5); self.wob = 0.4;
            }
            _ => {}
        }
    }
    fn fish_step(&mut self, w: &World, dt: f32) {
        self.fish_t += dt;
        match self.fish_phase {
            0 => {
                if let Some(mut bp) = self.bobber {
                    bp[1] = w.pond_level + (self.t * 3.5).sin() * 0.025;
                    self.bobber = Some(bp);
                }
                self.fish_nibble -= dt;
                if self.fish_nibble <= 0.0 && self.fish_t < self.fish_wait - 0.45 {
                    self.fish_nibble = self.rng.r(1.1, 1.8);
                    self.splash(w.fish_water, 0.35);
                    self.events |= EV_FISH_NIBBLE;
                }
                if self.fish_t >= self.fish_wait {
                    self.fish_phase = 1; self.fish_t = 0.0;
                    self.splash(w.fish_water, 1.2);
                    self.events |= EV_FISH_BITE;
                    self.surprise = 1.0; self.sq_v -= 2.5;
                }
            }
            1 => {
                if let Some(mut bp) = self.bobber {
                    bp[1] = w.pond_level - 0.12 + (self.t * 28.0).sin() * 0.04;
                    self.bobber = Some(bp);
                }
                if self.fish_t >= self.fish_window {
                    self.combo = 0; self.last_gain = 0;
                    self.events |= EV_FISH_MISS;
                    self.fish_phase = 3; self.fish_t = 1.35;
                    self.bobber = None;
                }
            }
            _ => {
                self.fish_t -= dt * 2.0; // fish_t counts down in phases 2 and 3 (compensating += dt above)
                if self.fish_t <= 0.0 {
                    if self.fish_round >= FISH_ROUNDS { self.finish_play(); } else { self.begin_fish_round(w); }
                }
            }
        }
    }

    // ---------- cozy island foraging & digging ----------
    fn spawn_forage(&mut self, w: &World) {
        if self.forage.len() >= 6 { return; }
        for _ in 0..32 {
            let a = self.rng.r(0.0, TAU); let d = self.rng.r(2.8, 15.0);
            let (x, z) = (self.pos[0] + a.cos() * d, self.pos[2] + a.sin() * d);
            if !w.walkable(x, z) { continue; }
            if self.forage.iter().any(|f| len2(f.p[0] - x, f.p[2] - z) < 2.2) { continue; }
            let h = w.height(x, z);
            let r = self.rng.f();
            let (mesh_kind, item_id) = if r < 0.20 {
                (4u32, 19 + self.rng.i(3) as i32) // buried treasure mound -> rare treasures 19..=21
            } else if h < 1.15 {
                (0u32, 1 + self.rng.i(2) as i32) // seashell / pearl
            } else if r < 0.48 {
                (1u32, 3 + self.rng.i(2) as i32) // glowing shroom / mooncap
            } else if r < 0.74 {
                (2u32, 5 + self.rng.i(2) as i32) // star clover / sun petal
            } else {
                (3u32, 7 + self.rng.i(3) as i32) // golden acorn / pine amber / rainbow pebble
            };
            let spin = self.rng.r(0.0, TAU);
            self.forage.push(ForageSpot { p: [x, h, z], mesh_kind, item_id, spin, age: 0.0 });
            return;
        }
    }
    fn collect_forage(&mut self, f: ForageSpot) {
        self.last_item = f.item_id;
        let dig = f.mesh_kind == 4;
        self.events |= if dig { EV_DIG } else { EV_FORAGE };
        self.hop(if dig { 3.8 } else { 2.8 });
        self.sq_v -= 3.5; self.wob = 0.65; self.happy_eyes = 1.0;
        let col = if dig { [1.0, 0.85, 0.28] } else { [0.6, 0.98, 0.82] };
        for _ in 0..10 {
            self.spawn(P_SPARK, add(f.p, [0.0, 0.18, 0.0]), [self.rng.r(-1.0, 1.0), self.rng.r(0.8, 2.0), self.rng.r(-1.0, 1.0)], 0.9, 0.09, col);
        }
    }
    fn forage_step(&mut self, w: &World, dt: f32) {
        if self.play != Play::None { return; }
        self.forage_t -= dt;
        if self.forage_t <= 0.0 {
            self.forage_t = self.rng.r(10.0, 18.0);
            self.spawn_forage(w);
        }
        let mut i = 0;
        while i < self.forage.len() {
            self.forage[i].age += dt;
            let fp = self.forage[i].p;
            if self.mode != Mode::Sleep && len2(fp[0] - self.pos[0], fp[2] - self.pos[2]) < 0.72 {
                let f = self.forage.remove(i);
                self.collect_forage(f);
                continue;
            }
            if self.forage[i].age > 240.0 {
                self.forage.remove(i);
                continue;
            }
            i += 1;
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
        self.reset_feet(w);
        self.body_h = self.stand(); self.body_hv = 0.0; self.hop_y = 0.0; self.hop_v = 0.0;
        self.look_target = add(self.arena, [0.0, 0.5, 0.0]);
        self.next_hint = 7.5;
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
                // compute how closely the camera is looking toward Bubble (0..1) for audible giggle warmth!
                let cf = norm(sub(self.cam.at, self.cam.eye));
                let tb = norm(sub(self.body_center(), self.cam.eye));
                self.hint_proximity = sat((dot(cf, tb) - 0.35) / 0.62);
                // giggles give him away after a while, then little hops
                if self.seek_t > self.next_hint {
                    self.next_hint = self.seek_t + if self.seek_t > 22.0 { 2.4 } else { 3.8 };
                    let c = self.body_center();
                    for k in 0..2 { self.spawn(P_NOTE, add(c, [0.1 * k as f32, 0.45, 0.0]), [self.rng.r(-0.2, 0.2), 0.55, self.rng.r(-0.2, 0.2)], 1.8, 0.13, [1.0, 0.85, 0.4]); }
                    self.wob = 0.5; self.sq_v -= 2.0;
                    self.events |= EV_GIGGLE;
                    if self.seek_t > 22.0 { self.hop(3.2); }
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

    fn spawn(&mut self, kind: u32, p: V3, v: V3, life: f32, size: f32, col: V3) {
        if self.particles.len() >= 160 { return; }
        let spin = self.rng.r(-2.0, 2.0);
        self.particles.push(Particle { p, v, life, max: life, size, kind, col, spin });
    }

    // ---------- simulation ----------
    pub fn step(&mut self, w: &World, dt: f32) {
        let dt = dt.min(0.05);
        self.t += dt;
        if let Some(tc) = self.touch.as_mut() { tc.t += dt; }
        if self.spin_t > 0.0 {
            self.spin_t = (self.spin_t - dt).max(0.0);
            self.yaw += TAU * 1.45 * dt;
        }
        if self.sing_t > 0.0 {
            self.sing_t = (self.sing_t - dt).max(0.0);
            self.sing_note_t -= dt;
            if self.sing_note_t <= 0.0 {
                self.sing_note_t = 0.32;
                let c = self.body_center();
                let col = [[1.0, 0.82, 0.38], [1.0, 0.58, 0.82], [0.55, 0.88, 1.0]][self.rng.i(3)];
                self.spawn(P_NOTE, add(c, [self.rng.r(-0.18, 0.18), 0.48, 0.0]), [self.rng.r(-0.22, 0.22), 0.65, self.rng.r(-0.22, 0.22)], 1.6, 0.14, col);
                self.sq_v -= 1.4;
            }
        }
        self.think(w, dt);
        match self.play {
            Play::Rush => self.rush_step(w, dt),
            Play::Seek => self.seek_step(w, dt),
            Play::Flutter => self.flutter_step(w, dt),
            Play::Fish => self.fish_step(w, dt),
            Play::None => self.forage_step(w, dt),
        }
        self.walk(w, dt);
        self.springs(w, dt);
        self.face(dt);
        self.step_pals(w, dt);
        self.things(w, dt);
        self.ambient(w, dt);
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
                self.hop(3.9);
                let c = self.body_center();
                for _ in 0..6 { let col = [[1.0, 0.85, 0.3], [0.5, 0.8, 1.0], [1.0, 0.5, 0.7]][self.rng.i(3)]; self.spawn(P_SPARK, add(c, [0.0, 0.35, 0.0]), [self.rng.r(-1.2, 1.2), self.rng.r(1.4, 2.4), self.rng.r(-1.2, 1.2)], 1.0, 0.1, col); }
                self.spawn(P_HEART, add(c, [0.0, 0.5, 0.0]), [self.rng.r(-0.2, 0.2), 0.6, 0.0], 1.5, 0.15, [1.0, 0.4, 0.55]);
            }
        }
        match self.mode {
            Mode::Idle => {
                self.has_target = false;
                if self.mode_t <= 0.0 && self.pet_t <= 0.0 && self.play == Play::None {
                    let r = self.rng.f();
                    if self.happiness > 0.65 && r < 0.1 && !sleepy { self.set_mode(Mode::Hop, 1.2); self.hop(3.6); }
                    else if r < 0.22 && !sleepy && self.happiness > 0.5 && self.energy > 0.45 { self.start_romp(w); }
                    else if r < 0.3 && !sleepy {
                        // sniff the ground just ahead
                        let a = self.yaw + self.rng.r(-0.7, 0.7);
                        self.sniff_at = [self.pos[0] + a.sin() * 0.7, w.height(self.pos[0] + a.sin() * 0.7, self.pos[2] + a.cos() * 0.7) + 0.05, self.pos[2] + a.cos() * 0.7];
                        self.sniff_t = self.rng.r(1.6, 2.6);
                        self.set_mode(Mode::Idle, self.sniff_t + self.rng.r(0.3, 1.0));
                    }
                    else if r < 0.5 && !sleepy && self.energy > 0.3 && self.ball_near(w, 20.0) {
                        // the ball is lying about: he goes and plays with it on his own
                        self.kicks = 0; self.solo_ball = true; self.kick_goal = 3 + self.rng.i(5) as u32;
                        self.set_mode(Mode::Ball, 30.0); self.surprise = self.surprise.max(0.3);
                    }
                    else { self.pick_wander(w); }
                }
                // glance around now and then, sometimes a quick double take
                if self.sniff_t <= 0.0 && self.rng.chance(dt * 0.7) {
                    let a = self.rng.r(0.0, TAU); let h = self.rng.r(0.2, 1.6);
                    self.look_target = add(self.pos, [a.cos() * 4.0, h, a.sin() * 4.0]);
                    if self.rng.chance(0.2) { self.surprise = self.surprise.max(0.25); }
                }
            }
            Mode::Hop => { if self.mode_t <= 0.0 { self.set_mode(Mode::Idle, self.rng.r(1.0, 3.0)); } }
            Mode::Romp => {
                if self.romp_bow > 0.0 {
                    // play bow: front down, bottom up, a wiggle, then off again
                    self.romp_bow -= dt; self.has_target = false;
                    if self.rng.chance(dt * 6.0) { self.wob = self.wob.max(0.3); }
                    if self.romp_bow <= 0.0 { self.romp_dash(w); self.hop(3.0); }
                } else {
                    let arrived = len2(self.target[0] - self.pos[0], self.target[2] - self.pos[2]) < 0.7;
                    if !self.has_target || arrived {
                        if arrived && self.rng.chance(0.35) { self.romp_bow = self.rng.r(0.7, 1.1); self.vel = mul(self.vel, 0.3); self.sq_v -= 2.0; }
                        else { self.romp_dash(w); }
                    }
                    // the gallop: at a run he goes in low bounds, and now and then takes a big leap
                    self.romp_jump -= dt;
                    if self.speed > 2.0 && self.hop_y <= 0.001 && self.hop_v == 0.0 {
                        if self.romp_jump <= 0.0 {
                            self.hop(4.4); self.romp_jump = self.rng.r(1.8, 3.6);
                            let c = self.body_center();
                            for _ in 0..4 { self.spawn(P_SPARK, add(c, [0.0, -0.2, 0.0]), [self.rng.r(-0.6, 0.6), self.rng.r(0.3, 0.9), self.rng.r(-0.6, 0.6)], 0.6, 0.07, [1.0, 0.95, 0.75]); }
                        } else { self.hop(1.6); }
                    }
                }
                self.happy_eyes = self.happy_eyes.max(0.6);
                if self.mode_t <= 0.0 { self.has_target = false; self.romp_bow = 0.0; self.set_mode(Mode::Hop, 1.2); self.hop(3.4); }
            }
            Mode::Wander | Mode::GoTo => {
                if !self.has_target || self.mode_t <= 0.0 || len2(self.target[0] - self.pos[0], self.target[2] - self.pos[2]) < 0.35 {
                    let arrived = self.has_target;
                    self.has_target = false; self.trot = 1.0;
                    let rest = if sleepy { self.rng.r(3.0, 6.0) } else { self.rng.r(0.8, 3.0) };
                    self.set_mode(Mode::Idle, rest);
                    if arrived && !sleepy && self.rng.chance(0.45) {
                        let a = self.yaw + self.rng.r(-0.5, 0.5);
                        let (x, z) = (self.pos[0] + a.sin() * 0.65, self.pos[2] + a.cos() * 0.65);
                        self.sniff_at = [x, w.height(x, z) + 0.05, z]; self.sniff_t = self.rng.r(1.4, 2.4);
                        self.set_mode(Mode::Idle, self.sniff_t + rest * 0.5);
                    }
                } else if self.mode == Mode::Wander && self.rng.chance(dt * 0.08) && self.trot <= 1.0 {
                    // stop short to check something out on the way
                    self.has_target = false;
                    let a = self.yaw + self.rng.r(-0.9, 0.9);
                    let (x, z) = (self.pos[0] + a.sin() * 0.7, self.pos[2] + a.cos() * 0.7);
                    self.sniff_at = [x, w.height(x, z) + 0.05, z]; self.sniff_t = self.rng.r(1.2, 2.0);
                    self.set_mode(Mode::Idle, self.sniff_t + 0.4);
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
                if self.mode_t <= 0.0 { self.set_mode(Mode::Hop, 1.0); self.hop(3.4); }
            }
            Mode::Ball => {
                if let Some((bp, bv, _, _)) = self.ball {
                    self.look_target = bp;
                    let d = len2(bp[0] - self.pos[0], bp[2] - self.pos[2]);
                    let settled = len(bv) < 3.0;
                    if settled { self.target = [bp[0], 0.0, bp[2]]; self.has_target = true; } else { self.has_target = false; }
                    // a ball on ground he won't step onto (the pond's edge) he reaches for with a nub
                    let reach = if w.ground_ok(bp[0], bp[2]) { 0.62 } else { 1.0 };
                    if d < reach && bp[1] - w.height(bp[0], bp[2]) < 0.45 {
                        // kick it on, away from Bubble, a little upward, and away from the pond when it is close
                        let mut dir = norm([bp[0] - self.pos[0], 0.0, bp[2] - self.pos[2]]);
                        let to_pond = [w.pond_c[0] - bp[0], 0.0, w.pond_c[1] - bp[2]];
                        if len(to_pond) < w.pond_r * 2.0 && dot(dir, norm(to_pond)) > -0.2 { dir = norm(sub(dir, mul(norm(to_pond), 1.4))); }
                        let side = [-dir[2], 0.0, dir[0]];
                        // on his own he mixes soft nudges he can chase with the odd big kick
                        let power = if self.solo_ball && self.rng.chance(0.7) { self.rng.r(1.6, 2.6) } else { self.rng.r(2.8, 4.2) };
                        let kick = add(add(mul(dir, power), mul(side, self.rng.r(-1.2, 1.2))), [0.0, self.rng.r(1.0, 3.0) * power / 4.2, 0.0]);
                        if let Some(b) = self.ball.as_mut() { b.1 = kick; b.3 = 0.0; }
                        self.kicks += 1; self.sq_v -= 3.0; self.wob = 0.6;
                        if !self.solo_ball {
                            self.rally += 1;
                            self.events |= EV_PLAYED | EV_RALLY;
                        }
                        self.hop(2.4);
                        if self.kicks >= self.kick_goal { self.set_mode(Mode::Hop, 1.4); }
                    }
                }
                if self.mode_t <= 0.0 { self.set_mode(Mode::Idle, 2.0); }
            }
            Mode::ToBed => {
                self.target = w.nest; self.has_target = true; self.look_target = add(w.nest, [0.0, 0.3, 0.0]);
                if len2(w.nest[0] - self.pos[0], w.nest[2] - self.pos[2]) < 0.15 {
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
        // the ball stays lying about after a game so he can go back to it; it is gone only once it has sat far from
        // him (over 30 m) or in the water for a while
        let (me, alone) = (self.pos, self.mode != Mode::Ball);
        if let Some(b) = self.ball.as_mut() {
            b.3 += dt;
            let far = len2(b.0[0] - me[0], b.0[2] - me[2]) > 30.0 || w.water_at(b.0[0], b.0[2]).is_some();
            if !far { b.3 = b.3.min(1.0); }
            if far && b.3 > 40.0 && alone { self.ball = None; }
        }
    }

    /// is the ball lying on dry ground within `r` of him?
    fn ball_near(&self, w: &World, r: f32) -> bool {
        self.ball.is_some_and(|b| len2(b.0[0] - self.pos[0], b.0[2] - self.pos[2]) < r && w.ground_ok(b.0[0], b.0[2]))
    }
    /// his home switched between the nest and the cave: eggs move to their new spot, and he steps clear of new walls
    pub fn home_changed(&mut self, w: &World) {
        for k in 0..crate::pals::MAX_PALS {
            let egg = self.pals[k].as_ref().is_some_and(|p| p.kind == crate::pals::PAL_EGG);
            if egg { let at = crate::pals::egg_spot(w, k); if let Some(p) = self.pals[k].as_mut() { p.pos = at; } }
        }
        let (cx, cz) = w.collide(self.pos[0], self.pos[2], self.radii()[0] * 0.95);
        if cx != 0.0 || cz != 0.0 { self.pos[0] += cx; self.pos[2] += cz; self.pos[1] = w.height(self.pos[0], self.pos[2]); self.reset_feet(w); }
    }
    /// zoomies: a burst of galloping about between nearby spots
    fn start_romp(&mut self, w: &World) {
        self.romp_bow = 0.0; self.romp_jump = self.rng.r(1.0, 2.5);
        self.set_mode(Mode::Romp, self.rng.r(9.0, 15.0));
        self.surprise = self.surprise.max(0.4); self.hop(3.2);
        self.romp_dash(w);
    }
    fn romp_dash(&mut self, w: &World) {
        for _ in 0..30 {
            // off somewhere a few metres away, often doubling back the way he came
            let back = self.rng.chance(0.4);
            let a = if back { self.yaw + PI + self.rng.r(-0.8, 0.8) } else { self.yaw + self.rng.r(-1.6, 1.6) };
            let d = self.rng.r(3.5, 8.0);
            let (x, z) = (self.pos[0] + a.sin() * d, self.pos[2] + a.cos() * d);
            if !w.walkable(x, z) || !w.walkable((x + self.pos[0]) * 0.5, (z + self.pos[2]) * 0.5) { continue; }
            self.target = [x, w.height(x, z), z]; self.has_target = true;
            self.look_target = add(self.target, [0.0, 0.3, 0.0]);
            return;
        }
        self.has_target = false;
    }
    fn pick_wander(&mut self, w: &World) {
        // wander somewhere interesting: a flower patch, the pond's edge, a berry bush, the foot of a tree or rock, a
        // rise in the ground with a view, or just off into the meadow. Happy, rested Bubble roams farther.
        let bold = sat(0.4 + self.happiness * 0.6) * sat(self.energy * 2.0);
        let far = 9.0 + 9.0 * bold;
        for _ in 0..40 {
            let r = self.rng.f();
            let (c, d) = if r < 0.2 && !w.patches.is_empty() { (w.patches[self.rng.i(w.patches.len())].0, self.rng.r(0.5, 2.5)) }
                else if r < 0.3 { ([w.pond_c[0], 0.0, w.pond_c[1]], w.pond_r + self.rng.r(1.0, 2.0)) }
                else if r < 0.38 && !w.berry_bushes.is_empty() { (w.berry_bushes[self.rng.i(w.berry_bushes.len())], self.rng.r(1.2, 2.0)) }
                else if r < 0.55 && !w.obstacles.is_empty() { let o = w.obstacles[self.rng.i(w.obstacles.len())]; ([o[0], 0.0, o[1]], o[2] + 0.75) }
                else if r < 0.7 {
                    // the highest ground nearby: go see the view
                    let mut best = self.pos; let mut bh = w.height(self.pos[0], self.pos[2]);
                    for _ in 0..10 { let a = self.rng.r(0.0, TAU); let dd = self.rng.r(4.0, far); let q = [self.pos[0] + a.cos() * dd, 0.0, self.pos[2] + a.sin() * dd]; let h = w.height(q[0], q[2]); if h > bh && w.walkable(q[0], q[2]) { bh = h; best = q; } }
                    (best, self.rng.r(0.0, 0.8))
                }
                else { (self.pos, self.rng.r(3.0, far)) };
            let a = self.rng.r(0.0, TAU);
            let p = [c[0] + a.cos() * d, 0.0, c[2] + a.sin() * d];
            let dist = len2(p[0] - self.pos[0], p[2] - self.pos[2]);
            if dist > far + 2.0 || dist < 1.5 { continue; }
            if !w.walkable(p[0], p[2]) { continue; }
            self.target = [p[0], w.height(p[0], p[2]), p[2]]; self.has_target = true;
            self.look_target = add(self.target, [0.0, 0.4, 0.0]);
            // a long way off and in a good mood: trot there
            self.trot = if dist > 6.0 && self.rng.chance(0.35 + 0.4 * bold) && self.energy > 0.4 { 1.7 } else { 1.0 };
            self.set_mode(Mode::Wander, 8.0 + dist * 1.6);
            return;
        }
        self.set_mode(Mode::Idle, 2.0);
    }

    fn walk(&mut self, w: &World, dt: f32) {
        let sleepy = self.energy < 0.25;
        let base = (if self.play == Play::Rush || self.play == Play::Flutter { 2.75 } else if self.mode == Mode::Romp { 3.3 } else if self.mode == Mode::Ball { 2.1 } else if self.mode == Mode::Food { 1.5 } else if sleepy { 0.55 } else { 0.95 }) * self.speed_mult.clamp(0.85, 1.45);
        let mut want = [0.0f32; 3];
        if self.has_target {
            let to = [self.target[0] - self.pos[0], 0.0, self.target[2] - self.pos[2]];
            let d = len(to);
            if d > 0.05 {
                // with the cave as his home, in and out goes through its doorway: when the cave is in the way he
                // follows a planned path round it (or, if none is found, steps round its outside)
                let mut way = w.cave_route(self.pos, self.target);
                let mut on_path = false;
                if len(sub(way, self.target)) > 0.01 {
                    self.path_t -= dt;
                    if self.path_t <= 0.0 || len(sub(self.path_goal, self.target)) > 0.4 {
                        self.path = w.find_path(self.pos, self.target, self.radii()[0] * 0.95 + 0.05).unwrap_or_default();
                        self.path_i = 0; self.path_goal = self.target; self.path_t = 1.5;
                    }
                    while self.path_i + 1 < self.path.len() && len2(self.path[self.path_i][0] - self.pos[0], self.path[self.path_i][2] - self.pos[2]) < 0.3 { self.path_i += 1; }
                    if let Some(p) = self.path.get(self.path_i) { way = *p; on_path = true; }
                } else if !self.path.is_empty() { self.path.clear(); }
                let tw = [way[0] - self.pos[0], 0.0, way[2] - self.pos[2]];
                let mut dir = if len(tw) > 0.05 { norm(tw) } else { mul(to, 1.0 / d) };
                let round_cave = !on_path && w.cave && len2(self.pos[0] - w.nest[0], self.pos[2] - w.nest[2]) > crate::world::CAVE_RI
                    && len2(way[0] - w.nest[0], way[2] - w.nest[2]) > crate::world::CAVE_RI;
                let cave_o = [w.nest[0], w.nest[2], crate::world::CAVE_RO];
                // steer around trunks, rocks and bushes: feel ahead for anything close in the way and curve past it
                let br = self.radii()[0] * 1.05;
                for o in w.obstacles.iter().chain(std::iter::once(&cave_o).filter(|_| round_cave)).filter(|_| !on_path) {
                    let rel = [o[0] - self.pos[0], 0.0, o[1] - self.pos[2]];
                    let dist = len(rel); let clear = o[2] + br + 0.15;
                    if dist < clear + 1.3 && dot(rel, dir) > -0.2 * dist {
                        let side = cross(rel, [0.0, 1.0, 0.0]);
                        let s = if dot(side, dir) > 0.0 { 1.0 } else { -1.0 };
                        let push = sat((clear + 1.3 - dist) / 1.3);
                        dir = norm(add(dir, mul(norm(side), s * push * 1.8)));
                    }
                }
                // hills: a touch quicker going down, a touch slower climbing, never shy of a slope
                let n = w.normal(self.pos[0], self.pos[2]);
                let down = dot([n[0], 0.0, n[2]], dir);
                let sp = base * sstep(0.0, 0.9, d) * (1.0 + clamp(down * 1.6, -0.25, 0.35)) * self.trot;
                want = mul(dir, sp);
            }
        }
        // keep out of water and off cliffs: look ahead (trunks and rocks are handled by steering and collision)
        let ahead = add(self.pos, mul(want, 0.5));
        if len(want) > 0.01 && !w.ground_ok(ahead[0], ahead[2]) {
            want = [0.0; 3];
            if self.mode == Mode::Wander || self.mode == Mode::GoTo || self.mode == Mode::Romp { self.has_target = false; }
        }
        let acc = if self.play == Play::Rush { 7.0 } else if self.mode == Mode::Romp { 5.0 } else if self.mode == Mode::Ball { 4.0 } else { 3.0 };
        let old_v = self.vel;
        let k = damp(acc, dt);
        self.vel = lerp3(self.vel, want, k);
        self.speed = len(self.vel);
        let mut np = add(self.pos, mul(self.vel, dt));
        if !(w.ground_ok(np[0], np[2]) || !w.ground_ok(self.pos[0], self.pos[2])) { np = self.pos; self.vel = [0.0; 3]; }
        // solid things: his round body slides along a trunk or rock instead of passing through it
        let br = self.radii()[0] * 0.95;
        let (cx, cz) = w.collide(np[0], np[2], br);
        if cx != 0.0 || cz != 0.0 {
            np[0] += cx; np[2] += cz;
            // lose the part of the velocity going into it, and give a little squish on a hard bump
            let nn = norm([cx, 0.0, cz]);
            let into = dot(self.vel, nn);
            if into < 0.0 { self.vel = sub(self.vel, mul(nn, into)); if into < -0.6 { self.sq_v -= 0.4; self.wob = self.wob.max(0.3); } }
        }
        self.pos = np;
        self.speed = len(self.vel);
        self.pos[1] = w.height(self.pos[0], self.pos[2]);
        // turn toward motion (or toward what we look at when standing)
        let face = if self.speed > 0.08 { self.vel[0].atan2(self.vel[2]) } else {
            let lt = sub(self.look_target, self.pos);
            if len2(lt[0], lt[2]) > 0.5 && self.mode != Mode::Sleep { lt[0].atan2(lt[2]) } else { self.yaw }
        };
        let turn = if self.speed > 0.08 { 6.0 } else { 1.8 };
        self.yaw += ang_diff(self.yaw, face) * damp(turn, dt);
        // lean into acceleration (body frame)
        let a = mul(sub(self.vel, old_v), 1.0 / dt.max(1e-4));
        let la = [dot(a, self.right()), dot(a, self.fwd())];
        self.lean_v[0] += -la[0] * 0.012; self.lean_v[1] += la[1] * 0.012;

        // feet: diagonal pairs step when their spot drifts too far; the other pair waits
        let swinging = |f: &[Foot; 4], p: usize| (0..4).any(|k| PAIR[k] == p && f[k].swing);
        let progress = |f: &[Foot; 4], p: usize| (0..4).filter(|&k| PAIR[k] == p).map(|k| if f[k].swing { f[k].t } else { 1.0 }).fold(1.0f32, f32::min);
        let tucked = self.mode == Mode::Sleep;
        let thresh = (if self.speed > 0.05 { 0.13 + self.speed * 0.08 } else { 0.09 }) * self.size.max(0.6);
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
            let hip = add(self.body_center(), q_rot(self.body_q(), self.hip(k)));
            let d = sub(self.feet[k].pos, hip);
            let maxr = 0.62 * self.size;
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
        let st = self.stand();
        let mut stand = st;
        match self.mode {
            Mode::Sleep => { rest = 0.72; stand = 0.24 * self.size; }
            Mode::Eat => { let k = 1.7 - self.mode_t; let dip = (k * 3.6).sin().max(0.0); rest = 1.0 - 0.12 * dip; stand = st - 0.05 * dip * self.size; }
            Mode::Wake => { rest = 1.0 + 0.18 * (self.mode_t * 2.2).sin().max(0.0); }
            _ => {}
        }
        if self.pet_t > 0.0 && self.mode != Mode::Sleep { rest = 0.9; stand = st - 0.04 * self.size; }
        if self.play == Play::Seek && self.seek_phase == 1 { rest = 0.88; stand = st - 0.05 * self.size; }
        if self.chew_t > 0.0 { rest -= 0.04 * (self.t * 22.0).sin().abs(); }
        if self.sour_t > 0.0 { rest -= 0.06; }
        if self.energy < 0.25 && self.mode != Mode::Sleep { stand -= 0.04; rest -= 0.04; }
        // breathing
        rest += (self.t * if self.mode == Mode::Sleep { 1.3 } else { 2.2 }).sin() * 0.018;
        let (kk, dd) = (180.0, 9.0);
        self.sq_v += ((rest - self.sq) * kk - self.sq_v * dd) * dt;
        self.sq += self.sq_v * dt; self.sq = clamp(self.sq, 0.55, 1.5);
        // tilt with the hill: his body's up follows the ground's up under him (smoothed in world space, so turning
        // on a slope doesn't wobble it), and his legs come straight out of the bottom, square to the slope, so the
        // downhill ones don't stretch. Asleep he settles level in the nest.
        let gn = if self.mode == Mode::Sleep { [0.0, 1.0, 0.0] } else { ground_up(w, self.pos[0], self.pos[2], 0.3 * self.size.max(0.5)) };
        self.ground_up = norm(lerp3(self.ground_up, gn, damp(6.0, dt)));
        self.slope_tilt = tilt_to(self.ground_up, self.yaw);
        self.cog = lerp3(self.cog, [0.0; 3], damp(4.0, dt));
        let up = q_rot(tilt_q(self.yaw, self.slope_tilt), [0.0, 1.0, 0.0]);
        // body height: his centre sits his standing height out along his own up from the plane his planted feet
        // stand on, so slopes and steps carry the body
        let planted: Vec<V3> = self.feet.iter().filter(|f| !f.swing).map(|f| f.pos).collect();
        let under = w.floor(self.pos[0], self.pos[2]);
        let bob = if self.speed > 0.05 { (self.t * 12.0 * self.speed.min(2.0)).sin().abs() * 0.025 * self.speed.min(1.5) } else { 0.0 };
        let reach = stand * (0.5 + 0.5 * self.sq) + bob;
        let (cx, cz) = (self.pos[0] + self.cog[0], self.pos[2] + self.cog[2]);
        let centre_y = centre_over_feet(&planted, up, cx, cz, under, reach);
        // never sink into the nest under the body (its rim, its bed): only what stands on the ground, since the
        // jelly may settle a little into a hillside
        let mut solid = under;
        for (dx, dz) in [(0.22, 0.0), (-0.22, 0.0), (0.0, 0.22), (0.0, -0.22)] {
            let (x, z) = (self.pos[0] + dx, self.pos[2] + dz);
            if w.floor(x, z) > w.height(x, z) + 1e-3 { solid = solid.max(w.floor(x, z)); }
        }
        let centre_y = centre_y.max(solid - 0.03 + reach).max(under - 0.03 + reach);
        let target_h = centre_y - self.pos[1];
        self.body_hv += ((target_h - self.body_h) * 120.0 - self.body_hv * 14.0) * dt;
        self.body_h += self.body_hv * dt;
        // hard floor for the nest: the round underside of the body rides over the rim and the bed, never through
        let rad = self.radii();
        let sy = rad[1] * self.sq;
        let rr = rad[0].max(rad[2]) * 1.05;
        let mut min_h = f32::MIN;
        for r in [0.0f32, 0.12, 0.22, 0.3] {
            let r = r * rr / 0.38;
            let prof = sy * (1.0 - (r / rr) * (r / rr)).max(0.0).sqrt() - 0.015;
            for a in 0..if r == 0.0 { 1 } else { 8 } {
                let ang = a as f32 * PI / 4.0;
                let (x, z) = (self.pos[0] + ang.cos() * r, self.pos[2] + ang.sin() * r);
                let (f, g) = (w.floor(x, z), w.height(x, z));
                if f > g + 1e-3 { min_h = min_h.max(f + prof - self.pos[1]); }
            }
        }
        let lifted = (min_h - target_h).max(0.0);
        if self.body_h < min_h { self.body_h = min_h; self.body_hv = self.body_hv.max(0.0); }
        // how far the nest is holding him up off his feet: the renderer lets the nubs hang instead of reaching down
        self.lift = (self.lift * (-dt * 8.0).exp()).max(lifted.min(0.2));
        // hop
        if self.hop_v > 0.0 || self.hop_y > 0.0 {
            self.hop_v -= 14.0 * dt; self.hop_y += self.hop_v * dt;
            if self.hop_y <= 0.0 { self.hop_y = 0.0; if self.hop_v < -1.0 { self.sq_v -= self.hop_v.abs() * 1.2; } self.hop_v = 0.0; }
        }
        // sniffing: tip the nose down toward the spot, with small quick bobs
        if self.sniff_t > 0.0 {
            self.sniff_t -= dt;
            self.look_target = self.sniff_at;
            if self.rng.chance(dt * 3.0) { self.sq_v -= 0.25; }
        }
        let nod_want = if self.sniff_t > 0.0 && self.mode != Mode::Sleep { 0.2 + (self.t * 13.0).sin() * 0.035 }
            else if self.mode == Mode::Romp && self.romp_bow > 0.0 { 0.38 } else { 0.0 };
        self.nod += (nod_want - self.nod) * damp(7.0, dt);
        // lean spring
        for i in 0..2 {
            self.lean_v[i] += (-self.lean[i] * 60.0 - self.lean_v[i] * 7.0) * dt;
            self.lean[i] += self.lean_v[i] * dt;
            self.lean[i] = clamp(self.lean[i], -0.12, 0.12);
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
        let happy = if self.pet_t > 0.0 || self.mode == Mode::Hop || self.celebrate_t > 0.0 || found || (self.mode == Mode::Eat && self.mode_t < 1.0) { 1.0 }
            else if self.play == Play::Seek && self.seek_phase == 1 { 0.55 } else { 0.0 };
        self.happy_eyes += (happy - self.happy_eyes) * damp(8.0, dt);
        // chewing: after a bite, the cheeks puff and the mouth works
        let eat_k = 1.7 - self.mode_t;
        let chew = if self.chew_t > 0.0 || (self.mode == Mode::Eat && eat_k > 0.6 && eat_k < 1.5) { 1.0 } else { 0.0 };
        self.chew += (chew - self.chew) * damp(12.0, dt);
        let sour = if self.sour_t > 0.0 { 1.0 } else { 0.0 };
        self.sour += (sour - self.sour) * damp(14.0, dt);
        // eager: food is coming or lying close by
        let mut eager = 0.0;
        if self.mode == Mode::Food && self.berry.is_some() { eager = 1.0; }
        if self.play == Play::Rush && self.rush.iter().any(|b| b.kind != B_SOUR && len2(b.p[0] - self.pos[0], b.p[2] - self.pos[2]) < 3.0) { eager = 1.0; }
        if self.mode == Mode::Ball { eager = 0.6; }
        self.eager += (eager - self.eager) * damp(6.0, dt);
        // sad: hungry or lonely, unless something good is happening
        let low = self.hunger.min(self.happiness);
        let mut sad = sat((0.32 - low) / 0.25);
        if self.mode == Mode::Sleep || self.pet_t > 0.0 || happy > 0.0 || self.play != Play::None || eager > 0.0 { sad = 0.0; }
        self.sad += (sad - self.sad) * damp(2.5, dt);
        let mo = if self.chew > 0.5 { 0.0 } else if self.sing_t > 0.0 { 0.28 + 0.35 * (self.t * 14.0).sin().abs() } else if self.mode == Mode::Eat { let k = 1.7 - self.mode_t; if k < 0.6 { sstep(0.0, 0.3, k) } else { 0.25 * (k * 18.0).sin().abs() * sstep(1.7, 1.2, k) } }
            else if (self.mode == Mode::Ball || self.mode == Mode::Romp) && self.speed > 1.0 { 0.45 } else if self.surprise > 0.3 { 0.5 } else if self.mode == Mode::Hop { 0.35 } else { 0.0 };
        self.mouth_open += (mo - self.mouth_open) * damp(10.0, dt);
        let sm = if found || self.celebrate_t > 0.0 { 1.0 } else { 0.25 + 0.75 * self.happiness - 0.5 * sat(0.3 - self.hunger) * 3.0 - 0.6 * self.sour };
        self.smile += (clamp(sm, -0.6, 1.0) - self.smile) * damp(2.0, dt);
        let bl = if self.pet_t > 0.0 { 1.0 } else { 0.35 * self.happiness };
        self.blush += (bl - self.blush) * damp(3.0, dt);
        self.surprise = (self.surprise - dt * 1.5).max(0.0);
        // eyes look at their target, or at the camera when nothing else is going on
        let c = self.body_center();
        let tgt = if self.mode == Mode::Idle && self.pet_t <= 0.0 && ((self.t * 0.31).sin() > 0.3) { self.cam.eye } else if self.pet_t > 0.0 { self.cam.eye } else { self.look_target };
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
            // sitting in the water (floating, or on the bed of the shallows) it is washed out toward dry land at a
            // gentle pace, so it never stays where he can't reach it
            let wet = w.water_at(p[0], p[2]).is_some_and(|wl| p[1] < wl + r);
            // the soggy bank right at the pond's edge is somewhere he won't step either
            let bank = !w.ground_ok(p[0], p[2]) && len2(p[0] - w.pond_c[0], p[2] - w.pond_c[1]) < w.pond_r * 1.6
                && p[1] < w.height(p[0], p[2]) + r + 0.05 && v[0].hypot(v[2]) < 1.0;
            if (wet || bank) && v[1] <= 0.5 {
                // carried straight to the nearest dry, reachable spot along the way out of the water
                let out = if w.in_pond(p[0], p[2]) { norm([p[0] - w.pond_c[0], 0.0, p[2] - w.pond_c[1]]) } else { norm([-p[0], 0.0, -p[2]]) };
                let mut d = 0.0;
                while d < 8.0 && !w.ground_ok(p[0] + out[0] * d, p[2] + out[2] * d) { d += 0.1; }
                let step = (0.6 * dt).min(d + 0.6);
                p[0] += out[0] * step; p[2] += out[2] * step;
                let g = w.height(p[0], p[2]); let fl = w.water_at(p[0], p[2]).map_or(g, |wl| g.max(wl));
                p[1] = fl + r * 0.6;
                v = [out[0] * 0.6, 0.0, out[2] * 0.6];
                let axis = cross([0.0, 1.0, 0.0], out); q = q_norm(q_mul(q_axis(axis, step / r), q));
                self.ball = Some((p, v, q, age));
                return self.things_rest(w, dt);
            }
            v[1] -= 9.8 * dt;
            let np = add(p, mul(v, dt));
            for o in &w.obstacles {
                let rel = [np[0] - o[0], 0.0, np[2] - o[1]]; let d = len(rel);
                if d < o[2] + r && d > 1e-4 { let n = mul(rel, 1.0 / d); let vn = dot(v, n); if vn < 0.0 { v = sub(v, mul(n, 1.6 * vn)); } }
            }
            p = add(p, mul(v, dt));
            // the cave's walls
            let (cx, cz) = w.cave_push(p[0], p[2], r);
            if cx != 0.0 || cz != 0.0 {
                p[0] += cx; p[2] += cz;
                let n = norm([cx, 0.0, cz]); let vn = dot(v, n);
                if vn < 0.0 { v = sub(v, mul(n, 1.6 * vn)); }
            }
            let g = w.height(p[0], p[2]);
            let wl = w.water_at(p[0], p[2]);
            if let Some(wl) = wl {
                if p[1] < wl + r * 0.4 {
                    if v[1] < -2.0 { self.splash(p, 0.7); }
                    p[1] = wl + r * 0.4; v[1] = v[1].max(0.0) * 0.2; v[0] *= 1.0 - dt * 1.5; v[2] *= 1.0 - dt * 1.5;
                }
            }
            if p[1] < g + r {
                p[1] = g + r;
                let n = w.normal(p[0], p[2]);
                let vn = dot(v, n);
                if vn < 0.0 { v = sub(v, mul(n, (1.0 + if vn < -1.5 { 0.55 } else { 0.0 }) * vn)); }
                // roll: downhill pull and friction (not in the water, where it is being washed ashore instead)
                // (by the pond, a slow ball comes to rest in the grass, so it doesn't creep back to the water's edge)
                let by_pond = len2(p[0] - w.pond_c[0], p[2] - w.pond_c[1]) < w.pond_r * 2.0 && v[0].hypot(v[2]) < 0.5;
                if wl.is_none() && !by_pond { v = add(v, mul([n[0], 0.0, n[2]], 9.8 * dt)); }
                if by_pond { let fr = 1.0 - dt * 4.0; v[0] *= fr; v[2] *= fr; }
                let fr = 1.0 - dt * 1.1; v[0] *= fr; v[2] *= fr;
            }
            let hv = [v[0], 0.0, v[2]]; let sp = len(hv);
            if sp > 1e-3 { let axis = cross([0.0, 1.0, 0.0], mul(hv, 1.0 / sp)); q = q_norm(q_mul(q_axis(axis, sp * dt / r), q)); }
            if p[0].abs() > 60.0 || p[2].abs() > 60.0 { self.ball = None; } else { self.ball = Some((p, v, q, age)); }
        }
        self.things_rest(w, dt);
    }

    fn things_rest(&mut self, w: &World, dt: f32) {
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
        // Cozy particles for built island landmarks
        let dm = self.decor_mask;
        if (dm & 1) != 0 && self.rng.chance(dt * 4.5) {
            let p = add(w.campfire_pos, [self.rng.r(-0.18, 0.18), 0.42, self.rng.r(-0.18, 0.18)]);
            self.spawn(P_SPARK, p, [self.rng.r(-0.18, 0.18), self.rng.r(0.75, 1.45), self.rng.r(-0.18, 0.18)], self.rng.r(0.8, 1.5), 0.055, [1.0, 0.62, 0.18]);
        }
        if (dm & 8) != 0 && self.rng.chance(dt * 2.2) {
            let p = add(w.arch_pos, [self.rng.r(-1.1, 1.1), self.rng.r(1.6, 2.2), self.rng.r(-0.4, 0.4)]);
            self.spawn(P_PETAL, p, [self.rng.r(-0.25, 0.25), -0.35, self.rng.r(-0.25, 0.25)], 2.4, 0.075, [1.0, 0.72, 0.84]);
        }
        if (dm & 32) != 0 && self.rng.chance(dt * 0.75) {
            let p = add(w.chimes_pos, [self.rng.r(-0.35, 0.35), 1.15, self.rng.r(-0.2, 0.2)]);
            self.spawn(P_NOTE, p, [self.rng.r(-0.12, 0.12), 0.45, self.rng.r(-0.12, 0.12)], 2.0, 0.11, [1.0, 0.86, 0.42]);
        }
        let _ = day;
    }

    // ---------- camera ----------
    pub fn update_cam(&mut self, w: &World, dt: f32) {
        // while Bubble hides, the camera stays where the player is looking from
        let hiding = self.play == Play::Seek && self.seek_phase < 2;
        // free roam: the drag offset, kept on the island; outside hide and seek it eases back to Bubble once left alone
        if !hiding && self.cam_idle > 10.0 { self.cam_pan = lerp3(self.cam_pan, [0.0; 3], damp(0.8, dt)); }
        let base = if hiding { self.arena } else { self.pos };
        let lim = crate::world::HALF - 6.0;
        let fx = clamp(base[0] + self.cam_pan[0], -lim, lim); let fz = clamp(base[2] + self.cam_pan[2], -lim, lim);
        self.cam_pan = [fx - base[0], 0.0, fz - base[2]];
        let fy = if len(self.cam_pan) > 0.3 { w.height(fx, fz).max(w.water_at(fx, fz).unwrap_or(-99.0)).max(SEA_CLEAR) } else { base[1] };
        let want = [fx, fy + 0.55, fz];
        self.focus = lerp3(self.focus, want, damp(if len(self.cam_pan) > 0.3 { 8.0 } else { 4.0 }, dt));
        self.cam_idle += dt;
        // when left alone a while, drift gently behind-and-beside Bubble's view
        if self.cam_idle > 8.0 && self.speed > 0.3 && self.play == Play::None && len(self.cam_pan) < 0.5 {
            let behind = self.yaw + PI + 0.6;
            self.cam_yaw += ang_diff(self.cam_yaw, behind) * damp(0.15, dt);
        }
        // in his cave, the camera comes round to look in through the doorway (once left alone a moment)
        if w.cave && self.cam_idle > 2.5 && len(self.cam_pan) < 0.5 && len2(self.pos[0] - w.nest[0], self.pos[2] - w.nest[2]) < crate::world::CAVE_RI {
            let d = w.cave_door;
            self.cam_yaw += ang_diff(self.cam_yaw, d[0].atan2(d[2])) * damp(0.8, dt);
            self.cam_pitch += (0.3 - self.cam_pitch) * damp(0.8, dt);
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
