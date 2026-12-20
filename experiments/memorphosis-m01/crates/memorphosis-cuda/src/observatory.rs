use std::ffi::c_void;
use std::ptr;
use std::sync::Arc;
use std::time::Instant;

use anyhow::Result;
use memorphosis_core::{MachineAtlas, RawMeasurement, repack_ptq1_0_warp_coalesced};
use serde::{Deserialize, Serialize};

use crate::driver::{CudaApi, CudaGraphExec, CudaModule, CudaStream, DevMem, PinnedHostMem};
use crate::kernels::CUDA_KERNELS_SRC;

pub struct CudaContext {
    pub api: Arc<CudaApi>,
    pub module: CudaModule,
    pub stream: CudaStream,
    pub cc: (i32, i32),
}

impl CudaContext {
    pub fn new() -> Result<Self> {
        let api = CudaApi::load()?;
        let cc = api.compute_capability()?;
        let arch_flag = format!("--gpu-architecture=compute_{}{}", cc.0, cc.1);
        let ptx = api.compile_ptx("memorphosis_sm86.cu", CUDA_KERNELS_SRC, &arch_flag)?;
        let module = CudaModule::from_ptx(Arc::clone(&api), &ptx)?;
        let stream = CudaStream::new(Arc::clone(&api))?;
        Ok(Self {
            api,
            module,
            stream,
            cc,
        })
    }

    pub fn fn_ptr(&self, name: &str) -> Result<*mut c_void> {
        self.module.function(name)
    }

    pub fn timed_ms<F>(&self, mut f: F) -> Result<f64>
    where
        F: FnMut() -> Result<()>,
    {
        let mut e0: *mut c_void = ptr::null_mut();
        let mut e1: *mut c_void = ptr::null_mut();
        unsafe {
            crate::driver::check_cuda((self.api.cuda_event_create_with_flags)(&mut e0, 0), "ev0")?;
            crate::driver::check_cuda((self.api.cuda_event_create_with_flags)(&mut e1, 0), "ev1")?;
            crate::driver::check_cuda((self.api.cuda_event_record)(e0, self.stream.raw), "rec0")?;
        }
        f()?;
        let mut ms = 0.0f32;
        unsafe {
            crate::driver::check_cuda((self.api.cuda_event_record)(e1, self.stream.raw), "rec1")?;
            crate::driver::check_cuda((self.api.cuda_event_synchronize)(e1), "sync1")?;
            crate::driver::check_cuda((self.api.cuda_event_elapsed_time)(&mut ms, e0, e1), "elapsed")?;
            let _ = (self.api.cuda_event_destroy)(e0);
            let _ = (self.api.cuda_event_destroy)(e1);
        }
        Ok(ms as f64)
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ObservatoryResults {
    pub atlas: MachineAtlas,
    pub measurements: Vec<RawMeasurement>,
}

fn p50_p95(vals: &[f64]) -> (f64, f64) {
    let mut s = vals.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len();
    (s[n / 2], s[(((n as f64) * 0.95) as usize).min(n.saturating_sub(1))])
}

/// Converts row-major `[n_rows, nb, 4]` masks & `[n_rows, nb]` scales to K-major `[nb, 4, n_rows]` & `[nb, n_rows]`.
pub fn transpose_to_k_major(
    pos: &[u32],
    neg: &[u32],
    scales: &[u16],
    n_rows: usize,
    k_cols: usize,
) -> (Vec<u32>, Vec<u32>, Vec<u16>) {
    let nb = k_cols / 128;
    let mut pk = vec![0u32; nb * 4 * n_rows];
    let mut nk = vec![0u32; nb * 4 * n_rows];
    let mut dk = vec![0u16; nb * n_rows];
    for r in 0..n_rows {
        for b in 0..nb {
            let src_blk = r * nb + b;
            dk[b * n_rows + r] = scales[src_blk];
            for w in 0..4 {
                let dst_idx = (b * 4 + w) * n_rows + r;
                pk[dst_idx] = pos[src_blk * 4 + w];
                nk[dst_idx] = neg[src_blk * 4 + w];
            }
        }
    }
    (pk, nk, dk)
}

/// Converts raw row-major `PTQ1_0` (`[n_rows, nb * 28]`) into zero-overhead coalesced K-major SoA (`[nb, 7, n_rows]` u32 words, exact 1.75 bpw).
pub fn transpose_ptq1_to_soa_kmajor(src_rows: &[u8], n_rows: usize, k_cols: usize) -> Vec<u32> {
    let nb = k_cols / 128;
    let mut out = vec![0u32; nb * 7 * n_rows];
    for r in 0..n_rows {
        for b in 0..nb {
            let off = (r * nb + b) * 28;
            for w in 0..7 {
                let word = u32::from_le_bytes([
                    src_rows[off + w * 4],
                    src_rows[off + w * 4 + 1],
                    src_rows[off + w * 4 + 2],
                    src_rows[off + w * 4 + 3],
                ]);
                out[(b * 7 + w) * n_rows + r] = word;
            }
        }
    }
    out
}

/// Executes Expedition B Physical Observatory with `replicates >= 30` interleaved trials across all SM 8.6 mechanisms.
pub fn run_cuda_observatory(replicates: usize) -> Result<ObservatoryResults> {
    let ctx = CudaContext::new()?;
    let (free_b, total_b) = ctx.api.mem_info()?;
    let mut atlas = MachineAtlas {
        gpu_vram_total_bytes: total_b,
        gpu_vram_free_bytes: free_b,
        ..MachineAtlas::default()
    };
    let mut meas = Vec::new();
    let reps = replicates.max(30);

    // ------------------------------------------------------------------
    // B1: Eager 64-kernel launch vs CUDA Graph replay (interleaved)
    // ------------------------------------------------------------------
    let f_add = ctx.fn_ptr("add_inplace_f32")?;
    let n_elem = 5120i32;
    let d_a = DevMem::alloc(Arc::clone(&ctx.api), 5120 * 4)?;
    let d_b = DevMem::alloc(Arc::clone(&ctx.api), 5120 * 4)?;
    let launch_64 = || -> Result<()> {
        let mut pa = d_a.ptr;
        let mut pb = d_b.ptr;
        let mut nn = n_elem;
        let mut args: [*mut c_void; 3] = [
            (&mut pa as *mut *mut c_void) as *mut c_void,
            (&mut pb as *mut *mut c_void) as *mut c_void,
            (&mut nn as *mut i32) as *mut c_void,
        ];
        for _ in 0..64 {
            unsafe {
                ctx.module.launch(f_add, (20, 1, 1), (256, 1, 1), 0, ctx.stream.raw, &mut args)?;
            }
        }
        Ok(())
    };
    let graph64 = CudaGraphExec::capture(Arc::clone(&ctx.api), &ctx.stream, launch_64)?;
    launch_64()?;
    graph64.launch(&ctx.stream)?;
    ctx.stream.sync()?;

    let mut eager_us = Vec::with_capacity(reps);
    let mut graph_us = Vec::with_capacity(reps);
    for i in 0..reps {
        let mut run_e = || -> Result<()> {
            let t0 = Instant::now();
            launch_64()?;
            ctx.stream.sync()?;
            eager_us.push(t0.elapsed().as_secs_f64() * 1e6);
            Ok(())
        };
        let mut run_g = || -> Result<()> {
            let t0 = Instant::now();
            graph64.launch(&ctx.stream)?;
            ctx.stream.sync()?;
            graph_us.push(t0.elapsed().as_secs_f64() * 1e6);
            Ok(())
        };
        if i % 2 == 0 { run_e()?; run_g()?; } else { run_g()?; run_e()?; }
    }
    let (e_p50, e_p95) = p50_p95(&eager_us);
    let (g_p50, g_p95) = p50_p95(&graph_us);
    atlas.eager_64_launch_us = e_p50;
    atlas.graph_64_replay_us = g_p50;
    meas.push(RawMeasurement {
        suite: "B1_dispatch".into(), trial_idx: reps, arm: "eager_64_launches".into(),
        metric: "latency_us".into(), value: e_p50, unit: "us".into(),
        p50: Some(e_p50), p95: Some(e_p95), host_cpu_pct: None, gpu_vram_used_mib: None,
        notes: "64 back-to-back residual adds + stream sync".into(),
    });
    meas.push(RawMeasurement {
        suite: "B1_dispatch".into(), trial_idx: reps, arm: "cuda_graph_64_replay".into(),
        metric: "latency_us".into(), value: g_p50, unit: "us".into(),
        p50: Some(g_p50), p95: Some(g_p95), host_cpu_pct: None, gpu_vram_used_mib: None,
        notes: "CUDA Graph instantiated 64-op DAG replay".into(),
    });

    // ------------------------------------------------------------------
    // B2: Dense 1024x1024 Hadamard GEMM vs Fused RMSNorm+Signs+FWHT-1024 (5120 dim)
    // ------------------------------------------------------------------
    let f_dense_h = ctx.fn_ptr("dense_hadamard_1024_bench")?;
    let f_fused_fwht = ctx.fn_ptr("fused_rmsnorm_signs_fwht_5120")?;
    let d_hmat = DevMem::alloc(Arc::clone(&ctx.api), 1024 * 1024 * 4)?;
    let d_signs = DevMem::alloc(Arc::clone(&ctx.api), 5120 * 4)?;
    let d_norm_w = DevMem::alloc(Arc::clone(&ctx.api), 5120 * 4)?;
    let d_x5120 = DevMem::alloc(Arc::clone(&ctx.api), 5120 * 4)?;
    let d_out5120 = DevMem::alloc(Arc::clone(&ctx.api), 5120 * 4)?;

    let mut dense_us = Vec::with_capacity(reps);
    let mut fused_us = Vec::with_capacity(reps);
    for i in 0..reps {
        let mut run_dense = || -> Result<()> {
            let mut ph = d_hmat.ptr;
            let mut px = d_x5120.ptr;
            let mut po = d_out5120.ptr;
            let mut dim = 5120i32;
            let mut args: [*mut c_void; 4] = [
                (&mut ph as *mut *mut c_void) as *mut c_void,
                (&mut px as *mut *mut c_void) as *mut c_void,
                (&mut po as *mut *mut c_void) as *mut c_void,
                (&mut dim as *mut i32) as *mut c_void,
            ];
            let ms = ctx.timed_ms(|| unsafe {
                ctx.module.launch(f_dense_h, (5, 256, 1), (128, 1, 1), 0, ctx.stream.raw, &mut args)
            })?;
            dense_us.push(ms * 1000.0);
            Ok(())
        };
        let mut run_fused = || -> Result<()> {
            let mut px = d_x5120.ptr;
            let mut pw = d_norm_w.ptr;
            let mut ps = d_signs.ptr;
            let mut pnorm: *mut c_void = ptr::null_mut();
            let mut pfw = d_out5120.ptr;
            let mut eps = 1e-6f32;
            let mut args: [*mut c_void; 6] = [
                (&mut px as *mut *mut c_void) as *mut c_void,
                (&mut pw as *mut *mut c_void) as *mut c_void,
                (&mut ps as *mut *mut c_void) as *mut c_void,
                (&mut pnorm as *mut *mut c_void) as *mut c_void,
                (&mut pfw as *mut *mut c_void) as *mut c_void,
                (&mut eps as *mut f32) as *mut c_void,
            ];
            let ms = ctx.timed_ms(|| unsafe {
                ctx.module.launch(f_fused_fwht, (1, 1, 1), (512, 1, 1), 0, ctx.stream.raw, &mut args)
            })?;
            fused_us.push(ms * 1000.0);
            Ok(())
        };
        if i % 2 == 0 { run_dense()?; run_fused()?; } else { run_fused()?; run_dense()?; }
    }
    let (dh_p50, dh_p95) = p50_p95(&dense_us);
    let (ff_p50, ff_p95) = p50_p95(&fused_us);
    atlas.fwht_dense_gemm_us = dh_p50;
    atlas.fwht_butterfly_smem_us = ff_p50;
    // Across 401 Hadamard ops/token, compute savings vs dense 1024x1024 baseline
    atlas.fused_fwht_savings_ms = ((dh_p50 - ff_p50).max(0.0) * 128.0) / 1000.0;
    meas.push(RawMeasurement {
        suite: "B2_hadamard".into(), trial_idx: reps, arm: "dense_1024x1024_gemm_5120".into(),
        metric: "latency_us".into(), value: dh_p50, unit: "us".into(),
        p50: Some(dh_p50), p95: Some(dh_p95), host_cpu_pct: None, gpu_vram_used_mib: None,
        notes: "Dense MUL_MAT(prism.hadamard.1024) on 5120 vec".into(),
    });
    meas.push(RawMeasurement {
        suite: "B2_hadamard".into(), trial_idx: reps, arm: "fused_rmsnorm_signs_fwht1024_5120".into(),
        metric: "latency_us".into(), value: ff_p50, unit: "us".into(),
        p50: Some(ff_p50), p95: Some(ff_p95), host_cpu_pct: None, gpu_vram_used_mib: None,
        notes: "Fused RMSNorm+Signs+SMEM butterfly (0 weight reads)".into(),
    });

    // ------------------------------------------------------------------
    // B3: Ternary Projection Competition on exact FFN shape [17408 x 5120]
    //     Native GGUF PTQ1_0 (19.5 MB) vs Coalesced Bit-Sliced F32 vs Coalesced Bit-Sliced __dp4a
    // ------------------------------------------------------------------
    let n_rows = 17_408usize;
    let k_cols = 5_120usize;
    let nb = k_cols / 128;
    let raw_bytes_len = n_rows * nb * 28;
    let mut raw_w = vec![0x55u8; raw_bytes_len];
    for r in 0..n_rows {
        for b in 0..nb {
            let off = (r * nb + b) * 28;
            raw_w[off + 26] = 0x00;
            raw_w[off + 27] = 0x3c; // d = 1.0
        }
    }
    let (pos, neg, sc) = repack_ptq1_0_warp_coalesced(&raw_w, n_rows, k_cols)?;
    let (pk, nk, dk) = transpose_to_k_major(&pos, &neg, &sc, n_rows, k_cols);
    let soa_k = transpose_ptq1_to_soa_kmajor(&raw_w, n_rows, k_cols);

    let d_raw_w = DevMem::alloc(Arc::clone(&ctx.api), raw_bytes_len)?;
    d_raw_w.copy_h2d(&raw_w)?;
    let d_soa_k = DevMem::alloc(Arc::clone(&ctx.api), soa_k.len() * 4)?;
    d_soa_k.copy_h2d(unsafe { std::slice::from_raw_parts(soa_k.as_ptr() as *const u8, soa_k.len() * 4) })?;
    let d_pk = DevMem::alloc(Arc::clone(&ctx.api), pk.len() * 4)?;
    d_pk.copy_h2d(unsafe { std::slice::from_raw_parts(pk.as_ptr() as *const u8, pk.len() * 4) })?;
    let d_nk = DevMem::alloc(Arc::clone(&ctx.api), nk.len() * 4)?;
    d_nk.copy_h2d(unsafe { std::slice::from_raw_parts(nk.as_ptr() as *const u8, nk.len() * 4) })?;
    let d_dk = DevMem::alloc(Arc::clone(&ctx.api), dk.len() * 2)?;
    d_dk.copy_h2d(unsafe { std::slice::from_raw_parts(dk.as_ptr() as *const u8, dk.len() * 2) })?;
    let d_y17k = DevMem::alloc(Arc::clone(&ctx.api), n_rows * 4)?;
    let d_xi8 = DevMem::alloc(Arc::clone(&ctx.api), k_cols)?;
    let d_xs128 = DevMem::alloc(Arc::clone(&ctx.api), nb * 4)?;

    let f_ptq_nat = ctx.fn_ptr("ptq1_native_gemv_f32")?;
    let f_ptq_soa = ctx.fn_ptr("ptq1_soa_k_major_f32")?;
    let f_ptq_soa4 = ctx.fn_ptr("ptq1_soa_k_major_4warp_f32")?;
    let f_ptq_bs = ctx.fn_ptr("ptq1_bitsliced_k_major_branchless_f32")?;
    let f_qact = ctx.fn_ptr("quantize_act_i8_k128")?;
    let f_dp4a = ctx.fn_ptr("ptq1_bitsliced_k_major_dp4a")?;

    let mut nat_us = Vec::with_capacity(reps);
    let mut soa_us = Vec::with_capacity(reps);
    let mut soa4_us = Vec::with_capacity(reps);
    let mut bs_us = Vec::with_capacity(reps);
    let mut dp4a_us = Vec::with_capacity(reps);

    for _ in 0..reps {
        // Native
        let ms_n = ctx.timed_ms(|| {
            let mut pw = d_raw_w.ptr;
            let mut px = d_x5120.ptr;
            let mut py = d_y17k.ptr;
            let mut nr = n_rows as i32;
            let mut kc = k_cols as i32;
            let mut args: [*mut c_void; 5] = [
                (&mut pw as *mut *mut c_void) as *mut c_void,
                (&mut px as *mut *mut c_void) as *mut c_void,
                (&mut py as *mut *mut c_void) as *mut c_void,
                (&mut nr as *mut i32) as *mut c_void,
                (&mut kc as *mut i32) as *mut c_void,
            ];
            unsafe { ctx.module.launch(f_ptq_nat, (n_rows.div_ceil(4) as u32, 1, 1), (128, 1, 1), 0, ctx.stream.raw, &mut args) }
        })?;
        nat_us.push(ms_n * 1000.0);

        // Coalesced 1.75 bpw SoA
        let ms_s = ctx.timed_ms(|| {
            let mut pw = d_soa_k.ptr;
            let mut px = d_x5120.ptr;
            let mut py = d_y17k.ptr;
            let mut nr = n_rows as i32;
            let mut kc = k_cols as i32;
            let mut args: [*mut c_void; 5] = [
                (&mut pw as *mut *mut c_void) as *mut c_void,
                (&mut px as *mut *mut c_void) as *mut c_void,
                (&mut py as *mut *mut c_void) as *mut c_void,
                (&mut nr as *mut i32) as *mut c_void,
                (&mut kc as *mut i32) as *mut c_void,
            ];
            unsafe { ctx.module.launch(f_ptq_soa, (n_rows.div_ceil(128) as u32, 1, 1), (128, 1, 1), 0, ctx.stream.raw, &mut args) }
        })?;
        soa_us.push(ms_s * 1000.0);

        // Coalesced 1.75 bpw SoA 4-warp K-split
        let ms_s4 = ctx.timed_ms(|| {
            let mut pw = d_soa_k.ptr;
            let mut px = d_x5120.ptr;
            let mut py = d_y17k.ptr;
            let mut nr = n_rows as i32;
            let mut kc = k_cols as i32;
            let mut args: [*mut c_void; 5] = [
                (&mut pw as *mut *mut c_void) as *mut c_void,
                (&mut px as *mut *mut c_void) as *mut c_void,
                (&mut py as *mut *mut c_void) as *mut c_void,
                (&mut nr as *mut i32) as *mut c_void,
                (&mut kc as *mut i32) as *mut c_void,
            ];
            unsafe { ctx.module.launch(f_ptq_soa4, (n_rows.div_ceil(32) as u32, 1, 1), (128, 1, 1), 0, ctx.stream.raw, &mut args) }
        })?;
        soa4_us.push(ms_s4 * 1000.0);

        // Coalesced Bit-sliced F32
        let ms_b = ctx.timed_ms(|| {
            let mut pp = d_pk.ptr;
            let mut pn = d_nk.ptr;
            let mut pd = d_dk.ptr;
            let mut px = d_x5120.ptr;
            let mut py = d_y17k.ptr;
            let mut nr = n_rows as i32;
            let mut kc = k_cols as i32;
            let mut args: [*mut c_void; 7] = [
                (&mut pp as *mut *mut c_void) as *mut c_void,
                (&mut pn as *mut *mut c_void) as *mut c_void,
                (&mut pd as *mut *mut c_void) as *mut c_void,
                (&mut px as *mut *mut c_void) as *mut c_void,
                (&mut py as *mut *mut c_void) as *mut c_void,
                (&mut nr as *mut i32) as *mut c_void,
                (&mut kc as *mut i32) as *mut c_void,
            ];
            unsafe { ctx.module.launch(f_ptq_bs, (n_rows.div_ceil(128) as u32, 1, 1), (128, 1, 1), 0, ctx.stream.raw, &mut args) }
        })?;
        bs_us.push(ms_b * 1000.0);

        // Coalesced Bit-sliced __dp4a (including dynamic activation quantize!)
        let ms_d = ctx.timed_ms(|| {
            let mut px = d_x5120.ptr;
            let mut pi = d_xi8.ptr;
            let mut ps = d_xs128.ptr;
            let mut kc = k_cols as i32;
            let mut qa: [*mut c_void; 4] = [
                (&mut px as *mut *mut c_void) as *mut c_void,
                (&mut pi as *mut *mut c_void) as *mut c_void,
                (&mut ps as *mut *mut c_void) as *mut c_void,
                (&mut kc as *mut i32) as *mut c_void,
            ];
            unsafe { ctx.module.launch(f_qact, (1, nb as u32, 1), (32, 1, 1), 0, ctx.stream.raw, &mut qa)?; }

            let mut pp = d_pk.ptr;
            let mut pn = d_nk.ptr;
            let mut pd = d_dk.ptr;
            let mut pxi = d_xi8.ptr;
            let mut pxs = d_xs128.ptr;
            let mut py = d_y17k.ptr;
            let mut nr = n_rows as i32;
            let mut kc2 = k_cols as i32;
            let mut args: [*mut c_void; 8] = [
                (&mut pp as *mut *mut c_void) as *mut c_void,
                (&mut pn as *mut *mut c_void) as *mut c_void,
                (&mut pd as *mut *mut c_void) as *mut c_void,
                (&mut pxi as *mut *mut c_void) as *mut c_void,
                (&mut pxs as *mut *mut c_void) as *mut c_void,
                (&mut py as *mut *mut c_void) as *mut c_void,
                (&mut nr as *mut i32) as *mut c_void,
                (&mut kc2 as *mut i32) as *mut c_void,
            ];
            unsafe { ctx.module.launch(f_dp4a, (n_rows.div_ceil(128) as u32, 1, 1), (128, 1, 1), 0, ctx.stream.raw, &mut args) }
        })?;
        dp4a_us.push(ms_d * 1000.0);
    }

    let (n_p50, n_p95) = p50_p95(&nat_us);
    let (s_p50, s_p95) = p50_p95(&soa_us);
    let (s4_p50, s4_p95) = p50_p95(&soa4_us);
    let (b_p50, b_p95) = p50_p95(&bs_us);
    let (d_p50, d_p95) = p50_p95(&dp4a_us);
    let coal_bytes = (pk.len() * 4 + nk.len() * 4 + dk.len() * 2) as f64;
    atlas.ptq1_native_4k_gb_s = (raw_bytes_len as f64) / (n_p50 * 1e3);
    atlas.ptq1_coalesced_4k_gb_s = (raw_bytes_len as f64) / (s_p50.min(s4_p50) * 1e3);
    // Analytical physical prediction for full 64-layer trunk (5.44 GB) + LM head (0.28 GB) + DeltaNet state/epilogues
    atlas.gpu_base_step_ms =
        (5_720.0 / atlas.ptq1_coalesced_4k_gb_s.max(50.0)) + (g_p50 * 10.0 / 1000.0) + 1.5;

    for (arm, p50, p95, bytes) in [
        ("ptq1_native_28b_17408x5120", n_p50, n_p95, raw_bytes_len as f64),
        ("ptq1_soa_k_major_1p75bpw_17408x5120", s_p50, s_p95, raw_bytes_len as f64),
        ("ptq1_soa_k_major_4warp_1p75bpw_17408x5120", s4_p50, s4_p95, raw_bytes_len as f64),
        ("ptq1_coalesced_bitsliced_f32_17408x5120", b_p50, b_p95, coal_bytes),
        ("ptq1_coalesced_bitsliced_dp4a_17408x5120", d_p50, d_p95, coal_bytes),
    ] {
        meas.push(RawMeasurement {
            suite: "B3_ternary_gemv".into(), trial_idx: reps, arm: arm.into(),
            metric: "latency_us".into(), value: p50, unit: "us".into(),
            p50: Some(p50), p95: Some(p95), host_cpu_pct: None, gpu_vram_used_mib: None,
            notes: format!("eff_bw={:.1} GB/s", bytes / (p50 * 1e3)),
        });
    }

    // ------------------------------------------------------------------
    // B4: LM-Head Tax [248,320 x 5,120]: Materialized Logits + Argmax vs Fused Block Argmax
    // ------------------------------------------------------------------
    let n_vocab = 248_320usize;
    let vocab_blks = n_vocab * nb;
    let d_vpk = DevMem::alloc(Arc::clone(&ctx.api), vocab_blks * 4 * 4)?;
    let d_vnk = DevMem::alloc(Arc::clone(&ctx.api), vocab_blks * 4 * 4)?;
    let d_vdk = DevMem::alloc(Arc::clone(&ctx.api), vocab_blks * 2)?;
    let d_logits = DevMem::alloc(Arc::clone(&ctx.api), n_vocab * 4)?;
    let grid_lm = n_vocab.div_ceil(128);
    let grid_am = n_vocab.div_ceil(256);
    let d_bval = DevMem::alloc(Arc::clone(&ctx.api), grid_lm.max(grid_am) * 4)?;
    let d_bidx = DevMem::alloc(Arc::clone(&ctx.api), grid_lm.max(grid_am) * 4)?;

    let f_am = ctx.fn_ptr("argmax_f32")?;
    let f_lm_fused = ctx.fn_ptr("ptq1_lm_head_fused_argmax")?;

    let mut lm_mat_us = Vec::with_capacity(reps);
    let mut lm_fused_us = Vec::with_capacity(reps);
    for i in 0..reps {
        let mut run_mat = || -> Result<()> {
            let ms = ctx.timed_ms(|| {
                let mut pp = d_vpk.ptr;
                let mut pn = d_vnk.ptr;
                let mut pd = d_vdk.ptr;
                let mut px = d_x5120.ptr;
                let mut py = d_logits.ptr;
                let mut nr = n_vocab as i32;
                let mut kc = k_cols as i32;
                let mut a1: [*mut c_void; 7] = [
                    (&mut pp as *mut *mut c_void) as *mut c_void,
                    (&mut pn as *mut *mut c_void) as *mut c_void,
                    (&mut pd as *mut *mut c_void) as *mut c_void,
                    (&mut px as *mut *mut c_void) as *mut c_void,
                    (&mut py as *mut *mut c_void) as *mut c_void,
                    (&mut nr as *mut i32) as *mut c_void,
                    (&mut kc as *mut i32) as *mut c_void,
                ];
                unsafe { ctx.module.launch(f_ptq_bs, (grid_lm as u32, 1, 1), (128, 1, 1), 0, ctx.stream.raw, &mut a1)?; }
                let mut pl = d_logits.ptr;
                let mut pbv = d_bval.ptr;
                let mut pbi = d_bidx.ptr;
                let mut nv = n_vocab as i32;
                let mut a2: [*mut c_void; 4] = [
                    (&mut pl as *mut *mut c_void) as *mut c_void,
                    (&mut pbv as *mut *mut c_void) as *mut c_void,
                    (&mut pbi as *mut *mut c_void) as *mut c_void,
                    (&mut nv as *mut i32) as *mut c_void,
                ];
                unsafe { ctx.module.launch(f_am, (grid_am as u32, 1, 1), (256, 1, 1), 0, ctx.stream.raw, &mut a2) }
            })?;
            lm_mat_us.push(ms * 1000.0);
            Ok(())
        };
        let mut run_fus = || -> Result<()> {
            let ms = ctx.timed_ms(|| {
                let mut pp = d_vpk.ptr;
                let mut pn = d_vnk.ptr;
                let mut pd = d_vdk.ptr;
                let mut px = d_x5120.ptr;
                let mut pbv = d_bval.ptr;
                let mut pbi = d_bidx.ptr;
                let mut nv = n_vocab as i32;
                let mut kc = k_cols as i32;
                let mut a1: [*mut c_void; 8] = [
                    (&mut pp as *mut *mut c_void) as *mut c_void,
                    (&mut pn as *mut *mut c_void) as *mut c_void,
                    (&mut pd as *mut *mut c_void) as *mut c_void,
                    (&mut px as *mut *mut c_void) as *mut c_void,
                    (&mut pbv as *mut *mut c_void) as *mut c_void,
                    (&mut pbi as *mut *mut c_void) as *mut c_void,
                    (&mut nv as *mut i32) as *mut c_void,
                    (&mut kc as *mut i32) as *mut c_void,
                ];
                unsafe { ctx.module.launch(f_lm_fused, (grid_lm as u32, 1, 1), (128, 1, 1), 0, ctx.stream.raw, &mut a1) }
            })?;
            lm_fused_us.push(ms * 1000.0);
            Ok(())
        };
        if i % 2 == 0 { run_mat()?; run_fus()?; } else { run_fus()?; run_mat()?; }
    }
    let (lmm_p50, lmm_p95) = p50_p95(&lm_mat_us);
    let (lmf_p50, lmf_p95) = p50_p95(&lm_fused_us);
    atlas.lm_head_materialized_ms = lmm_p50 / 1000.0;
    atlas.lm_head_fused_argmax_ms = lmf_p50 / 1000.0;
    meas.push(RawMeasurement {
        suite: "B4_lm_head".into(), trial_idx: reps, arm: "lm_head_materialized_logits_argmax".into(),
        metric: "latency_us".into(), value: lmm_p50, unit: "us".into(),
        p50: Some(lmm_p50), p95: Some(lmm_p95), host_cpu_pct: None, gpu_vram_used_mib: None,
        notes: "Writes 993 KB logits + 2nd-pass argmax".into(),
    });
    meas.push(RawMeasurement {
        suite: "B4_lm_head".into(), trial_idx: reps, arm: "lm_head_fused_block_argmax".into(),
        metric: "latency_us".into(), value: lmf_p50, unit: "us".into(),
        p50: Some(lmf_p50), p95: Some(lmf_p95), host_cpu_pct: None, gpu_vram_used_mib: None,
        notes: "Writes 15.5 KB block-max pairs only".into(),
    });

    // ------------------------------------------------------------------
    // B5: System-Scope Mapped-Memory Poll vs cudaStreamSynchronize (with bounded timeout!)
    // ------------------------------------------------------------------
    let mapped = PinnedHostMem::alloc_mapped(Arc::clone(&ctx.api), 64)?;
    let seq_ptr = mapped.ptr as *mut std::sync::atomic::AtomicU32;
    let pay_ptr = unsafe { (mapped.ptr as *mut u8).add(16) as *mut f32 };
    let seq_dev = mapped.dev_ptr;
    let pay_dev = unsafe { (mapped.dev_ptr as *mut u8).add(16) as *mut c_void };
    let f_poll = ctx.fn_ptr("mapped_poll_ping_probe")?;

    let mut poll_us = Vec::with_capacity(reps);
    let mut evsync_us = Vec::with_capacity(reps);
    for r in 0..reps {
        let next_s = (r as u32) + 1;
        unsafe { (*seq_ptr).store(0, std::sync::atomic::Ordering::SeqCst); }
        let t0 = Instant::now();
        let mut sd = seq_dev;
        let mut pd = pay_dev;
        let mut ns = next_s;
        let mut val = 42.5f32;
        let mut args: [*mut c_void; 4] = [
            (&mut sd as *mut *mut c_void) as *mut c_void,
            (&mut pd as *mut *mut c_void) as *mut c_void,
            (&mut ns as *mut u32) as *mut c_void,
            (&mut val as *mut f32) as *mut c_void,
        ];
        unsafe { ctx.module.launch(f_poll, (1, 1, 1), (1, 1, 1), 0, ctx.stream.raw, &mut args)?; }
        let deadline = Instant::now() + std::time::Duration::from_millis(200);
        while unsafe { (*seq_ptr).load(std::sync::atomic::Ordering::Acquire) } != next_s {
            if Instant::now() > deadline {
                ctx.stream.sync()?;
                break;
            }
            std::hint::spin_loop();
        }
        let seen = unsafe { std::ptr::read_volatile(pay_ptr) };
        assert!((seen - 42.5).abs() < 1e-4, "mapped coherence lost: {seen}");
        poll_us.push(t0.elapsed().as_secs_f64() * 1e6);

        let t1 = Instant::now();
        unsafe { ctx.module.launch(f_poll, (1, 1, 1), (1, 1, 1), 0, ctx.stream.raw, &mut args)?; }
        ctx.stream.sync()?;
        evsync_us.push(t1.elapsed().as_secs_f64() * 1e6);
    }
    let (mp_p50, mp_p95) = p50_p95(&poll_us);
    let (es_p50, es_p95) = p50_p95(&evsync_us);
    meas.push(RawMeasurement {
        suite: "B5_sync_coherence".into(), trial_idx: reps, arm: "mapped_threadfence_system_poll".into(),
        metric: "latency_us".into(), value: mp_p50, unit: "us".into(),
        p50: Some(mp_p50), p95: Some(mp_p95), host_cpu_pct: None, gpu_vram_used_mib: None,
        notes: "Verified value=42.5 coherence with 200ms fallback".into(),
    });
    meas.push(RawMeasurement {
        suite: "B5_sync_coherence".into(), trial_idx: reps, arm: "cuda_stream_synchronize".into(),
        metric: "latency_us".into(), value: es_p50, unit: "us".into(),
        p50: Some(es_p50), p95: Some(es_p95), host_cpu_pct: None, gpu_vram_used_mib: None,
        notes: "Standard cudaStreamSynchronize barrier".into(),
    });

    Ok(ObservatoryResults { atlas, measurements: meas })
}
