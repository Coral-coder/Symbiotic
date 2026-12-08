//! Renders still frames of the island without a window (Vulkan, e.g. lavapipe) to check the look.
//! usage: preview <out dir> [quality] [seed]
use symbiotic_engine::Engine;

fn save(e: &mut Engine, device: &wgpu::Device, queue: &wgpu::Queue, w: u32, h: u32, path: &str) {
    let tex = device.create_texture(&wgpu::TextureDescriptor { label: None, size: wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 }, mip_level_count: 1, sample_count: 1,
        dimension: wgpu::TextureDimension::D2, format: wgpu::TextureFormat::Rgba8Unorm, usage: wgpu::TextureUsages::RENDER_ATTACHMENT | wgpu::TextureUsages::COPY_SRC, view_formats: &[] });
    let view = tex.create_view(&Default::default());
    e.draw_to(&view);
    let bpr = (w * 4 + 255) / 256 * 256;
    let buf = device.create_buffer(&wgpu::BufferDescriptor { label: None, size: (bpr * h) as u64, usage: wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::MAP_READ, mapped_at_creation: false });
    let mut enc = device.create_command_encoder(&Default::default());
    enc.copy_texture_to_buffer(wgpu::TexelCopyTextureInfo { texture: &tex, mip_level: 0, origin: Default::default(), aspect: Default::default() },
        wgpu::TexelCopyBufferInfo { buffer: &buf, layout: wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(bpr), rows_per_image: None } },
        wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 });
    queue.submit([enc.finish()]);
    buf.slice(..).map_async(wgpu::MapMode::Read, |_| {});
    let _ = device.poll(wgpu::PollType::wait_indefinitely());
    let data = buf.slice(..).get_mapped_range().expect("map");
    let mut img = image::RgbaImage::new(w, h);
    for y in 0..h { for x in 0..w { let o = (y * bpr + x * 4) as usize; img.put_pixel(x, y, image::Rgba([data[o], data[o + 1], data[o + 2], 255])); } }
    drop(data);
    img.save(path).unwrap();
    println!("wrote {path}");
}

fn run(e: &mut Engine, secs: f32) { let n = (secs * 60.0) as u32; for _ in 0..n { e.step(1.0 / 60.0); } }

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let out = args.get(1).cloned().unwrap_or_else(|| "preview".into());
    let q: u32 = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(0);
    let seed: u32 = args.get(3).and_then(|s| s.parse().ok()).unwrap_or(7);
    let only: Option<String> = args.get(4).cloned();
    std::fs::create_dir_all(&out).unwrap();
    let (w, h) = (540, 1170);
    let t0 = std::time::Instant::now();
    let (mut e, device, queue) = Engine::headless(w, h, q, seed, wgpu::Backends::VULKAN).expect("no GPU adapter");
    println!("built in {:.2}s", t0.elapsed().as_secs_f32());
    e.r.hues = [195.0, 170.0, 320.0];
    let want = |name: &str| only.as_deref().map_or(true, |o| name.contains(o));
    let shot = |e: &mut Engine, name: &str| { let t = std::time::Instant::now(); save(e, &device, &queue, w, h, &format!("{out}/{name}.png")); println!("  {:.2}s", t.elapsed().as_secs_f32()); };

    e.game.hour = 13.0;
    run(&mut e, 2.0);
    if want("day") { shot(&mut e, "day"); }
    if want("close") {
        e.game.cam_dist = 3.4; e.game.cam_pitch = 0.22; run(&mut e, 0.5);
        shot(&mut e, "close");
    }
    if want("walk") {
        e.game.cam_dist = 4.2; e.game.cam_pitch = 0.3;
        let w = &e.world as *const _; e.game.action(unsafe { &*w }, 1);
        run(&mut e, 1.6);
        shot(&mut e, "walk1");
        run(&mut e, 0.13);
        shot(&mut e, "walk2");
        run(&mut e, 2.5);
        shot(&mut e, "eat");
    }
    if want("aerial") {
        e.game.cam_dist = 16.0; e.game.cam_pitch = 0.75; run(&mut e, 0.5);
        shot(&mut e, "aerial");
    }
    if want("dusk") {
        e.game.cam_dist = 8.0; e.game.cam_pitch = 0.25; e.game.hour = 18.9; run(&mut e, 0.5);
        shot(&mut e, "dusk");
    }
    if want("face") || want("hat") {
        e.game.hour = 13.0;
        let w = &e.world as *const _; e.game.action(unsafe { &*w }, 3); e.game.action(unsafe { &*w }, 4);
        e.game.set_mode(symbiotic_engine::game::Mode::Idle, 1.0e3);
        run(&mut e, 2.0);
        let faces: [(&str, [f32; 10]); 7] = [
            // happy, blush, smile, mouth, surprise, sad, eager, sour, chew, blink
            ("face_happy", [1.0, 1.0, 1.0, 0.3, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
            ("face_surprised", [0.0, 0.3, 0.3, 0.5, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
            ("face_sad", [0.0, 0.0, -0.6, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0]),
            ("face_eager", [0.0, 0.4, 0.9, 0.25, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0]),
            ("face_sour", [0.0, 0.0, -0.3, 0.0, 0.0, 0.0, 0.0, 1.0, 0.6, 0.0]),
            ("face_chew", [0.0, 0.6, 0.6, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0]),
            ("face_calm", [0.0, 0.3, 0.6, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]),
        ];
        let set = |e: &mut Engine, f: &[f32; 10]| {
            let g = &mut e.game;
            g.happy_eyes = f[0]; g.blush = f[1]; g.smile = f[2]; g.mouth_open = f[3]; g.surprise = f[4]; g.sad = f[5]; g.eager = f[6]; g.sour = f[7]; g.chew = f[8]; g.blink = f[9];
            g.look = [0.0, 0.05];
        };
        e.game.cam_dist = 2.5; e.game.cam_pitch = 0.16; e.game.cam_yaw = e.game.yaw + 0.25;
        run(&mut e, 1.5);
        if want("face") { for (name, f) in faces.iter() { set(&mut e, f); shot(&mut e, name); } }
        if want("hat") {
            for (k, name) in ["hat_sprout", "hat_flower", "hat_bow", "hat_party", "hat_crown"].iter().enumerate() {
                e.game.accessory = k as u32 + 1; set(&mut e, &faces[6].1); shot(&mut e, name);
            }
            e.game.accessory = 0;
        }
    }
    if want("rush") {
        e.game.hour = 13.0;
        let w = &e.world as *const _; e.game.action(unsafe { &*w }, 5);
        run(&mut e, 4.0);
        // steer toward the nearest berry like a player would
        for _ in 0..40 {
            if let Some(b) = e.game.rush.iter().filter(|b| b.kind != 2).min_by(|a, b| { let da = (a.p[0] - e.game.pos[0]).hypot(a.p[2] - e.game.pos[2]); let db = (b.p[0] - e.game.pos[0]).hypot(b.p[2] - e.game.pos[2]); da.partial_cmp(&db).unwrap() }) {
                let p = b.p; let (sx, sy, _) = e.game.to_screen([p[0], b.ground, p[2]]);
                let w = &e.world as *const _;
                e.game.touch(unsafe { &*w }, 0, 1, sx, sy, 540.0, 1170.0); e.game.touch(unsafe { &*w }, 2, 1, sx, sy, 540.0, 1170.0);
            }
            run(&mut e, 0.25);
        }
        println!("rush score {} caught {} combo {}", e.game.score, e.game.caught, e.game.best_combo);
        shot(&mut e, "rush");
        e.game.cam_dist = 4.0; e.game.cam_pitch = 0.5; run(&mut e, 0.3);
        shot(&mut e, "rush_close");
    }
    if want("hop") {
        e.game.cam_dist = 3.4; e.game.cam_pitch = 0.2; e.game.cam_yaw = e.game.yaw + 0.4;
        let w = &e.world as *const _; e.game.action(unsafe { &*w }, 8);
        run(&mut e, 0.22);
        shot(&mut e, "hop");
    }
    if want("berries") {
        let w = &e.world as *const _; e.game.action(unsafe { &*w }, 5);
        run(&mut e, 0.2);
        let (f, r) = (e.game.fwd(), e.game.right());
        e.game.rush.clear();
        for k in 0..3u32 {
            let off = (k as f32 - 1.0) * 0.55;
            let x = e.game.pos[0] + f[0] * 1.2 + r[0] * off; let z = e.game.pos[2] + f[2] * 1.2 + r[2] * off;
            let g = e.world.height(x, z);
            e.game.rush.push(symbiotic_engine::game::RushBerry { p: [x, g, z], v: [0.0; 3], kind: k, ground_t: 1.0, landed: true, spin: 0.0, ground: g });
        }
        run(&mut e, 1.5); e.game.cam_dist = 3.6; e.game.cam_pitch = 0.55; e.game.cam_yaw = e.game.yaw;
        for _ in 0..30 { e.game.update_cam(&e.world, 0.1); }
        let w = &e.world as *const _; e.game.update_cam(unsafe { &*w }, 0.016);
        shot(&mut e, "berries");
    }
    if want("seek") {
        e.game.hour = 13.0;
        let w = &e.world as *const _; e.game.action(unsafe { &*w }, 6);
        run(&mut e, 5.0);
        shot(&mut e, "seek_hidden");
        // look from the far side of where he hides
        let c = e.game.body_center(); let f = e.game.focus;
        let away = [c[0] - f[0], c[2] - f[2]];
        e.game.cam_yaw = away[0].atan2(away[1]); e.game.cam_dist = 5.0; run(&mut e, 0.6);
        shot(&mut e, "seek_turned");
        let c = e.game.body_center(); let (sx, sy, vis) = e.game.to_screen(c);
        println!("bubble on screen {vis} at {sx},{sy}");
        let w = &e.world as *const _;
        e.game.touch(unsafe { &*w }, 0, 1, sx, sy, 540.0, 1170.0); e.game.touch(unsafe { &*w }, 2, 1, sx, sy, 540.0, 1170.0);
        run(&mut e, 0.5);
        println!("seek score {} phase {}", e.game.score, e.game.seek_phase);
        shot(&mut e, "seek_found");
    }
    if want("night") {
        e.game.hour = 22.5; run(&mut e, 0.5);
        shot(&mut e, "night");
    }
}
