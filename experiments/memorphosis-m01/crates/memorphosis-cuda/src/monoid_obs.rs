use std::ffi::c_void;
use std::process::Command;
use std::sync::Arc;

use anyhow::Result;
use serde::{Deserialize, Serialize};

use crate::driver::{DeviceProperties, KernelResourceInfo};
use crate::{CudaContext, DevMem};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TilingCellMeasurement {
    pub arm: String,          // A0, A1_r1, A2_r2, A3_r3, A4_r6, A6_mrow
    pub context_len: usize,   // L
    pub tile_c: usize,        // C (0 for A0)
    pub r_group: usize,       // 1, 2, 3, 6
    pub n_rows: usize,        // b (1 for single-row decode, 2/4 for A6)
    pub partitions: usize,    // P = ceil(L / C)
    pub ctas_stage_a: usize,  // N_CTA = (24 / r) * P
    pub sm_coverage_pct: f64, // min(100, 100 * ctas / sm_count)
    pub partial_scratch_bytes: usize,
    pub logical_kv_bytes_per_layer: usize,
    pub unique_kv_bytes_per_layer: usize,
    pub stage_a_p50_us: f64,
    pub stage_a_p95_us: f64,
    pub stage_b_p50_us: f64,
    pub stage_b_p95_us: f64,
    pub combined_p50_us: f64,
    pub combined_p95_us: f64,
    pub eff_unique_kv_bw_gb_s: f64,
    pub replicates: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GpuTrafficAudit {
    pub device: DeviceProperties,
    pub live_nvidia_smi_snapshot: String,
    pub kernel_resources: Vec<KernelResourceInfo>,
    pub profiler_capabilities: Vec<(String, String)>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct MonoidObservatoryReport {
    pub traffic_audit: GpuTrafficAudit,
    pub cells: Vec<TilingCellMeasurement>,
}

fn p50_p95(vals: &[f64]) -> (f64, f64) {
    let mut s = vals.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len();
    (s[n / 2], s[(((n as f64) * 0.95) as usize).min(n.saturating_sub(1))])
}

fn query_nvidia_smi() -> String {
    let out = Command::new("nvidia-smi")
        .args([
            "--query-gpu=name,clocks.sm,clocks.mem,temperature.gpu,power.draw,utilization.gpu,utilization.memory,memory.used,memory.free",
            "--format=csv,noheader",
        ])
        .output();
    match out {
        Ok(o) if o.status.success() => String::from_utf8_lossy(&o.stdout).trim().to_owned(),
        _ => "unavailable".into(),
    }
}

fn probe_cupti_pmu_status() -> Vec<(String, String)> {
    let mut out = Vec::new();
    let cupti_path =
        r"C:\Users\shuga\AppData\Local\Programs\Python\Python313\Lib\site-packages\torch\lib\cupti64_2025.1.1.dll";
    let has_cupti = std::path::Path::new(cupti_path).exists();
    out.push((
        "cupti64_2025.1.1.dll".into(),
        if has_cupti { "present_loaded_ver_26".into() } else { "unavailable".into() },
    ));
    out.push((
        "cuFuncGetAttribute_and_cuOccupancyMaxActiveBlocks".into(),
        "available_live_driver_api".into(),
    ));
    out.push((
        "nvidia_smi_clocks_temp_power_vram".into(),
        "available_live_nvml_cli".into(),
    ));
    // Check if ncu.exe / nsys.exe CLI exists for hardware DRAM PMU counters
    let has_ncu = Command::new("where.exe").arg("ncu").output().map(|o| o.status.success()).unwrap_or(false);
    out.push((
        "nsight_compute_dram_l2_pmu_counters".into(),
        if has_ncu {
            "ncu_available".into()
        } else {
            "unavailable (ncu.exe / hardware PMU counters not installed; theoretical occupancy & logical/unique payload reported separately)".into()
        },
    ));
    out
}

pub fn run_monoid_tiling_observatory(replicates: usize) -> Result<MonoidObservatoryReport> {
    let ctx = CudaContext::new()?;
    let dev = ctx.api.device_properties()?;
    let reps = replicates.max(30);

    let kernel_resources = vec![
        ctx.module.kernel_resources("gqa_flash_decode_dyn_fp16_f32", 256, 0, &dev)?,
        ctx.module.kernel_resources("monoid_attn_stage_a_r1_fp16", 32, 0, &dev)?,
        ctx.module.kernel_resources("monoid_attn_stage_a_grouped_fp16", 64, 0, &dev)?,
        ctx.module.kernel_resources("monoid_attn_stage_a_grouped_fp16", 96, 0, &dev)?,
        ctx.module.kernel_resources("monoid_attn_stage_a_grouped_fp16", 192, 0, &dev)?,
        ctx.module.kernel_resources("monoid_attn_stage_a_multirow_fp16", 96, 0, &dev)?,
        ctx.module.kernel_resources("monoid_attn_stage_a_multirow_fp16", 192, 0, &dev)?,
        ctx.module.kernel_resources("monoid_attn_stage_b_merge_gate_fp16", 256, 0, &dev)?,
    ];

    let traffic_audit = GpuTrafficAudit {
        device: dev.clone(),
        live_nvidia_smi_snapshot: query_nvidia_smi(),
        kernel_resources,
        profiler_capabilities: probe_cupti_pmu_status(),
    };

    // Allocate single-layer FP16 KV buffer up to L_max = 8192 (8192 * 2048 * 2 = 33.5 MB)
    let max_l = 8192usize;
    let max_rows = 4usize;
    let p_stride = max_l.div_ceil(64); // 128 max partitions

    let d_q = DevMem::alloc(Arc::clone(&ctx.api), max_rows * 24 * 256 * 4)?;
    let d_gate = DevMem::alloc(Arc::clone(&ctx.api), max_rows * 24 * 256 * 4)?;
    let d_k = DevMem::alloc(Arc::clone(&ctx.api), max_l * 4 * 256 * 2)?;
    let d_v = DevMem::alloc(Arc::clone(&ctx.api), max_l * 4 * 256 * 2)?;
    let d_out = DevMem::alloc(Arc::clone(&ctx.api), max_rows * 24 * 256 * 4)?;
    let d_pm = DevMem::alloc(Arc::clone(&ctx.api), max_rows * 24 * p_stride * 4)?;
    let d_pl = DevMem::alloc(Arc::clone(&ctx.api), max_rows * 24 * p_stride * 4)?;
    let d_pu = DevMem::alloc(Arc::clone(&ctx.api), max_rows * 24 * p_stride * 256 * 4)?;
    let d_tend = DevMem::alloc(Arc::clone(&ctx.api), 4)?;

    let f_m00 = ctx.fn_ptr("gqa_flash_decode_dyn_fp16_f32")?;
    let f_r1 = ctx.fn_ptr("monoid_attn_stage_a_r1_fp16")?;
    let f_grp = ctx.fn_ptr("monoid_attn_stage_a_grouped_fp16")?;
    let f_mrow = ctx.fn_ptr("monoid_attn_stage_a_multirow_fp16")?;
    let f_sb = ctx.fn_ptr("monoid_attn_stage_b_merge_gate_fp16")?;

    let mut cells = Vec::new();
    let lengths = [64usize, 128, 256, 512, 1024, 2048, 3584, 4096, 8192];
    let tiles = [64usize, 128, 256, 512, 1024];

    for &l_ctx in &lengths {
        let te_i = l_ctx as i32;
        d_tend.copy_h2d(&te_i.to_le_bytes())?;

        // Arm A0: frozen M00 24-CTA baseline
        let mut a0_us = Vec::with_capacity(reps);
        for _ in 0..3 {
            let _ = ctx.timed_ms(|| {
                let mut pq = d_q.ptr;
                let mut pg = d_gate.ptr;
                let mut pk = d_k.ptr;
                let mut pv = d_v.ptr;
                let mut po = d_out.ptr;
                let mut pte = d_tend.ptr;
                let mut ts = 0i32;
                let mut sc = 1.0f32 / 16.0f32;
                let mut args: [*mut c_void; 8] = [
                    (&mut pq as *mut *mut c_void) as *mut c_void,
                    (&mut pg as *mut *mut c_void) as *mut c_void,
                    (&mut pk as *mut *mut c_void) as *mut c_void,
                    (&mut pv as *mut *mut c_void) as *mut c_void,
                    (&mut po as *mut *mut c_void) as *mut c_void,
                    (&mut pte as *mut *mut c_void) as *mut c_void,
                    (&mut ts as *mut i32) as *mut c_void,
                    (&mut sc as *mut f32) as *mut c_void,
                ];
                unsafe { ctx.module.launch(f_m00, (24, 1, 1), (256, 1, 1), 0, ctx.stream.raw, &mut args) }
            })?;
        }
        for _ in 0..reps {
            let ms = ctx.timed_ms(|| {
                let mut pq = d_q.ptr;
                let mut pg = d_gate.ptr;
                let mut pk = d_k.ptr;
                let mut pv = d_v.ptr;
                let mut po = d_out.ptr;
                let mut pte = d_tend.ptr;
                let mut ts = 0i32;
                let mut sc = 1.0f32 / 16.0f32;
                let mut args: [*mut c_void; 8] = [
                    (&mut pq as *mut *mut c_void) as *mut c_void,
                    (&mut pg as *mut *mut c_void) as *mut c_void,
                    (&mut pk as *mut *mut c_void) as *mut c_void,
                    (&mut pv as *mut *mut c_void) as *mut c_void,
                    (&mut po as *mut *mut c_void) as *mut c_void,
                    (&mut pte as *mut *mut c_void) as *mut c_void,
                    (&mut ts as *mut i32) as *mut c_void,
                    (&mut sc as *mut f32) as *mut c_void,
                ];
                unsafe { ctx.module.launch(f_m00, (24, 1, 1), (256, 1, 1), 0, ctx.stream.raw, &mut args) }
            })?;
            a0_us.push(ms * 1000.0);
        }
        let (a0_p50, a0_p95) = p50_p95(&a0_us);
        let uniq = 4096 * l_ctx;
        cells.push(TilingCellMeasurement {
            arm: "A0_m00_24cta".into(),
            context_len: l_ctx,
            tile_c: 0,
            r_group: 1,
            n_rows: 1,
            partitions: 1,
            ctas_stage_a: 24,
            sm_coverage_pct: (24.0 / dev.sm_count as f64) * 100.0,
            partial_scratch_bytes: 0,
            logical_kv_bytes_per_layer: uniq * 6,
            unique_kv_bytes_per_layer: uniq,
            stage_a_p50_us: a0_p50,
            stage_a_p95_us: a0_p95,
            stage_b_p50_us: 0.0,
            stage_b_p95_us: 0.0,
            combined_p50_us: a0_p50,
            combined_p95_us: a0_p95,
            eff_unique_kv_bw_gb_s: (uniq as f64) / (a0_p50 * 1e3),
            replicates: reps,
        });

        // Arms A1..A4: (r in {1, 2, 3, 6}) x (C in {64, 128, 256, 512, 1024})
        for &tile_c in &tiles {
            if tile_c > l_ctx && tile_c > 64 && l_ctx < 512 {
                // Skip overly coarse tile where P=1 already covered by C=64..l_ctx
                continue;
            }
            let p_cnt = l_ctx.div_ceil(tile_c);
            for &(arm_name, r_grp) in &[("A1_r1", 1usize), ("A2_r2", 2), ("A3_r3", 3), ("A4_r6", 6)] {
                let mut sa_us = Vec::with_capacity(reps);
                let mut sb_us = Vec::with_capacity(reps);
                let mut comb_us = Vec::with_capacity(reps);

                for rep in 0..(reps + 2) {
                    let ms_a = ctx.timed_ms(|| {
                        let mut pq = d_q.ptr;
                        let mut pk = d_k.ptr;
                        let mut pv = d_v.ptr;
                        let mut ppm = d_pm.ptr;
                        let mut ppl = d_pl.ptr;
                        let mut ppu = d_pu.ptr;
                        let mut pte = d_tend.ptr;
                        let mut te_sc = l_ctx as i32;
                        let mut tc = tile_c as i32;
                        let mut ps = p_cnt as i32;
                        let mut sc = 1.0f32 / 16.0f32;
                        let mut rg = r_grp as i32;
                        if r_grp == 1 {
                            let mut args: [*mut c_void; 11] = [
                                (&mut pq as *mut *mut c_void) as *mut c_void,
                                (&mut pk as *mut *mut c_void) as *mut c_void,
                                (&mut pv as *mut *mut c_void) as *mut c_void,
                                (&mut ppm as *mut *mut c_void) as *mut c_void,
                                (&mut ppl as *mut *mut c_void) as *mut c_void,
                                (&mut ppu as *mut *mut c_void) as *mut c_void,
                                (&mut pte as *mut *mut c_void) as *mut c_void,
                                (&mut te_sc as *mut i32) as *mut c_void,
                                (&mut tc as *mut i32) as *mut c_void,
                                (&mut ps as *mut i32) as *mut c_void,
                                (&mut sc as *mut f32) as *mut c_void,
                            ];
                            unsafe { ctx.module.launch(f_r1, (4, p_cnt as u32, 6), (32, 1, 1), 0, ctx.stream.raw, &mut args) }
                        } else {
                            let mut args: [*mut c_void; 12] = [
                                (&mut pq as *mut *mut c_void) as *mut c_void,
                                (&mut pk as *mut *mut c_void) as *mut c_void,
                                (&mut pv as *mut *mut c_void) as *mut c_void,
                                (&mut ppm as *mut *mut c_void) as *mut c_void,
                                (&mut ppl as *mut *mut c_void) as *mut c_void,
                                (&mut ppu as *mut *mut c_void) as *mut c_void,
                                (&mut pte as *mut *mut c_void) as *mut c_void,
                                (&mut te_sc as *mut i32) as *mut c_void,
                                (&mut tc as *mut i32) as *mut c_void,
                                (&mut ps as *mut i32) as *mut c_void,
                                (&mut rg as *mut i32) as *mut c_void,
                                (&mut sc as *mut f32) as *mut c_void,
                            ];
                            unsafe {
                                ctx.module.launch(
                                    f_grp,
                                    (4, p_cnt as u32, (6 / r_grp) as u32),
                                    ((32 * r_grp) as u32, 1, 1),
                                    0,
                                    ctx.stream.raw,
                                    &mut args,
                                )
                            }
                        }
                    })?;

                    let ms_b = ctx.timed_ms(|| {
                        let mut ppm = d_pm.ptr;
                        let mut ppl = d_pl.ptr;
                        let mut ppu = d_pu.ptr;
                        let mut pg = d_gate.ptr;
                        let mut po = d_out.ptr;
                        let mut pte = d_tend.ptr;
                        let mut te_sc = l_ctx as i32;
                        let mut tc = tile_c as i32;
                        let mut ps = p_cnt as i32;
                        let mut args: [*mut c_void; 9] = [
                            (&mut ppm as *mut *mut c_void) as *mut c_void,
                            (&mut ppl as *mut *mut c_void) as *mut c_void,
                            (&mut ppu as *mut *mut c_void) as *mut c_void,
                            (&mut pg as *mut *mut c_void) as *mut c_void,
                            (&mut po as *mut *mut c_void) as *mut c_void,
                            (&mut pte as *mut *mut c_void) as *mut c_void,
                            (&mut te_sc as *mut i32) as *mut c_void,
                            (&mut tc as *mut i32) as *mut c_void,
                            (&mut ps as *mut i32) as *mut c_void,
                        ];
                        unsafe { ctx.module.launch(f_sb, (24, 1, 1), (256, 1, 1), 0, ctx.stream.raw, &mut args) }
                    })?;

                    let ms_c = ctx.timed_ms(|| {
                        let mut pq = d_q.ptr;
                        let mut pk = d_k.ptr;
                        let mut pv = d_v.ptr;
                        let mut ppm = d_pm.ptr;
                        let mut ppl = d_pl.ptr;
                        let mut ppu = d_pu.ptr;
                        let mut pte = d_tend.ptr;
                        let mut te_sc = l_ctx as i32;
                        let mut tc = tile_c as i32;
                        let mut ps = p_cnt as i32;
                        let mut sc = 1.0f32 / 16.0f32;
                        let mut rg = r_grp as i32;
                        if r_grp == 1 {
                            let mut args: [*mut c_void; 11] = [
                                (&mut pq as *mut *mut c_void) as *mut c_void,
                                (&mut pk as *mut *mut c_void) as *mut c_void,
                                (&mut pv as *mut *mut c_void) as *mut c_void,
                                (&mut ppm as *mut *mut c_void) as *mut c_void,
                                (&mut ppl as *mut *mut c_void) as *mut c_void,
                                (&mut ppu as *mut *mut c_void) as *mut c_void,
                                (&mut pte as *mut *mut c_void) as *mut c_void,
                                (&mut te_sc as *mut i32) as *mut c_void,
                                (&mut tc as *mut i32) as *mut c_void,
                                (&mut ps as *mut i32) as *mut c_void,
                                (&mut sc as *mut f32) as *mut c_void,
                            ];
                            unsafe { ctx.module.launch(f_r1, (4, p_cnt as u32, 6), (32, 1, 1), 0, ctx.stream.raw, &mut args)?; }
                        } else {
                            let mut args: [*mut c_void; 12] = [
                                (&mut pq as *mut *mut c_void) as *mut c_void,
                                (&mut pk as *mut *mut c_void) as *mut c_void,
                                (&mut pv as *mut *mut c_void) as *mut c_void,
                                (&mut ppm as *mut *mut c_void) as *mut c_void,
                                (&mut ppl as *mut *mut c_void) as *mut c_void,
                                (&mut ppu as *mut *mut c_void) as *mut c_void,
                                (&mut pte as *mut *mut c_void) as *mut c_void,
                                (&mut te_sc as *mut i32) as *mut c_void,
                                (&mut tc as *mut i32) as *mut c_void,
                                (&mut ps as *mut i32) as *mut c_void,
                                (&mut rg as *mut i32) as *mut c_void,
                                (&mut sc as *mut f32) as *mut c_void,
                            ];
                            unsafe {
                                ctx.module.launch(
                                    f_grp,
                                    (4, p_cnt as u32, (6 / r_grp) as u32),
                                    ((32 * r_grp) as u32, 1, 1),
                                    0,
                                    ctx.stream.raw,
                                    &mut args,
                                )?;
                            }
                        }
                        let mut pg = d_gate.ptr;
                        let mut po = d_out.ptr;
                        let mut b_args: [*mut c_void; 9] = [
                            (&mut ppm as *mut *mut c_void) as *mut c_void,
                            (&mut ppl as *mut *mut c_void) as *mut c_void,
                            (&mut ppu as *mut *mut c_void) as *mut c_void,
                            (&mut pg as *mut *mut c_void) as *mut c_void,
                            (&mut po as *mut *mut c_void) as *mut c_void,
                            (&mut pte as *mut *mut c_void) as *mut c_void,
                            (&mut te_sc as *mut i32) as *mut c_void,
                            (&mut tc as *mut i32) as *mut c_void,
                            (&mut ps as *mut i32) as *mut c_void,
                        ];
                        unsafe { ctx.module.launch(f_sb, (24, 1, 1), (256, 1, 1), 0, ctx.stream.raw, &mut b_args) }
                    })?;

                    if rep >= 2 {
                        sa_us.push(ms_a * 1000.0);
                        sb_us.push(ms_b * 1000.0);
                        comb_us.push(ms_c * 1000.0);
                    }
                }
                let (sa_p50, sa_p95) = p50_p95(&sa_us);
                let (sb_p50, sb_p95) = p50_p95(&sb_us);
                let (c_p50, c_p95) = p50_p95(&comb_us);
                let ctas = (24 / r_grp) * p_cnt;
                cells.push(TilingCellMeasurement {
                    arm: arm_name.into(),
                    context_len: l_ctx,
                    tile_c,
                    r_group: r_grp,
                    n_rows: 1,
                    partitions: p_cnt,
                    ctas_stage_a: ctas,
                    sm_coverage_pct: ((ctas as f64 / dev.sm_count as f64) * 100.0).min(100.0),
                    partial_scratch_bytes: 24_768 * p_cnt,
                    logical_kv_bytes_per_layer: uniq * (6 / r_grp),
                    unique_kv_bytes_per_layer: uniq,
                    stage_a_p50_us: sa_p50,
                    stage_a_p95_us: sa_p95,
                    stage_b_p50_us: sb_p50,
                    stage_b_p95_us: sb_p95,
                    combined_p50_us: c_p50,
                    combined_p95_us: c_p95,
                    eff_unique_kv_bw_gb_s: (uniq as f64) / (c_p50 * 1e3),
                    replicates: reps,
                });
            }
        }
    }

    // Arm A6 Multi-Row (`b in {1, 2, 4}`) at L=3584 across (r=3,6) x (C=128,256)
    let l_m = 3584usize;
    let te_m = l_m as i32;
    d_tend.copy_h2d(&te_m.to_le_bytes())?;
    for &(tile_c, r_grp) in &[(128usize, 6usize), (256, 3)] {
        let p_cnt = l_m.div_ceil(tile_c);
        for &b_rows in &[1usize, 2, 4] {
            let mut comb_us = Vec::with_capacity(reps);
            for rep in 0..(reps + 2) {
                let ms_c = ctx.timed_ms(|| {
                    let mut pq = d_q.ptr;
                    let mut pk = d_k.ptr;
                    let mut pv = d_v.ptr;
                    let mut ppm = d_pm.ptr;
                    let mut ppl = d_pl.ptr;
                    let mut ppu = d_pu.ptr;
                    let mut pte = d_tend.ptr;
                    let mut te_sc = l_m as i32;
                    let mut tc = tile_c as i32;
                    let mut ps = p_cnt as i32;
                    let mut rg = r_grp as i32;
                    let mut nr = b_rows as i32;
                    let mut causal = 1i32;
                    let mut sc = 1.0f32 / 16.0f32;
                    let mut a_m: [*mut c_void; 14] = [
                        (&mut pq as *mut *mut c_void) as *mut c_void,
                        (&mut pk as *mut *mut c_void) as *mut c_void,
                        (&mut pv as *mut *mut c_void) as *mut c_void,
                        (&mut ppm as *mut *mut c_void) as *mut c_void,
                        (&mut ppl as *mut *mut c_void) as *mut c_void,
                        (&mut ppu as *mut *mut c_void) as *mut c_void,
                        (&mut pte as *mut *mut c_void) as *mut c_void,
                        (&mut te_sc as *mut i32) as *mut c_void,
                        (&mut tc as *mut i32) as *mut c_void,
                        (&mut ps as *mut i32) as *mut c_void,
                        (&mut rg as *mut i32) as *mut c_void,
                        (&mut nr as *mut i32) as *mut c_void,
                        (&mut causal as *mut i32) as *mut c_void,
                        (&mut sc as *mut f32) as *mut c_void,
                    ];
                    unsafe {
                        ctx.module.launch(
                            f_mrow,
                            (4, p_cnt as u32, (6 / r_grp) as u32),
                            ((32 * r_grp) as u32, 1, 1),
                            0,
                            ctx.stream.raw,
                            &mut a_m,
                        )?;
                    }
                    let mut pg = d_gate.ptr;
                    let mut po = d_out.ptr;
                    let mut b_args: [*mut c_void; 9] = [
                        (&mut ppm as *mut *mut c_void) as *mut c_void,
                        (&mut ppl as *mut *mut c_void) as *mut c_void,
                        (&mut ppu as *mut *mut c_void) as *mut c_void,
                        (&mut pg as *mut *mut c_void) as *mut c_void,
                        (&mut po as *mut *mut c_void) as *mut c_void,
                        (&mut pte as *mut *mut c_void) as *mut c_void,
                        (&mut te_sc as *mut i32) as *mut c_void,
                        (&mut tc as *mut i32) as *mut c_void,
                        (&mut ps as *mut i32) as *mut c_void,
                    ];
                    unsafe { ctx.module.launch(f_sb, (24, b_rows as u32, 1), (256, 1, 1), 0, ctx.stream.raw, &mut b_args) }
                })?;
                if rep >= 2 {
                    comb_us.push(ms_c * 1000.0);
                }
            }
            let (c_p50, c_p95) = p50_p95(&comb_us);
            let uniq = 4096 * l_m;
            let ctas = (24 / r_grp) * p_cnt;
            cells.push(TilingCellMeasurement {
                arm: format!("A6_mrow_b{b_rows}_r{r_grp}"),
                context_len: l_m,
                tile_c,
                r_group: r_grp,
                n_rows: b_rows,
                partitions: p_cnt,
                ctas_stage_a: ctas,
                sm_coverage_pct: ((ctas as f64 / dev.sm_count as f64) * 100.0).min(100.0),
                partial_scratch_bytes: 24_768 * b_rows * p_cnt,
                logical_kv_bytes_per_layer: uniq * (6 / r_grp),
                unique_kv_bytes_per_layer: uniq,
                stage_a_p50_us: c_p50,
                stage_a_p95_us: c_p95,
                stage_b_p50_us: 0.0,
                stage_b_p95_us: 0.0,
                combined_p50_us: c_p50,
                combined_p95_us: c_p95,
                eff_unique_kv_bw_gb_s: (uniq as f64) / (c_p50 * 1e3),
                replicates: reps,
            });
        }
    }

    Ok(MonoidObservatoryReport { traffic_audit, cells })
}
