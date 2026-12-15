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
    if want("nest") {
        e.game.hour = 13.0; e.game.cam_dist = 3.2; e.game.cam_pitch = 0.45;
        let n = e.world.nest;
        // start 1.8 m out and walk him to bed, checking he never dips into the nest
        e.game.pos = [n[0] + 1.8, e.world.height(n[0] + 1.8, n[2]), n[2]];
        let w = &e.world as *const _; e.game.reset_feet(unsafe { &*w });
        e.game.energy = 0.05;
        e.game.set_mode(symbiotic_engine::game::Mode::ToBed, 30.0);
        let mut worst = 0.0f32; let mut shots = 0;
        for i in 0..600 {
            run(&mut e, 1.0 / 60.0);
            let g = &e.game; let (c, _) = g.body_frame(); let bottom = c[1] - 0.31 * g.sq;
            let mut pen = 0.0f32;
            for r in [0.0f32, 0.1, 0.2, 0.28] { for a in 0..12 {
                let ang = a as f32 * 0.5236; let (x, z) = (c[0] + ang.cos() * r, c[2] + ang.sin() * r);
                let under = bottom + 0.31 * g.sq * (1.0 - (1.0 - (r / 0.36) * (r / 0.36)).max(0.0).sqrt());
                if e.world.floor(x, z) > e.world.height(x, z) + 1e-3 { pen = pen.max(e.world.floor(x, z) - under); }
            } }
            let d = (c[0] - n[0]).hypot(c[2] - n[2]);
            if pen > worst { worst = pen; }
            if (i % 30 == 0) && d < 1.3 { println!("i{i} d {:.2} pen {:+.3} mode {:?}", d, pen, g.mode); }
            if d < 1.05 && d > 0.6 && shots == 0 { shot(&mut e, "nest_rim"); shots = 1; }
        }
        println!("worst nest penetration {:.3}", worst);
        shot(&mut e, "nest_bed");
    }
    if want("clear") {
        // put a big tree between the camera and Bubble, then shoot with the clear view on, off, and zoomed far out
        let w = &e.world as *const symbiotic_engine::world::World; let w = unsafe { &*w };
        let start = e.game.pos;
        let mut best = None; let mut bd = f32::MAX;
        for o in &w.obstacles { if o[2] < 0.45 { continue; } let d = ((o[0] - start[0]).powi(2) + (o[1] - start[2]).powi(2)).sqrt(); if d < bd { bd = d; best = Some(*o); } }
        let o = best.unwrap();
        let mut placed = false;
        for a in 0..24 { let ang = a as f32 * 0.26; let u = [ang.cos(), ang.sin()];
            let (x, z) = (o[0] + u[0] * 3.0, o[1] + u[1] * 3.0);
            if w.walkable(x, z) { e.game.pos = [x, w.height(x, z), z]; e.game.reset_feet(w); e.game.cam_yaw = (-u[0]).atan2(-u[1]); placed = true; break; } }
        println!("clear: tree r {:.2} placed {}", o[2], placed);
        e.game.energy = 0.05; e.game.set_mode(symbiotic_engine::game::Mode::Idle, 30.0);
        e.game.cam_dist = 8.0; e.game.cam_pitch = 0.3;
        run(&mut e, 0.5); e.game.cam_dist = 8.0;
        e.game.clear_view = false; run(&mut e, 0.05); shot(&mut e, "clear_off");
        e.game.clear_view = true; run(&mut e, 0.05); shot(&mut e, "clear_on");
        e.game.cam_dist = 40.0; e.game.cam_pitch = 0.5; run(&mut e, 0.5); shot(&mut e, "clear_far");
        e.game.cam_dist = 64.0; run(&mut e, 0.5); shot(&mut e, "zoom_max");
    }
    if want("roam") {
        // let him live for a while and measure how far his body ever gets into a trunk, rock or bush, and how far he roams
        e.game.energy = 0.9; e.game.happiness = 0.9;
        let start = e.game.pos; let mut worst = 0.0f32; let mut far = 0.0f32; let mut sniffs = 0; let mut was = false; let mut maxh = 0.0f32; let h0 = start[1];
        for i in 0..3600 {
            run(&mut e, 0.5);
            let g = &e.game; let r = g.radii()[0] * 0.95;
            for o in &e.world.obstacles { let d = ((g.pos[0] - o[0]).powi(2) + (g.pos[2] - o[1]).powi(2)).sqrt(); worst = worst.max(o[2] + r - d); }
            far = far.max(((g.pos[0] - start[0]).powi(2) + (g.pos[2] - start[2]).powi(2)).sqrt());
            maxh = maxh.max(g.pos[1] - h0);
            let sn = g.nod > 0.1; if sn && !was { sniffs += 1; } was = sn;
            if i == 3599 { e.game.energy = 0.9; }
            e.game.energy = 0.9; e.game.happiness = 0.9; e.game.hunger = 0.1;
        }
        println!("roam: worst overlap {:.3} m, farthest {:.1} m, highest climb {:.1} m, nose-downs {}", worst, far, maxh, sniffs);
        shot(&mut e, "roam");
    }
    if want("ballplay") {
        // a player game, then ten minutes alone: how often he goes back to the ball on his own
        let w = &e.world as *const _; e.game.action(unsafe { &*w }, 2);
        let (mut games, mut was, mut played) = (0, false, 0u32);
        for i in 0..(60 * 60 * 11) {
            e.step(1.0 / 60.0);
            if e.game.events & symbiotic_engine::game::EV_PLAYED != 0 { played += 1; }
            e.game.events = 0;
            let on = e.game.mode == symbiotic_engine::game::Mode::Ball;
            if on && !was && i > 60 * 60 { games += 1; } was = on;
            e.game.energy = 0.8; e.game.happiness = 0.8; e.game.hunger = 0.2;
            if i % 600 == 0 && std::env::var("DBG").is_ok() { let g = &e.game; eprintln!("t{} mode {:?} pos {:.1},{:.1} ball {:?} pondc {:?} r {:.2} lvl {:.2}", i / 60, g.mode, g.pos[0], g.pos[2], g.ball.map(|b| (b.0, b.1, e.world.height(b.0[0], b.0[2]), e.world.water_at(b.0[0], b.0[2]), e.world.in_pond(b.0[0], b.0[2]))), e.world.pond_c, e.world.pond_r, e.world.pond_level); }
        }
        if std::env::var("DBG").is_ok() { for o in &e.world.obstacles { if ((o[0] + 7.28f32).powi(2) + (o[1] + 0.74f32).powi(2)).sqrt() < 2.5 { eprintln!("obstacle {:?}", o); } } }
        println!("ballplay: player-game kick events {}, solo ball games in 10 min {}, ball still out {}", played, games, e.game.ball.is_some());
        shot(&mut e, "ballplay");
    }
    if want("cave") {
        // the cave as his home: from behind it he walks round to the doorway, in, and to bed; then wakes and goes out.
        // Measures how far his body ever gets into the walls.
        use symbiotic_engine::game::Mode;
        e.world.cave = true;
        let w = &e.world as *const symbiotic_engine::world::World; let w = unsafe { &*w };
        e.game.home_changed(w);
        let n = w.nest; let d = w.cave_door;
        if std::env::var("DBG").is_ok() { eprintln!("nest {:?} door {:?}", n, d); for o in &w.obstacles { if (o[0] - n[0]).hypot(o[1] - n[2]) < 5.0 { eprintln!("  obstacle {:?} at {:.2}", o, (o[0] - n[0]).hypot(o[1] - n[2])); } } }
        let (bx, bz) = (n[0] - d[0] * 3.2, n[2] - d[2] * 3.2);
        e.game.pos = [bx, w.height(bx, bz), bz]; e.game.reset_feet(w);
        e.game.hour = 13.0; e.game.energy = 0.05; e.game.cam_dist = 6.0; e.game.cam_pitch = 0.4;
        e.game.cam_yaw = d[0].atan2(d[2]) + 0.5;
        run(&mut e, 0.5); shot(&mut e, "cave_outside");
        e.game.set_mode(Mode::ToBed, 60.0);
        let mut worst = 0.0f32; let mut t_in = -1.0f32;
        for i in 0..(60 * 60) {
            e.step(1.0 / 60.0);
            let g = &e.game; let r = g.radii()[0] * 0.95;
            let (px, pz) = w.cave_push(g.pos[0], g.pos[2], r); worst = worst.max(px.hypot(pz));
            if g.mode == Mode::Sleep && t_in < 0.0 { t_in = i as f32 / 60.0; }
            if i % 300 == 0 { println!("cave t{} mode {:?} d {:.2}", i / 60, g.mode, (g.pos[0] - n[0]).hypot(g.pos[2] - n[2])); }
            if i % 60 == 0 && i < 600 && std::env::var("DBG").is_ok() { let way = w.cave_route(g.pos, w.nest); eprintln!("  pos {:.2},{:.2} vel {:?} way {:.2},{:.2} ok {} n {:?}", g.pos[0], g.pos[2], g.vel, way[0], way[2], w.ground_ok(g.pos[0], g.pos[2]), w.normal(g.pos[0], g.pos[2])); }
        }
        let dn = (e.game.pos[0] - n[0]).hypot(e.game.pos[2] - n[2]);
        println!("cave: asleep after {:.1} s, {:.2} m from the bed's centre, mode {:?}, worst wall overlap {:.3}", t_in, dn, e.game.mode, worst);
        run(&mut e, 4.0); shot(&mut e, "cave_asleep");
        // awake: he should find his way out and about
        e.game.energy = 0.9; e.game.happiness = 0.9; let w2 = &e.world as *const _; e.game.action(unsafe { &*w2 }, 4);
        let mut out_t = -1.0f32; let mut worst2 = 0.0f32;
        for i in 0..(60 * 120) {
            e.step(1.0 / 60.0); e.game.energy = 0.9;
            let g = &e.game; let r = g.radii()[0] * 0.95;
            let (px, pz) = w.cave_push(g.pos[0], g.pos[2], r); worst2 = worst2.max(px.hypot(pz));
            if out_t < 0.0 && (g.pos[0] - n[0]).hypot(g.pos[2] - n[2]) > 2.0 { out_t = i as f32 / 60.0; }
        }
        println!("cave: out of the cave after {:.1} s, worst wall overlap {:.3}", out_t, worst2);
        // a ball thrown at the cave bounces off its walls
        let mut worst3 = 0.0f32;
        e.game.ball = Some(([n[0] - d[0] * 3.0, n[1] + 0.6, n[2] - d[2] * 3.0], [d[0] * 5.0, 0.5, d[2] * 5.0], [0.0, 0.0, 0.0, 1.0], 0.0));
        for _ in 0..120 { e.step(1.0 / 60.0); if let Some(b) = e.game.ball { let (px, pz) = w.cave_push(b.0[0], b.0[2], 0.17); worst3 = worst3.max(px.hypot(pz)); } }
        println!("cave: ball wall overlap {:.3}, ball {:?}", worst3, e.game.ball.map(|b| (b.0[0] - n[0]).hypot(b.0[2] - n[2])));
        e.game.cam_dist = 9.0; e.game.cam_pitch = 0.5; e.game.cam_yaw = d[0].atan2(d[2]) + 0.9; run(&mut e, 0.3); shot(&mut e, "cave_day");
        e.world.cave = false; let w3 = &e.world as *const _; e.game.home_changed(unsafe { &*w3 });
    }
    if want("romp") {
        // ten minutes of a happy, rested Bubble: how often he romps, how fast, how high, and that he stays out of
        // trunks and water while doing it
        use symbiotic_engine::game::Mode;
        let (mut romps, mut was, mut top, mut hi, mut worst, mut wet) = (0, false, 0.0f32, 0.0f32, 0.0f32, 0);
        let mut shot_done = false;
        for i in 0..(60 * 600) {
            e.step(1.0 / 60.0);
            e.game.energy = 0.85; e.game.happiness = 0.9; e.game.hunger = 0.2;
            let g = &e.game; let on = g.mode == Mode::Romp;
            if on && !was { romps += 1; } was = on;
            if on { top = top.max(g.speed); hi = hi.max(g.hop_y); }
            let r = g.radii()[0] * 0.95;
            for o in &e.world.obstacles { let d = ((g.pos[0] - o[0]).powi(2) + (g.pos[2] - o[1]).powi(2)).sqrt(); worst = worst.max(o[2] + r - d); }
            if e.world.water_at(g.pos[0], g.pos[2]).is_some() { wet += 1; }
            if on && g.hop_y > 0.35 && !shot_done && i > 600 { e.game.cam_dist = 5.0; shot(&mut e, "romp_leap"); shot_done = true; }
        }
        println!("romp: {} romps in 10 min, top speed {:.2} m/s, highest leap {:.2} m, worst obstacle overlap {:.3}, frames in water {}", romps, top, hi, worst, wet);
    }
    if want("pan") {
        // two-finger free roam: dragging slides the look point across the island, during hide and seek too
        let f0 = e.game.focus;
        for _ in 0..30 { e.game.pan(-20.0, 0.0); e.step(1.0 / 60.0); }
        run(&mut e, 1.0);
        let f1 = e.game.focus;
        println!("pan: drag 600 pt left moved the look point {:.2} m", ((f1[0] - f0[0]).powi(2) + (f1[2] - f0[2]).powi(2)).sqrt());
        let w = &e.world as *const _; e.game.action(unsafe { &*w }, 6);
        run(&mut e, 4.0);
        let a = e.game.arena;
        for _ in 0..40 { e.game.pan(0.0, 25.0); e.step(1.0 / 60.0); }
        run(&mut e, 12.0);
        let f2 = e.game.focus;
        println!("pan: in hide and seek, 1000 pt down moved the look point {:.2} m from the start spot, still there after 12 s", ((f2[0] - a[0]).powi(2) + (f2[2] - a[2]).powi(2)).sqrt());
        shot(&mut e, "pan_seek");
        let w = &e.world as *const _; e.game.action(unsafe { &*w }, 7);
    }
    if want("ground") {
        e.game.energy = 0.1; e.game.cam_dist = 3.0; e.game.cam_pitch = 0.5;
        // find a sloped walkable spot near the start and put him there
        let (sx, sz) = (e.game.pos[0], e.game.pos[2]);
        let mut best = (sx, sz, 0.0f32);
        for a in 0..64 { for r in 1..20 {
            let ang = a as f32 * 0.098; let rr = r as f32 * 0.6;
            let (x, z) = (sx + ang.cos() * rr, sz + ang.sin() * rr);
            if !e.world.walkable(x, z) { continue; }
            let sl = 1.0 - e.world.normal(x, z)[1];
            if sl > best.2 && sl < 0.08 { best = (x, z, sl); }
        } }
        println!("slope spot {:.1},{:.1} slope {:.3}", best.0, best.1, best.2);
        if std::env::var("SLOPE").is_ok() { e.game.pos = [best.0, e.world.height(best.0, best.1), best.1]; let w = &e.world as *const _; e.game.reset_feet(unsafe { &*w }); }
        for i in 0..40 {
            run(&mut e, 0.25);
            let g = &e.game; let (c, _) = g.body_frame();
            let gh = e.world.height(g.pos[0], g.pos[2]);
            let feet: Vec<String> = g.feet.iter().map(|f| format!("{:+.3}", f.pos[1] - e.world.height(f.pos[0], f.pos[2]))).collect();
            let shape_y = 0.31 * g.sq;
            let (_, q) = g.body_frame(); let qi = [-q[0], -q[1], -q[2], q[3]];
            let fy: Vec<String> = (0..4).map(|k| {
                use symbiotic_engine::math::*;
                let h = symbiotic_engine::game::HIPS[k]; let sxz = 1.0 / g.sq.max(0.3).sqrt();
                let f = add(g.feet[k].pos, [0.0, 0.042, 0.0]);
                let mut fl = q_rot(qi, sub(f, c));
                let rest = [h[0] * 1.15, -shape_y * 0.97, h[2] * 1.15]; let _ = sxz;
                let mut d = sub(fl, rest); let reach = (d[0] * d[0] + d[2] * d[2]).sqrt();
                if std::env::var("DBG").is_ok() { eprintln!("  foot{k} d {:+.3} {:+.3} {:+.3} reach {:.3}", d[0], d[1], d[2], reach); }
                if reach > 0.13 { d[0] *= 0.13 / reach; d[2] *= 0.13 / reach; }
                d[1] = d[1].clamp(symbiotic_engine::FOOT_DOWN, symbiotic_engine::FOOT_UP);
                fl = add(rest, d);
                let wpos = add(c, q_rot(q, fl));
                format!("{:+.3}", wpos[1] - 0.058 - e.world.floor(wpos[0], wpos[2]) + 0.016) }).collect();
            let tilt = g.slope_tilt;
            {
                use symbiotic_engine::math::*;
                let bu = q_rot(q, [0.0, 1.0, 0.0]); let gn = e.world.normal(g.pos[0], g.pos[2]);
                let ds: Vec<f32> = (0..4).filter(|&k| !g.feet[k].swing).map(|k| {
                    let h = symbiotic_engine::game::HIPS[k];
                    let fl = q_rot(qi, sub(add(g.feet[k].pos, [0.0, 0.042, 0.0]), c));
                    fl[1] - (-shape_y * 0.97) + 0.0 * h[0] }).collect();
                let st = ds.iter().cloned().fold(f32::MAX, f32::min);
                println!("     up-vs-ground {:.1} deg, leg stretch (local, planted) min {:+.3} max {:+.3}", dot(bu, gn).clamp(-1.0, 1.0).acos().to_degrees(), st, ds.iter().cloned().fold(f32::MIN, f32::max));
            }
            println!("t{:>2} spd {:.2} lean {:+.3} {:+.3} sq {:.2} centre-ground {:+.3} foot-ground [{}] render-gap [{}] slope {:.2} tilt {:+.2} {:+.2}",
                i, g.speed, g.lean[0], g.lean[1], g.sq, c[1] - gh, feet.join(" "), fy.join(" "), 1.0 - e.world.normal(g.pos[0], g.pos[2])[1], tilt[0], tilt[1]);
            if i % 10 == 9 { shot(&mut e, &format!("ground{i}")); }
        }
    }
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
    if want("grow") {
        e.game.hour = 13.0;
        let w = &e.world as *const _; e.game.action(unsafe { &*w }, 3); e.game.action(unsafe { &*w }, 4);
        e.game.set_mode(symbiotic_engine::game::Mode::Idle, 1.0e3);
        // size, plump, ears, tuft, antenna, tail, pattern, amount
        let looks: [(&str, [f32; 8]); 7] = [
            ("grow_baby", [0.72, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.15]),
            ("grow_kid_plump", [0.85, 0.8, 0.0, 0.4, 0.0, 0.0, 1.0, 0.5]),
            ("grow_teen_bouncy", [0.95, 0.1, 0.9, 0.0, 0.0, 0.6, 2.0, 0.8]),
            ("grow_adult_dreamy", [1.05, 0.2, 0.3, 0.0, 1.0, 0.3, 3.0, 1.0]),
            ("grow_adult_cuddly", [1.05, 0.4, 0.5, 1.0, 0.0, 0.8, 4.0, 1.0]),
            ("grow_adult_back", [1.05, 0.4, 0.5, 1.0, 0.0, 0.8, 1.0, 1.0]),
            ("grow_adult_night", [1.05, 0.2, 0.3, 0.0, 1.0, 0.3, 3.0, 1.0]),
        ];
        e.game.cam_dist = 2.8; e.game.cam_pitch = 0.2; e.game.cam_yaw = e.game.yaw + 0.5;
        for (name, l) in looks.iter() {
            let g = &mut e.game;
            g.size = l[0]; g.plump = l[1]; g.form = [l[2], l[3], l[4], l[5]]; g.pattern = [l[6], l[7]];
            g.happy_eyes = 0.0; g.smile = 0.6; g.blush = 0.3; g.look = [0.0, 0.05];
            if name.ends_with("back") { g.cam_yaw = g.yaw + 2.6; } else { g.cam_yaw = g.yaw + 0.5; }
            if name.ends_with("night") { g.hour = 22.5; } else { g.hour = 13.0; }
            run(&mut e, 1.2);
            shot(&mut e, name);
        }
        e.game.size = 1.0; e.game.plump = 0.0; e.game.form = [0.0; 4]; e.game.pattern = [0.0; 2];
    }
    if want("family") {
        e.game.hour = 13.0;
        let w = &e.world as *const _; let w = unsafe { &*w };
        e.game.action(w, 3); e.game.action(w, 4);
        e.game.set_mode(symbiotic_engine::game::Mode::Idle, 2.0);
        run(&mut e, 1.0);
        use symbiotic_engine::pals::*;
        // a coral partner, a baby, an egg
        e.game.set_pal(w, 0, PAL_PARTNER, [12.0, 345.0, 40.0], 0.95, 0.1, [0.0, 0.6, 0.0, 0.7], [1.0, 0.9]);
        e.game.set_pal(w, 1, PAL_BABY, [200.0, 300.0, 30.0], 0.7, 0.0, [0.0; 4], [4.0, 0.3]);
        e.game.set_pal(w, 2, PAL_EGG, [195.0, 340.0, 40.0], 1.0, 0.0, [0.0; 4], [1.0, 1.0]);
        e.game.cam_dist = 5.5; e.game.cam_pitch = 0.3;
        run(&mut e, 3.0);
        shot(&mut e, "family_day");
        e.game.action(w, 1); run(&mut e, 4.0); shot(&mut e, "family_feed");
        e.game.action(w, 2); run(&mut e, 5.0); shot(&mut e, "family_ball");
        e.game.pal_action(0, 1); run(&mut e, 6.0); shot(&mut e, "family_cuddle");
        println!("events {:b}", e.game.events);
        // a visitor walks in
        e.game.set_pal(w, 3, PAL_VISITOR, [280.0, 160.0, 60.0], 1.0, 0.3, [0.8, 0.0, 0.0, 0.0], [2.0, 1.0]);
        run(&mut e, 6.0); shot(&mut e, "family_visitor");
        // the egg hatches
        if let Some(p) = e.game.pals[2].as_mut() { p.hatch = 1.0; }
        let (bp, r) = (e.game.pos, e.game.right());
        if let Some(p) = e.game.pals[2].as_mut() { p.pos = [bp[0] - r[0] * 0.9, bp[1], bp[2] - r[2] * 0.9]; p.pos[1] = w.height(p.pos[0], p.pos[2]); }
        e.game.cam_dist = 3.2;
        run(&mut e, 1.0); shot(&mut e, "family_egg");
        e.game.set_pal(w, 2, PAL_BABY, [195.0, 340.0, 40.0], 0.7, 0.0, [0.0; 4], [1.0, 0.3]);
        run(&mut e, 0.3); shot(&mut e, "family_hatch");
        e.game.action(w, 3); e.game.hour = 21.5; run(&mut e, 14.0); shot(&mut e, "family_sleep");
        println!("events {:b}", e.game.events);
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
