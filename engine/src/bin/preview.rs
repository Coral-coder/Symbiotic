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
    if want("night") {
        e.game.hour = 22.5; run(&mut e, 0.5);
        shot(&mut e, "night");
    }
}
