//! Headless RTX 3080 Multi-Scale Benchmark Harness (7.7K ORRÆNIX · 1M · 10M · 50M Nodes & Edges).

use crate::archive::GraphArchiveV2;
use crate::camera::CameraV2;
use crate::generator::{generate_synthetic_archive, import_live_orraenix_archive};
use crate::picker::ray_pick_node;
use crate::renderer::{request_headless_device, GraphRendererV2};
use anyhow::Result;
use glam::Vec3;
use serde::Serialize;
use std::path::Path;
use std::time::Instant;

#[derive(Clone, Debug, Serialize)]
pub struct ScaleBenchResult {
    pub name: String,
    pub archive_path: String,
    pub node_count: u64,
    pub edge_count: u64,
    pub brick_count: u32,
    pub file_size_mib: f64,
    pub bytes_per_node_and_edge: f64,
    pub build_or_import_s: f64,
    pub mmap_open_ms: f64,
    pub gpu_vram_mib: f64,
    // Macro view (whole universe fitted in 1920x1080)
    pub macro_gpu_p50_ms: f64,
    pub macro_gpu_p95_ms: f64,
    pub macro_fps_p50: f64,
    pub macro_visible_splats: u32,
    pub macro_micro_bricks: u32,
    pub macro_culled_bricks: u32,
    // Zoomed-in micro view (inside a dense cluster)
    pub micro_stream_warmup_ms: f64,
    pub micro_gpu_p50_ms: f64,
    pub micro_gpu_p95_ms: f64,
    pub micro_fps_p50: f64,
    pub micro_visible_splats: u32,
    pub micro_micro_bricks: u32,
    pub micro_culled_bricks: u32,
    pub micro_drawn_node_slots: u32,
    pub micro_drawn_edge_slots: u32,
    // Silent spatial brick-tree ray picker (0 GPU pick passes!)
    pub pick_p50_us: f64,
    pub pick_p95_us: f64,
    pub pick_hit_rate_pct: f64,
}

#[derive(Clone, Debug, Serialize)]
pub struct FullBenchReport {
    pub adapter_name: String,
    pub adapter_backend: String,
    pub resolution: [u32; 2],
    pub max_resident_bricks: usize,
    pub scales: Vec<ScaleBenchResult>,
}

fn percentile(sorted: &[f64], p: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = ((sorted.len() - 1) as f64 * p).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn bench_one_archive(
    name: &str,
    path: &Path,
    build_s: f64,
    max_resident_bricks: usize,
    width: u32,
    height: u32,
) -> Result<ScaleBenchResult> {
    let t_open = Instant::now();
    let archive = GraphArchiveV2::open(path)?;
    let mmap_open_ms = t_open.elapsed().as_secs_f64() * 1000.0;

    let (device, queue, info) = request_headless_device()?;
    let format = wgpu::TextureFormat::Bgra8UnormSrgb;
    let color_tex = device.create_texture(&wgpu::TextureDescriptor {
        label: Some("v2 headless color target"),
        size: wgpu::Extent3d {
            width,
            height,
            depth_or_array_layers: 1,
        },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
        view_formats: &[],
    });
    let target_view = color_tex.create_view(&wgpu::TextureViewDescriptor::default());

    let mut renderer = GraphRendererV2::new(
        device,
        queue,
        &info,
        format,
        width,
        height,
        &archive,
        max_resident_bricks,
    )?;

    // 1. Macro View (whole universe fitted in frame)
    let mut cam_macro = CameraV2::default();
    cam_macro.fit_bounds(archive.header.world_min, archive.header.world_max);
    // Warm up resident bricks for macro view (up to 512 uploads)
    for _ in 0..4 {
        let s = renderer.render_to_view(&target_view, &archive, &cam_macro, [0.0; 4], 256, true)?;
        if s.stream.pending_stream_bricks == 0 {
            break;
        }
    }
    let mut macro_times = Vec::with_capacity(25);
    let mut macro_counters = Default::default();
    for _ in 0..25 {
        let s = renderer.render_to_view(&target_view, &archive, &cam_macro, [0.0; 4], 32, true)?;
        macro_times.push(s.gpu_submit_wait_ms);
        macro_counters = s.counters;
    }
    macro_times.sort_by(f64::total_cmp);

    // 2. Micro Zoomed-In View (aim straight at brick 0 centroid, close enough to trigger micro SDF bricks!)
    let mut cam_micro = cam_macro;
    let focus_brick = &archive.bricks()[0];
    cam_micro.target = Vec3::from_array(focus_brick.centroid);
    cam_micro.distance = (focus_brick.proxy_radius * 3.8).max(8.0);

    let t_warm = Instant::now();
    for _ in 0..8 {
        let s = renderer.render_to_view(&target_view, &archive, &cam_micro, [0.0; 4], 128, true)?;
        if s.stream.pending_stream_bricks == 0 {
            break;
        }
    }
    let micro_stream_warmup_ms = t_warm.elapsed().as_secs_f64() * 1000.0;

    let mut micro_times = Vec::with_capacity(25);
    let mut micro_counters = Default::default();
    for i in 0..25 {
        // Subtle orbit per frame so GPU executes real changing camera matrices!
        cam_micro.yaw += 0.015 * if i % 2 == 0 { 1.0 } else { -0.5 };
        let s = renderer.render_to_view(&target_view, &archive, &cam_micro, [0.0; 4], 32, true)?;
        micro_times.push(s.gpu_submit_wait_ms);
        micro_counters = s.counters;
    }
    micro_times.sort_by(f64::total_cmp);

    // 3. Silent Spatial Brick-Tree Ray-Pick Benchmark (200 rays across micro viewport)
    let mut pick_us = Vec::with_capacity(200);
    let mut hits = 0usize;
    for i in 0..200 {
        let gx = (i % 20) as f32 / 19.0;
        let gy = (i / 20) as f32 / 9.0;
        let px = width as f32 * (0.25 + 0.50 * gx);
        let py = height as f32 * (0.25 + 0.50 * gy);
        let t0 = Instant::now();
        let hit = ray_pick_node(&archive, &cam_micro, px, py, width, height, 10.0);
        pick_us.push(t0.elapsed().as_secs_f64() * 1_000_000.0);
        if hit.is_some() {
            hits += 1;
        }
    }
    pick_us.sort_by(f64::total_cmp);

    let total_edges = archive.header.intra_edge_count + archive.header.cross_edge_count;
    let total_prims = (archive.header.node_count + total_edges).max(1) as f64;
    let macro_p50 = percentile(&macro_times, 0.50);
    let micro_p50 = percentile(&micro_times, 0.50);

    Ok(ScaleBenchResult {
        name: name.to_string(),
        archive_path: path.display().to_string(),
        node_count: archive.header.node_count,
        edge_count: total_edges,
        brick_count: archive.header.brick_count,
        file_size_mib: archive.file_size_bytes() as f64 / (1024.0 * 1024.0),
        bytes_per_node_and_edge: archive.file_size_bytes() as f64 / total_prims,
        build_or_import_s: build_s,
        mmap_open_ms,
        gpu_vram_mib: renderer.total_vram_bytes() as f64 / (1024.0 * 1024.0),
        macro_gpu_p50_ms: macro_p50,
        macro_gpu_p95_ms: percentile(&macro_times, 0.95),
        macro_fps_p50: if macro_p50 > 0.0 { 1000.0 / macro_p50 } else { 0.0 },
        macro_visible_splats: macro_counters.macro_instance_count,
        macro_micro_bricks: macro_counters.micro_brick_count,
        macro_culled_bricks: macro_counters.culled_bricks,
        micro_stream_warmup_ms,
        micro_gpu_p50_ms: micro_p50,
        micro_gpu_p95_ms: percentile(&micro_times, 0.95),
        micro_fps_p50: if micro_p50 > 0.0 { 1000.0 / micro_p50 } else { 0.0 },
        micro_visible_splats: micro_counters.macro_instance_count,
        micro_micro_bricks: micro_counters.micro_brick_count,
        micro_culled_bricks: micro_counters.culled_bricks,
        micro_drawn_node_slots: micro_counters.micro_node_instance_count,
        micro_drawn_edge_slots: micro_counters.micro_edge_instance_count,
        pick_p50_us: percentile(&pick_us, 0.50),
        pick_p95_us: percentile(&pick_us, 0.95),
        pick_hit_rate_pct: (hits as f64 / 200.0) * 100.0,
    })
}

pub fn run_full_benchmark_suite(lab_dir: &Path, max_resident_bricks: usize) -> Result<FullBenchReport> {
    std::fs::create_dir_all(lab_dir)?;
    let (_, _, info) = request_headless_device()?;
    let (width, height) = (1920, 1080);
    let mut scales = Vec::new();

    // 1. Live ORRÆNIX Research Graph (if workspace exe & config exist)
    let orr_exe = Path::new(r"D:\orraenix-workbench-r02\orraenix-workspace.exe");
    let orr_cfg = Path::new(r"D:\orraenix-workbench-r02\website-agent.json");
    let orr_out = lab_dir.join("orraenix-live.phxg2");
    if orr_exe.exists() && orr_cfg.exists() {
        eprintln!("[1/4] Importing live ORRÆNIX Research Graph -> {}", orr_out.display());
        let (_, build_s) = import_live_orraenix_archive(orr_exe, orr_cfg, &orr_out)?;
        let res = bench_one_archive("ORRÆNIX Live", &orr_out, build_s, max_resident_bricks, width, height)?;
        eprintln!(
            "  DONE ORRÆNIX Live: {}N / {}E | macro={:.2}ms ({:.0} FPS) | micro={:.2}ms ({:.0} FPS) | pick={:.1}us",
            res.node_count, res.edge_count, res.macro_gpu_p50_ms, res.macro_fps_p50, res.micro_gpu_p50_ms, res.micro_fps_p50, res.pick_p50_us
        );
        scales.push(res);
    }

    // 2. Synthetic 1M, 10M, 50M Scale Ladder
    let ladder: [(&str, &str, u64, u64); 3] = [
        ("1M Scale", "synth-1m.phxg2", 1_000_000, 1_000_000),
        ("10M Scale", "synth-10m.phxg2", 10_000_000, 10_000_000),
        ("50M Scale", "synth-50m.phxg2", 50_000_000, 50_000_000),
    ];

    for (idx, (label, filename, n, e)) in ladder.iter().enumerate() {
        let out_path = lab_dir.join(filename);
        let build_s = if out_path.exists() {
            eprintln!("[{}/4] Reusing cached {label} archive: {}", idx + 2, out_path.display());
            0.0
        } else {
            eprintln!("[{}/4] Streaming {label} ({n} nodes, {e} edges) -> {}", idx + 2, out_path.display());
            let (_, s) = generate_synthetic_archive(&out_path, *n, *e)?;
            eprintln!("  Built {label} in {s:.2} s");
            s
        };
        let res = bench_one_archive(label, &out_path, build_s, max_resident_bricks, width, height)?;
        eprintln!(
            "  DONE {label}: {}N / {}E ({:.1} MiB disk, {:.1} MiB VRAM) | macro={:.2}ms ({:.0} FPS) | micro={:.2}ms ({:.0} FPS) | pick={:.1}us",
            res.node_count, res.edge_count, res.file_size_mib, res.gpu_vram_mib, res.macro_gpu_p50_ms, res.macro_fps_p50, res.micro_gpu_p50_ms, res.micro_fps_p50, res.pick_p50_us
        );
        scales.push(res);
    }

    let report = FullBenchReport {
        adapter_name: info.name,
        adapter_backend: format!("{:?}", info.backend),
        resolution: [width, height],
        max_resident_bricks,
        scales,
    };

    let json_path = lab_dir.join("benchmark-rtx3080-v2.json");
    std::fs::write(&json_path, serde_json::to_string_pretty(&report)?)?;
    eprintln!("Saved benchmark receipt -> {}", json_path.display());
    Ok(report)
}
