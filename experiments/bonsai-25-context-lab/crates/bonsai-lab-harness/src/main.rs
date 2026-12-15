use std::time::Instant;

use anyhow::Result;
use serde::Serialize;
use tilekv_zen3::{
    GQA_RATIO, HEAD_DIM, KeyMeanBias, KvFormat, N_FULL_ATTN_LAYERS, N_KV_HEADS, ParkedSessionKv,
    TileKvLayerStore, TileKvThreadPool, attention_layer_avx2_tiled, attention_layer_avx2_with_pool,
};

#[derive(Serialize)]
struct BenchRow {
    sweep_kind: &'static str,
    format: String,
    prefix_tokens_per_layer: usize,
    kv_bytes_all_16_layers: usize,
    fits_96mib_l3_all_16_layers: bool,
    q_tokens_mtp: usize,
    q_rows_per_kv_head: usize,
    threads: usize,
    sweep_16_layers_p50_ms: f64,
    single_layer_equiv_p50_us: f64,
    effective_kv_bw_gb_s: f64,
}

#[derive(Serialize)]
struct BiasQualityRow {
    format: String,
    biased_k_mean: f32,
    mean_l2_error_vs_fp16: f64,
    max_abs_error_vs_fp16: f64,
}

#[derive(Serialize)]
struct LabReport {
    cpu_note: &'static str,
    raw_l3_read_64mib_gb_s: f64,
    raw_dram_read_288mib_gb_s: f64,
    tilekv_zen3_benchmarks: Vec<BenchRow>,
    k_bias_quality_checks: Vec<BiasQualityRow>,
    parking_16k_q4_alloc_push_ms: f64,
}

fn measure_raw_read_gb_s(pool: &TileKvThreadPool, total_bytes: usize, threads: usize) -> f64 {
    let words = total_bytes / 8;
    let buf: Vec<u64> = (0..words).map(|i| (i as u64).wrapping_mul(0x9e37_79b9_7f4a_7c15)).collect();
    let measure = || {
        let sink = std::sync::atomic::AtomicU64::new(0);
        pool.execute_scoped(threads, &|wid| {
            let chunk = words.div_ceil(threads);
            let lo = wid * chunk;
            let hi = (lo + chunk).min(words);
            if lo >= hi {
                return;
            }
            let mut acc0 = 0u64;
            let mut acc1 = 0u64;
            let mut acc2 = 0u64;
            let mut acc3 = 0u64;
            let slice = &buf[lo..hi];
            let mut idx = 0usize;
            while idx + 4 <= slice.len() {
                acc0 = acc0.wrapping_add(slice[idx]);
                acc1 = acc1.wrapping_add(slice[idx + 1]);
                acc2 = acc2.wrapping_add(slice[idx + 2]);
                acc3 = acc3.wrapping_add(slice[idx + 3]);
                idx += 4;
            }
            for &v in &slice[idx..] {
                acc0 = acc0.wrapping_add(v);
            }
            sink.fetch_xor(acc0 ^ acc1 ^ acc2 ^ acc3, std::sync::atomic::Ordering::Relaxed);
        });
        std::hint::black_box(sink.load(std::sync::atomic::Ordering::Relaxed));
    };
    measure();
    let mut best_ms = f64::INFINITY;
    for _ in 0..5 {
        let t0 = Instant::now();
        measure();
        best_ms = best_ms.min(t0.elapsed().as_secs_f64() * 1000.0);
    }
    (total_bytes as f64) / (best_ms * 1e6)
}

fn main() -> Result<()> {
    let mut rows = Vec::new();
    let scale = 1.0 / (HEAD_DIM as f32).sqrt();
    let pool = TileKvThreadPool::new(16);

    // Measure realistic 16-layer distinct buffers so 96 MiB 3D V-Cache vs DDR4 spill is genuinely exercised!
    // Q4_0: 1024 (18 MiB), 4096 (72 MiB -> fits 96 MiB L3), 8192 (144 MiB -> DDR4), 16384 (288 MiB -> DDR4)
    // Q8_0 / Fp16: 1024, 4096, 8192
    for &fmt in &[KvFormat::Fp16, KvFormat::Q8_0, KvFormat::Q4_0] {
        let tok_list: &[usize] = if fmt == KvFormat::Q4_0 {
            &[1024usize, 4096usize, 8192usize, 16384usize]
        } else {
            &[1024usize, 4096usize]
        };
        for &n_tok in tok_list {
            let tok_elems = N_KV_HEADS * HEAD_DIM;
            let k_tok: Vec<f32> = (0..tok_elems).map(|i| ((i as f32) * 0.13).sin() * 0.5).collect();
            let v_tok: Vec<f32> = (0..tok_elems).map(|i| ((i as f32) * 0.17).cos() * 0.5).collect();
            let mut layer_stores = Vec::with_capacity(N_FULL_ATTN_LAYERS);
            for l_idx in 0..N_FULL_ATTN_LAYERS {
                let mut st = TileKvLayerStore::new(fmt, n_tok, KeyMeanBias::zero());
                // Populate in batch with slight layer-specific phase so pages are distinct physical allocations
                let mut k_b = vec![0.0_f32; n_tok * tok_elems];
                let mut v_b = vec![0.0_f32; n_tok * tok_elems];
                let phase = (l_idx as f32) * 0.01;
                for t in 0..n_tok {
                    for i in 0..tok_elems {
                        k_b[t * tok_elems + i] = k_tok[i] + phase;
                        v_b[t * tok_elems + i] = v_tok[i] - phase;
                    }
                }
                st.push_batch(&k_b, &v_b, n_tok)?;
                layer_stores.push(st);
            }
            let total_16_bytes: usize = layer_stores.iter().map(|s| s.used_bytes()).sum();
            let fits_l3 = total_16_bytes <= 88 * 1024 * 1024;

            for &q_tok in &[1usize, 4usize] {
                let m_rows = GQA_RATIO * q_tok;
                let q_all: Vec<f32> = (0..N_KV_HEADS * m_rows * HEAD_DIM)
                    .map(|i| ((i as f32) * 0.09).cos() * 0.4)
                    .collect();

                for &threads in &[4usize, 8usize, 16usize] {
                    // Warmup 16-layer sweep
                    for st in &layer_stores {
                        let _ = attention_layer_avx2_with_pool(&pool, st, &q_all, q_tok, scale, threads);
                    }
                    let mut times_ms = Vec::with_capacity(5);
                    for _ in 0..5 {
                        let t0 = Instant::now();
                        for st in &layer_stores {
                            let res = attention_layer_avx2_with_pool(&pool, st, &q_all, q_tok, scale, threads);
                            std::hint::black_box(&res);
                        }
                        times_ms.push(t0.elapsed().as_secs_f64() * 1000.0);
                    }
                    times_ms.sort_by(|a, b| a.total_cmp(b));
                    let p50_ms = times_ms[2];
                    let single_us = (p50_ms * 1000.0) / (N_FULL_ATTN_LAYERS as f64);
                    let bw_gb_s = (total_16_bytes as f64) / (p50_ms * 1e6);

                    rows.push(BenchRow {
                        sweep_kind: "16L_distinct_buffers",
                        format: format!("{fmt:?}"),
                        prefix_tokens_per_layer: n_tok,
                        kv_bytes_all_16_layers: total_16_bytes,
                        fits_96mib_l3_all_16_layers: fits_l3,
                        q_tokens_mtp: q_tok,
                        q_rows_per_kv_head: m_rows,
                        threads,
                        sweep_16_layers_p50_ms: p50_ms,
                        single_layer_equiv_p50_us: single_us,
                        effective_kv_bw_gb_s: bw_gb_s,
                    });
                }
            }
        }
    }

    // Quality comparison on biased K distribution (B25-B0 uncalibrated Q4_0 vs B25-B1 mean-centered Q4_0 vs Q8_0 vs Fp16)
    let mut qual_rows = Vec::new();
    let n_q_test = 128usize;
    let tok_elems = N_KV_HEADS * HEAD_DIM;
    let biased_mean = 4.0_f32;
    let mut k_batch = vec![0.0_f32; n_q_test * tok_elems];
    let mut v_batch = vec![0.0_f32; n_q_test * tok_elems];
    for t in 0..n_q_test {
        for i in 0..tok_elems {
            // Non-zero channel offset + structured peak so softmax distribution matters
            let spike = if t == 42 { 0.8 } else { 0.0 };
            k_batch[t * tok_elems + i] = biased_mean + spike + ((t as f32) * 0.37 + (i as f32) * 0.11).sin() * 0.25;
            v_batch[t * tok_elems + i] = ((t as f32) * 0.29 - (i as f32) * 0.07).cos() * 0.7;
        }
    }
    let mut bias = KeyMeanBias::zero();
    for h in 0..N_KV_HEADS {
        for d in 0..HEAD_DIM {
            bias.k_mean_per_kv_head[h][d] = biased_mean;
        }
    }
    let mut s_fp16 = TileKvLayerStore::new(KvFormat::Fp16, n_q_test, KeyMeanBias::zero());
    let mut s_q8 = TileKvLayerStore::new(KvFormat::Q8_0, n_q_test, KeyMeanBias::zero());
    let mut s_q4_u = TileKvLayerStore::new(KvFormat::Q4_0, n_q_test, KeyMeanBias::zero());
    let mut s_q4_c = TileKvLayerStore::new(KvFormat::Q4_0, n_q_test, bias);
    s_fp16.push_batch(&k_batch, &v_batch, n_q_test)?;
    s_q8.push_batch(&k_batch, &v_batch, n_q_test)?;
    s_q4_u.push_batch(&k_batch, &v_batch, n_q_test)?;
    s_q4_c.push_batch(&k_batch, &v_batch, n_q_test)?;

    let q_test: Vec<f32> = (0..N_KV_HEADS * GQA_RATIO * HEAD_DIM)
        .map(|i| ((i as f32) * 0.31).sin() * 0.6)
        .collect();
    let ref_out = attention_layer_avx2_tiled(&s_fp16, &q_test, 1, scale, 4);
    for (lbl, st) in [
        ("Q8_0_uncalibrated", &s_q8),
        ("Q4_0_uncalibrated", &s_q4_u),
        ("Q4_0_mean_centered_bias", &s_q4_c),
    ] {
        let cand = attention_layer_avx2_tiled(st, &q_test, 1, scale, 4);
        let mut sq = 0.0_f64;
        let mut cnt = 0usize;
        let mut mx = 0.0_f64;
        for h in 0..N_KV_HEADS {
            let a = ref_out[h].finalize_normalized();
            let b = cand[h].finalize_normalized();
            for (x, y) in a.iter().zip(b.iter()) {
                let df = (*x as f64 - *y as f64).abs();
                sq += df * df;
                mx = mx.max(df);
                cnt += 1;
            }
        }
        qual_rows.push(BiasQualityRow {
            format: lbl.into(),
            biased_k_mean: biased_mean,
            mean_l2_error_vs_fp16: (sq / cnt as f64).sqrt(),
            max_abs_error_vs_fp16: mx,
        });
    }

    // Host KV Parking micro-timing (`B25-C0`, 16K Q4_0 across 16 layers = 288 MiB)
    let tp0 = Instant::now();
    let mut parked = ParkedSessionKv::allocate("park-test-16k", KvFormat::Q4_0, 16_384, &KeyMeanBias::zero());
    let k1: Vec<f32> = vec![0.1; N_KV_HEADS * HEAD_DIM];
    let v1: Vec<f32> = vec![0.2; N_KV_HEADS * HEAD_DIM];
    for layer in &mut parked.layers {
        for _ in 0..1024 {
            layer.push_token(&k1, &v1)?;
        }
    }
    let park_ms = tp0.elapsed().as_secs_f64() * 1000.0;

    let raw_l3_gb_s = measure_raw_read_gb_s(&pool, 64 * 1024 * 1024, 16);
    let raw_dram_gb_s = measure_raw_read_gb_s(&pool, 288 * 1024 * 1024, 16);
    println!("Raw 5800X3D read ceiling (16T): L3 (64 MiB) = {raw_l3_gb_s:.1} GB/s | DDR4 (288 MiB) = {raw_dram_gb_s:.1} GB/s");

    let report = LabReport {
        cpu_note: "AMD Ryzen 7 5800X3D (AVX2 + FMA + F16C, 96 MiB 3D V-Cache, 32 GiB DDR4)",
        raw_l3_read_64mib_gb_s: raw_l3_gb_s,
        raw_dram_read_288mib_gb_s: raw_dram_gb_s,
        tilekv_zen3_benchmarks: rows,
        k_bias_quality_checks: qual_rows,
        parking_16k_q4_alloc_push_ms: park_ms,
    };

    let out_dir = std::path::PathBuf::from(r"C:\code land\clean-rust\experiments\bonsai-25-context-lab\artifacts");
    std::fs::create_dir_all(&out_dir)?;
    let out_path = out_dir.join("tilekv_zen3_standalone_bench.json");
    std::fs::write(&out_path, serde_json::to_string_pretty(&report)? + "\n")?;
    println!("Wrote {:?}", out_path);
    println!("Bias quality checks: {}", serde_json::to_string_pretty(&report.k_bias_quality_checks)?);
    for r in report.tilekv_zen3_benchmarks.iter().filter(|r| r.threads == 8 || r.threads == 16) {
        println!(
            "{:4} | {:5} tok ({:6.1} MiB, L3={:5}) | q={} (M={:2}) | {:2}T | 1L={:6.1} us | 16L={:6.2} ms ({:5.1} GB/s)",
            r.format,
            r.prefix_tokens_per_layer,
            r.kv_bytes_all_16_layers as f64 / (1024.0 * 1024.0),
            r.fits_96mib_l3_all_16_layers,
            r.q_tokens_mtp,
            r.q_rows_per_kv_head,
            r.threads,
            r.single_layer_equiv_p50_us,
            r.sweep_16_layers_p50_ms,
            r.effective_kv_bw_gb_s
        );
    }
    Ok(())
}
