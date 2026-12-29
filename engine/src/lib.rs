//! Symbiotic's engine: the code-generated meadow island and Bubble, drawn with wgpu (Metal on iPhone).
//! The C functions at the bottom are what the Swift app calls (see include/symbiotic_engine.h).
pub mod game;
pub use game::{FOOT_DOWN, FOOT_UP};
pub mod math;
pub mod meshes;
pub mod pals;
pub mod renderer;
pub mod world;

use game::{Game, Mode};
use renderer::Renderer;
use std::panic::{catch_unwind, AssertUnwindSafe};
use world::World;

pub struct Engine {
    pub world: World,
    pub game: Game,
    pub r: Renderer,
    surface: Option<(wgpu::Surface<'static>, wgpu::SurfaceConfiguration)>,
    device: wgpu::Device,
    fps: f32,
}

pub fn pick_format(formats: &[wgpu::TextureFormat]) -> wgpu::TextureFormat {
    for f in [wgpu::TextureFormat::Bgra8Unorm, wgpu::TextureFormat::Rgba8Unorm] { if formats.contains(&f) { return f; } }
    formats.first().copied().unwrap_or(wgpu::TextureFormat::Bgra8Unorm).remove_srgb_suffix()
}

fn limits(adapter: &wgpu::Adapter) -> wgpu::Limits {
    let a = adapter.limits();
    wgpu::Limits { max_texture_dimension_2d: a.max_texture_dimension_2d, max_buffer_size: a.max_buffer_size, ..wgpu::Limits::default() }
}

impl Engine {
    /// an engine that draws into a texture of its own (for previews and tests)
    pub fn headless(width: u32, height: u32, quality: u32, seed: u32, backends: wgpu::Backends) -> Option<(Engine, wgpu::Device, wgpu::Queue)> {
        let instance = wgpu::Instance::new(wgpu::InstanceDescriptor { backends, ..wgpu::InstanceDescriptor::new_without_display_handle() });
        let adapter = pollster::block_on(instance.request_adapter(&wgpu::RequestAdapterOptions { power_preference: wgpu::PowerPreference::HighPerformance, ..Default::default() })).ok()?;
        let (device, queue) = pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor { label: None, required_features: wgpu::Features::empty(), required_limits: limits(&adapter), ..Default::default() })).ok()?;
        let e = Engine::build(device.clone(), queue.clone(), wgpu::TextureFormat::Rgba8Unorm, None, width, height, quality, seed);
        Some((e, device, queue))
    }

    /// an engine that draws into a CAMetalLayer
    #[cfg(any(target_os = "ios", target_os = "macos"))]
    pub fn with_layer(layer: *mut std::ffi::c_void, width: u32, height: u32, quality: u32, seed: u32) -> Option<Engine> {
        let instance = wgpu::Instance::new(wgpu::InstanceDescriptor { backends: wgpu::Backends::METAL, ..wgpu::InstanceDescriptor::new_without_display_handle() });
        let surface = unsafe { instance.create_surface_unsafe(wgpu::SurfaceTargetUnsafe::CoreAnimationLayer(layer)) }.ok()?;
        let adapter = pollster::block_on(instance.request_adapter(&wgpu::RequestAdapterOptions { power_preference: wgpu::PowerPreference::HighPerformance, compatible_surface: Some(&surface), ..Default::default() })).ok()?;
        let (device, queue) = pollster::block_on(adapter.request_device(&wgpu::DeviceDescriptor { label: None, required_features: wgpu::Features::empty(), required_limits: limits(&adapter), ..Default::default() })).ok()?;
        let caps = surface.get_capabilities(&adapter);
        let format = pick_format(&caps.formats);
        let alpha = if caps.alpha_modes.contains(&wgpu::CompositeAlphaMode::Opaque) { wgpu::CompositeAlphaMode::Opaque } else { caps.alpha_modes[0] };
        let cfg = wgpu::SurfaceConfiguration { usage: wgpu::TextureUsages::RENDER_ATTACHMENT, format, width: width.max(1), height: height.max(1), present_mode: wgpu::PresentMode::Fifo, alpha_mode: alpha, view_formats: vec![], desired_maximum_frame_latency: 2, color_space: Default::default() };
        surface.configure(&device, &cfg);
        Some(Engine::build(device, queue, format, Some((surface, cfg)), width, height, quality, seed))
    }

    fn build(device: wgpu::Device, queue: wgpu::Queue, format: wgpu::TextureFormat, surface: Option<(wgpu::Surface<'static>, wgpu::SurfaceConfiguration)>, width: u32, height: u32, quality: u32, seed: u32) -> Engine {
        let quality = quality.min(2);
        let world = World::new(seed, quality);
        let game = Game::new(&world, width.max(1) as f32 / height.max(1) as f32);
        let r = Renderer::new(device.clone(), queue, format, quality, &world, width.max(1), height.max(1));
        Engine { world, game, r, surface, device, fps: 60.0 }
    }

    pub fn resize(&mut self, w: u32, h: u32) {
        if w == 0 || h == 0 { return; }
        if let Some((s, cfg)) = self.surface.as_mut() { cfg.width = w; cfg.height = h; s.configure(&self.device, cfg); }
        self.game.cam.aspect = w as f32 / h as f32;
        self.r.resize(w, h);
    }

    pub fn step(&mut self, dt: f32) {
        let dt = dt.clamp(0.0, 0.1);
        self.game.step(&self.world, dt);
        if dt > 0.0 { self.fps += (1.0 / dt - self.fps) * 0.05; }
    }

    fn glow(&self) -> f32 { self.game.happiness }

    /// draws into the given view (headless)
    pub fn draw_to(&mut self, view: &wgpu::TextureView) { let g = self.glow(); self.r.render(&self.game, &self.world, g, view); }

    /// steps the world and draws one frame into the layer, then presents it
    pub fn frame(&mut self, dt: f32) {
        self.step(dt);
        self.r.adapt(dt);
        let Some((surface, cfg)) = self.surface.as_ref() else { return; };
        let frame = match surface.get_current_texture() {
            wgpu::CurrentSurfaceTexture::Success(f) => f,
            wgpu::CurrentSurfaceTexture::Suboptimal(f) => { drop(f); surface.configure(&self.device, cfg); return; }
            wgpu::CurrentSurfaceTexture::Outdated | wgpu::CurrentSurfaceTexture::Lost => { surface.configure(&self.device, cfg); return; }
            _ => return,
        };
        let view = frame.texture.create_view(&Default::default());
        let g = self.glow();
        self.r.render(&self.game, &self.world, g, &view);
        self.r.present(frame);
    }
}

// ---------------------------------------------------------------- C interface
pub struct SymEngine { e: Engine }

fn guard<T>(fallback: T, f: impl FnOnce() -> T) -> T { catch_unwind(AssertUnwindSafe(f)).unwrap_or(fallback) }
fn with(engine: *mut SymEngine, f: impl FnOnce(&mut Engine)) { if engine.is_null() { return; } guard((), || f(unsafe { &mut (*engine).e })) }

#[no_mangle]
pub extern "C" fn sym_engine_create(metal_layer: *mut std::ffi::c_void, width_px: u32, height_px: u32, quality: u32, world_seed: u32) -> *mut SymEngine {
    if metal_layer.is_null() { return std::ptr::null_mut(); }
    guard(std::ptr::null_mut(), || {
        #[cfg(any(target_os = "ios", target_os = "macos"))]
        { if let Some(e) = Engine::with_layer(metal_layer, width_px, height_px, quality, world_seed) { return Box::into_raw(Box::new(SymEngine { e })); } }
        let _ = (width_px, height_px, quality, world_seed);
        std::ptr::null_mut()
    })
}
#[no_mangle]
pub extern "C" fn sym_engine_destroy(engine: *mut SymEngine) {
    if engine.is_null() { return; }
    guard((), || drop(unsafe { Box::from_raw(engine) }));
}
#[no_mangle]
pub extern "C" fn sym_engine_resize(engine: *mut SymEngine, w: u32, h: u32) { with(engine, |e| e.resize(w, h)) }
#[no_mangle]
pub extern "C" fn sym_engine_set_view_size(engine: *mut SymEngine, w: f32, h: f32) {
    with(engine, |e| if w.is_finite() && h.is_finite() && w > 0.0 && h > 0.0 { e.game.view_w = w; e.game.view_h = h; })
}
#[no_mangle]
pub extern "C" fn sym_engine_set_creature(engine: *mut SymEngine, h1: f32, h2: f32, h3: f32) { with(engine, |e| e.r.hues = [h1, h2, h3]) }
#[no_mangle]
pub extern "C" fn sym_engine_set_needs(engine: *mut SymEngine, hunger: f32, energy: f32, happiness: f32) {
    with(engine, |e| { e.game.hunger = math::sat(hunger); e.game.energy = math::sat(energy); e.game.happiness = math::sat(happiness); })
}
#[no_mangle]
pub extern "C" fn sym_engine_set_clock(engine: *mut SymEngine, hour: f32) { with(engine, |e| if hour.is_finite() { e.game.hour = hour.rem_euclid(24.0) }) }
#[no_mangle]
pub extern "C" fn sym_engine_frame(engine: *mut SymEngine, dt: f64) { with(engine, |e| e.frame(dt as f32)) }
#[no_mangle]
pub extern "C" fn sym_engine_touch(engine: *mut SymEngine, phase: i32, id: i64, x: f32, y: f32, vw: f32, vh: f32) {
    with(engine, |e| { let w = &e.world; e.game.touch(w, phase, id, x, y, vw, vh) })
}
#[no_mangle]
pub extern "C" fn sym_engine_set_clear_view(engine: *mut SymEngine, on: i32) { with(engine, |e| e.game.clear_view = on != 0) }
/// his home: 1 the cave, 0 the nest
#[no_mangle]
pub extern "C" fn sym_engine_set_cave(engine: *mut SymEngine, on: i32) {
    with(engine, |e| { let on = on != 0; if e.world.cave != on { e.world.cave = on; let w = &e.world; e.game.home_changed(w); } })
}
/// two-finger drag by (dx, dy) view points: free-roam the camera across the island
#[no_mangle]
pub extern "C" fn sym_engine_pan(engine: *mut SymEngine, dx: f32, dy: f32) { with(engine, |e| e.game.pan(dx, dy)) }
#[no_mangle]
pub extern "C" fn sym_engine_zoom(engine: *mut SymEngine, factor: f32) { with(engine, |e| e.game.zoom(factor)) }
#[no_mangle]
pub extern "C" fn sym_engine_action(engine: *mut SymEngine, action: i32) { with(engine, |e| { let w = &e.world; e.game.action(w, action) }) }
#[no_mangle]
pub extern "C" fn sym_engine_take_events(engine: *mut SymEngine) -> u32 {
    let mut out = 0; with(engine, |e| { out = e.game.events; e.game.events = 0; }); out
}
#[no_mangle]
pub extern "C" fn sym_engine_is_sleeping(engine: *mut SymEngine) -> i32 {
    let mut out = 0; with(engine, |e| out = (e.game.mode == Mode::Sleep) as i32); out
}
#[no_mangle]
pub extern "C" fn sym_engine_fps(engine: *mut SymEngine) -> f32 { let mut out = 0.0; with(engine, |e| out = e.fps); out }
#[no_mangle]
pub extern "C" fn sym_engine_set_accessory(engine: *mut SymEngine, accessory: i32) { with(engine, |e| e.game.accessory = accessory.clamp(0, 8) as u32) }
#[no_mangle]
pub extern "C" fn sym_engine_set_stats(engine: *mut SymEngine, speed_mult: f32, bounce_mult: f32, charm_mult: f32) {
    with(engine, |e| {
        if speed_mult.is_finite() { e.game.speed_mult = speed_mult.clamp(0.8, 1.6); }
        if bounce_mult.is_finite() { e.game.bounce_mult = bounce_mult.clamp(0.8, 1.6); }
        if charm_mult.is_finite() { e.game.charm_mult = charm_mult.clamp(0.8, 1.8); }
    })
}
#[no_mangle]
pub extern "C" fn sym_engine_set_decor(engine: *mut SymEngine, decor_mask: u32) {
    with(engine, |e| e.game.decor_mask = decor_mask)
}

/// how grown Bubble is and what care has given him: size (1 = earlier builds), plump, ears, tuft, antenna and tail (0..1),
/// his pattern (0 none, 1 spots, 2 stripes, 3 clouds, 4 hearts) and how strongly it shows (0..1)
#[no_mangle]
pub extern "C" fn sym_engine_set_growth(engine: *mut SymEngine, size: f32, plump: f32, ears: f32, tuft: f32, antenna: f32, tail: f32, pattern: i32, pattern_amount: f32) {
    with(engine, |e| {
        let f = |v: f32| if v.is_finite() { math::sat(v) } else { 0.0 };
        let g = &mut e.game;
        g.size = if size.is_finite() { size.clamp(0.5, 1.3) } else { 1.0 };
        g.plump = f(plump);
        g.form = [f(ears), f(tuft), f(antenna), f(tail)];
        g.pattern = [pattern.clamp(0, 4) as f32, f(pattern_amount)];
    })
}

#[no_mangle]
pub extern "C" fn sym_engine_set_pal(engine: *mut SymEngine, slot: i32, kind: i32, h1: f32, h2: f32, h3: f32, size: f32, plump: f32,
    ears: f32, tuft: f32, antenna: f32, tail: f32, pattern: i32, pattern_amount: f32) {
    with(engine, |e| {
        if slot < 0 || slot as usize >= pals::MAX_PALS { return; }
        let f = |v: f32| if v.is_finite() { math::sat(v) } else { 0.0 };
        let h = |v: f32| if v.is_finite() { v.rem_euclid(360.0) } else { 0.0 };
        let size = if size.is_finite() { size.clamp(0.4, 1.3) } else { 1.0 };
        let kind = if (0..=5).contains(&kind) { kind as u32 } else { 0 };
        e.game.set_pal(&e.world, slot as usize, kind, [h(h1), h(h2), h(h3)], size, f(plump),
            [f(ears), f(tuft), f(antenna), f(tail)], [pattern.clamp(0, 4) as f32, f(pattern_amount)]);
    })
}

#[no_mangle]
pub extern "C" fn sym_engine_set_pal_hatch(engine: *mut SymEngine, slot: i32, progress: f32) {
    with(engine, |e| {
        if slot < 0 || slot as usize >= pals::MAX_PALS { return; }
        if let Some(p) = e.game.pals[slot as usize].as_mut() { p.hatch = if progress.is_finite() { math::sat(progress) } else { 0.0 }; }
    })
}

#[no_mangle]
pub extern "C" fn sym_engine_pal_action(engine: *mut SymEngine, slot: i32, action: i32) {
    with(engine, |e| { if slot >= 0 { e.game.pal_action(slot as usize, action); } })
}

/// the slot of the pal behind the last pal event (petted, cuddled, hatched, arrived, left), then -1
#[no_mangle]
pub extern "C" fn sym_engine_take_pal_slot(engine: *mut SymEngine) -> i32 {
    let mut r = -1;
    with(engine, |e| { r = e.game.pal_touched; e.game.pal_touched = -1; });
    r
}

/// whether a slot holds a pal (a visitor that walked off empties its slot)
#[no_mangle]
pub extern "C" fn sym_engine_pal_kind(engine: *mut SymEngine, slot: i32) -> i32 {
    let mut r = 0;
    with(engine, |e| { if slot >= 0 && (slot as usize) < pals::MAX_PALS { r = e.game.pals[slot as usize].as_ref().map_or(0, |p| p.kind as i32); } });
    r
}

/// what a mini-game is doing, for the app's game screen (see SymPlayState in the header)
#[repr(C)]
pub struct SymPlayState {
    pub game: i32, pub score: i32, pub combo: i32, pub best_combo: i32, pub caught: i32,
    pub round: i32, pub rounds: i32, pub phase: i32, pub last_gain: i32,
    pub time_left: f32, pub bubble_x: f32, pub bubble_y: f32, pub bubble_visible: i32,
    pub last_item: i32, pub rally: i32, pub hint_proximity: f32,
}
#[no_mangle]
pub extern "C" fn sym_engine_play_state(engine: *mut SymEngine, out: *mut SymPlayState) {
    if out.is_null() { return; }
    with(engine, |e| {
        let g = &e.game;
        let head = math::add(g.body_center(), [0.0, 0.5, 0.0]);
        let (x, y, vis) = g.to_screen(head);
        let (game_id, round, rounds, phase, time_left) = match g.play {
            game::Play::None => (0, 0, 0, 0, 0.0),
            game::Play::Rush => (1, 0, 0, 0, g.play_t),
            game::Play::Seek => (2, g.seek_round as i32, game::SEEK_ROUNDS as i32, g.seek_phase as i32, g.seek_t),
            game::Play::Flutter => (3, 0, 0, 0, g.play_t),
            game::Play::Fish => (4, g.fish_round as i32, game::FISH_ROUNDS as i32, g.fish_phase as i32, g.fish_t),
        };
        let s = SymPlayState {
            game: game_id,
            score: g.score, combo: g.combo as i32, best_combo: g.best_combo as i32, caught: g.caught as i32,
            round, rounds, phase, last_gain: g.last_gain,
            time_left, bubble_x: x, bubble_y: y, bubble_visible: vis as i32,
            last_item: g.last_item, rally: g.rally as i32, hint_proximity: g.hint_proximity,
        };
        unsafe { out.write(s) };
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::math::Rng;
    use crate::meshes::{self, MeshB};
    use crate::world::{mesh_defs, Mk};

    #[test]
    fn all_wgsl_shaders_parse_validate_and_compile_to_metal() {
        let common = include_str!("../shaders/common.wgsl");
        let shaders: [(&str, &str, bool); 8] = [
            ("terrain", include_str!("../shaders/terrain.wgsl"), true),
            ("grass", include_str!("../shaders/grass.wgsl"), true),
            ("props", include_str!("../shaders/props.wgsl"), true),
            ("water", include_str!("../shaders/water.wgsl"), true),
            ("sky", include_str!("../shaders/sky.wgsl"), true),
            ("bubble", include_str!("../shaders/bubble.wgsl"), true),
            ("particles", include_str!("../shaders/particles.wgsl"), true),
            ("post", include_str!("../shaders/post.wgsl"), false),
        ];
        let mut validator = naga::valid::Validator::new(
            naga::valid::ValidationFlags::all(),
            naga::valid::Capabilities::all(),
        );
        let msl_opts = naga::back::msl::Options {
            lang_version: (2, 4),
            ..Default::default()
        };
        let msl_pipe = naga::back::msl::PipelineOptions::default();
        for (name, src, with_common) in shaders {
            let full = if with_common { format!("{}\n{}", common, src) } else { src.to_string() };
            let module = naga::front::wgsl::parse_str(&full)
                .unwrap_or_else(|e| panic!("WGSL parse failed in {name}.wgsl:\n{}", e.emit_to_string(&full)));
            let info = validator.validate(&module)
                .unwrap_or_else(|e| panic!("WGSL validation failed in {name}.wgsl:\n{}", e.emit_to_string(&full)));
            let mut overrides = naga::back::PipelineConstants::default();
            if name == "grass" {
                overrides.insert("RING".into(), 0.0);
                overrides.insert("GN".into(), 192.0);
                overrides.insert("SEG".into(), 3.0);
            }
            let (module, info) = naga::back::pipeline_constants::process_overrides(
                &module, &info, None, &overrides,
            ).unwrap_or_else(|e| panic!("Override resolution failed in {name}.wgsl: {e}"));
            let (msl, _) = naga::back::msl::write_string(&module, &info, &msl_opts, &msl_pipe)
                .unwrap_or_else(|e| panic!("Metal MSL codegen failed in {name}.wgsl: {e}"));
            assert!(!msl.is_empty(), "empty MSL output for {name}.wgsl");
        }
    }

    #[test]
    fn all_procedural_meshes_build_without_panic() {
        for (k, def) in mesh_defs().iter().enumerate() {
            let mut m = MeshB::new();
            let mut rng = Rng::new(42 * 31 + k as u64 * 7919 + 17);
            match def.kind {
                Mk::Oak => meshes::oak(&mut m, &mut rng, if def.variant == 0 { 1.45 } else { 1.0 }),
                Mk::Pine => meshes::pine(&mut m, &mut rng),
                Mk::Birch => meshes::birch(&mut m, &mut rng),
                Mk::Bush => meshes::bush(&mut m, &mut rng, None),
                Mk::BerryBush => meshes::bush(&mut m, &mut rng, Some([0.55, 0.03, 0.1])),
                Mk::Rock => meshes::rock(&mut m, &mut rng, 1.0),
                Mk::FlatRock => meshes::rock(&mut m, &mut rng, 0.45),
                Mk::Flower(f) => meshes::flower(&mut m, &mut rng, f),
                Mk::Mushroom(red) => meshes::mushroom(&mut m, &mut rng, red),
                Mk::Reeds => meshes::reeds(&mut m, &mut rng),
                Mk::Lily(b) => meshes::lily(&mut m, &mut rng, b),
                Mk::Log => meshes::log(&mut m, &mut rng),
                Mk::Fern => meshes::fern(&mut m, &mut rng),
                Mk::Nest => meshes::nest(&mut m, &mut rng),
                Mk::Berry => meshes::berry(&mut m, def.variant),
                Mk::Ball => meshes::ball(&mut m),
                Mk::Cave => meshes::cave(&mut m, &mut rng),
                Mk::Campfire => meshes::campfire(&mut m, &mut rng),
                Mk::Lantern => meshes::lantern(&mut m, &mut rng),
                Mk::Dock => meshes::dock(&mut m, &mut rng),
                Mk::Arch => meshes::arch(&mut m, &mut rng),
                Mk::Canopy => meshes::canopy(&mut m, &mut rng),
                Mk::Chimes => meshes::chimes(&mut m, &mut rng),
                Mk::Forage(fk) => meshes::forage(&mut m, &mut rng, fk),
                Mk::Bobber => meshes::bobber(&mut m),
            }
            assert!(!m.v.is_empty(), "empty vertices for {:?}", def.kind);
            assert!(!m.i.is_empty(), "empty indices for {:?}", def.kind);
            assert_eq!(m.i.len() % 3, 0);
            let gv = m.gpu();
            assert_eq!(gv.len(), m.v.len());
        }
    }

    #[test]
    fn world_and_new_gameplay_loops_run_cleanly() {
        let w = World::new(12345, 0);
        let mut g = Game::new(&w, 0.5);
        g.decor_mask = 0x3f;
        for action in [11, 12, 13, 14, 15, 2, 9, 7, 10, 7, 6, 7, 5, 7] {
            g.action(&w, action);
            for _ in 0..20 { g.step(&w, 1.0 / 60.0); }
        }
        assert!(g.pos[0].is_finite() && g.pos[1].is_finite() && g.pos[2].is_finite());
    }
}

