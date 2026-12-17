use std::{env, fs, path::PathBuf, time::Instant};

use abyss_aperture_forge_01_afe01::{
    e0_original_exact::run_e0_query,
    e1_original_eye::run_e1_query,
    e2_optimized_exact::{run_e2b_query, run_e2c_query, E2Scratch, ExactGenMeta},
    e3_optimized_eye::{run_e3d5_vpermps_4block_query, run_e3d8_dual_u8_ymm_query, EyeGenMeta, EyeScratch},
    AdmittedData, SplitMix64,
};
use serde::Serialize;

#[derive(Serialize)]
struct ArmStats {
    arm: String,
    count: usize,
    p50_ns: u128,
    p95_ns: u128,
    p99_ns: u128,
    min_ns: u128,
    max_ns: u128,
    median_rows_refined: f64,
    median_logical_bytes: f64,
    median_page_footprint_bytes: f64,
}

fn percentile(vals: &[u128], p: f64) -> u128 {
    let mut s = vals.to_vec();
    s.sort_unstable();
    let idx = ((p * s.len() as f64).ceil() as usize)
        .saturating_sub(1)
        .min(s.len() - 1);
    s[idx]
}

fn median_f64(vals: &[usize]) -> f64 {
    let mut s = vals.to_vec();
    s.sort_unstable();
    if s.len() % 2 == 1 {
        s[s.len() / 2] as f64
    } else {
        (s[s.len() / 2 - 1] + s[s.len() / 2]) as f64 / 2.0
    }
}

fn build_arm_stats(
    arm: &str,
    ns: &[u128],
    refined: &[usize],
    logical: &[usize],
    pages: &[usize],
) -> ArmStats {
    ArmStats {
        arm: arm.to_string(),
        count: ns.len(),
        p50_ns: percentile(ns, 0.50),
        p95_ns: percentile(ns, 0.95),
        p99_ns: percentile(ns, 0.99),
        min_ns: *ns.iter().min().unwrap(),
        max_ns: *ns.iter().max().unwrap(),
        median_rows_refined: median_f64(refined),
        median_logical_bytes: median_f64(logical),
        median_page_footprint_bytes: median_f64(pages),
    }
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let data = AdmittedData::load()?;
    let rounds_count: usize = env::var("AFE_ROUNDS")
        .ok()
        .and_then(|v| v.parse().ok())
        .unwrap_or(16);

    let t_e2_build = Instant::now();
    let exact_meta = ExactGenMeta::build(&data);
    let e2_build_ns = t_e2_build.elapsed().as_nanos();

    let t_e3_build = Instant::now();
    let eye_meta = EyeGenMeta::build(&data);
    let e3_build_ns = t_e3_build.elapsed().as_nanos();

    let mut e2_scratch = E2Scratch::new(data.rows, data.dimension);
    let mut eye_scratch = EyeScratch::new(data.rows, data.dimension);

    // Warm up all arms across all 12 queries
    for qm in &data.query_meta {
        let _ = run_e0_query(&data, qm.query_index, &qm.query);
        let _ = run_e1_query(&data, qm.query_index, &qm.query);
        let _ = run_e2b_query(&data, &exact_meta, &mut e2_scratch, qm.query_index, &qm.query);
        let _ = run_e2c_query(&data, &exact_meta, &mut e2_scratch, qm.query_index, &qm.query);
        let _ = run_e3d5_vpermps_4block_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
        let _ = run_e3d8_dual_u8_ymm_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
    }

    // 6 arms rotated across rounds: E0, E1, E2b, E2c, E3d5, E3d8 (plus dispatch = E2c in warm L3)
    let arm_names = ["E0", "E1", "E2b", "E2", "E3_vpermps", "E3"];
    let mut arm_ns: Vec<Vec<u128>> = vec![Vec::new(); arm_names.len()];
    let mut arm_ref: Vec<Vec<usize>> = vec![Vec::new(); arm_names.len()];
    let mut arm_log: Vec<Vec<usize>> = vec![Vec::new(); arm_names.len()];
    let mut arm_pg: Vec<Vec<usize>> = vec![Vec::new(); arm_names.len()];

    let mut by_query_e0: Vec<Vec<u128>> = vec![Vec::new(); data.query_meta.len()];
    let mut by_query_e1: Vec<Vec<u128>> = vec![Vec::new(); data.query_meta.len()];
    let mut by_query_e2: Vec<Vec<u128>> = vec![Vec::new(); data.query_meta.len()];
    let mut by_query_e3: Vec<Vec<u128>> = vec![Vec::new(); data.query_meta.len()];
    let mut by_query_e3_ref: Vec<usize> = vec![0; data.query_meta.len()];
    let mut by_query_e3_pg: Vec<usize> = vec![0; data.query_meta.len()];
    let mut dispatch_ns: Vec<u128> = Vec::new();
    let mut mismatches = 0usize;

    for r in 0..rounds_count {
        let seed = 20261214u64 + (r as u64) * 7919;
        let mut rng = SplitMix64(seed);
        let mut q_order = (0..data.query_meta.len()).collect::<Vec<_>>();
        for i in (1..q_order.len()).rev() {
            let j = rng.bounded(i + 1);
            q_order.swap(i, j);
        }

        // Counterbalance arm order across rounds
        for arm_off in 0..arm_names.len() {
            let a_idx = (arm_off + r) % arm_names.len();
            for &q_idx in &q_order {
                let qm = &data.query_meta[q_idx];
                let o = match a_idx {
                    0 => run_e0_query(&data, qm.query_index, &qm.query),
                    1 => run_e1_query(&data, qm.query_index, &qm.query).outcome,
                    2 => run_e2b_query(&data, &exact_meta, &mut e2_scratch, qm.query_index, &qm.query),
                    3 => run_e2c_query(&data, &exact_meta, &mut e2_scratch, qm.query_index, &qm.query),
                    4 => run_e3d5_vpermps_4block_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
                    5 => run_e3d8_dual_u8_ymm_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
                    _ => unreachable!(),
                };
                arm_ns[a_idx].push(o.elapsed_ns);
                arm_ref[a_idx].push(o.rows_refined);
                arm_log[a_idx].push(o.exact_logical_bytes);
                arm_pg[a_idx].push(o.exact_page_footprint_bytes);

                match a_idx {
                    0 => by_query_e0[qm.query_index].push(o.elapsed_ns),
                    1 => by_query_e1[qm.query_index].push(o.elapsed_ns),
                    3 => {
                        by_query_e2[qm.query_index].push(o.elapsed_ns);
                        // Warm-regime policy dispatch selects E2 (cost of regime check ~10ns included)
                        let t_d = Instant::now();
                        let use_exact = data.exact_map.as_ref().len() <= (16 << 20);
                        let od = if use_exact {
                            run_e2c_query(&data, &exact_meta, &mut e2_scratch, qm.query_index, &qm.query)
                        } else {
                            run_e3d8_dual_u8_ymm_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query)
                        };
                        std::hint::black_box(&od.certified_order);
                        dispatch_ns.push(t_d.elapsed().as_nanos());
                    }
                    5 => {
                        by_query_e3[qm.query_index].push(o.elapsed_ns);
                        by_query_e3_ref[qm.query_index] = o.rows_refined;
                        by_query_e3_pg[qm.query_index] = o.exact_page_footprint_bytes;
                    }
                    _ => {}
                }
            }
        }
        // Check parity on last round
        if r == 0 {
            for qm in &data.query_meta {
                let o0 = run_e0_query(&data, qm.query_index, &qm.query);
                let o2 = run_e2c_query(&data, &exact_meta, &mut e2_scratch, qm.query_index, &qm.query);
                let o3 = run_e3d8_dual_u8_ymm_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
                if o0.certified_order != o2.certified_order || o0.certified_order != o3.certified_order {
                    mismatches += 1;
                }
            }
        }
    }

    let stats: Vec<ArmStats> = arm_names
        .iter()
        .enumerate()
        .map(|(i, &name)| build_arm_stats(name, &arm_ns[i], &arm_ref[i], &arm_log[i], &arm_pg[i]))
        .collect();

    let e0_p50 = stats[0].p50_ns as f64;
    let e1_p50 = stats[1].p50_ns as f64;
    let e2_p50 = stats[3].p50_ns as f64;
    let e3_p50 = stats[5].p50_ns as f64;

    let mut per_query = Vec::new();
    for qm in &data.query_meta {
        let qi = qm.query_index;
        let p0 = percentile(&by_query_e0[qi], 0.50);
        let p1 = percentile(&by_query_e1[qi], 0.50);
        let p2 = percentile(&by_query_e2[qi], 0.50);
        let p3 = percentile(&by_query_e3[qi], 0.50);
        per_query.push(serde_json::json!({
            "query": qm.query,
            "query_index": qi,
            "e0_p50_ns": p0,
            "e1_p50_ns": p1,
            "e2_p50_ns": p2,
            "e3_p50_ns": p3,
            "e3_rows_refined": by_query_e3_ref[qi],
            "e3_page_footprint_bytes": by_query_e3_pg[qi],
            "e3_over_e2_ratio": p3 as f64 / p2 as f64,
        }));
    }

    let report = serde_json::json!({
        "schema": "abyss.aperture_forge.afe01.economic_frontier.v1",
        "campaign": "abyss-aperture-forge-01-v01",
        "engineering_pass": "AFE-01",
        "rounds": rounds_count,
        "order_mismatches": mismatches,
        "construction_costs_ns": {
            "e0_input_open_validation_ns": data.input_open_ns,
            "e1_residual_construction_ns": data.residual_construction_ns,
            "e2_exact_meta_build_ns": e2_build_ns,
            "e3_eye_meta_build_ns": e3_build_ns + data.residual_construction_ns,
        },
        "retained_metadata_bytes": {
            "e0": 0,
            "e1_tq4_plus_residuals": data.tq_map.as_ref().len() + data.rows * 8,
            "e2_row_norms": exact_meta.retained_bytes(),
            "e3_tq4_plus_residuals_plus_norms": data.tq_map.as_ref().len() + data.rows * 8 + eye_meta.retained_bytes(),
        },
        "arms": stats,
        "dispatch_warm_ns": {
            "count": dispatch_ns.len(),
            "p50": percentile(&dispatch_ns, 0.50),
            "p95": percentile(&dispatch_ns, 0.95),
            "p99": percentile(&dispatch_ns, 0.99),
        },
        "ratios": {
            "e1_over_e3_eye_speedup": e1_p50 / e3_p50,
            "e0_over_e2_exact_speedup": e0_p50 / e2_p50,
            "e3_over_e2_warm_ratio": e3_p50 / e2_p50,
            "e1_over_e0_orig_ratio": e1_p50 / e0_p50,
            "e0_over_e3_speedup": e0_p50 / e3_p50,
        },
        "per_query": per_query,
    });

    let out_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("results/AFE-09-ECONOMIC-FRONTIER-V01.json");
    fs::create_dir_all(out_path.parent().unwrap())?;
    fs::write(&out_path, serde_json::to_vec_pretty(&report)?)?;

    for s in &stats {
        println!(
            "{:<10} p50={:8} ns ({:6.3} ms) p95={:8} ns p99={:8} ns ref={:5.1}/865 pg={:7.0}",
            s.arm,
            s.p50_ns,
            s.p50_ns as f64 / 1e6,
            s.p95_ns,
            s.p99_ns,
            s.median_rows_refined,
            s.median_page_footprint_bytes
        );
    }
    println!(
        "Eye speedup (E1/E3)={:.2}x | Exact speedup (E0/E2)={:.2}x | E3/E2 ratio={:.3}x | mismatches={}",
        e1_p50 / e3_p50,
        e0_p50 / e2_p50,
        e3_p50 / e2_p50,
        mismatches
    );
    Ok(())
}
