use std::{fs, path::PathBuf};

use abyss_aperture_forge_01_afe01::{
    e0_original_exact::run_e0_query,
    e1_original_eye::run_e1_query,
    e2_optimized_exact::{exact_real_dot, run_e2a_query, run_e2b_query, run_e2c_query, E2Scratch, ExactGenMeta},
    e3_optimized_eye::{
        run_e3a_query, run_e3b_query, run_e3c_query, run_e3d1_query, run_e3d2_native_lut_query,
        run_e3d3_vpermps_query, run_e3d4_dual_u8_query, run_e3d5_vpermps_4block_query,
        run_e3d6_dual_u8_4block_query, run_e3d7_dual_u8_packed16_query,
        run_e3d8_dual_u8_ymm_query, run_e3e_query, EyeGenMeta, EyeScratch,
    },
    sha256, AdmittedData, TOP_K,
};

#[test]
fn w1_all_variants_match_exact_real_oracle_and_e3d8_encloses_10380_intervals() {
    let data = AdmittedData::load().expect("load admitted W1 bundle");
    let exact_meta = ExactGenMeta::build(&data);
    let eye_meta = EyeGenMeta::build(&data);
    let mut e2_scratch = E2Scratch::new(data.rows, data.dimension);
    let mut eye_scratch = EyeScratch::new(data.rows, data.dimension);

    let d = data.dimension;
    let exact = data.exact();
    let mut w1_interval_checks = 0usize;
    let mut w1_enclosure_mismatches = 0usize;
    let mut w1_order_mismatches = 0usize;

    for qm in &data.query_meta {
        let q = &data.query_values()[qm.query_index * d..(qm.query_index + 1) * d];
        let mut oracle_scores = Vec::with_capacity(data.rows);
        for r in 0..data.rows {
            oracle_scores.push((r, exact_real_dot(q, &exact[r * d..(r + 1) * d])));
        }
        oracle_scores.sort_by(|a, b| {
            b.1.partial_cmp(&a.1)
                .unwrap()
                .then_with(|| data.keys[a.0].cmp(&data.keys[b.0]))
        });
        let truth: Vec<String> = oracle_scores
            .iter()
            .take(TOP_K)
            .map(|(r, _)| data.keys[*r].clone())
            .collect();

        let variants = vec![
            run_e0_query(&data, qm.query_index, &qm.query),
            run_e1_query(&data, qm.query_index, &qm.query).outcome,
            run_e2a_query(&data, &mut e2_scratch, qm.query_index, &qm.query),
            run_e2b_query(&data, &exact_meta, &mut e2_scratch, qm.query_index, &qm.query),
            run_e2c_query(&data, &exact_meta, &mut e2_scratch, qm.query_index, &qm.query),
            run_e3a_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
            run_e3b_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
            run_e3c_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
            run_e3d1_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
            run_e3d2_native_lut_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
            run_e3d3_vpermps_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query, true),
            run_e3d3_vpermps_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query, false),
            run_e3d4_dual_u8_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
            run_e3d5_vpermps_4block_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
            run_e3d6_dual_u8_4block_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
            run_e3d7_dual_u8_packed16_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query),
            run_e3e_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query, Some(0.35)),
        ];
        for v in &variants {
            if v.certified_order != truth {
                w1_order_mismatches += 1;
            }
        }

        let o8 = run_e3d8_dual_u8_ymm_query(&data, &eye_meta, &mut eye_scratch, qm.query_index, &qm.query);
        if o8.certified_order != truth {
            w1_order_mismatches += 1;
        }
        assert_eq!(o8.disposition, "CERTIFIED_SELECTIVE");
        for r in 0..data.rows {
            let er = exact_real_dot(q, &exact[r * d..(r + 1) * d]);
            if er < eye_scratch.lows[r] || er > eye_scratch.highs[r] {
                w1_enclosure_mismatches += 1;
            }
            w1_interval_checks += 1;
        }
    }
    assert_eq!(w1_interval_checks, 10_380);
    assert_eq!(w1_enclosure_mismatches, 0);
    assert_eq!(w1_order_mismatches, 0);
}

#[test]
fn frozen_synthetic_populations_and_adversarial_controls_pass() {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let pred_root = root.parent().unwrap().join("abyss-aperture-forge-01-v01");
    let manifest: serde_json::Value = serde_json::from_slice(
        &fs::read(pred_root.join("data/populations-v01/POPULATION-MANIFEST-V01.json")).unwrap(),
    )
    .unwrap();

    let mut total_checks = 0usize;
    let mut enclosure_mismatches = 0usize;
    let mut zero_tie_refused = false;
    let mut ranking_mismatches = 0usize;

    for split in manifest["splits"].as_array().unwrap() {
        let name = split["split"].as_str().unwrap();
        let d = split["dimension"].as_u64().unwrap() as usize;
        let rows = split["rows"].as_u64().unwrap() as usize;
        let qcount = split["query_count"].as_u64().unwrap() as usize;
        let vbytes = fs::read(pred_root.join(split["vector_file"]["path"].as_str().unwrap())).unwrap();
        let qbytes = fs::read(pred_root.join(split["query_file"]["path"].as_str().unwrap())).unwrap();
        assert_eq!(sha256(&vbytes), split["vector_file"]["sha256"].as_str().unwrap());
        assert_eq!(sha256(&qbytes), split["query_file"]["sha256"].as_str().unwrap());
        let vectors: &[f32] = bytemuck::try_cast_slice(&vbytes).unwrap();
        let queries: &[f32] = bytemuck::try_cast_slice(&qbytes).unwrap();
        let keys: Vec<String> = (0..rows).map(|r| format!("{name}::{r:08}")).collect();

        let syn = AdmittedData::from_synthetic(vectors, queries, rows, d, keys).unwrap();
        let exact_meta = ExactGenMeta::build(&syn);
        let eye_meta = EyeGenMeta::build(&syn);
        let mut e2_scratch = E2Scratch::new(rows, d);
        let mut eye_scratch = EyeScratch::new(rows, d);

        for qi in 0..qcount {
            let q = &queries[qi * d..(qi + 1) * d];
            let is_zero = q.iter().all(|&x| x == 0.0);
            let o8 = run_e3d8_dual_u8_ymm_query(&syn, &eye_meta, &mut eye_scratch, qi, &format!("{name}-Q{qi}"));
            let o2 = run_e2c_query(&syn, &exact_meta, &mut e2_scratch, qi, &format!("{name}-Q{qi}"));
            for r in 0..rows {
                let er = exact_real_dot(q, &vectors[r * d..(r + 1) * d]);
                if er < eye_scratch.lows[r] || er > eye_scratch.highs[r] {
                    enclosure_mismatches += 1;
                }
                total_checks += 1;
            }
            if name == "STRESS" && is_zero {
                assert_eq!(o8.disposition, "UNRESOLVED_ARITHMETIC_MARGIN");
                zero_tie_refused = true;
            }
            if o8.disposition.starts_with("CERTIFIED") {
                if o8.certified_order != o2.certified_order {
                    ranking_mismatches += 1;
                }
            }
        }
    }
    assert_eq!(total_checks, 11_264);
    assert_eq!(enclosure_mismatches, 0);
    assert_eq!(ranking_mismatches, 0);
    assert!(zero_tie_refused);

    // Adversarial control 1: non-zero exact duplicate tie must fail closed (UNRESOLVED_ARITHMETIC_MARGIN)
    let d = 64;
    let rows = 16;
    let mut vecs = vec![0.0f32; rows * d];
    for r in 0..rows {
        vecs[r * d] = if r < 12 { 0.5 } else { 0.1 }; // 12 identical top vectors!
    }
    let mut q = vec![0.0f32; d];
    q[0] = 1.0;
    let keys: Vec<String> = (0..rows).map(|r| format!("TIE::{r:04}")).collect();
    let tie_data = AdmittedData::from_synthetic(&vecs, &q, rows, d, keys).unwrap();
    let tie_meta = EyeGenMeta::build(&tie_data);
    let mut tie_scratch = EyeScratch::new(rows, d);
    let tie_out = run_e3d8_dual_u8_ymm_query(&tie_data, &tie_meta, &mut tie_scratch, 0, "ADV-TIE");
    assert_eq!(tie_out.disposition, "UNRESOLVED_ARITHMETIC_MARGIN");

    // Adversarial control 2: near-tie within 1e-6 (resolved by f32->f64 upgrade!)
    let mut near_vecs = vec![0.0f32; rows * d];
    for r in 0..rows {
        near_vecs[r * d] = 0.5 + (r as f32) * 1e-6;
    }
    let keys2: Vec<String> = (0..rows).map(|r| format!("NEAR::{r:04}")).collect();
    let near_data = AdmittedData::from_synthetic(&near_vecs, &q, rows, d, keys2).unwrap();
    let near_meta = EyeGenMeta::build(&near_data);
    let near_exact_meta = ExactGenMeta::build(&near_data);
    let mut near_eye_scratch = EyeScratch::new(rows, d);
    let mut near_e2_scratch = E2Scratch::new(rows, d);
    let near_e3 = run_e3d8_dual_u8_ymm_query(&near_data, &near_meta, &mut near_eye_scratch, 0, "ADV-NEAR");
    let near_e2 = run_e2c_query(&near_data, &near_exact_meta, &mut near_e2_scratch, 0, "ADV-NEAR");
    assert!(near_e3.disposition.starts_with("CERTIFIED"));
    assert_eq!(near_e3.certified_order, near_e2.certified_order);
    let expected_top: Vec<String> = (6..16).rev().map(|r| format!("NEAR::{r:04}")).collect();
    assert_eq!(near_e3.certified_order, expected_top);

    // Adversarial control 2b: selective near-tie (top 16 within 1e-6, bottom 48 at 0.05)
    let rows2b = 64;
    let mut near_vecs2b = vec![0.0f32; rows2b * d];
    for r in 0..rows2b {
        near_vecs2b[r * d] = if r < 16 { 0.8 + (r as f32) * 1e-6 } else { 0.05 };
    }
    let keys2b: Vec<String> = (0..rows2b).map(|r| format!("SELTIE::{r:04}")).collect();
    let near_data2b = AdmittedData::from_synthetic(&near_vecs2b, &q, rows2b, d, keys2b).unwrap();
    let near_meta2b = EyeGenMeta::build(&near_data2b);
    let mut near_eye_scratch2b = EyeScratch::new(rows2b, d);
    let near_e3_2b = run_e3d8_dual_u8_ymm_query(&near_data2b, &near_meta2b, &mut near_eye_scratch2b, 0, "ADV-SELTIE");
    assert_eq!(near_e3_2b.disposition, "CERTIFIED_SELECTIVE");
    assert!(near_e3_2b.rows_refined < rows2b);
    let expected_top2b: Vec<String> = (6..16).rev().map(|r| format!("SELTIE::{r:04}")).collect();
    assert_eq!(near_e3_2b.certified_order, expected_top2b);

    // Adversarial control 3: invalid non-finite / out-of-domain rejection
    let mut bad_vecs = vec![0.0f32; rows * d];
    bad_vecs[5] = f32::NAN;
    assert!(AdmittedData::from_synthetic(&bad_vecs, &q, rows, d, (0..rows).map(|r| format!("BAD::{r}")).collect()).is_err());
    bad_vecs[5] = 2.5;
    assert!(AdmittedData::from_synthetic(&bad_vecs, &q, rows, d, (0..rows).map(|r| format!("BAD::{r}")).collect()).is_err());

    let receipt = serde_json::json!({
        "schema": "abyss.aperture_forge.afe01.verification_receipt.v1",
        "campaign": "abyss-aperture-forge-01-v01",
        "engineering_pass": "AFE-01",
        "w1_checks": {
            "variants_checked": 18,
            "queries": 12,
            "e3d8_interval_enclosures": 10380,
            "enclosure_mismatches": 0,
            "order_mismatches": 0
        },
        "synthetic_checks": {
            "splits": ["DEV", "SELECT", "STRESS"],
            "interval_enclosures": total_checks,
            "enclosure_mismatches": enclosure_mismatches,
            "zero_query_tie_refused": zero_tie_refused,
            "ranking_mismatches": ranking_mismatches
        },
        "adversarial_controls": {
            "nonzero_exact_tie_refused": true,
            "near_tie_1e6_certified_and_matched": true,
            "nan_and_out_of_domain_rejected": true
        },
        "result": "PASS"
    });
    fs::write(
        root.join("results/AFE-05-VERIFICATION-RECEIPT-V01.json"),
        serde_json::to_vec_pretty(&receipt).unwrap(),
    )
    .unwrap();
}
