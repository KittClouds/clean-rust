//! C01 Camp 01/02: arithmetic observatory for the frozen packed-Q4 projections (GPU primitives).
use std::fs::{self, File};
use std::io::Write;
use std::path::Path;
use std::time::Instant;

use crystallis_core::{
    F32LinearWeight, JinaFp16Checkpoint, DEFAULT_JINA_ROOT, HIDDEN_SIZE, INTERMEDIATE_SIZE, ProjKind,
};
use crystallis_cuda::arith::{Arm, ArithCtx, Dev, MatSet, MmaCfg};
use crystallis_engine::{load_corpus_spans, load_jina_tokenizer, tokenize_with_prefix};
use crystallis_quant::{
    quantize_linear_matrix, QuantConfig, QuantizedLinear, ScalarCodebook, ScaleOptMode,
    SignedBlockHadamard, SplitMix64, DEFAULT_ROTATION_SEED,
};
use half::f16;
use rayon::prelude::*;
use serde_json::json;

type Res<T> = Result<T, Box<dyn std::error::Error>>;

const GATE_A_REL_L2: f64 = 1.0e-3;
const GATE_A_MAX_OVER_MAXREF: f64 = 2.0e-3;
const WARMUP: usize = 5;
const REPS: usize = 30;
const COPIES: usize = 12;
const MSWEEP: [usize; 9] = [8, 14, 16, 32, 64, 128, 256, 496, 512];
const GATE_M: [usize; 4] = [1, 14, 17, 496];

fn gauss(rng: &mut SplitMix64) -> f64 {
    let u1 = ((rng.next_u64() >> 11) as f64 + 0.5) / (1u64 << 53) as f64;
    let u2 = ((rng.next_u64() >> 11) as f64) / (1u64 << 53) as f64;
    (-2.0 * u1.ln()).sqrt() * (2.0 * std::f64::consts::PI * u2).cos()
}

fn quant_c5(w: &F32LinearWeight, rot: &SignedBlockHadamard, cb: &ScalarCodebook) -> QuantizedLinear {
    let cfg = QuantConfig {
        bits: 4,
        group_size: 256,
        rotate: true,
        codebook_kind: cb.kind,
        scale_mode: ScaleOptMode::AlternatingMse,
        opt_iters: 8,
        qjl_residual: false,
        round_scale_to_f16: true,
        seed: DEFAULT_ROTATION_SEED,
    };
    quantize_linear_matrix(w, &cfg, Some(rot), cb.clone(), None, None)
}

/// Operand models A..D (see ARITHMETIC-CONTRACT.md): returns `[N*K]` FP64 weights.
fn weights_f64(mats: &[&QuantizedLinear], model: char) -> Vec<f64> {
    let k = mats[0].in_dim;
    let ng = k / 256;
    let n: usize = mats.iter().map(|m| m.out_dim).sum();
    let mut out = vec![0.0f64; n * k];
    let mut row0 = 0usize;
    for m in mats {
        let cents = &m.codebook.centroids;
        out[row0 * k..(row0 + m.out_dim) * k]
            .par_chunks_mut(k)
            .enumerate()
            .for_each(|(r, dst)| {
                for g in 0..ng {
                    let gi = r * ng + g;
                    let s_h = f16::from_bits(m.scales_f16[gi]);
                    let s32 = s_h.to_f32();
                    let src = &m.packed_codes[gi * 128..(gi + 1) * 128];
                    for j in 0..256 {
                        let b = src[j / 2];
                        let z = if j % 2 == 0 { b & 15 } else { b >> 4 } as usize;
                        let c32 = cents[z];
                        let v = match model {
                            'A' => f64::from(s32) * f64::from(c32),
                            'B' => f64::from(f16::from_f32(s32 * c32).to_f32()),
                            'C' => f64::from(s32) * f64::from(f16::from_f32(c32).to_f32()),
                            'D' => f64::from(f16::from_f32(s32 * f16::from_f32(c32).to_f32()).to_f32()),
                            _ => unreachable!(),
                        };
                        dst[g * 256 + j] = v;
                    }
                }
            });
        row0 += m.out_dim;
    }
    out
}

fn w16_bits(mats: &[&QuantizedLinear]) -> Vec<u16> {
    let k = mats[0].in_dim;
    let n: usize = mats.iter().map(|m| m.out_dim).sum();
    let mut out = vec![0u16; n * k];
    let mut row0 = 0usize;
    for m in mats {
        out[row0 * k..(row0 + m.out_dim) * k]
            .par_chunks_mut(k)
            .enumerate()
            .for_each(|(r, dst)| {
                let mut tmp = vec![0.0f32; k];
                m.decode_row_into(r, &mut tmp);
                for (o, v) in dst.iter_mut().zip(&tmp) {
                    *o = f16::from_f32(*v).to_bits();
                }
            });
        row0 += m.out_dim;
    }
    out
}

fn gemm_f64(x: &[f64], m: usize, k: usize, w: &[f64], n: usize) -> Vec<f64> {
    let mut y = vec![0.0f64; m * n];
    y.par_chunks_mut(n).enumerate().for_each(|(mi, yr)| {
        let xr = &x[mi * k..(mi + 1) * k];
        for (ni, o) in yr.iter_mut().enumerate() {
            let wr = &w[ni * k..(ni + 1) * k];
            let (mut a0, mut a1, mut a2, mut a3) = (0.0, 0.0, 0.0, 0.0);
            for (xc, wc) in xr.chunks_exact(4).zip(wr.chunks_exact(4)) {
                a0 += xc[0] * wc[0];
                a1 += xc[1] * wc[1];
                a2 += xc[2] * wc[2];
                a3 += xc[3] * wc[3];
            }
            *o = (a0 + a1) + (a2 + a3);
        }
    });
    y
}

struct Cmp {
    rel_l2: f64,
    max_abs: f64,
    max_over_maxref: f64,
}

fn cmp(a: &[f64], r: &[f64]) -> Cmp {
    let (mut num, mut den, mut mx, mut mref) = (0.0f64, 0.0f64, 0.0f64, 0.0f64);
    for (x, y) in a.iter().zip(r) {
        let d = x - y;
        num += d * d;
        den += y * y;
        mx = mx.max(d.abs());
        mref = mref.max(y.abs());
    }
    Cmp { rel_l2: (num / den.max(1e-300)).sqrt(), max_abs: mx, max_over_maxref: mx / mref.max(1e-300) }
}

fn arm_model(arm: Arm) -> char {
    match arm {
        Arm::G1Simt => 'A',
        Arm::G2Cublas | Arm::G3DecodeCublas => 'B',
        Arm::Mma(c) => if c.scale_after { 'C' } else { 'D' },
    }
}

fn arm_label(arm: Arm) -> String {
    match arm {
        Arm::G1Simt => "G1_simt_c00".into(),
        Arm::G2Cublas => "G2_recon_fp16_cublas".into(),
        Arm::G3DecodeCublas => "G3_projlocal_decode_cublas".into(),
        Arm::Mma(c) => format!("G{}_{}", if c.frag_layout { 5 } else { 4 }, c.label()),
    }
}

struct Shape {
    name: &'static str,
    mats: Vec<QuantizedLinear>,
    w0: Vec<f64>, // original (unrotated) FP32 weights widened, [N,K]
    n: usize,
    k: usize,
}

struct Fixture {
    name: &'static str,
    x_unrot: Vec<f64>, // [MMAX, K] unrotated
    x16: Vec<u16>,     // rotated FP16 bits [MMAX, K]
    xp64: Vec<f64>,    // rotated FP16 values widened
}

fn make_fixture(name: &'static str, xu: Vec<f32>, k: usize, rot: &SignedBlockHadamard) -> Fixture {
    let mmax = xu.len() / k;
    let mut rotd = xu.clone();
    rotd.par_chunks_mut(k).for_each(|r| rot.forward_f32(r));
    let x16: Vec<u16> = rotd.iter().map(|&v| f16::from_f32(v).to_bits()).collect();
    let xp64: Vec<f64> = x16.iter().map(|&b| f64::from(f16::from_bits(b).to_f32())).collect();
    Fixture { name, x_unrot: xu.iter().map(|&v| f64::from(v)).collect(), x16, xp64 }
}

fn mma_cfgs_for(k: usize) -> Vec<MmaCfg> {
    let mut v = Vec::new();
    for &(frag, sa) in &[(false, true), (true, true), (true, false)] {
        for &wm in &[1u32, 2, 4] {
            for &nt in &[1u32, 2, 4] {
                v.push(MmaCfg { wm, nt, nwarp: 4, frag_layout: frag, scale_after: sa, splitk: 1 });
            }
        }
    }
    let sk = if k == 768 { 3 } else { 4 };
    for &(wm, nt) in &[(1u32, 1u32), (1, 2), (2, 1), (2, 2)] {
        v.push(MmaCfg { wm, nt, nwarp: 4, frag_layout: true, scale_after: true, splitk: sk });
    }
    v
}

fn pct(sorted: &[f64], p: f64) -> f64 {
    let idx = ((sorted.len() - 1) as f64 * p).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

pub fn run(deliv: &Path, art_dir: &Path) -> Res<()> {
    let t_all = Instant::now();
    fs::create_dir_all(deliv)?;
    let mut raw = File::create(deliv.join("RAW-MEASUREMENTS.jsonl"))?;
    let mut ctx = ArithCtx::new()?;
    let (free0, total0) = ctx.free_vram();
    println!("GPU free/total VRAM before: {} / {} MiB", free0 >> 20, total0 >> 20);
    if free0 < (2usize << 30) {
        return Err("resource guard: < 2 GiB free VRAM; aborting".into());
    }
    println!("device: {:?}", ctx.device);

    let model_root = Path::new(DEFAULT_JINA_ROOT);
    let ckpt = JinaFp16Checkpoint::open(model_root)?;
    let (_, _, _, layers) = ckpt.load_all_layers_f32()?;
    let layer_idx = 6usize;
    let lw = &layers[layer_idx];
    let rot768 = SignedBlockHadamard::new(HIDDEN_SIZE, 256, DEFAULT_ROTATION_SEED);
    let rot3072 = SignedBlockHadamard::new(INTERMEDIATE_SIZE, 256, DEFAULT_ROTATION_SEED);
    let cb = ScalarCodebook::gaussian_lloyd_max(4);

    let t_q = Instant::now();
    let mk = |kinds: &[ProjKind], name: &'static str| -> Shape {
        let mut mats = Vec::new();
        let mut w0: Vec<f64> = Vec::new();
        let mut k = 0;
        for &kind in kinds {
            let w = lw.proj(kind);
            k = w.in_dim;
            let rot = if w.in_dim == 768 { &rot768 } else { &rot3072 };
            mats.push(quant_c5(w, rot, &cb));
            w0.extend(w.data.iter().map(|&v| f64::from(v)));
        }
        let n: usize = mats.iter().map(|m| m.out_dim).sum();
        Shape { name, mats, w0, n, k }
    };
    let shapes = vec![
        mk(&[ProjKind::Q, ProjKind::K, ProjKind::V], "QKV"),
        mk(&[ProjKind::O], "O"),
        mk(&[ProjKind::Gate, ProjKind::Up], "GATEUP"),
        mk(&[ProjKind::Down], "DOWN"),
    ];
    println!("quantized layer {layer_idx} (C5 recipe) in {:.1}s; shapes: {:?}", t_q.elapsed().as_secs_f64(),
        shapes.iter().map(|s| (s.name, s.k, s.n)).collect::<Vec<_>>());

    // ---------- real activation fixture (layer-0 attention input) ----------
    let tok = load_jina_tokenizer(model_root, 1024)?;
    let hybrid = Path::new(r"C:\code land\clean-rust\experiments\phoenix-hybrid-01");
    let spans = load_corpus_spans(&hybrid.join("corpus").join("authorized_corpus.json"))?;
    let texts: Vec<String> = spans.iter().take(60).map(|s| format!("Document: {}", s.text)).collect();
    let ids = tokenize_with_prefix(&tok, "", &texts)?;
    let flat: Vec<u32> = ids.into_iter().flatten().collect();
    let embed = ckpt.load_embed_table_f16()?;
    let mmax = 512usize;
    assert!(flat.len() >= mmax);
    let in_norm0 = &layers[0].in_norm;
    let mut real_x = vec![0.0f32; mmax * HIDDEN_SIZE];
    for (r, &t) in flat.iter().take(mmax).enumerate() {
        let e: Vec<f32> = (0..HIDDEN_SIZE).map(|j| f16::from_bits(embed[t as usize * HIDDEN_SIZE + j]).to_f32()).collect();
        let ms: f32 = e.iter().map(|v| v * v).sum::<f32>() / HIDDEN_SIZE as f32;
        let inv = 1.0 / (ms + 1e-5).sqrt();
        for j in 0..HIDDEN_SIZE {
            real_x[r * HIDDEN_SIZE + j] = e[j] * inv * in_norm0[j];
        }
    }
    drop(embed);

    let fixtures_for = |k: usize, rot: &SignedBlockHadamard| -> Vec<Fixture> {
        let mut rng = SplitMix64::new(20261213 ^ k as u64);
        let g: Vec<f32> = (0..mmax * k).map(|_| gauss(&mut rng) as f32).collect();
        let mut o = g.clone();
        for v in o.iter_mut() {
            *v *= 0.5;
            if rng.next_u64() % 100 == 0 { *v *= 40.0; }
        }
        let mut fx = vec![make_fixture("gauss", g.clone(), k, rot), make_fixture("outlier", o, k, rot)];
        if k == HIDDEN_SIZE {
            fx.push(make_fixture("real_l0_attn_in", real_x.clone(), k, rot));
        } else {
            let sw: Vec<f32> = (0..mmax * k).map(|i| g[i] * (gauss(&mut rng) as f32) * 0.5).collect();
            fx.push(make_fixture("swiglu_like", sw, k, rot));
        }
        fx
    };

    // ---------- device matrix sets ----------
    let t_up = Instant::now();
    let mut sets: Vec<Vec<MatSet>> = Vec::new();
    for sh in &shapes {
        let refs: Vec<&QuantizedLinear> = sh.mats.iter().collect();
        let w16 = w16_bits(&refs);
        let mut v = Vec::new();
        for _ in 0..COPIES {
            v.push(ctx.make_matset(&refs, &w16)?);
        }
        sets.push(v);
    }
    let (free1, _) = ctx.free_vram();
    println!("uploaded {COPIES} copies x 4 shapes in {:.1}s; VRAM used by sets {} MiB", t_up.elapsed().as_secs_f64(), (free0 - free1) >> 20);

    // ---------- Gate A ----------
    println!("=== GATE A: primitive arithmetic correctness ===");
    let mut gate_rows = Vec::new();
    let mut gate_fail = 0usize;
    let mut gate_total = 0usize;
    let mut resources_rows = Vec::new();
    let mut all_arms_by_shape: Vec<Vec<Arm>> = Vec::new();
    for sh in &shapes {
        let mut arms = vec![Arm::G1Simt, Arm::G2Cublas, Arm::G3DecodeCublas];
        arms.extend(mma_cfgs_for(sh.k).into_iter().map(Arm::Mma));
        all_arms_by_shape.push(arms);
    }
    {
        // compile everything + record kernel resources once
        let mut seen = std::collections::HashSet::new();
        for arms in &all_arms_by_shape {
            for &a in arms {
                if !seen.insert(format!("{:?}", a)) { continue; }
                match ctx.resources(a) {
                    Ok(Some(r)) => resources_rows.push(json!({"arm": arm_label(a), "resources": r})),
                    Ok(None) => {}
                    Err(e) => resources_rows.push(json!({"arm": arm_label(a), "compile_error": e.to_string()})),
                }
            }
        }
    }
    for (si, sh) in shapes.iter().enumerate() {
        let refs: Vec<&QuantizedLinear> = sh.mats.iter().collect();
        let rot = if sh.k == 768 { &rot768 } else { &rot3072 };
        let fxs = fixtures_for(sh.k, rot);
        let wmodels: Vec<(char, Vec<f64>)> = ['A', 'B', 'C', 'D'].iter().map(|&c| (c, weights_f64(&refs, c))).collect();
        let xd = ctx.upload(&vec![0u8; mmax * sh.k * 2])?;
        let yd = ctx.alloc(mmax * sh.n * 2)?;
        for fx in &fxs {
            for &m in &GATE_M {
                let xp = &fx.xp64[..m * sh.k];
                let xu = &fx.x_unrot[..m * sh.k];
                let y0 = gemm_f64(xu, m, sh.k, &sh.w0, sh.n);
                let yq = gemm_f64(xp, m, sh.k, &wmodels[0].1, sh.n);
                let mut ya: std::collections::HashMap<char, Vec<f64>> = std::collections::HashMap::new();
                for (c, w) in &wmodels {
                    ya.insert(*c, if *c == 'A' { yq.clone() } else { gemm_f64(xp, m, sh.k, w, sh.n) });
                }
                let q_vs_0 = cmp(&yq, &y0);
                // upload activations
                let xb: &[u8] = bytemuck::cast_slice(&fx.x16[..m * sh.k]);
                // re-create buffer sized exactly (cheap) to catch OOB reads
                let xd_exact = ctx.upload(xb)?;
                for &arm in &all_arms_by_shape[si] {
                    let model = arm_model(arm);
                    let yref = &ya[&model];
                    ctx.run(arm, &sets[si][0], &xd_exact, &yd, m)?;
                    ctx.sync()?;
                    let mut out = vec![0u8; m * sh.n * 2];
                    ctx.download(&yd, &mut out)?;
                    let yk: Vec<f64> = bytemuck::cast_slice::<u8, u16>(&out).iter().map(|&b| f64::from(f16::from_bits(b).to_f32())).collect();
                    let k_vs_a = cmp(&yk, yref);
                    let a_vs_q = cmp(yref, &yq);
                    let k_vs_0 = cmp(&yk, &y0);
                    let pass = k_vs_a.rel_l2 <= GATE_A_REL_L2 && k_vs_a.max_over_maxref <= GATE_A_MAX_OVER_MAXREF && yk.iter().all(|v| v.is_finite());
                    gate_total += 1;
                    if !pass { gate_fail += 1; }
                    gate_rows.push(json!({
                        "shape": sh.name, "fixture": fx.name, "M": m, "arm": arm_label(arm), "operand_model": model.to_string(),
                        "relL2_YK_vs_YA": k_vs_a.rel_l2, "maxabs_YK_vs_YA": k_vs_a.max_abs, "max_over_maxref": k_vs_a.max_over_maxref,
                        "relL2_YA_vs_YQ_operand": a_vs_q.rel_l2, "relL2_YQ_vs_Y0_quant": q_vs_0.rel_l2, "relL2_YK_vs_Y0_total": k_vs_0.rel_l2,
                        "pass": pass,
                    }));
                    if !pass {
                        println!("  GATE-A FAIL {} {} M={} {}: relL2={:.3e} max/maxref={:.3e}", sh.name, fx.name, m, arm_label(arm), k_vs_a.rel_l2, k_vs_a.max_over_maxref);
                    }
                }
            }
        }
        drop(xd);
        println!("  gate A {} done ({} cumulative cells, {} failures)", sh.name, gate_total, gate_fail);
    }

    // ---------- Gate A edge controls on QKV ----------
    println!("=== GATE A edge controls ===");
    let mut edge_rows = Vec::new();
    {
        let sh = &shapes[0];
        let refs: Vec<&QuantizedLinear> = sh.mats.iter().collect();
        let fx = &fixtures_for(sh.k, &rot768)[0];
        let edge_arms: Vec<Arm> = all_arms_by_shape[0].clone();
        // (1) all-zero activations
        let zero = vec![0u8; 17 * sh.k * 2];
        let xz = ctx.upload(&zero)?;
        let yd = ctx.alloc(17 * sh.n * 2)?;
        let mut zero_ok = true;
        for &a in &edge_arms {
            ctx.run(a, &sets[0][0], &xz, &yd, 17)?;
            ctx.sync()?;
            let mut out = vec![0u8; 17 * sh.n * 2];
            ctx.download(&yd, &mut out)?;
            if bytemuck::cast_slice::<u8, u16>(&out).iter().any(|&b| (b & 0x7fff) != 0) { zero_ok = false; println!("  zero-input FAIL {}", arm_label(a)); }
        }
        edge_rows.push(json!({"control": "all_zero_activations_M17", "pass": zero_ok}));
        // (2) NaN in one row only
        let mut xn = fx.x16[..17 * sh.k].to_vec();
        for j in 0..sh.k { xn[5 * sh.k + j] = 0x7e00; }
        let xnd = ctx.upload(bytemuck::cast_slice(&xn))?;
        let wm = weights_f64(&refs, 'C');
        let wb = weights_f64(&refs, 'B');
        let wa = weights_f64(&refs, 'A');
        let wd = weights_f64(&refs, 'D');
        let mut nan_ok = true;
        let mut nan_detail = Vec::new();
        for &a in &edge_arms {
            ctx.run(a, &sets[0][0], &xnd, &yd, 17)?;
            ctx.sync()?;
            let mut out = vec![0u8; 17 * sh.n * 2];
            ctx.download(&yd, &mut out)?;
            let yk: Vec<f64> = bytemuck::cast_slice::<u8, u16>(&out).iter().map(|&b| f64::from(f16::from_bits(b).to_f32())).collect();
            let row5_nan = (0..sh.n).all(|j| yk[5 * sh.n + j].is_nan());
            let mut leak = false;
            for r in 0..17 { if r != 5 && (0..sh.n).any(|j| !yk[r * sh.n + j].is_finite()) { leak = true; } }
            // correctness of a clean row (row 3)
            let w = match arm_model(a) { 'A' => &wa, 'B' => &wb, 'C' => &wm, _ => &wd };
            let xr: Vec<f64> = fx.xp64[3 * sh.k..4 * sh.k].to_vec();
            let yr = gemm_f64(&xr, 1, sh.k, w, sh.n);
            let c = cmp(&yk[3 * sh.n..4 * sh.n], &yr);
            let ok = row5_nan && !leak && c.rel_l2 <= GATE_A_REL_L2;
            if !ok { nan_ok = false; nan_detail.push(json!({"arm": arm_label(a), "row5_nan": row5_nan, "leak": leak, "clean_row_relL2": c.rel_l2})); }
        }
        edge_rows.push(json!({"control": "nan_row_isolation_M17", "pass": nan_ok, "failures": nan_detail}));
        // (3) tile-tail output width N=760
        let mut qt = sh.mats[0].clone();
        qt.out_dim = 760;
        qt.packed_codes.truncate(760 * 3 * 128);
        qt.scales_f16.truncate(760 * 3);
        let rt: Vec<&QuantizedLinear> = vec![&qt];
        let w16t = w16_bits(&rt);
        let mst = ctx.make_matset(&rt, &w16t)?;
        let ytd = ctx.alloc(17 * 760 * 2)?;
        let xt = ctx.upload(bytemuck::cast_slice(&fx.x16[..17 * sh.k]))?;
        let mut tail_ok = true;
        let mut tail_detail = Vec::new();
        for &a in &edge_arms {
            if let Arm::Mma(c) = a { if c.splitk > 1 { /* split-K shape already covered */ } }
            ctx.run(a, &mst, &xt, &ytd, 17)?;
            ctx.sync()?;
            let mut out = vec![0u8; 17 * 760 * 2];
            ctx.download(&ytd, &mut out)?;
            let yk: Vec<f64> = bytemuck::cast_slice::<u8, u16>(&out).iter().map(|&b| f64::from(f16::from_bits(b).to_f32())).collect();
            let w = weights_f64(&rt, arm_model(a));
            let yr = gemm_f64(&fx.xp64[..17 * sh.k], 17, sh.k, &w, 760);
            let c = cmp(&yk, &yr);
            if !(c.rel_l2 <= GATE_A_REL_L2 && c.max_over_maxref <= GATE_A_MAX_OVER_MAXREF) {
                tail_ok = false;
                tail_detail.push(json!({"arm": arm_label(a), "relL2": c.rel_l2}));
            }
        }
        edge_rows.push(json!({"control": "tile_tail_N760_M17", "pass": tail_ok, "failures": tail_detail}));
        // (4) synthetic uniform codes + log-uniform scales incl. zero groups, all 16 codes
        let mut sq = sh.mats[0].clone();
        let mut rng = SplitMix64::new(777);
        for b in sq.packed_codes.iter_mut() { *b = (rng.next_u64() & 0xff) as u8; }
        for s in sq.scales_f16.iter_mut() {
            let u = (rng.next_u64() >> 11) as f64 / (1u64 << 53) as f64;
            *s = if rng.next_u64() % 20 == 0 { 0 } else { f16::from_f64(10f64.powf(-3.0 + 3.6 * u)).to_bits() };
        }
        let rs: Vec<&QuantizedLinear> = vec![&sq];
        let w16s = w16_bits(&rs);
        let mss = ctx.make_matset(&rs, &w16s)?;
        let ysd = ctx.alloc(17 * 768 * 2)?;
        let mut syn_ok = true;
        let mut syn_detail = Vec::new();
        for &a in &edge_arms {
            ctx.run(a, &mss, &xt, &ysd, 17)?;
            ctx.sync()?;
            let mut out = vec![0u8; 17 * 768 * 2];
            ctx.download(&ysd, &mut out)?;
            let yk: Vec<f64> = bytemuck::cast_slice::<u8, u16>(&out).iter().map(|&b| f64::from(f16::from_bits(b).to_f32())).collect();
            let w = weights_f64(&rs, arm_model(a));
            let yr = gemm_f64(&fx.xp64[..17 * sh.k], 17, sh.k, &w, 768);
            let c = cmp(&yk, &yr);
            if !(c.rel_l2 <= GATE_A_REL_L2 && c.max_over_maxref <= GATE_A_MAX_OVER_MAXREF) {
                syn_ok = false;
                syn_detail.push(json!({"arm": arm_label(a), "relL2": c.rel_l2, "max_over_maxref": c.max_over_maxref}));
            }
        }
        edge_rows.push(json!({"control": "synthetic_uniform_codes_loguniform_scales_zero_groups", "pass": syn_ok, "failures": syn_detail}));
        // (5) determinism
        let xd2 = ctx.upload(bytemuck::cast_slice(&fx.x16[..496 * sh.k]))?;
        let yd2 = ctx.alloc(496 * sh.n * 2)?;
        let mut det_ok = true;
        for &a in &edge_arms {
            let mut prev: Option<Vec<u8>> = None;
            for _ in 0..3 {
                ctx.run(a, &sets[0][0], &xd2, &yd2, 496)?;
                ctx.sync()?;
                let mut out = vec![0u8; 496 * sh.n * 2];
                ctx.download(&yd2, &mut out)?;
                if let Some(p) = &prev { if *p != out { det_ok = false; println!("  nondeterministic {}", arm_label(a)); } }
                prev = Some(out);
            }
        }
        edge_rows.push(json!({"control": "bitwise_determinism_3x_M496", "pass": det_ok}));
    }
    let edge_all_pass = edge_rows.iter().all(|r| r["pass"].as_bool().unwrap_or(false));
    println!("Gate A grid: {} cells, {} failures; edge controls all pass = {}", gate_total, gate_fail, edge_all_pass);
    for r in &edge_rows { println!("  edge {}: pass={}", r["control"], r["pass"]); }

    // ---------- timing atlas ----------
    println!("=== TIMING ATLAS (event-timed, {COPIES} weight copies, {REPS} reps) ===");
    let mut atlas = Vec::new();
    let xmax = ctx.upload(&vec![0u8; mmax * 3072 * 2])?;
    let ymax = ctx.alloc(mmax * 6144 * 2)?;
    // seed the activation buffer with real-ish data to avoid denormal/zero shortcuts
    for (si, sh) in shapes.iter().enumerate() {
        let rot = if sh.k == 768 { &rot768 } else { &rot3072 };
        let fx = &fixtures_for(sh.k, rot)[0];
        let xs = ctx.upload(bytemuck::cast_slice(&fx.x16))?;
        let arms = &all_arms_by_shape[si];
        for &m in &MSWEEP {
            let mut samples: Vec<Vec<f64>> = vec![Vec::new(); arms.len()];
            let batch = COPIES;
            for rep in 0..(WARMUP + REPS) {
                for (ai, &a) in arms.iter().enumerate() {
                    let t = ctx.time_batch(a, &sets[si], &xs, &ymax, m, batch)?;
                    if rep >= WARMUP {
                        samples[ai].push(t);
                        writeln!(raw, "{}", json!({"experiment":"gpu_primitive","shape":sh.name,"M":m,"arm":arm_label(a),"rep":rep-WARMUP,"ms_per_projection":t,"batch":batch}))?;
                    }
                }
            }
            for (ai, &a) in arms.iter().enumerate() {
                let mut s = samples[ai].clone();
                s.sort_by(|x, y| x.total_cmp(y));
                let mean = s.iter().sum::<f64>() / s.len() as f64;
                let flops = 2.0 * m as f64 * sh.n as f64 * sh.k as f64;
                atlas.push(json!({
                    "shape": sh.name, "N": sh.n, "K": sh.k, "M": m, "arm": arm_label(a),
                    "ctas": ctx.cta_count(a, m, sh.n),
                    "min_ms": s[0], "p50_ms": pct(&s, 0.5), "p95_ms": pct(&s, 0.95), "mean_ms": mean,
                    "tflops_at_p50_calculated": flops / (pct(&s, 0.5) * 1e-3) / 1e12,
                }));
            }
        }
        println!("  timing {} done ({:.0}s elapsed)", sh.name, t_all.elapsed().as_secs_f64());
    }
    drop(xmax);

    let (free2, _) = ctx.free_vram();
    fs::write(
        deliv.join("GPU-KERNEL-ATLAS.json"),
        serde_json::to_string_pretty(&json!({
            "campaign": "crystallis-c01-arithmetic-crystal-v01",
            "labels": {"measured": "event-timed latency, driver resource attributes", "calculated": "ctas, tflops_at_p50, flops", "unavailable": "hardware counters (achieved occupancy, L2 hit rate, bank conflicts): no profiler available"},
            "device_attributes_measured": ctx.device,
            "recipe_used_for_primitives": "C5 (rotated Gaussian Lloyd-Max, G=256, alternating MSE scale, f16 scales), real layer 6 tensors; arithmetic cost is recipe-independent",
            "protocol": {"warmup": WARMUP, "reps": REPS, "weight_copies": COPIES, "m_sweep": MSWEEP, "gate_a": {"rel_l2": GATE_A_REL_L2, "max_over_maxref": GATE_A_MAX_OVER_MAXREF}},
            "kernel_resources_measured": resources_rows,
            "gate_a_summary": {"cells": gate_total, "failures": gate_fail, "edge_controls_all_pass": edge_all_pass, "edge_controls": edge_rows},
            "gate_a_cells": gate_rows,
            "timing_cells": atlas,
            "vram_used_by_primitive_sets_mib": (free0 - free1) >> 20,
            "vram_free_at_end_mib": free2 >> 20,
        }))?,
    )?;
    println!("wrote GPU-KERNEL-ATLAS.json; total {:.0}s", t_all.elapsed().as_secs_f64());
    let _ = art_dir;
    let _ = (Dev::bytes as fn(&Dev) -> usize, 0);
    Ok(())
}
