//! Renders crisp native-resolution App Store screenshots directly from the live Rust 3D engine.
//! Usage: store_shots <out_dir> <width> <height>
use symbiotic_engine::pals::*;
use symbiotic_engine::Engine;

fn save_rgb(e: &mut Engine, device: &wgpu::Device, queue: &wgpu::Queue, w: u32, h: u32, path: &str) {
    let tex = device.create_texture(&wgpu::TextureDescriptor {
        label: None,
        size: wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: wgpu::TextureFormat::Rgba8Unorm,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC,
        view_formats: &[],
    });
    let view = tex.create_view(&Default::default());
    e.draw_to(&view);
    let bpr = (w * 4 + 255) / 256 * 256;
    let buf = device.create_buffer(&wgpu::BufferDescriptor {
        label: None,
        size: (bpr * h) as u64,
        usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ,
        mapped_at_creation: false,
    });
    let mut enc = device.create_command_encoder(&Default::default());
    enc.copy_texture_to_buffer(
        wgpu::TexelCopyTextureInfo { texture: &tex, mip_level: 0, origin: Default::default(), aspect: Default::default() },
        wgpu::TexelCopyBufferInfo {
            buffer: &buf,
            layout: wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(bpr), rows_per_image: None },
        },
        wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 },
    );
    queue.submit([enc.finish()]);
    buf.slice(..).map_async(wgpu::MapMode::Read, |_| {});
    let _ = device.poll(wgpu::PollType::wait_indefinitely());
    let data = buf.slice(..).get_mapped_range().expect("map");
    let mut img = image::RgbImage::new(w, h);
    for y in 0..h {
        for x in 0..w {
            let o = (y * bpr + x * 4) as usize;
            img.put_pixel(x, y, image::Rgb([data[o], data[o + 1], data[o + 2]]));
        }
    }
    drop(data);
    img.save(path).expect("save png");
    println!("wrote {path} ({w}x{h})");
}

fn step_secs(e: &mut Engine, secs: f32) {
    let n = (secs * 60.0) as u32;
    for _ in 0..n {
        e.step(1.0 / 60.0);
    }
}

/// Settles camera immediately to the exact requested angle and makes Bubble face the camera cleanly.
fn frame_face(e: &mut Engine, yaw: f32, dist: f32, pitch: f32) {
    e.game.yaw = yaw;
    e.game.cam_yaw = yaw + 0.25;
    e.game.cam_dist = dist;
    e.game.cam_pitch = pitch;
    e.game.smile = 0.85;
    e.game.blush = 0.35;
    e.game.happy_eyes = 0.0;
    e.game.look = [0.0, 0.05];
    let world_ptr = &e.world as *const symbiotic_engine::world::World;
    for _ in 0..45 {
        e.game.update_cam(unsafe { &*world_ptr }, 0.08);
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let out = args.get(1).cloned().unwrap_or_else(|| "store_shots".into());
    let w: u32 = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(1320);
    let h: u32 = args.get(3).and_then(|s| s.parse().ok()).unwrap_or(2868);
    std::fs::create_dir_all(&out).unwrap();

    let t0 = std::time::Instant::now();
    let (mut e, device, queue) =
        Engine::headless(w, h, 0, 7, wgpu::Backends::VULKAN).expect("no Vulkan GPU/lavapipe adapter");
    println!("engine ready in {:.2}s for {w}x{h}", t0.elapsed().as_secs_f32());

    let world_ptr = &e.world as *const symbiotic_engine::world::World;
    let world_ref = unsafe { &*world_ptr };

    e.r.hues = [205.0, 330.0, 50.0]; // vibrant sky-blue to rose Bubble
    e.game.clear_view = true;
    e.game.hunger = 0.9;
    e.game.energy = 0.9;
    e.game.happiness = 0.95;

    // Pick a clean open meadow spot near the starting path
    let home = e.game.pos;

    // 1. Sunny meadow hero shot: Bubble facing camera with Sprout hat, cozy meadow & lake behind
    e.game.decor_mask = 0x2d; // Campfire + Dock + Arch + Chimes (clean foreground without path lantern blocking face)
    e.game.hour = 13.0;
    e.game.accessory = 1; // Sprout
    e.game.size = 1.0;
    e.game.form = [0.1, 0.2, 0.0, 0.0];
    e.game.pattern = [0.0, 0.0];
    e.game.pos = home;
    e.game.reset_feet(world_ref);
    e.game.set_mode(symbiotic_engine::game::Mode::Idle, 10.0);
    step_secs(&mut e, 0.5);
    frame_face(&mut e, 2.35, 3.3, 0.24);
    save_rgb(&mut e, &device, &queue, w, h, &format!("{out}/01_meadow.png"));

    // 2. Berry Rush mini-game: Bubble with Daisy hat dashing toward bright red & golden berries
    {
        e.game.decor_mask = 0x2d;
        e.game.hour = 14.5;
        e.game.accessory = 2; // Daisy
        e.game.pos = home;
        e.game.reset_feet(world_ref);
        e.game.action(world_ref, 5); // Start Berry Rush
        step_secs(&mut e, 0.4);
        e.game.rush.clear();
        frame_face(&mut e, 2.35, 4.4, 0.40);
        let (f, r) = (e.game.fwd(), e.game.right());
        for (i, (fwd, side, kind)) in [
            (0.95f32, -0.58f32, 1u32), // golden berry
            (1.15, 0.52, 0),            // pink-red berry
            (1.75, -0.18, 1),           // golden berry
            (1.55, 0.72, 0),            // pink-red berry
            (2.1, -0.70, 2),            // sour purple berry
            (0.65, 0.85, 1),            // golden berry
        ]
        .iter()
        .enumerate()
        {
            let x = e.game.pos[0] + f[0] * fwd + r[0] * side;
            let z = e.game.pos[2] + f[2] * fwd + r[2] * side;
            let g = world_ref.height(x, z);
            e.game.rush.push(symbiotic_engine::game::RushBerry {
                p: [x, g + if i % 3 == 0 { 0.75 } else { 0.0 }, z],
                v: [0.0, -0.4, 0.0],
                kind: *kind,
                ground_t: 1.0,
                landed: i % 3 != 0,
                spin: i as f32 * 0.7,
                ground: g,
            });
        }
        e.game.update_cam(world_ref, 0.016);
        save_rgb(&mut e, &device, &queue, w, h, &format!("{out}/02_minigames.png"));
        e.game.action(world_ref, 7); // Stop game
    }

    // 3. Meadow Family shot: Bubble (Crown) + Coral Partner + Mint Baby + Spotted Egg all clearly framed!
    {
        e.game.decor_mask = 0x2d;
        e.game.hour = 16.3; // warm golden afternoon
        e.game.accessory = 5; // Crown
        e.game.size = 1.0;
        e.game.form = [0.2, 0.5, 0.3, 0.4];
        e.game.pattern = [1.0, 0.65];
        e.game.pos = home;
        e.game.reset_feet(world_ref);
        e.game.set_mode(symbiotic_engine::game::Mode::Idle, 10.0);
        frame_face(&mut e, 2.35, 5.2, 0.28);

        e.game.set_pal(world_ref, 0, PAL_PARTNER, [12.0, 345.0, 40.0], 0.96, 0.12, [0.0, 0.6, 0.0, 0.7], [1.0, 0.85]);
        e.game.set_pal(world_ref, 1, PAL_BABY, [155.0, 200.0, 330.0], 0.70, 0.05, [0.0; 4], [4.0, 0.45]);
        e.game.set_pal(world_ref, 2, PAL_EGG, [48.0, 330.0, 200.0], 1.0, 0.0, [0.0; 4], [1.0, 1.0]);

        let bp = e.game.pos;
        let r = e.game.right();
        let f = e.game.fwd();
        // Arrange in a cute arc facing the camera
        if let Some(p) = e.game.pals[0].as_mut() {
            let x = bp[0] + r[0] * 0.92 + f[0] * 0.28;
            let z = bp[2] + r[2] * 0.92 + f[2] * 0.28;
            p.pos = [x, world_ref.height(x, z), z];
            p.yaw = e.game.yaw - 0.15;
            p.smile = 0.8;
        }
        if let Some(p) = e.game.pals[1].as_mut() {
            let x = bp[0] - r[0] * 0.86 + f[0] * 0.32;
            let z = bp[2] - r[2] * 0.86 + f[2] * 0.32;
            p.pos = [x, world_ref.height(x, z), z];
            p.yaw = e.game.yaw + 0.15;
            p.smile = 0.8;
        }
        if let Some(p) = e.game.pals[2].as_mut() {
            let x = bp[0] + r[0] * 0.08 + f[0] * 0.82;
            let z = bp[2] + r[2] * 0.08 + f[2] * 0.82;
            p.pos = [x, world_ref.height(x, z), z];
        }
        frame_face(&mut e, 2.35, 5.2, 0.28);
        save_rgb(&mut e, &device, &queue, w, h, &format!("{out}/03_family.png"));
        for slot in 0..4 {
            e.game.pals[slot] = None;
        }
    }

    // 4. Butterfly Flutter & Wizard Hat (already looked AMAZING!)
    {
        e.game.decor_mask = 0x3f;
        e.game.hour = 11.2;
        e.game.accessory = 6; // Wizard Hat
        e.game.form = [0.6, 0.2, 0.5, 0.2];
        e.game.pattern = [2.0, 0.75];
        e.game.pos = home;
        e.game.reset_feet(world_ref);
        e.game.action(world_ref, 9); // Start Butterfly Flutter
        step_secs(&mut e, 1.5);
        frame_face(&mut e, 2.35, 3.8, 0.30);
        save_rgb(&mut e, &device, &queue, w, h, &format!("{out}/04_flutter.png"));
        e.game.action(world_ref, 7); // Stop game
    }

    // 5. Starry Night with Glowing Angel Halo + Cozy Campfire & Path Lanterns
    {
        e.game.decor_mask = 0x0f; // Campfire + Lanterns + Dock + Arch (no Canopy roof hiding starry sky!)
        e.game.hour = 21.8;
        e.game.accessory = 7; // Angel Halo
        e.game.form = [0.2, 0.3, 0.85, 0.2]; // softly glowing antenna tips
        e.game.pattern = [3.0, 0.85];
        let cp = world_ref.campfire_pos;
        // Stand slightly beside the campfire so both Bubble's smiling face and the glowing campfire sit in frame!
        let bx = cp[0] - 0.85;
        let bz = cp[2] - 0.55;
        e.game.pos = [bx, world_ref.height(bx, bz), bz];
        e.game.reset_feet(world_ref);
        e.game.set_mode(symbiotic_engine::game::Mode::Idle, 10.0);
        step_secs(&mut e, 0.8);
        // Camera looks from (-x, -z) toward Bubble and the warm campfire behind-right, with starry sky above
        let to_cam_yaw = (-0.95f32).atan2(-0.85f32);
        frame_face(&mut e, to_cam_yaw, 4.0, 0.20);
        save_rgb(&mut e, &device, &queue, w, h, &format!("{out}/05_night.png"));
    }
}
