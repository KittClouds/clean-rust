use std::fs;
use std::path::PathBuf;

use abyss_aperture_forge_01_afe01::{
    e0_original_exact::run_e0_query,
    e1_original_eye::run_e1_query,
    e2_optimized_exact::{run_e2a_query, run_e2b_query, run_e2c_query, E2Scratch, ExactGenMeta},
    e3_optimized_eye::{
        run_e3a_query, run_e3b_query, run_e3c_query, run_e3d1_query, run_e3d2_native_lut_query,
        run_e3d3_vpermps_query, run_e3d4_dual_u8_query, run_e3d5_vpermps_4block_query,
        run_e3d6_dual_u8_4block_query, run_e3d7_dual_u8_packed16_query, run_e3d8_dual_u8_ymm_query,
        run_e3e_query, EyeGenMeta, EyeScratch,
    },
    AdmittedData, SplitMix64,
};
use serde::Serialize;

#[derive(Serialize)]
struct VariantSummary {
    name: String,
    p50_ns: u128,
    p95_ns: u128,
    min_ns: u128,
    max_ns: u128,
    median_rows_refined: f64,
    median_logical_bytes: f64,
    median_page_bytes: f64,
    order_mismatches: usize,
    certified_queries: usize,
}

fn percentile(vals: &[u128], p: f64) -> u128 {
    let mut s = vals.to_vec();
    s.sort_unstable();
    let idx = ((p * s.len() as f64).ceil() as usize)
        .saturating_sub(1)
        .min(s.len() - 1);
    s[idx]
}

fn median_usize(vals: &[usize]) -> f64 {
    let mut s = vals.to_vec();
    s.sort_unstable();
    if s.len() % 2 == 1 {
        s[s.len() / 2] as f64
    } else {
        (s[s.len() / 2 - 1] + s[s.len() / 2]) as f64 / 2.0
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let data = AdmittedData::load()?;
    let gen_build_start = std::time::Instant::now();
    let exact_meta = ExactGenMeta::build(&data);
    let exact_meta_ns = gen_build_start.elapsed().as_nanos();

    let eye_build_start = std::time::Instant::now();
    let eye_meta = EyeGenMeta::build(&data);
    let eye_meta_ns = eye_build_start.elapsed().as_nanos();

    let mut e2_scratch = E2Scratch::new(data.rows, data.dimension);
    let mut eye_scratch = EyeScratch::new(data.rows, data.dimension);

    // Reference truth orders from E0
    let mut ref_orders: Vec<Vec<String>> = vec![Vec::new(); data.query_meta.len()];
    for qm in &data.query_meta {
        let o = run_e0_query(&data, qm.query_index, &qm.query);
        ref_orders[qm.query_index] = o.certified_order;
    }

    // Warm up all variants
    for qm in &data.query_meta {
        let _ = run_e2a_query(&data, &mut e2_scratch, qm.query_index, &qm.query);
        let _ = run_e2b_query(&data, &exact_meta, &mut e2_scratch, qm.query_index, &qm.query);
        let _ = run_e2c_query(&data, &exact_meta, &mut e2_scratch, qm.query_index, &qm.query);
        let _ = run_e3a_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
        let _ = run_e3b_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
        let _ = run_e3c_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
        let _ = run_e3d1_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
        let _ = run_e3d2_native_lut_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
        let _ = run_e3d3_vpermps_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query, true);
        let _ = run_e3d3_vpermps_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query, false);
        let _ = run_e3d4_dual_u8_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
        let _ = run_e3d5_vpermps_4block_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
        let _ = run_e3d6_dual_u8_4block_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
        let _ = run_e3d7_dual_u8_packed16_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
        let _ = run_e3d8_dual_u8_ymm_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
        let _ = run_e3e_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query, None);
    }

    let rounds = 8usize;
    let variants = [
        "E0_orig_exact",
        "E1_orig_eye",
        "E2a_twosum_heap",
        "E2b_avx2_8acc_exact",
        "E2c_f32_tier_exact",
        "E3a_hoist_no_twosum",
        "E3b_monotone_cutoff",
        "E3c_block8_f64_lut",
        "E3d1_block8_f32_lut",
        "E3d2_native_u8_pshufb",
        "E3d3_vpermps_sorted",
        "E3d3_vpermps_seq",
        "E3d4_dual_u8_pshufb",
        "E3d5_vpermps_4block",
        "E3d6_dual_u8_4block",
        "E3d7_dual_u8_pack16",
        "E3d8_dual_u8_ymm",
        "E3e_crossover_0.35",
    ];

    let mut timings: Vec<Vec<u128>> = vec![Vec::new(); variants.len()];
    let mut refined: Vec<Vec<usize>> = vec![Vec::new(); variants.len()];
    let mut logical_b: Vec<Vec<usize>> = vec![Vec::new(); variants.len()];
    let mut page_b: Vec<Vec<usize>> = vec![Vec::new(); variants.len()];
    let mut mismatches = vec![0usize; variants.len()];
    let mut certified = vec![0usize; variants.len()];

    for r in 0..rounds {
        let seed = 20261214u64 + (r as u64) * 7919;
        let mut rng = SplitMix64(seed);
        let mut order = (0..data.query_meta.len()).collect::<Vec<_>>();
        for i in (1..order.len()).rev() {
            let j = rng.bounded(i + 1);
            order.swap(i, j);
        }

        // Rotate which variant runs first each round to counterbalance cache/branch effects
        for v_offset in 0..variants.len() {
            let v_idx = (v_offset + r) % variants.len();
            for &q_idx in &order {
                let qm = &data.query_meta[q_idx];
                let o = match v_idx {
                    0 => run_e0_query(&data, qm.query_index, &qm.query),
                    1 => run_e1_query(&data, qm.query_index, &qm.query).outcome,
                    2 => run_e2a_query(&data, &mut e2_scratch, qm.query_index, &qm.query),
                    3 => run_e2b_query(&data, &exact_meta, &mut e2_scratch, qm.query_index, &qm.query),
                    4 => run_e2c_query(&data, &exact_meta, &mut e2_scratch, qm.query_index, &qm.query),
                    5 => run_e3a_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
                    6 => run_e3b_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
                    7 => run_e3c_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
                    8 => run_e3d1_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
                    9 => run_e3d2_native_lut_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
                    10 => run_e3d3_vpermps_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query, true),
                    11 => run_e3d3_vpermps_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query, false),
                    12 => run_e3d4_dual_u8_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
                    13 => run_e3d5_vpermps_4block_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
                    14 => run_e3d6_dual_u8_4block_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
                    15 => run_e3d7_dual_u8_packed16_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
                    16 => run_e3d8_dual_u8_ymm_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
                    17 => run_e3e_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query, Some(0.35)),
                    _ => unreachable!(),
                };
                if o.certified_order != ref_orders[qm.query_index] {
                    mismatches[v_idx] += 1;
                }
                if o.disposition.starts_with("CERTIFIED") || o.disposition.starts_with("OPTIMIZED_DIRECT") || o.disposition.starts_with("DIRECT_EXACT") {
                    certified[v_idx] += 1;
                }
                timings[v_idx].push(o.elapsed_ns);
                refined[v_idx].push(o.rows_refined);
                logical_b[v_idx].push(o.exact_logical_bytes);
                page_b[v_idx].push(o.exact_page_footprint_bytes);
            }
        }
    }

    let mut summaries = Vec::new();
    for (i, name) in variants.iter().enumerate() {
        let p50 = percentile(&timings[i], 0.50);
        let p95 = percentile(&timings[i], 0.95);
        let min = *timings[i].iter().min().unwrap();
        let max = *timings[i].iter().max().unwrap();
        let med_ref = median_usize(&refined[i]);
        let med_log = median_usize(&logical_b[i]);
        let med_pg = median_usize(&page_b[i]);
        println!(
            "{:<24} p50={:8} ns ({:6.3} ms)  p95={:8} ns  ref={:5.1}/865 ({:4.1}%)  pg={:7.0}  mismatches={}",
            name,
            p50,
            p50 as f64 / 1e6,
            p95,
            med_ref,
            med_ref / data.rows as f64 * 100.0,
            med_pg,
            mismatches[i]
        );
        summaries.push(VariantSummary {
            name: name.to_string(),
            p50_ns: p50,
            p95_ns: p95,
            min_ns: min,
            max_ns: max,
            median_rows_refined: med_ref,
            median_logical_bytes: med_log,
            median_page_bytes: med_pg,
            order_mismatches: mismatches[i],
            certified_queries: certified[i],
        });
    }

    let report = serde_json::json!({
        "schema": "abyss.aperture_forge.afe01.ablation_v1",
        "rounds": rounds,
        "exact_meta_build_ns": exact_meta_ns,
        "exact_meta_bytes": exact_meta.retained_bytes(),
        "eye_meta_build_ns": eye_meta_ns,
        "eye_meta_bytes": eye_meta.retained_bytes(),
        "variants": summaries,
    });
    let out_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("results/AFE-06-ABLATION-SWEEP-V01.json");
    fs::write(&out_path, serde_json::to_vec_pretty(&report)?)?;
    Ok(())
}
