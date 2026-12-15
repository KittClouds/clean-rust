use std::ffi::c_void;
use std::path::Path;
use std::ptr;
use std::sync::Arc;

use memorphosis_core::{
    GgufFile, apply_hadamard_signs_1024, dot_ptq1_0_f32_scalar, repack_ptq1_0_warp_coalesced,
};
use memorphosis_cuda::observatory::{transpose_ptq1_to_soa_kmajor, transpose_to_k_major};
use memorphosis_cuda::{CudaContext, DevMem};

const MODEL_PATH: &str =
    r"D:\models\bonsai-2.5-heretic\Ternary-Bonsai-2.5-27B-Uncensored-Heretic-PTQ1_0-mtp.gguf";

#[test]
fn nvrtc_sm86_compiles_and_verifies_kernels() {
    let ctx = CudaContext::new().expect("CUDA init & NVRTC compile compute_86");
    println!("Compiled SM {}.{} PTX successfully", ctx.cc.0, ctx.cc.1);

    // 1. Verify fused_rmsnorm_signs_fwht_5120 vs CPU scalar reference
    let x: Vec<f32> = (0..5120).map(|i| ((i as f32) * 0.037).sin() * 0.9).collect();
    let w: Vec<f32> = (0..5120).map(|i| 0.95 + ((i as f32) * 0.011).cos() * 0.1).collect();
    let signs_i32: Vec<i32> = (0..5120).map(|i| if (i * 7 + 3) % 2 == 0 { 1 } else { -1 }).collect();
    let signs_f32: Vec<f32> = signs_i32.iter().map(|&s| s as f32).collect();

    let ms = x.iter().map(|&v| v * v).sum::<f32>() / 5120.0;
    let inv = 1.0f32 / (ms + 1e-6).sqrt();
    let mut cpu_fwht: Vec<f32> = (0..5120).map(|i| x[i] * inv * w[i]).collect();
    apply_hadamard_signs_1024(&mut cpu_fwht, &signs_i32).unwrap();

    let d_x = DevMem::alloc(Arc::clone(&ctx.api), 5120 * 4).unwrap();
    let d_w = DevMem::alloc(Arc::clone(&ctx.api), 5120 * 4).unwrap();
    let d_s = DevMem::alloc(Arc::clone(&ctx.api), 5120 * 4).unwrap();
    let d_out = DevMem::alloc(Arc::clone(&ctx.api), 5120 * 4).unwrap();
    d_x.copy_h2d(unsafe { std::slice::from_raw_parts(x.as_ptr() as *const u8, 5120 * 4) }).unwrap();
    d_w.copy_h2d(unsafe { std::slice::from_raw_parts(w.as_ptr() as *const u8, 5120 * 4) }).unwrap();
    d_s.copy_h2d(unsafe { std::slice::from_raw_parts(signs_f32.as_ptr() as *const u8, 5120 * 4) }).unwrap();

    let f_fused = ctx.fn_ptr("fused_rmsnorm_signs_fwht_5120").unwrap();
    let mut px = d_x.ptr;
    let mut pw = d_w.ptr;
    let mut ps = d_s.ptr;
    let mut pn: *mut c_void = ptr::null_mut();
    let mut po = d_out.ptr;
    let mut eps = 1e-6f32;
    let mut args: [*mut c_void; 6] = [
        (&mut px as *mut *mut c_void) as *mut c_void,
        (&mut pw as *mut *mut c_void) as *mut c_void,
        (&mut ps as *mut *mut c_void) as *mut c_void,
        (&mut pn as *mut *mut c_void) as *mut c_void,
        (&mut po as *mut *mut c_void) as *mut c_void,
        (&mut eps as *mut f32) as *mut c_void,
    ];
    unsafe { ctx.module.launch(f_fused, (1, 1, 1), (512, 1, 1), 0, ctx.stream.raw, &mut args).unwrap(); }
    ctx.stream.sync().unwrap();

    let mut gpu_fwht = vec![0.0f32; 5120];
    d_out.copy_d2h(unsafe { std::slice::from_raw_parts_mut(gpu_fwht.as_mut_ptr() as *mut u8, 5120 * 4) }).unwrap();
    for i in 0..5120 {
        assert!((cpu_fwht[i] - gpu_fwht[i]).abs() < 1e-4, "fwht mismatch at {i}");
    }

    // 2. Verify all 3 ternary GEMV kernels + fused LM-head argmax on real blk.0.attn_gate.weight!
    let path = Path::new(MODEL_PATH);
    if !path.exists() {
        return;
    }
    let gguf = GgufFile::open(path).unwrap();
    let raw_gate = gguf.tensor_bytes_by_name("blk.0.attn_gate.weight").unwrap();
    let n_rows = 256usize;
    let k_cols = 5120usize;
    let nb = k_cols / 128;
    let sub_raw = &raw_gate[..n_rows * nb * 28];

    let mut cpu_gemv = vec![0.0f32; n_rows];
    for r in 0..n_rows {
        cpu_gemv[r] = dot_ptq1_0_f32_scalar(&sub_raw[r * nb * 28..(r + 1) * nb * 28], &x).unwrap();
    }

    let (pos, neg, sc) = repack_ptq1_0_warp_coalesced(sub_raw, n_rows, k_cols).unwrap();
    let (pk, nk, dk) = transpose_to_k_major(&pos, &neg, &sc, n_rows, k_cols);

    let d_raw = DevMem::alloc(Arc::clone(&ctx.api), sub_raw.len()).unwrap();
    d_raw.copy_h2d(sub_raw).unwrap();
    let d_pk = DevMem::alloc(Arc::clone(&ctx.api), pk.len() * 4).unwrap();
    d_pk.copy_h2d(unsafe { std::slice::from_raw_parts(pk.as_ptr() as *const u8, pk.len() * 4) }).unwrap();
    let d_nk = DevMem::alloc(Arc::clone(&ctx.api), nk.len() * 4).unwrap();
    d_nk.copy_h2d(unsafe { std::slice::from_raw_parts(nk.as_ptr() as *const u8, nk.len() * 4) }).unwrap();
    let d_dk = DevMem::alloc(Arc::clone(&ctx.api), dk.len() * 2).unwrap();
    d_dk.copy_h2d(unsafe { std::slice::from_raw_parts(dk.as_ptr() as *const u8, dk.len() * 2) }).unwrap();

    let d_y = DevMem::alloc(Arc::clone(&ctx.api), n_rows * 4).unwrap();
    let mut gpu_y = vec![0.0f32; n_rows];

    // Kernel A: ptq1_native_gemv_f32
    let f_nat = ctx.fn_ptr("ptq1_native_gemv_f32").unwrap();
    let mut pw = d_raw.ptr;
    let mut px2 = d_x.ptr;
    let mut py2 = d_y.ptr;
    let mut nr = n_rows as i32;
    let mut kc = k_cols as i32;
    let mut a_nat: [*mut c_void; 5] = [
        (&mut pw as *mut *mut c_void) as *mut c_void,
        (&mut px2 as *mut *mut c_void) as *mut c_void,
        (&mut py2 as *mut *mut c_void) as *mut c_void,
        (&mut nr as *mut i32) as *mut c_void,
        (&mut kc as *mut i32) as *mut c_void,
    ];
    unsafe { ctx.module.launch(f_nat, (n_rows.div_ceil(4) as u32, 1, 1), (128, 1, 1), 0, ctx.stream.raw, &mut a_nat).unwrap(); }
    ctx.stream.sync().unwrap();
    d_y.copy_d2h(unsafe { std::slice::from_raw_parts_mut(gpu_y.as_mut_ptr() as *mut u8, n_rows * 4) }).unwrap();
    for r in 0..n_rows {
        assert!((cpu_gemv[r] - gpu_y[r]).abs() < 1e-3, "native gemv mismatch at {r}: {} vs {}", cpu_gemv[r], gpu_y[r]);
    }

    // Kernel B: ptq1_bitsliced_k_major_branchless_f32
    let f_bs = ctx.fn_ptr("ptq1_bitsliced_k_major_branchless_f32").unwrap();
    let mut pp = d_pk.ptr;
    let mut pn_ptr = d_nk.ptr;
    let mut pd = d_dk.ptr;
    let mut px3 = d_x.ptr;
    let mut py3 = d_y.ptr;
    let mut a_bs: [*mut c_void; 7] = [
        (&mut pp as *mut *mut c_void) as *mut c_void,
        (&mut pn_ptr as *mut *mut c_void) as *mut c_void,
        (&mut pd as *mut *mut c_void) as *mut c_void,
        (&mut px3 as *mut *mut c_void) as *mut c_void,
        (&mut py3 as *mut *mut c_void) as *mut c_void,
        (&mut nr as *mut i32) as *mut c_void,
        (&mut kc as *mut i32) as *mut c_void,
    ];
    unsafe { ctx.module.launch(f_bs, (n_rows.div_ceil(128) as u32, 1, 1), (128, 1, 1), 0, ctx.stream.raw, &mut a_bs).unwrap(); }
    ctx.stream.sync().unwrap();
    d_y.copy_d2h(unsafe { std::slice::from_raw_parts_mut(gpu_y.as_mut_ptr() as *mut u8, n_rows * 4) }).unwrap();
    for r in 0..n_rows {
        assert!((cpu_gemv[r] - gpu_y[r]).abs() < 1e-3, "bitsliced mismatch at {r}");
    }

    // Kernel C: Fused block argmax check vs exact CPU argmax!
    let grid_lm = n_rows.div_ceil(128);
    let d_bv = DevMem::alloc(Arc::clone(&ctx.api), grid_lm * 4).unwrap();
    let d_bi = DevMem::alloc(Arc::clone(&ctx.api), grid_lm * 4).unwrap();
    let f_lm = ctx.fn_ptr("ptq1_lm_head_fused_argmax").unwrap();
    let mut pbv = d_bv.ptr;
    let mut pbi = d_bi.ptr;
    let mut a_lm: [*mut c_void; 8] = [
        (&mut pp as *mut *mut c_void) as *mut c_void,
        (&mut pn_ptr as *mut *mut c_void) as *mut c_void,
        (&mut pd as *mut *mut c_void) as *mut c_void,
        (&mut px3 as *mut *mut c_void) as *mut c_void,
        (&mut pbv as *mut *mut c_void) as *mut c_void,
        (&mut pbi as *mut *mut c_void) as *mut c_void,
        (&mut nr as *mut i32) as *mut c_void,
        (&mut kc as *mut i32) as *mut c_void,
    ];
    unsafe { ctx.module.launch(f_lm, (grid_lm as u32, 1, 1), (128, 1, 1), 0, ctx.stream.raw, &mut a_lm).unwrap(); }
    ctx.stream.sync().unwrap();
    let mut bv = vec![0.0f32; grid_lm];
    let mut bi = vec![0i32; grid_lm];
    d_bv.copy_d2h(unsafe { std::slice::from_raw_parts_mut(bv.as_mut_ptr() as *mut u8, grid_lm * 4) }).unwrap();
    d_bi.copy_d2h(unsafe { std::slice::from_raw_parts_mut(bi.as_mut_ptr() as *mut u8, grid_lm * 4) }).unwrap();
    let gpu_best = bv.iter().zip(bi.iter()).max_by(|a, b| a.0.total_cmp(b.0)).unwrap();
    let cpu_best = cpu_gemv.iter().enumerate().max_by(|a, b| a.1.total_cmp(b.1)).unwrap();
    assert_eq!(*gpu_best.1 as usize, cpu_best.0, "fused argmax token mismatch");

    // Kernel D: Coalesced 1.75 bpw SoA check vs CPU scalar reference!
    let soa_k = transpose_ptq1_to_soa_kmajor(sub_raw, n_rows, k_cols);
    let d_soa = DevMem::alloc(Arc::clone(&ctx.api), soa_k.len() * 4).unwrap();
    d_soa.copy_h2d(unsafe { std::slice::from_raw_parts(soa_k.as_ptr() as *const u8, soa_k.len() * 4) }).unwrap();
    let f_soa = ctx.fn_ptr("ptq1_soa_k_major_f32").unwrap();
    let mut psoa = d_soa.ptr;
    let mut px4 = d_x.ptr;
    let mut py4 = d_y.ptr;
    let mut a_soa: [*mut c_void; 5] = [
        (&mut psoa as *mut *mut c_void) as *mut c_void,
        (&mut px4 as *mut *mut c_void) as *mut c_void,
        (&mut py4 as *mut *mut c_void) as *mut c_void,
        (&mut nr as *mut i32) as *mut c_void,
        (&mut kc as *mut i32) as *mut c_void,
    ];
    unsafe { ctx.module.launch(f_soa, (n_rows.div_ceil(128) as u32, 1, 1), (128, 1, 1), 0, ctx.stream.raw, &mut a_soa).unwrap(); }
    ctx.stream.sync().unwrap();
    d_y.copy_d2h(unsafe { std::slice::from_raw_parts_mut(gpu_y.as_mut_ptr() as *mut u8, n_rows * 4) }).unwrap();
    for r in 0..n_rows {
        assert!((cpu_gemv[r] - gpu_y[r]).abs() < 1e-3, "soa gemv mismatch at {r}: {} vs {}", cpu_gemv[r], gpu_y[r]);
    }

    // Kernel E: Coalesced 1.75 bpw SoA 4-warp check!
    let f_soa4 = ctx.fn_ptr("ptq1_soa_k_major_4warp_f32").unwrap();
    unsafe { ctx.module.launch(f_soa4, (n_rows.div_ceil(32) as u32, 1, 1), (128, 1, 1), 0, ctx.stream.raw, &mut a_soa).unwrap(); }
    ctx.stream.sync().unwrap();
    d_y.copy_d2h(unsafe { std::slice::from_raw_parts_mut(gpu_y.as_mut_ptr() as *mut u8, n_rows * 4) }).unwrap();
    for r in 0..n_rows {
        assert!((cpu_gemv[r] - gpu_y[r]).abs() < 1e-3, "soa4 gemv mismatch at {r}: {} vs {}", cpu_gemv[r], gpu_y[r]);
    }
}

#[test]
fn monoid_cuda_arms_a1_to_a6_match_fp64_and_m00() {
    use half::f16;
    use memorphosis_core::attention_reference_fp64;

    let ctx = CudaContext::new().expect("CUDA init");
    let dev_props = ctx.api.device_properties().expect("device properties");
    println!(
        "GPU SM_COUNT={}, CC={}.{}, peak_bw={:.1} GB/s",
        dev_props.sm_count, dev_props.cc_major, dev_props.cc_minor, dev_props.peak_mem_bw_gb_s
    );
    assert_eq!(dev_props.sm_count, 70, "Expected 70 SMs on RTX 3080 12GB");

    let max_ctx = 3600usize;
    let n_q = 24usize;
    let n_kv = 4usize;
    let d_head = 256usize;
    let scale = 1.0f32 / 16.0f32;
    let max_rows = 4usize;

    // Deterministic f32 inputs matching Bonsai full-attention geometry
    let q_host: Vec<f32> = (0..max_rows * n_q * d_head)
        .map(|i| (((i * 17 + 5) % 199) as f32 - 99.0) * 0.025)
        .collect();
    let gate_host: Vec<f32> = (0..max_rows * n_q * d_head)
        .map(|i| (((i * 29 + 3) % 127) as f32 - 63.0) * 0.04)
        .collect();
    let k_host_u16: Vec<u16> = (0..max_ctx * n_kv * d_head)
        .map(|i| f16::from_f32((((i * 13 + 7) % 173) as f32 - 86.0) * 0.02).to_bits())
        .collect();
    let v_host_u16: Vec<u16> = (0..max_ctx * n_kv * d_head)
        .map(|i| f16::from_f32((((i * 31 + 11) % 167) as f32 - 83.0) * 0.022).to_bits())
        .collect();

    let d_q = DevMem::alloc(Arc::clone(&ctx.api), q_host.len() * 4).unwrap();
    let d_gate = DevMem::alloc(Arc::clone(&ctx.api), gate_host.len() * 4).unwrap();
    let d_k = DevMem::alloc(Arc::clone(&ctx.api), k_host_u16.len() * 2).unwrap();
    let d_v = DevMem::alloc(Arc::clone(&ctx.api), v_host_u16.len() * 2).unwrap();
    let d_out_m00 = DevMem::alloc(Arc::clone(&ctx.api), n_q * d_head * 4).unwrap();
    let d_out_mon = DevMem::alloc(Arc::clone(&ctx.api), max_rows * n_q * d_head * 4).unwrap();
    let d_tend = DevMem::alloc(Arc::clone(&ctx.api), 4).unwrap();

    d_q.copy_h2d(unsafe { std::slice::from_raw_parts(q_host.as_ptr() as *const u8, q_host.len() * 4) }).unwrap();
    d_gate.copy_h2d(unsafe { std::slice::from_raw_parts(gate_host.as_ptr() as *const u8, gate_host.len() * 4) }).unwrap();
    d_k.copy_h2d(unsafe { std::slice::from_raw_parts(k_host_u16.as_ptr() as *const u8, k_host_u16.len() * 2) }).unwrap();
    d_v.copy_h2d(unsafe { std::slice::from_raw_parts(v_host_u16.as_ptr() as *const u8, v_host_u16.len() * 2) }).unwrap();

    let p_stride = 64usize; // Supports up to 64 partitions cleanly (with empty tail partitions for bucket testing!)
    let d_pm = DevMem::alloc(Arc::clone(&ctx.api), max_rows * n_q * p_stride * 4).unwrap();
    let d_pl = DevMem::alloc(Arc::clone(&ctx.api), max_rows * n_q * p_stride * 4).unwrap();
    let d_pu = DevMem::alloc(Arc::clone(&ctx.api), max_rows * n_q * p_stride * d_head * 4).unwrap();

    let f_m00 = ctx.fn_ptr("gqa_flash_decode_dyn_fp16_f32").unwrap();
    let f_r1 = ctx.fn_ptr("monoid_attn_stage_a_r1_fp16").unwrap();
    let f_grp = ctx.fn_ptr("monoid_attn_stage_a_grouped_fp16").unwrap();
    let f_mrow = ctx.fn_ptr("monoid_attn_stage_a_multirow_fp16").unwrap();
    let f_sb = ctx.fn_ptr("monoid_attn_stage_b_merge_gate_fp16").unwrap();

    // 1. Check t_end = 0 fully-masked safety (MI-02 / MI-07)
    let te0 = 0i32;
    d_tend.copy_h2d(&te0.to_le_bytes()).unwrap();
    let mut pq = d_q.ptr;
    let mut pk = d_k.ptr;
    let mut pv = d_v.ptr;
    let mut ppm = d_pm.ptr;
    let mut ppl = d_pl.ptr;
    let mut ppu = d_pu.ptr;
    let mut pte = d_tend.ptr;
    let mut te_sc = 0i32;
    let mut tc = 128i32;
    let mut ps = p_stride as i32;
    let mut sc = scale;
    let mut rg = 6i32;
    let mut a_grp: [*mut c_void; 12] = [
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
    unsafe { ctx.module.launch(f_grp, (4, 4, 1), (32 * 6, 1, 1), 0, ctx.stream.raw, &mut a_grp).unwrap(); }
    let mut pga = d_gate.ptr;
    let mut po = d_out_mon.ptr;
    let mut a_sb: [*mut c_void; 9] = [
        (&mut ppm as *mut *mut c_void) as *mut c_void,
        (&mut ppl as *mut *mut c_void) as *mut c_void,
        (&mut ppu as *mut *mut c_void) as *mut c_void,
        (&mut pga as *mut *mut c_void) as *mut c_void,
        (&mut po as *mut *mut c_void) as *mut c_void,
        (&mut pte as *mut *mut c_void) as *mut c_void,
        (&mut te_sc as *mut i32) as *mut c_void,
        (&mut tc as *mut i32) as *mut c_void,
        (&mut ps as *mut i32) as *mut c_void,
    ];
    unsafe { ctx.module.launch(f_sb, (24, 1, 1), (256, 1, 1), 0, ctx.stream.raw, &mut a_sb).unwrap(); }
    ctx.stream.sync().unwrap();
    let mut mon_out = vec![1.0f32; n_q * d_head];
    d_out_mon.copy_d2h(unsafe { std::slice::from_raw_parts_mut(mon_out.as_mut_ptr() as *mut u8, n_q * d_head * 4) }).unwrap();
    assert!(mon_out.iter().all(|&v| v == 0.0), "t_end=0 did not produce exact zeros!");

    // 2. Compare all Arms (r in {1, 2, 3, 6}, C in {64, 128, 256, 512, 1024}) on non-aligned lengths
    let test_configs = [
        (1usize, 1usize, 64usize),
        (17, 2, 64),
        (129, 3, 64),
        (513, 6, 128),
        (513, 3, 256),
        (3584, 1, 128),
        (3584, 2, 128),
        (3584, 3, 256),
        (3584, 6, 128),
        (3584, 6, 512),
        (3584, 6, 1024),
    ];
    let mut m00_out = vec![0.0f32; n_q * d_head];
    let mut max_vs_fp64 = 0.0f64;
    let mut max_vs_m00 = 0.0f64;

    for &(len, r_g, tile_c) in &test_configs {
        let te_i = len as i32;
        d_tend.copy_h2d(&te_i.to_le_bytes()).unwrap();

        // Run M00 reference
        let mut ts = 0i32;
        let mut a_m00: [*mut c_void; 8] = [
            (&mut pq as *mut *mut c_void) as *mut c_void,
            (&mut pga as *mut *mut c_void) as *mut c_void,
            (&mut pk as *mut *mut c_void) as *mut c_void,
            (&mut pv as *mut *mut c_void) as *mut c_void,
            (&mut po as *mut *mut c_void) as *mut c_void,
            (&mut pte as *mut *mut c_void) as *mut c_void,
            (&mut ts as *mut i32) as *mut c_void,
            (&mut sc as *mut f32) as *mut c_void,
        ];
        let mut pm0 = d_out_m00.ptr;
        a_m00[4] = (&mut pm0 as *mut *mut c_void) as *mut c_void;
        unsafe { ctx.module.launch(f_m00, (24, 1, 1), (256, 1, 1), 0, ctx.stream.raw, &mut a_m00).unwrap(); }
        ctx.stream.sync().unwrap();
        d_out_m00.copy_d2h(unsafe { std::slice::from_raw_parts_mut(m00_out.as_mut_ptr() as *mut u8, n_q * d_head * 4) }).unwrap();

        // Launch MONOID Stage A with extra bucket empty partition (+2)
        let p_launch = len.div_ceil(tile_c) + 2;
        assert!(p_launch <= p_stride);
        tc = tile_c as i32;
        rg = r_g as i32;
        if r_g == 1 {
            let mut a_r1: [*mut c_void; 11] = [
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
            unsafe { ctx.module.launch(f_r1, (4, p_launch as u32, 6), (32, 1, 1), 0, ctx.stream.raw, &mut a_r1).unwrap(); }
        } else {
            let mut a_grp_i: [*mut c_void; 12] = [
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
                ctx.module
                    .launch(f_grp, (4, p_launch as u32, (6 / r_g) as u32), ((32 * r_g) as u32, 1, 1), 0, ctx.stream.raw, &mut a_grp_i)
                    .unwrap();
            }
        }
        unsafe { ctx.module.launch(f_sb, (24, 1, 1), (256, 1, 1), 0, ctx.stream.raw, &mut a_sb).unwrap(); }
        ctx.stream.sync().unwrap();
        d_out_mon.copy_d2h(unsafe { std::slice::from_raw_parts_mut(mon_out.as_mut_ptr() as *mut u8, n_q * d_head * 4) }).unwrap();

        for i in 0..n_q * d_head {
            let d = (mon_out[i] - m00_out[i]).abs() as f64;
            max_vs_m00 = max_vs_m00.max(d);
            assert!(d < 5e-5, "len={len} r={r_g} C={tile_c} idx={i} diff vs M00={d}");
        }

        // Also check direct FP64 reference on heads 0 and 19 for len <= 513
        if len <= 513 {
            for qh in [0usize, 19usize] {
                let kvh = qh / 6;
                let mut scores = Vec::with_capacity(len);
                let mut vals = Vec::with_capacity(len);
                let mask = vec![true; len];
                for t in 0..len {
                    let mut dot = 0.0f32;
                    let base = (t * n_kv + kvh) * d_head;
                    let mut v_arr = [0.0f32; 256];
                    for d in 0..256 {
                        let kf = f16::from_bits(k_host_u16[base + d]).to_f32();
                        v_arr[d] = f16::from_bits(v_host_u16[base + d]).to_f32();
                        dot += q_host[qh * 256 + d] * kf;
                    }
                    scores.push(dot * scale);
                    vals.push(v_arr);
                }
                let ref64 = attention_reference_fp64(&scores, &vals, &mask).unwrap().unwrap();
                for d in 0..256 {
                    let sig = 1.0f64 / (1.0f64 + (-gate_host[qh * 256 + d] as f64).exp());
                    let exp_val = ref64[d] * sig;
                    let err = ((mon_out[qh * 256 + d] as f64) - exp_val).abs();
                    max_vs_fp64 = max_vs_fp64.max(err);
                    assert!(err < 5e-5, "FP64 mismatch len={len} qh={qh} d={d}: {err}");
                }
            }
        }
    }

    // 3. Verify Arm A6 multi-row (n_rows=4, r=3, C=128) causal masking vs FP64 reference!
    let len_m = 200usize;
    let mut nr = 4i32;
    let mut causal = 1i32;
    tc = 128i32;
    rg = 3i32;
    let p_m = len_m.div_ceil(128);
    let te_m = len_m as i32;
    d_tend.copy_h2d(&te_m.to_le_bytes()).unwrap();
    let mut a_mrow: [*mut c_void; 14] = [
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
        ctx.module
            .launch(f_mrow, (4, p_m as u32, 2), (32 * 3, 1, 1), 0, ctx.stream.raw, &mut a_mrow)
            .unwrap();
        ctx.module
            .launch(f_sb, (24, nr as u32, 1), (256, 1, 1), 0, ctx.stream.raw, &mut a_sb)
            .unwrap();
    }
    ctx.stream.sync().unwrap();
    let mut mrow_out = vec![0.0f32; (nr as usize) * n_q * d_head];
    d_out_mon
        .copy_d2h(unsafe { std::slice::from_raw_parts_mut(mrow_out.as_mut_ptr() as *mut u8, mrow_out.len() * 4) })
        .unwrap();
    for r in 0..4usize {
        let row_end = len_m - (3 - r);
        let qh = 5usize;
        let kvh = 0usize;
        let mut scores = Vec::with_capacity(row_end);
        let mut vals = Vec::with_capacity(row_end);
        let mask = vec![true; row_end];
        for t in 0..row_end {
            let mut dot = 0.0f32;
            let base = (t * n_kv + kvh) * d_head;
            let mut v_arr = [0.0f32; 256];
            for d in 0..256 {
                let kf = f16::from_bits(k_host_u16[base + d]).to_f32();
                v_arr[d] = f16::from_bits(v_host_u16[base + d]).to_f32();
                dot += q_host[(r * n_q + qh) * 256 + d] * kf;
            }
            scores.push(dot * scale);
            vals.push(v_arr);
        }
        let ref64 = attention_reference_fp64(&scores, &vals, &mask).unwrap().unwrap();
        for (d, &r_val) in ref64.iter().enumerate() {
            let idx = (r * n_q + qh) * 256 + d;
            let sig = 1.0f64 / (1.0f64 + (-gate_host[idx] as f64).exp());
            let err = ((mrow_out[idx] as f64) - r_val * sig).abs();
            max_vs_fp64 = max_vs_fp64.max(err);
            assert!(err < 5e-5, "A6 multirow r={r} d={d} err={err}");
        }
    }

    println!("ALL MONOID CUDA parity checks passed! max_vs_m00={max_vs_m00:.3e}, max_vs_fp64={max_vs_fp64:.3e}");
}
