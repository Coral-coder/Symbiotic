//! Draws the island and Bubble with wgpu: a sun shadow map, then one HDR pass (terrain, props, grass, Bubble, sky,
//! water, particles) with MSAA, then bloom and a filmic tonemap into the screen. Light, sky colours and the moon
//! follow the local time of day.
use crate::game::*;
use crate::math::*;
use crate::meshes::{self, GpuVert, MeshB};
use crate::world::{mesh_defs, mesh_index, Mk, World, HALF, N};
use bytemuck::{Pod, Zeroable};
use wgpu::util::DeviceExt;

pub const HDR: wgpu::TextureFormat = wgpu::TextureFormat::Rgba16Float;
pub const DEPTH: wgpu::TextureFormat = wgpu::TextureFormat::Depth32Float;

const COMMON: &str = include_str!("../shaders/common.wgsl");
const S_TERRAIN: &str = include_str!("../shaders/terrain.wgsl");
const S_GRASS: &str = include_str!("../shaders/grass.wgsl");
const S_PROPS: &str = include_str!("../shaders/props.wgsl");
const S_WATER: &str = include_str!("../shaders/water.wgsl");
const S_SKY: &str = include_str!("../shaders/sky.wgsl");
const S_BUBBLE: &str = include_str!("../shaders/bubble.wgsl");
const S_PART: &str = include_str!("../shaders/particles.wgsl");
const S_POST: &str = include_str!("../shaders/post.wgsl");

#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct GU {
    vp: [f32; 16], inv_vp: [f32; 16], shadow_vp: [f32; 16],
    cam: V4, sun: V4, sun_col: V4, zen: V4, hor: V4, amb: V4, sundisc: V4, focus: V4, water: V4, scr: V4,
    sph: [V4; 8], rip: [V4; 4], misc: V4, moon: V4,
}
#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct BU {
    q: V4, c: V4, bmin: V4, bmax: V4, feet: [V4; 4], hips: [V4; 4], nub: V4, shape: V4,
    col1: V4, col2: V4, col3: V4, face: V4, face2: V4, wob: V4, face3: V4, face4: V4, form: V4, form2: V4,
}
#[repr(C)]
#[derive(Clone, Copy, Pod, Zeroable)]
struct PU { a: V4, inv: V4 }

type InstG = [f32; 12];

/// settings per quality tier: 0 high, 1 medium, 2 low
#[derive(Clone, Copy)]
pub struct Tier { pub msaa: u32, pub shadow: u32, pub shadow_r: f32, pub gn: [u32; 2], pub gsp: [f32; 2], pub seg: u32, pub scale: f32, pub small_dist: f32 }
pub fn tier(q: u32) -> Tier {
    match q {
        0 => Tier { msaa: 4, shadow: 2048, shadow_r: 30.0, gn: [192, 160], gsp: [0.1, 0.3], seg: 3, scale: 1.0, small_dist: 42.0 },
        1 => Tier { msaa: 4, shadow: 1536, shadow_r: 26.0, gn: [144, 128], gsp: [0.12, 0.36], seg: 3, scale: 0.9, small_dist: 34.0 },
        _ => Tier { msaa: 1, shadow: 1024, shadow_r: 22.0, gn: [96, 96], gsp: [0.16, 0.45], seg: 2, scale: 0.8, small_dist: 26.0 },
    }
}

struct Mesh { v0: i32, i0: u32, n: u32, radius: f32, casts: bool, small: bool }

struct Targets { w: u32, h: u32, ms: Option<wgpu::TextureView>, hdr: wgpu::TextureView, depth: wgpu::TextureView, bg_bright: wgpu::BindGroup, bg_blur: wgpu::BindGroup, bg_post: wgpu::BindGroup, bloom_a: wgpu::TextureView, bloom_b: wgpu::TextureView, bw: u32, bh: u32 }

pub struct Renderer {
    device: wgpu::Device,
    queue: wgpu::Queue,
    pub tier: Tier,
    pub quality: u32,
    out_w: u32, out_h: u32,
    pub scale: f32,
    targets: Targets,
    // shared
    ubo: wgpu::Buffer, bubo: wgpu::Buffer, pubo: wgpu::Buffer,
    bg0: wgpu::BindGroup, bg0_shadow: wgpu::BindGroup, bg_bubble: wgpu::BindGroup,
    /// one uniform buffer and bind group per pal slot (the other creatures on the island)
    pal_bufs: Vec<(wgpu::Buffer, wgpu::BindGroup)>,
    bgl_post: wgpu::BindGroupLayout, s_lin: wgpu::Sampler,
    shadow: wgpu::TextureView,
    // pipelines
    p_terrain: wgpu::RenderPipeline, p_terrain_sh: wgpu::RenderPipeline,
    p_props: wgpu::RenderPipeline, p_props_sh: wgpu::RenderPipeline,
    p_grass: [wgpu::RenderPipeline; 2],
    p_bubble: wgpu::RenderPipeline, p_sky: wgpu::RenderPipeline, p_water: wgpu::RenderPipeline, p_part: wgpu::RenderPipeline,
    p_post: wgpu::RenderPipeline, p_bright: wgpu::RenderPipeline, p_blur: wgpu::RenderPipeline,
    // geometry
    terr_ib: wgpu::Buffer, terr_n: u32,
    vb: wgpu::Buffer, ib: wgpu::Buffer, meshes: Vec<Mesh>,
    insts: Vec<Vec<InstG>>,
    inst_buf: wgpu::Buffer, inst_cap: usize, scratch: Vec<InstG>,
    water_vb: wgpu::Buffer, water_ib: wgpu::Buffer, water_n: u32,
    part_buf: wgpu::Buffer, part_cap: usize, parts: Vec<InstG>,
    berry_mesh: usize, ball_mesh: usize,
    campfire_mesh: usize, lantern_mesh: usize, dock_mesh: usize, arch_mesh: usize, canopy_mesh: usize, chimes_mesh: usize,
    forage_mesh: usize, bobber_mesh: usize,
    // world facts for uniforms
    pond: [f32; 4],
    pub hues: [f32; 3],
    // dynamic resolution
    dyn_t: f32, dyn_n: u32, dyn_sum: f32, dyn_cool: f32,
}

fn v4(v: V3, w: f32) -> V4 { [v[0], v[1], v[2], w] }

impl Renderer {
    pub fn new(device: wgpu::Device, queue: wgpu::Queue, out_format: wgpu::TextureFormat, quality: u32, world: &World, out_w: u32, out_h: u32) -> Renderer {
        let tr = tier(quality);
        let d = &device;
        let ra = wgpu::TextureUsages::RENDER_ATTACHMENT; let tb = wgpu::TextureUsages::TEXTURE_BINDING; let cd = wgpu::TextureUsages::COPY_DST;
        let tex = |w: u32, h: u32, format: wgpu::TextureFormat, usage: wgpu::TextureUsages, mips: u32| d.create_texture(&wgpu::TextureDescriptor {
            label: None, size: wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 }, mip_level_count: mips, sample_count: 1,
            dimension: wgpu::TextureDimension::D2, format, usage, view_formats: &[] });
        let lin = wgpu::FilterMode::Linear;
        let s_rep = d.create_sampler(&wgpu::SamplerDescriptor { address_mode_u: wgpu::AddressMode::Repeat, address_mode_v: wgpu::AddressMode::Repeat, mag_filter: lin, min_filter: lin, mipmap_filter: wgpu::MipmapFilterMode::Linear, ..Default::default() });
        let s_clamp = d.create_sampler(&wgpu::SamplerDescriptor { mag_filter: lin, min_filter: lin, ..Default::default() });
        let s_cmp = d.create_sampler(&wgpu::SamplerDescriptor { compare: Some(wgpu::CompareFunction::LessEqual), mag_filter: lin, min_filter: lin, ..Default::default() });
        let s_lin = d.create_sampler(&wgpu::SamplerDescriptor { mag_filter: lin, min_filter: lin, ..Default::default() });

        // textures: shadow map, a stand-in for the shadow pass, the terrain and the noise
        let shadow = tex(tr.shadow, tr.shadow, DEPTH, ra | tb, 1).create_view(&Default::default());
        let dummy = tex(1, 1, DEPTH, ra | tb, 1).create_view(&Default::default());
        let terr_t = tex(N as u32, N as u32, wgpu::TextureFormat::Rgba16Float, tb | cd, 1);
        let td = world.texture_data();
        queue.write_texture(wgpu::TexelCopyTextureInfo { texture: &terr_t, mip_level: 0, origin: Default::default(), aspect: Default::default() }, bytemuck::cast_slice(&td),
            wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(N as u32 * 8), rows_per_image: None }, wgpu::Extent3d { width: N as u32, height: N as u32, depth_or_array_layers: 1 });
        let noise_levels = noise_texture();
        let noise_t = tex(256, 256, wgpu::TextureFormat::Rgba8Unorm, tb | cd, noise_levels.len() as u32);
        for (lvl, data) in noise_levels.iter().enumerate() {
            let s = 256u32 >> lvl;
            queue.write_texture(wgpu::TexelCopyTextureInfo { texture: &noise_t, mip_level: lvl as u32, origin: Default::default(), aspect: Default::default() }, data,
                wgpu::TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(s * 4), rows_per_image: None }, wgpu::Extent3d { width: s, height: s, depth_or_array_layers: 1 });
        }
        let terr_v = terr_t.create_view(&Default::default());
        let noise_v = noise_t.create_view(&Default::default());

        // uniforms and bind groups
        let ub = |size: u64| d.create_buffer(&wgpu::BufferDescriptor { label: None, size, usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST, mapped_at_creation: false });
        let ubo = ub(std::mem::size_of::<GU>() as u64);
        let bubo = ub(std::mem::size_of::<BU>() as u64);
        let pubo = ub(std::mem::size_of::<PU>() as u64);
        use wgpu::ShaderStages as SS;
        let vf = SS::VERTEX | SS::FRAGMENT;
        let ent = |binding: u32, visibility: SS, ty: wgpu::BindingType| wgpu::BindGroupLayoutEntry { binding, visibility, ty, count: None };
        let ubuf = wgpu::BindingType::Buffer { ty: wgpu::BufferBindingType::Uniform, has_dynamic_offset: false, min_binding_size: None };
        let ff = wgpu::BindingType::Texture { sample_type: wgpu::TextureSampleType::Float { filterable: true }, view_dimension: wgpu::TextureViewDimension::D2, multisampled: false };
        let dt = wgpu::BindingType::Texture { sample_type: wgpu::TextureSampleType::Depth, view_dimension: wgpu::TextureViewDimension::D2, multisampled: false };
        let filt = wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Filtering);
        let bgl0 = d.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor { label: Some("scene"), entries: &[
            ent(0, vf, ubuf), ent(1, vf, dt), ent(2, vf, wgpu::BindingType::Sampler(wgpu::SamplerBindingType::Comparison)),
            ent(3, vf, ff), ent(4, vf, ff), ent(5, vf, filt), ent(6, vf, filt),
        ] });
        let mk_bg0 = |sh: &wgpu::TextureView| d.create_bind_group(&wgpu::BindGroupDescriptor { label: None, layout: &bgl0, entries: &[
            wgpu::BindGroupEntry { binding: 0, resource: ubo.as_entire_binding() },
            wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(sh) },
            wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::Sampler(&s_cmp) },
            wgpu::BindGroupEntry { binding: 3, resource: wgpu::BindingResource::TextureView(&terr_v) },
            wgpu::BindGroupEntry { binding: 4, resource: wgpu::BindingResource::TextureView(&noise_v) },
            wgpu::BindGroupEntry { binding: 5, resource: wgpu::BindingResource::Sampler(&s_rep) },
            wgpu::BindGroupEntry { binding: 6, resource: wgpu::BindingResource::Sampler(&s_clamp) },
        ] });
        let bg0 = mk_bg0(&shadow);
        let bg0_shadow = mk_bg0(&dummy);
        let bgl_b = d.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor { label: Some("bubble"), entries: &[ent(0, vf, ubuf)] });
        let bg_bubble = d.create_bind_group(&wgpu::BindGroupDescriptor { label: None, layout: &bgl_b, entries: &[wgpu::BindGroupEntry { binding: 0, resource: bubo.as_entire_binding() }] });
        let pal_bufs: Vec<(wgpu::Buffer, wgpu::BindGroup)> = (0..crate::pals::MAX_PALS).map(|_| {
            let buf = ub(std::mem::size_of::<BU>() as u64);
            let bg = d.create_bind_group(&wgpu::BindGroupDescriptor { label: None, layout: &bgl_b, entries: &[wgpu::BindGroupEntry { binding: 0, resource: buf.as_entire_binding() }] });
            (buf, bg)
        }).collect();
        let bgl_post = d.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor { label: Some("post"), entries: &[
            ent(0, SS::FRAGMENT, ubuf), ent(1, SS::FRAGMENT, ff), ent(2, SS::FRAGMENT, ff), ent(3, SS::FRAGMENT, filt),
        ] });
        let pl0 = d.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor { label: None, bind_group_layouts: &[Some(&bgl0)], immediate_size: 0 });
        let pl_b = d.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor { label: None, bind_group_layouts: &[Some(&bgl0), Some(&bgl_b)], immediate_size: 0 });
        let pl_post = d.create_pipeline_layout(&wgpu::PipelineLayoutDescriptor { label: None, bind_group_layouts: &[Some(&bgl_post)], immediate_size: 0 });

        // shaders and pipelines
        let module = |src: &str, label: &str, common: bool| {
            let s = if common { format!("{}\n{}", COMMON, src) } else { src.to_string() };
            d.create_shader_module(wgpu::ShaderModuleDescriptor { label: Some(label), source: wgpu::ShaderSource::Wgsl(s.into()) })
        };
        let m_terr = module(S_TERRAIN, "terrain", true);
        let m_grass = module(S_GRASS, "grass", true);
        let m_props = module(S_PROPS, "props", true);
        let m_water = module(S_WATER, "water", true);
        let m_sky = module(S_SKY, "sky", true);
        let m_bub = module(S_BUBBLE, "bubble", true);
        let m_part = module(S_PART, "particles", true);
        let m_post = module(S_POST, "post", false);

        use wgpu::VertexFormat as VF;
        let at = |l: u32, o: u64, f: VF| wgpu::VertexAttribute { shader_location: l, offset: o, format: f };
        let a_vert: &'static [wgpu::VertexAttribute] = Box::leak(vec![at(0, 0, VF::Float32x3), at(1, 12, VF::Snorm8x4), at(2, 16, VF::Unorm8x4)].into_boxed_slice());
        let a_inst: &'static [wgpu::VertexAttribute] = Box::leak(vec![at(3, 0, VF::Float32x4), at(4, 16, VF::Float32x4), at(5, 32, VF::Float32x4)].into_boxed_slice());
        let a_water: &'static [wgpu::VertexAttribute] = Box::leak(vec![at(0, 0, VF::Float32x4)].into_boxed_slice());
        let a_part: &'static [wgpu::VertexAttribute] = Box::leak(vec![at(0, 0, VF::Float32x4), at(1, 16, VF::Float32x4), at(2, 32, VF::Float32x4)].into_boxed_slice());
        let vl = |stride: u64, inst: bool, attributes: &'static [wgpu::VertexAttribute]| wgpu::VertexBufferLayout { array_stride: stride, step_mode: if inst { wgpu::VertexStepMode::Instance } else { wgpu::VertexStepMode::Vertex }, attributes };
        let l_vert = vl(std::mem::size_of::<GpuVert>() as u64, false, a_vert);
        let l_inst = vl(48, true, a_inst);
        let l_water = vl(16, false, a_water);
        let l_part = vl(48, true, a_part);

        let alpha = wgpu::BlendState::ALPHA_BLENDING;
        let pre = wgpu::BlendState::PREMULTIPLIED_ALPHA_BLENDING;
        struct Po<'a> { strip: bool, cull: Option<wgpu::Face>, blend: Option<wgpu::BlendState>, cmp: wgpu::CompareFunction, write: bool, consts: &'a [(&'a str, f64)] }
        let po = |strip: bool, cull: Option<wgpu::Face>, blend: Option<wgpu::BlendState>| Po { strip, cull, blend, cmp: wgpu::CompareFunction::Greater, write: blend.is_none(), consts: &[] };
        let prim = |o: &Po| wgpu::PrimitiveState { topology: if o.strip { wgpu::PrimitiveTopology::TriangleStrip } else { wgpu::PrimitiveTopology::TriangleList }, cull_mode: o.cull, ..Default::default() };
        let msaa = tr.msaa;
        let scene_pipe = |layout: &wgpu::PipelineLayout, m: &wgpu::ShaderModule, vs: &str, fs: &str, buffers: &[wgpu::VertexBufferLayout], o: Po| {
            let buffers: Vec<Option<wgpu::VertexBufferLayout>> = buffers.iter().cloned().map(Some).collect();
            d.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some(vs), layout: Some(layout),
                vertex: wgpu::VertexState { module: m, entry_point: Some(vs), buffers: &buffers, compilation_options: wgpu::PipelineCompilationOptions { constants: o.consts, ..Default::default() } },
                fragment: Some(wgpu::FragmentState { module: m, entry_point: Some(fs), targets: &[Some(wgpu::ColorTargetState { format: HDR, blend: o.blend, write_mask: wgpu::ColorWrites::ALL })], compilation_options: wgpu::PipelineCompilationOptions { constants: o.consts, ..Default::default() } }),
                primitive: prim(&o),
                depth_stencil: Some(wgpu::DepthStencilState { format: DEPTH, depth_write_enabled: Some(o.write), depth_compare: Some(o.cmp), stencil: Default::default(), bias: Default::default() }),
                multisample: wgpu::MultisampleState { count: msaa, ..Default::default() }, multiview_mask: None, cache: None })
        };
        let shadow_pipe = |m: &wgpu::ShaderModule, vs: &str, buffers: &[wgpu::VertexBufferLayout]| {
            let buffers: Vec<Option<wgpu::VertexBufferLayout>> = buffers.iter().cloned().map(Some).collect();
            d.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
                label: Some("shadow"), layout: Some(&pl0),
                vertex: wgpu::VertexState { module: m, entry_point: Some(vs), buffers: &buffers, compilation_options: Default::default() },
                fragment: None, primitive: wgpu::PrimitiveState::default(),
                depth_stencil: Some(wgpu::DepthStencilState { format: DEPTH, depth_write_enabled: Some(true), depth_compare: Some(wgpu::CompareFunction::Less), stencil: Default::default(), bias: wgpu::DepthBiasState { constant: 2, slope_scale: 2.0, clamp: 0.0 } }),
                multisample: Default::default(), multiview_mask: None, cache: None })
        };
        let p_terrain = scene_pipe(&pl0, &m_terr, "vs", "fs", &[], po(false, None, None));
        let p_terrain_sh = shadow_pipe(&m_terr, "vs_shadow", &[]);
        let p_props = scene_pipe(&pl0, &m_props, "vs", "fs", &[l_vert.clone(), l_inst.clone()], po(false, None, None));
        let p_props_sh = shadow_pipe(&m_props, "vs_shadow", &[l_vert.clone(), l_inst.clone()]);
        let gconst0 = [("RING", 0.0), ("GN", tr.gn[0] as f64), ("SEG", tr.seg as f64)];
        let gconst1 = [("RING", 1.0), ("GN", tr.gn[1] as f64), ("SEG", 1.0)];
        let p_grass = [
            scene_pipe(&pl0, &m_grass, "vs", "fs", &[], Po { strip: true, cull: None, blend: None, cmp: wgpu::CompareFunction::Greater, write: true, consts: &gconst0 }),
            scene_pipe(&pl0, &m_grass, "vs", "fs", &[], Po { strip: true, cull: None, blend: None, cmp: wgpu::CompareFunction::Greater, write: true, consts: &gconst1 }),
        ];
        let p_bubble = scene_pipe(&pl_b, &m_bub, "vs", "fs", &[], po(false, Some(wgpu::Face::Front), None));
        let p_sky = scene_pipe(&pl0, &m_sky, "vs", "fs", &[], Po { strip: false, cull: None, blend: None, cmp: wgpu::CompareFunction::GreaterEqual, write: false, consts: &[] });
        let p_water = scene_pipe(&pl0, &m_water, "vs", "fs", &[l_water], po(false, None, Some(alpha)));
        let p_part = scene_pipe(&pl0, &m_part, "vs", "fs", &[l_part], po(true, None, Some(pre)));
        let fs_pipe = |entry: &str, format: wgpu::TextureFormat| d.create_render_pipeline(&wgpu::RenderPipelineDescriptor {
            label: Some(entry), layout: Some(&pl_post), vertex: wgpu::VertexState { module: &m_post, entry_point: Some("vs"), buffers: &[], compilation_options: Default::default() },
            primitive: Default::default(), depth_stencil: None, multisample: Default::default(),
            fragment: Some(wgpu::FragmentState { module: &m_post, entry_point: Some(entry), targets: &[Some(wgpu::ColorTargetState { format, blend: None, write_mask: wgpu::ColorWrites::ALL })], compilation_options: Default::default() }),
            multiview_mask: None, cache: None });
        let p_post = fs_pipe("fs", out_format);
        let p_bright = fs_pipe("fs_bright", HDR);
        let p_blur = fs_pipe("fs_blur", HDR);

        // terrain grid indices
        let mut ti: Vec<u32> = Vec::with_capacity((N - 1) * (N - 1) * 6);
        for j in 0..N - 1 { for i in 0..N - 1 {
            let a = (j * N + i) as u32; let b = a + 1; let c = a + N as u32; let e = c + 1;
            // split each quad along the diagonal that follows the ground better
            let ha = world.h[a as usize]; let hb = world.h[b as usize]; let hc = world.h[c as usize]; let he = world.h[e as usize];
            if (ha - he).abs() < (hb - hc).abs() { ti.extend_from_slice(&[a, c, e, a, e, b]); } else { ti.extend_from_slice(&[a, c, b, b, c, e]); }
        } }
        let terr_ib = d.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: Some("terrain"), contents: bytemuck::cast_slice(&ti), usage: wgpu::BufferUsages::INDEX });

        // prop meshes
        let defs = mesh_defs();
        let mut verts: Vec<GpuVert> = vec![]; let mut idx: Vec<u32> = vec![];
        let mut meshes = vec![];
        for (k, def) in defs.iter().enumerate() {
            let mut m = MeshB::new();
            let mut rng = Rng::new(world.seed as u64 * 31 + k as u64 * 7919 + 17);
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
            let radius = m.v.iter().map(|v| len(v.p)).fold(0.1f32, f32::max);
            let small = matches!(def.kind, Mk::Flower(_) | Mk::Mushroom(_) | Mk::Fern | Mk::Reeds | Mk::Lily(_));
            meshes.push(Mesh { v0: verts.len() as i32, i0: idx.len() as u32, n: m.i.len() as u32, radius, casts: def.casts, small });
            verts.extend(m.gpu());
            idx.extend_from_slice(&m.i);
        }
        log::info!("props: {} meshes, {} vertices, {} triangles", meshes.len(), verts.len(), idx.len() / 3);
        let vb = d.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: Some("props vb"), contents: bytemuck::cast_slice(&verts), usage: wgpu::BufferUsages::VERTEX });
        let ib = d.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: Some("props ib"), contents: bytemuck::cast_slice(&idx), usage: wgpu::BufferUsages::INDEX });
        let insts: Vec<Vec<InstG>> = world.insts.iter().map(|l| l.iter().map(|i| [i.p[0], i.p[1], i.p[2], i.s, i.q[0], i.q[1], i.q[2], i.q[3], i.tint[0], i.tint[1], i.tint[2], i.ph]).collect()).collect();
        let total: usize = insts.iter().map(|l| l.len()).sum::<usize>() + 48;
        let inst_cap = total * 2;
        let inst_buf = d.create_buffer(&wgpu::BufferDescriptor { label: Some("instances"), size: (inst_cap * 48) as u64, usage: wgpu::BufferUsages::VERTEX | wgpu::BufferUsages::COPY_DST, mapped_at_creation: false });

        // water: the sea as rings around the island (fine near the shore, coarse far out) and the pond as a disc
        let (wv, wi) = water_mesh(world);
        let water_vb = d.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: Some("water vb"), contents: bytemuck::cast_slice(&wv), usage: wgpu::BufferUsages::VERTEX });
        let water_ib = d.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: Some("water ib"), contents: bytemuck::cast_slice(&wi), usage: wgpu::BufferUsages::INDEX });
        let part_cap = 640;
        let part_buf = d.create_buffer(&wgpu::BufferDescriptor { label: Some("particles"), size: (part_cap * 48) as u64, usage: wgpu::BufferUsages::VERTEX | wgpu::BufferUsages::COPY_DST, mapped_at_creation: false });

        let scale = tr.scale;
        let targets = make_targets(d, &bgl_post, &pubo, &s_lin, tr.msaa, out_w, out_h, scale);
        Renderer {
            tier: tr, quality, out_w, out_h, scale, targets,
            ubo, bubo, pubo, bg0, bg0_shadow, bg_bubble, pal_bufs, bgl_post, s_lin, shadow,
            p_terrain, p_terrain_sh, p_props, p_props_sh, p_grass, p_bubble, p_sky, p_water, p_part, p_post, p_bright, p_blur,
            terr_n: ti.len() as u32, terr_ib, vb, ib, meshes, insts, inst_buf, inst_cap, scratch: Vec::with_capacity(inst_cap),
            water_n: wi.len() as u32, water_vb, water_ib, part_buf, part_cap, parts: Vec::with_capacity(part_cap),
            berry_mesh: mesh_index(Mk::Berry, 0), ball_mesh: mesh_index(Mk::Ball, 0),
            campfire_mesh: mesh_index(Mk::Campfire, 0), lantern_mesh: mesh_index(Mk::Lantern, 0),
            dock_mesh: mesh_index(Mk::Dock, 0), arch_mesh: mesh_index(Mk::Arch, 0),
            canopy_mesh: mesh_index(Mk::Canopy, 0), chimes_mesh: mesh_index(Mk::Chimes, 0),
            forage_mesh: mesh_index(Mk::Forage(0), 0), bobber_mesh: mesh_index(Mk::Bobber, 0),
            pond: [world.pond_r, world.pond_level, world.pond_c[0], world.pond_c[1]],
            hues: [195.0, 170.0, 320.0],
            dyn_t: 0.0, dyn_n: 0, dyn_sum: 0.0, dyn_cool: 3.0,
            device, queue,
        }
    }

    pub fn resize(&mut self, w: u32, h: u32) {
        if w == 0 || h == 0 || (w == self.out_w && h == self.out_h) { return; }
        self.out_w = w; self.out_h = h;
        self.targets = make_targets(&self.device, &self.bgl_post, &self.pubo, &self.s_lin, self.tier.msaa, w, h, self.scale);
    }

    /// lowers or raises the render scale when frames run long or have room to spare (checked every couple of seconds)
    pub fn adapt(&mut self, dt: f32) {
        if !(dt > 0.0 && dt < 0.5) { return; }
        self.dyn_cool -= dt;
        self.dyn_t += dt; self.dyn_n += 1; self.dyn_sum += dt;
        if self.dyn_t < 2.0 { return; }
        let avg = self.dyn_sum / self.dyn_n as f32;
        self.dyn_t = 0.0; self.dyn_n = 0; self.dyn_sum = 0.0;
        if self.dyn_cool > 0.0 { return; }
        let top = self.tier.scale;
        let ns = if avg > 1.0 / 52.0 { (self.scale - 0.08).max(0.55) } else if avg < 1.0 / 58.5 && self.scale < top { (self.scale + 0.04).min(top) } else { self.scale };
        if (ns - self.scale).abs() > 0.01 {
            self.scale = ns;
            self.targets = make_targets(&self.device, &self.bgl_post, &self.pubo, &self.s_lin, self.tier.msaa, self.out_w, self.out_h, self.scale);
            self.dyn_cool = 4.0;
        }
    }

    pub fn present(&self, f: wgpu::SurfaceTexture) { self.queue.present(f); }

    pub fn render<'a>(&'a mut self, game: &Game, world: &World, needs_glow: f32, out: &'a wgpu::TextureView) {
        let t = game.t;
        let cam = &game.cam;
        let (rw, rh) = (self.targets.w as f32, self.targets.h as f32);
        // ---- light from the time of day
        let lt = light_at(game.hour);
        let focus = game.focus;
        let ldir = lt.key;
        // shadow box around the focus, snapped to texels so edges don't crawl
        let r = self.tier.shadow_r;
        let fwd = norm([focus[0] - cam.eye[0], 0.0, focus[2] - cam.eye[2]]);
        let sc = add(focus, mul(fwd, r * 0.45));
        let up = if ldir[1].abs() > 0.97 { [1.0, 0.0, 0.0] } else { [0.0, 1.0, 0.0] };
        let sview = m_look_at(add(sc, mul(ldir, 90.0)), sc, up);
        let mut svp = m_mul(&m_ortho(-r, r, -r, r, 1.0, 180.0), &sview);
        let o = m_xform(&svp, [0.0; 3]);
        let half = self.tier.shadow as f32 * 0.5;
        svp[12] += ((o[0] * half).round() - o[0] * half) / half;
        svp[13] += ((o[1] * half).round() - o[1] * half) / half;

        // ---- spheres for soft shadows and grass pushing: Bubble, its feet, the ball, the berry
        let (bc, _) = game.body_frame();
        let mut sph = [[0.0f32; 4]; 8];
        sph[0] = v4(bc, 0.34 * game.size);
        let air = sstep(0.0, 0.08, game.hop_y.max(game.lift));
        for k in 0..4 { let f = foot_world(game, k); sph[1 + k] = v4(f, 0.058 * game.size * (1.0 - air)); }
        if let Some((p, _, _, _)) = game.ball { sph[5] = v4(p, 0.17); }
        if let Some((p, _, _)) = game.berry { sph[6] = v4(add(p, [0.0, 0.1, 0.0]), 0.1); }
        // the other creatures cast soft shadows from whichever slots are free
        let free_slots: Vec<usize> = [7usize, 6, 5].into_iter().filter(|&k| sph[k][3] == 0.0).collect();
        let mut free = free_slots.into_iter();
        for p in game.pals.iter().flatten() {
            let Some(k) = free.next() else { break };
            let r = p.radii();
            sph[k] = v4(p.body_center(), r[0].max(r[1]) * 0.95);
        }
        let mut rip = [[0.0f32; 4]; 4];
        for (k, rr) in game.ripples.iter().rev().take(4).enumerate() { rip[k] = [rr.0, rr.1, t - rr.2, rr.3]; }
        // grass centre: a little ahead of Bubble toward where the camera looks
        let gc = add(focus, mul(fwd, 2.0));
        let tr = self.tier;
        let gu = GU {
            vp: cam.vp, inv_vp: m_inverse(&cam.vp), shadow_vp: svp,
            cam: v4(cam.eye, t), sun: v4(ldir, lt.key_int), sun_col: v4(lt.key_col, lt.night),
            zen: v4(lt.zen, 0.0055), hor: v4(lt.hor, 0.55 + 0.3 * (t * 0.05).sin()), amb: v4(lt.bounce, lt.exposure),
            sundisc: v4(lt.sun, lt.sun_vis), focus: [gc[0], gc[2], tr.gn[0] as f32 * tr.gsp[0] * 0.5, tr.gn[1] as f32 * tr.gsp[1] * 0.5],
            water: [crate::world::SEA, self.pond[1], self.pond[2], self.pond[3]], scr: [rw, rh, 1.0 / rw, 1.0 / rh],
            sph, rip, misc: [self.pond[0], self.quality as f32, tr.gsp[0], tr.gsp[1]], moon: v4(lt.moon, lt.moon_light),
        };
        self.queue.write_buffer(&self.ubo, 0, bytemuck::bytes_of(&gu));
        let mut bub = self.bubble_uniform(&game.pose(self.hues, needs_glow));
        let fever = if game.combo >= 5 { 0.65 } else if game.celebrate_t > 0.0 { 0.55 } else { 0.0 };
        bub.form2[3] = fever;
        self.queue.write_buffer(&self.bubo, 0, bytemuck::bytes_of(&bub));
        for (k, p) in game.pals.iter().enumerate() {
            if let Some(p) = p { self.queue.write_buffer(&self.pal_bufs[k].0, 0, bytemuck::bytes_of(&self.bubble_uniform(&p.pose(t)))); }
        }
        self.queue.write_buffer(&self.pubo, 0, bytemuck::bytes_of(&PU { a: [lt.exposure, 0.12, 1.0, 0.55], inv: [1.0 / rw, 1.0 / rh, 1.0 / self.targets.bw as f32, 1.0 / self.targets.bh as f32] }));

        // ---- visible instances: main view first, then the shadow caster set
        self.scratch.clear();
        let main_planes = planes(&cam.vp);
        let sh_planes = planes(&svp);
        let mut ranges_main = vec![(0u32, 0u32); self.meshes.len()];
        let mut ranges_sh = vec![(0u32, 0u32); self.meshes.len()];
        let pet = [game.pos[0], game.pos[1] + 0.35, game.pos[2]];
        let seg_len = len(sub(pet, cam.eye));
        let mut dynamic: Vec<(usize, InstG)> = vec![];
        if let Some((p, _, _)) = game.berry { dynamic.push((self.berry_mesh, [p[0], p[1], p[2], 1.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0, 0.0])); }
        if let Some((p, _, q, _)) = game.ball { dynamic.push((self.ball_mesh, [p[0], p[1], p[2], 1.0, q[0], q[1], q[2], q[3], 1.0, 1.0, 1.0, 0.0])); }
        if let Some(bp) = game.bobber { dynamic.push((self.bobber_mesh, [bp[0], bp[1], bp[2], 1.15, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0, 0.0])); }
        // Built cozy island landmarks
        let dm = game.decor_mask;
        if (dm & 1) != 0 {
            let p = world.campfire_pos;
            dynamic.push((self.campfire_mesh, [p[0], p[1] - 0.04, p[2], 1.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0, 0.1]));
        }
        if (dm & 2) != 0 {
            for (k, &(lp, yaw)) in world.lantern_spots.iter().enumerate() {
                let q = q_yaw(yaw);
                dynamic.push((self.lantern_mesh, [lp[0], lp[1] - 0.04, lp[2], 1.0, q[0], q[1], q[2], q[3], 1.0, 1.0, 1.0, k as f32 * 0.25]));
            }
        }
        if (dm & 4) != 0 {
            let p = world.dock_pos; let q = q_yaw(world.dock_yaw);
            dynamic.push((self.dock_mesh, [p[0], p[1], p[2], 1.0, q[0], q[1], q[2], q[3], 1.0, 1.0, 1.0, 0.0]));
        }
        if (dm & 8) != 0 {
            let p = world.arch_pos; let q = q_yaw(world.arch_yaw);
            dynamic.push((self.arch_mesh, [p[0], p[1] - 0.05, p[2], 1.0, q[0], q[1], q[2], q[3], 1.0, 1.0, 1.0, 0.3]));
        }
        if (dm & 16) != 0 && !world.cave {
            let p = world.nest;
            dynamic.push((self.canopy_mesh, [p[0], p[1] - 0.04, p[2], 1.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0, 0.5]));
        }
        if (dm & 32) != 0 {
            let p = world.chimes_pos; let q = q_yaw(world.chimes_yaw);
            dynamic.push((self.chimes_mesh, [p[0], p[1] - 0.04, p[2], 1.0, q[0], q[1], q[2], q[3], 1.0, 1.0, 1.0, 0.7]));
        }
        // Sparkling island forageables & buried treasure mounds (shown during free roam)
        if game.play == crate::game::Play::None {
            for f in &game.forage {
                let q = q_yaw(f.spin + if f.mesh_kind == 4 { 0.0 } else { game.t * 0.65 });
                let bob = if f.mesh_kind == 4 { 0.0 } else { (game.t * 2.4 + f.spin).sin() * 0.03 };
                dynamic.push((self.forage_mesh + f.mesh_kind.min(4) as usize, [f.p[0], f.p[1] + bob, f.p[2], 1.15, q[0], q[1], q[2], q[3], 1.0, 1.0, 1.0, f.spin]));
            }
        }
        // Berry Rush: big bright berries that spin as they fall and pulse when they are about to spoil
        for b in &game.rush {
            let left = crate::game::berry_life(b.kind) - b.ground_t;
            let pulse = if b.landed && left < 1.0 { 1.0 + 0.18 * (b.ground_t * 18.0).sin() } else { 1.0 };
            let q = q_yaw(b.spin + game.t * if b.landed { 0.8 } else { 4.0 });
            dynamic.push((self.berry_mesh + b.kind as usize, [b.p[0], b.p[1], b.p[2], 1.3 * pulse, q[0], q[1], q[2], q[3], 1.0, 1.0, 1.0, 0.0]));
        }
        let hiding = game.play == crate::game::Play::Seek && game.seek_phase < 2;
        // clear view: across the whole screen, nothing tall stands between the camera and Bubble
        let clear = game.clear_view && !hiding && game.cam_dist <= crate::game::CLEAR_VIEW_DIST + 0.01;
        let to_pet = sub(pet, cam.eye);
        let view_dir = { let l = len(to_pet).max(1e-4); mul(to_pet, 1.0 / l) };
        let pet_depth = dot(to_pet, view_dir);
        let nest_mesh = mesh_index(Mk::Nest, 0);
        let cave_mesh = mesh_index(Mk::Cave, 0);
        // his home: the nest or the cave (a setting), never both
        for pass in 0..2 {
            for (k, m) in self.meshes.iter().enumerate() {
                if pass == 1 && !m.casts { continue; }
                if (k == nest_mesh && world.cave) || (k == cave_mesh && !world.cave) { continue; }
                let start = self.scratch.len() as u32;
                let pl = if pass == 0 { &main_planes } else { &sh_planes };
                let n_static = self.insts[k].len();
                for (ii, inst) in self.insts[k].iter().chain(dynamic.iter().filter(|d| d.0 == k).map(|d| &d.1)).enumerate() {
                    let p = [inst[0], inst[1], inst[2]]; let rad = m.radius * inst[3];
                    if pass == 0 {
                        let dist = len(sub(p, cam.eye));
                        if m.small && dist > tr.small_dist { continue; }
                        if inst[3] < 0.35 && !m.small && dist > inst[3] * 110.0 { continue; }
                        // small things between the camera and Bubble step aside so he is never hidden
                        // (the berry, the ball and Berry Rush berries are part of the game, so they always show)
                        if !hiding && ii < n_static && k != cave_mesh && rad < 2.0 && dist < seg_len && blocks_view(cam.eye, pet, p, rad) { continue; }
                        if clear && ii < n_static && k != nest_mesh && k != cave_mesh && !m.small && rad >= 0.3 && dot(sub(p, cam.eye), view_dir) < pet_depth - 0.6 { continue; }
                    }
                    if !in_frustum(pl, p, rad) { continue; }
                    if self.scratch.len() >= self.inst_cap { break; }
                    self.scratch.push(*inst);
                }
                let n = self.scratch.len() as u32 - start;
                if pass == 0 { ranges_main[k] = (start, n); } else { ranges_sh[k] = (start, n); }
            }
        }
        if !self.scratch.is_empty() { self.queue.write_buffer(&self.inst_buf, 0, bytemuck::cast_slice(&self.scratch)); }

        // ---- particles and critters
        self.parts.clear();
        for p in &game.particles {
            if self.parts.len() >= self.part_cap { break; }
            let col = p.col;
            self.parts.push([p.p[0], p.p[1], p.p[2], p.size, col[0], col[1], col[2], 1.0, p.kind as f32, p.spin * (p.max - p.life), p.life / p.max.max(1e-3), p.spin]);
        }
        // Berry Rush: a ring on the ground under each berry: it closes in as the berry falls, then shrinks away as
        // the berry's time on the ground runs out
        for b in &game.rush {
            if self.parts.len() >= self.part_cap { break; }
            let col = crate::game::berry_col(b.kind);
            let (size, a) = if b.landed {
                let k = 1.0 - b.ground_t / crate::game::berry_life(b.kind);
                (0.22 + 0.2 * k.max(0.0), 0.9)
            } else {
                let h = sat((b.p[1] - b.ground) / 5.5);
                (0.42 + 0.5 * h, 0.35 + 0.6 * (1.0 - h))
            };
            self.parts.push([b.p[0], b.ground + 0.04, b.p[2], size, col[0], col[1], col[2], a, crate::game::P_RING as f32, 0.0, 0.5, if b.landed { 1.0 } else { 0.0 }]);
        }
        // Butterfly Flutter: bright butterflies + soft target rings on the ground
        for b in &game.flutter {
            if self.parts.len() + 2 >= self.part_cap { break; }
            let size = if b.rare { 0.20 } else { 0.16 };
            self.parts.push([b.p[0], b.p[1], b.p[2], size, b.col[0], b.col[1], b.col[2], 1.0, P_BUTTERFLY as f32, 0.3 * (b.phase * 2.0).sin(), 0.5, b.phase]);
            let ring_s = if b.rare { 0.45 } else { 0.36 };
            self.parts.push([b.p[0], b.ground + 0.04, b.p[2], ring_s, b.col[0], b.col[1], b.col[2], 0.72, P_RING as f32, 0.0, 0.5, 1.0]);
        }
        let day = 1.0 - lt.night;
        for c in &game.critters {
            if self.parts.len() >= self.part_cap { break; }
            let (vis, size) = if c.kind == P_BUTTERFLY { (sstep(0.3, 0.8, day), 0.085) } else { (sstep(0.35, 0.8, lt.night), 0.07) };
            if vis < 0.01 { continue; }
            let spin = if c.kind == P_BUTTERFLY { (c.v[0] * 0.4).clamp(-0.6, 0.6) } else { 0.0 };
            self.parts.push([c.p[0], c.p[1], c.p[2], size, c.col[0], c.col[1], c.col[2], vis, c.kind as f32, spin, 0.5, c.phase]);
        }
        if !self.parts.is_empty() { self.queue.write_buffer(&self.part_buf, 0, bytemuck::cast_slice(&self.parts)); }

        let mut e = self.device.create_command_encoder(&wgpu::CommandEncoderDescriptor { label: None });
        // ---- shadow map
        {
            let mut r = e.begin_render_pass(&wgpu::RenderPassDescriptor { label: Some("shadow"), color_attachments: &[],
                depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment { view: &self.shadow, depth_ops: Some(wgpu::Operations { load: wgpu::LoadOp::Clear(1.0), store: wgpu::StoreOp::Store }), stencil_ops: None }),
                timestamp_writes: None, occlusion_query_set: None, multiview_mask: None });
            r.set_bind_group(0, &self.bg0_shadow, &[]);
            r.set_pipeline(&self.p_terrain_sh);
            r.set_index_buffer(self.terr_ib.slice(..), wgpu::IndexFormat::Uint32);
            r.draw_indexed(0..self.terr_n, 0, 0..1);
            r.set_pipeline(&self.p_props_sh);
            r.set_vertex_buffer(0, self.vb.slice(..)); r.set_vertex_buffer(1, self.inst_buf.slice(..));
            r.set_index_buffer(self.ib.slice(..), wgpu::IndexFormat::Uint32);
            for (k, m) in self.meshes.iter().enumerate() { let (s, n) = ranges_sh[k]; if n > 0 { r.draw_indexed(m.i0..m.i0 + m.n, m.v0, s..s + n); } }
        }
        // ---- the scene
        {
            let tg = &self.targets;
            let (view, resolve) = match &tg.ms { Some(ms) => (ms, Some(&tg.hdr)), None => (&tg.hdr, None) };
            let mut r = e.begin_render_pass(&wgpu::RenderPassDescriptor { label: Some("scene"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment { view, depth_slice: None, resolve_target: resolve,
                    ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::BLACK), store: if resolve.is_some() { wgpu::StoreOp::Discard } else { wgpu::StoreOp::Store } } })],
                depth_stencil_attachment: Some(wgpu::RenderPassDepthStencilAttachment { view: &tg.depth, depth_ops: Some(wgpu::Operations { load: wgpu::LoadOp::Clear(0.0), store: wgpu::StoreOp::Discard }), stencil_ops: None }),
                timestamp_writes: None, occlusion_query_set: None, multiview_mask: None });
            r.set_bind_group(0, &self.bg0, &[]);
            // terrain
            r.set_pipeline(&self.p_terrain);
            r.set_index_buffer(self.terr_ib.slice(..), wgpu::IndexFormat::Uint32);
            r.draw_indexed(0..self.terr_n, 0, 0..1);
            // props
            r.set_pipeline(&self.p_props);
            r.set_vertex_buffer(0, self.vb.slice(..)); r.set_vertex_buffer(1, self.inst_buf.slice(..));
            r.set_index_buffer(self.ib.slice(..), wgpu::IndexFormat::Uint32);
            for (k, m) in self.meshes.iter().enumerate() { let (s, n) = ranges_main[k]; if n > 0 { r.draw_indexed(m.i0..m.i0 + m.n, m.v0, s..s + n); } }
            // grass: fine blades near, tufts further out
            r.set_pipeline(&self.p_grass[0]); r.draw(0..tr.seg * 2 + 1, 0..tr.gn[0] * tr.gn[0]);
            r.set_pipeline(&self.p_grass[1]); r.draw(0..3, 0..tr.gn[1] * tr.gn[1]);
            // Bubble
            r.set_pipeline(&self.p_bubble); r.set_bind_group(1, &self.bg_bubble, &[]); r.draw(0..36, 0..1);
            for (k, p) in game.pals.iter().enumerate() { if p.is_some() { r.set_bind_group(1, &self.pal_bufs[k].1, &[]); r.draw(0..36, 0..1); } }
            // sky behind everything
            r.set_pipeline(&self.p_sky); r.draw(0..3, 0..1);
            // water, then particles
            r.set_pipeline(&self.p_water);
            r.set_vertex_buffer(0, self.water_vb.slice(..)); r.set_index_buffer(self.water_ib.slice(..), wgpu::IndexFormat::Uint32);
            r.draw_indexed(0..self.water_n, 0, 0..1);
            if !self.parts.is_empty() { r.set_pipeline(&self.p_part); r.set_vertex_buffer(0, self.part_buf.slice(..)); r.draw(0..4, 0..self.parts.len() as u32); }
        }
        // ---- bloom and the final image
        let att = |v: &'a wgpu::TextureView| -> Option<wgpu::RenderPassColorAttachment<'a>> { Some(wgpu::RenderPassColorAttachment { view: v, depth_slice: None, resolve_target: None, ops: wgpu::Operations { load: wgpu::LoadOp::Clear(wgpu::Color::BLACK), store: wgpu::StoreOp::Store } }) };
        let tg = &self.targets;
        for (pipe, bg, target) in [(&self.p_bright, &tg.bg_bright, &tg.bloom_a), (&self.p_blur, &tg.bg_blur, &tg.bloom_b), (&self.p_post, &tg.bg_post, out)] {
            let mut r = e.begin_render_pass(&wgpu::RenderPassDescriptor { label: None, color_attachments: &[att(target)], depth_stencil_attachment: None, timestamp_writes: None, occlusion_query_set: None, multiview_mask: None });
            r.set_pipeline(pipe); r.set_bind_group(0, bg, &[]); r.draw(0..3, 0..1);
        }
        self.queue.submit([e.finish()]);
    }

    fn bubble_uniform(&self, g: &Pose) -> BU {
        let (c, q) = (g.c, g.q);
        let qi = [-q[0], -q[1], -q[2], q[3]];
        let sq = g.sq;
        let gs = g.size;
        let base = if g.egg { [0.13 * gs, 0.17 * gs, 0.13 * gs] } else { radii(gs, g.plump) };
        let sxz = 1.0 / sq.max(0.3).sqrt();
        let shape = [base[0] * sxz, base[1] * sq, base[2] * sxz];
        let sleep = g.sleep_k;
        let mut feet = [[0.0f32; 4]; 4];
        let mut hips = [[0.0f32; 4]; 4];
        let fr = 0.058 * gs;
        let mut lo = [-shape[0], -shape[1], -shape[2]];
        let mut hi = [shape[0], shape[1], shape[2]];
        for k in 0..4 {
            let h = hip(k, gs, g.plump);
            let hip = [h[0] * sxz, -shape[1] * 0.6, h[2] * sxz];
            hips[k] = v4(hip, 0.09 * gs);
            if g.egg { feet[k] = v4([0.0; 3], 0.001); hips[k] = v4([0.0; 3], 0.001); continue; }
            let fw = add(g.feet[k], [0.0, 0.042 * gs, 0.0]);
            let mut fl = q_rot(qi, sub(fw, c));
            // asleep, the feet tuck in under the body; in the air they come up with it instead of stretching to the ground
            let tuck = [h[0] * 1.1, -shape[1] * 0.85, h[2] * 1.05];
            fl = lerp3(fl, tuck, sleep);
            let dangle = [h[0] * 1.35, -shape[1] * 0.98, h[2] * 1.3];
            fl = lerp3(fl, dangle, g.air);
            // stubby nubs never stretch: however fast he runs, a foot stays a short step from under its hip
            let rest = [h[0] * 1.15, -shape[1] * 0.97, h[2] * 1.15];
            let mut d = sub(fl, rest);
            let reach = (d[0] * d[0] + d[2] * d[2]).sqrt();
            let lim = 0.13 * gs;
            if reach > lim { d[0] *= lim / reach; d[2] *= lim / reach; }
            d[1] = d[1].clamp(crate::game::FOOT_DOWN, crate::game::FOOT_UP);
            fl = add(rest, d);
            feet[k] = v4(fl, fr);
            for a in 0..3 { lo[a] = lo[a].min(fl[a] - fr * 1.3); hi[a] = hi[a].max(fl[a] + fr * 1.3); }
        }
        let nub_off = q_rot(qi, g.nub);
        let nub = [nub_off[0], 0.0, nub_off[2]];
        // room for the smooth blends to bulge, the jiggle, and the top's lag
        let pad = 0.07 + nub[0].abs().max(nub[2].abs());
        let mut lo = [lo[0] - pad, lo[1] - pad, lo[2] - pad]; let mut hi = [hi[0] + pad, hi[1] + pad, hi[2] + pad];
        // room on top for a hat
        if g.accessory != 0 { hi[1] += 0.26 * gs; }
        // room for ears, a tuft, an antenna and a tail
        hi[1] += 0.2 * gs * g.form[1].max(g.form[2]).max(g.form[0] * 0.5);
        lo[2] -= 0.1 * gs * g.form[3];
        for a in [0usize, 2] { lo[a] -= 0.06 * gs * g.form[0]; hi[a] += 0.06 * gs * g.form[0]; }
        let wd = q_rot(qi, g.wob_dir);
        let c1 = hue_rgb(g.hues[0], 0.5, 0.95);
        let c2 = hue_rgb(g.hues[1], 0.62, 0.78);
        let c3 = hue_rgb(g.hues[2], 0.55, 0.9);
        BU {
            q, c: v4(c, g.t), bmin: v4(lo, g.wob), bmax: v4(hi, g.wob_ph),
            feet, hips, nub: v4(nub, 0.0), shape: [shape[0], shape[1], shape[2], 0.15],
            col1: v4(c1, 0.12 + 0.45 * g.glow), col2: v4(c2, 0.0), col3: v4(c3, 0.0),
            face: [g.blink, g.happy_eyes, sleep, g.mouth_open], face2: [g.smile, g.blush, g.look[0], g.look[1]],
            wob: v4(wd, g.surprise),
            face3: [g.surprise, g.sad, g.eager, g.sour], face4: [g.chew, g.accessory as f32, gs, g.plump],
            form: g.form, form2: [g.pattern[0], g.pattern[1], if g.egg { 1.0 } else { 0.0 }, 0.0],
        }
    }
}

/// a foot's centre in world space (the game plants the sole on the ground)
fn foot_world(game: &Game, k: usize) -> V3 { add(game.feet[k].pos, [0.0, 0.042 * game.size, 0.0]) }

fn make_targets(d: &wgpu::Device, bgl: &wgpu::BindGroupLayout, pubo: &wgpu::Buffer, s: &wgpu::Sampler, msaa: u32, ow: u32, oh: u32, scale: f32) -> Targets {
    let w = ((ow as f32 * scale) as u32).max(16); let h = ((oh as f32 * scale) as u32).max(16);
    let tex = |w: u32, h: u32, format: wgpu::TextureFormat, samples: u32, usage: wgpu::TextureUsages| d.create_texture(&wgpu::TextureDescriptor { label: None, size: wgpu::Extent3d { width: w, height: h, depth_or_array_layers: 1 }, mip_level_count: 1, sample_count: samples, dimension: wgpu::TextureDimension::D2, format, usage, view_formats: &[] }).create_view(&Default::default());
    let ra = wgpu::TextureUsages::RENDER_ATTACHMENT; let tb = wgpu::TextureUsages::TEXTURE_BINDING;
    let ms = if msaa > 1 { Some(tex(w, h, HDR, msaa, ra)) } else { None };
    let hdr = tex(w, h, HDR, 1, ra | tb);
    let depth = tex(w, h, DEPTH, msaa, ra);
    let (bw, bh) = ((w / 4).max(4), (h / 4).max(4));
    let bloom_a = tex(bw, bh, HDR, 1, ra | tb);
    let bloom_b = tex(bw, bh, HDR, 1, ra | tb);
    let bg = |a: &wgpu::TextureView, b: &wgpu::TextureView| d.create_bind_group(&wgpu::BindGroupDescriptor { label: None, layout: bgl, entries: &[
        wgpu::BindGroupEntry { binding: 0, resource: pubo.as_entire_binding() },
        wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(a) },
        wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::TextureView(b) },
        wgpu::BindGroupEntry { binding: 3, resource: wgpu::BindingResource::Sampler(s) },
    ] });
    let bg_bright = bg(&hdr, &bloom_b);
    let bg_blur = bg(&hdr, &bloom_a);
    let bg_post = bg(&hdr, &bloom_b);
    Targets { w, h, ms, hdr, depth, bg_bright, bg_blur, bg_post, bloom_a, bloom_b, bw, bh }
}

// ---------------------------------------------------------------- culling
fn planes(m: &M4) -> [V4; 6] {
    let row = |r: usize| [m[r], m[4 + r], m[8 + r], m[12 + r]];
    let (r0, r1, r2, r3) = (row(0), row(1), row(2), row(3));
    let comb = |a: V4, b: V4, s: f32| { let p = [a[0] + s * b[0], a[1] + s * b[1], a[2] + s * b[2], a[3] + s * b[3]]; let l = len([p[0], p[1], p[2]]).max(1e-6); [p[0] / l, p[1] / l, p[2] / l, p[3] / l] };
    [comb(r3, r0, 1.0), comb(r3, r0, -1.0), comb(r3, r1, 1.0), comb(r3, r1, -1.0), comb(r2, r2, 0.0), comb(r3, r2, -1.0)]
}
/// does a prop at p (radius r, measured from its base) sit on the line from the eye to the pet?
fn blocks_view(eye: V3, pet: V3, p: V3, r: f32) -> bool {
    let c = [p[0], p[1] + r * 0.4, p[2]];
    let d = sub(pet, eye); let l2 = dot(d, d).max(1e-6);
    let t = (dot(sub(c, eye), d) / l2).clamp(0.0, 1.0);
    if t > 0.85 { return false; }
    let q = add(eye, mul(d, t));
    len(sub(c, q)) < r * 0.75 + 0.15
}
fn in_frustum(pl: &[V4; 6], p: V3, r: f32) -> bool {
    pl.iter().all(|q| q[0] * p[0] + q[1] * p[1] + q[2] * p[2] + q[3] > -r)
}

// ---------------------------------------------------------------- light
pub struct Light { pub key: V3, pub key_int: f32, pub key_col: V3, pub sun: V3, pub sun_vis: f32, pub moon: V3, pub moon_light: f32, pub zen: V3, pub hor: V3, pub bounce: V3, pub night: f32, pub exposure: f32 }

/// the sun rises around 6:30 and sets around 19:30; the moon runs opposite
pub fn light_at(hour: f32) -> Light {
    let h = ((hour % 24.0) + 24.0) % 24.0;
    let day_frac = (h - 6.5) / 13.0; // 0 at sunrise, 1 at sunset
    let el = (day_frac * PI).sin() * 1.05 - 0.06; // peak about 57 degrees
    let az = 0.4 + day_frac * PI;
    let el = if !(0.0..=1.0).contains(&day_frac) { -0.35 - 0.3 * ((h - 19.5).rem_euclid(24.0) / 11.0 * PI).sin() } else { el };
    let sun = norm([az.cos() * el.cos(), el.sin(), az.sin() * el.cos()]);
    let se = sun[1];
    let mfrac = ((h - 19.0).rem_euclid(24.0)) / 12.0;
    let mel = (mfrac.min(1.0) * PI).sin() * 0.95 + 0.04;
    let maz = 0.9 + mfrac * PI;
    let moon = norm([maz.cos() * mel.cos(), mel.sin(), maz.sin() * mel.cos()]);
    let day = sstep(-0.1, 0.3, se);
    let golden = sstep(-0.14, 0.0, se) * sstep(0.32, 0.04, se);
    let night = 1.0 - sstep(-0.22, 0.02, se);
    let mixv = |a: V3, b: V3, t: f32| lerp3(a, b, t);
    let zen = mixv(mixv([0.006, 0.01, 0.028], [0.13, 0.3, 0.72], day), [0.17, 0.2, 0.45], golden * 0.55);
    let hor = mixv(mixv([0.018, 0.028, 0.06], [0.52, 0.68, 0.88], day), [1.0, 0.5, 0.26], golden);
    let sun_col = mixv([1.0, 0.95, 0.86], [1.0, 0.56, 0.26], golden);
    let sun_int = 3.3 * sstep(-0.04, 0.14, se);
    let moon_int = 0.32 * sstep(-0.04, -0.22, se) * sstep(-0.05, 0.15, moon[1]);
    let (key, key_int, key_col) = if se > -0.04 { (sun, sun_int, sun_col) } else { (moon, moon_int, [0.55, 0.65, 1.0]) };
    let bounce = mixv([0.006, 0.008, 0.014], [0.11, 0.13, 0.06], day);
    Light { key, key_int, key_col, sun, sun_vis: sstep(-0.06, 0.02, se), moon, moon_light: 1.0, zen, hor, bounce, night, exposure: mix(1.0, 2.8, night) }
}

// ---------------------------------------------------------------- water mesh
fn water_mesh(w: &World) -> (Vec<[f32; 4]>, Vec<u32>) {
    let mut v: Vec<[f32; 4]> = vec![]; let mut idx: Vec<u32> = vec![];
    let seg = 160usize;
    let mut radii = vec![0.0f32];
    let mut r: f32 = 0.0;
    while r < 3000.0 { r += if r < 30.0 { 3.0 } else if r < 90.0 { 1.2 } else { r * 0.12 }; radii.push(r.min(3000.0)); }
    for (k, &rr) in radii.iter().enumerate() {
        if k == 0 { v.push([0.0, crate::world::SEA, 0.0, 0.0]); continue; }
        for s in 0..seg { let a = s as f32 / seg as f32 * TAU; v.push([a.cos() * rr, crate::world::SEA, a.sin() * rr, 0.0]); }
    }
    for s in 0..seg { idx.extend_from_slice(&[0, 1 + ((s + 1) % seg) as u32, 1 + s as u32]); }
    for k in 1..radii.len() - 1 {
        let a0 = 1 + (k - 1) * seg; let b0 = 1 + k * seg;
        for s in 0..seg { let s1 = (s + 1) % seg; idx.extend_from_slice(&[(a0 + s) as u32, (a0 + s1) as u32, (b0 + s) as u32, (a0 + s1) as u32, (b0 + s1) as u32, (b0 + s) as u32]); }
    }
    // pond disc
    let base = v.len() as u32;
    let (pc, pr, pl) = (w.pond_c, w.pond_r * 1.7, w.pond_level);
    let (rings, ps) = (14usize, 64usize);
    v.push([pc[0], pl, pc[1], 1.0]);
    for k in 1..=rings { let rr = pr * k as f32 / rings as f32; for s in 0..ps { let a = s as f32 / ps as f32 * TAU; v.push([pc[0] + a.cos() * rr, pl, pc[1] + a.sin() * rr, 1.0]); } }
    for s in 0..ps { idx.extend_from_slice(&[base, base + 1 + ((s + 1) % ps) as u32, base + 1 + s as u32]); }
    for k in 1..rings {
        let a0 = base as usize + 1 + (k - 1) * ps; let b0 = base as usize + 1 + k * ps;
        for s in 0..ps { let s1 = (s + 1) % ps; idx.extend_from_slice(&[(a0 + s) as u32, (a0 + s1) as u32, (b0 + s) as u32, (a0 + s1) as u32, (b0 + s1) as u32, (b0 + s) as u32]); }
    }
    let _ = HALF;
    (v, idx)
}

// ---------------------------------------------------------------- noise texture
fn tnoise(x: f32, y: f32, period: u32, seed: u32) -> f32 {
    let p = period as i32;
    let (ix, iy) = (x.floor() as i32, y.floor() as i32);
    let (fx, fy) = (x - ix as f32, y - iy as f32);
    let h = |i: i32, j: i32| hash2(i.rem_euclid(p), j.rem_euclid(p), seed);
    let (ux, uy) = (fx * fx * (3.0 - 2.0 * fx), fy * fy * (3.0 - 2.0 * fy));
    mix(mix(h(ix, iy), h(ix + 1, iy), ux), mix(h(ix, iy + 1), h(ix + 1, iy + 1), ux), uy)
}
fn tfbm(u: f32, v: f32, base: u32, oct: u32, seed: u32) -> f32 {
    let (mut s, mut a, mut n, mut p) = (0.0, 0.5, 0.0, base);
    for o in 0..oct { s += a * tnoise(u * p as f32, v * p as f32, p, seed + o * 101); n += a; a *= 0.5; p *= 2; }
    s / n
}
/// 256 x 256 tileable noise with all mip levels: r low, g mid, b high frequency fbm, a white
fn noise_texture() -> Vec<Vec<u8>> {
    let n = 256usize;
    let mut ch = vec![vec![0.0f32; n * n]; 3];
    for j in 0..n { for i in 0..n {
        let (u, v) = (i as f32 / n as f32, j as f32 / n as f32);
        ch[0][j * n + i] = tfbm(u, v, 4, 5, 11);
        ch[1][j * n + i] = tfbm(u, v, 16, 4, 23);
        ch[2][j * n + i] = tfbm(u, v, 64, 3, 37);
    } }
    // spread each channel to a useful range around 0.5
    for c in ch.iter_mut() {
        let mean = c.iter().sum::<f32>() / c.len() as f32;
        let var = c.iter().map(|x| (x - mean) * (x - mean)).sum::<f32>() / c.len() as f32;
        let sd = var.sqrt().max(1e-4);
        for x in c.iter_mut() { *x = sat(0.5 + (*x - mean) / sd * 0.17); }
    }
    let mut lvl0 = vec![0u8; n * n * 4];
    for k in 0..n * n {
        lvl0[k * 4] = (ch[0][k] * 255.0) as u8; lvl0[k * 4 + 1] = (ch[1][k] * 255.0) as u8; lvl0[k * 4 + 2] = (ch[2][k] * 255.0) as u8;
        lvl0[k * 4 + 3] = (hash2((k % n) as i32, (k / n) as i32, 77) * 255.0) as u8;
    }
    let mut levels = vec![lvl0];
    let mut s = n;
    while s > 1 {
        let prev = levels.last().unwrap(); let ns = s / 2;
        let mut out = vec![0u8; ns * ns * 4];
        for j in 0..ns { for i in 0..ns { for c in 0..4 {
            let at = |x: usize, y: usize| prev[(y * s + x) * 4 + c] as u32;
            out[(j * ns + i) * 4 + c] = ((at(i * 2, j * 2) + at(i * 2 + 1, j * 2) + at(i * 2, j * 2 + 1) + at(i * 2 + 1, j * 2 + 1) + 2) / 4) as u8;
        } } }
        levels.push(out); s = ns;
    }
    levels
}
