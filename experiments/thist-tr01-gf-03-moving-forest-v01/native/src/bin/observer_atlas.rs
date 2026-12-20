//! R02-C · Observer atlas on the reconstructed fixtures (SP, CL, TC families) against the 200-digit mpmath truth.
//!
//! Observers:
//!   O0 global Poincaré: absolute positions W·o in the root frame, then the Poincaré formula.
//!   O1 global stable polar: absolute positions, then the stable polar formula.
//!   O2 direct relative FP64: d(o, (W1⁻¹W2)·o) applied word by word, no compilation.
//!   O3 compiled relative: symbolic compile of W1⁻¹W2 (adjacent rules only), then the same application.
//!   O4 fixed-axis light-cone: admitted only for collinear words; otherwise OutsideContract.
//!
//! Pass criterion (declared before the run): relative error <= 1e-6 against the 40-digit truth.
//! usage: observer_atlas <fixtures.json> <out.jsonl> <summary.json>

use std::fs;
use std::io::Write;

use serde_json::{json, Value};
use thist_gf03::compile::{apply_word, compile, invert_word, Gen};
use thist_gf03::frame::{dist_origin, stable_distance, to_poincare};
use thist_gf03::lightcone::{lightcone_pair, LightConeResult};

const PASS_REL: f64 = 1e-6;

fn parse_word(v: &Value) -> Vec<Gen> {
    v.as_array()
        .unwrap()
        .iter()
        .map(|g| match g["k"].as_str().unwrap() {
            "b" => Gen::Boost { p: g["p"].as_array().unwrap().iter().map(|x| x.as_f64().unwrap()).collect() },
            "r" => Gen::Rot {
                m: g["m"].as_u64().unwrap() as usize,
                r: g["r"].as_array().unwrap().iter().map(|x| x.as_f64().unwrap()).collect(),
            },
            k => panic!("unknown generator {k}"),
        })
        .collect()
}

fn poincare_distance(a: &[f64], b: &[f64]) -> f64 {
    let pa = to_poincare(a);
    let pb = to_poincare(b);
    let du: f64 = pa.iter().zip(&pb).map(|(x, y)| (x - y) * (x - y)).sum();
    // norm2 is the Euclidean norm; the Poincaré denominator needs squared norms.
    let sq = |v: &[f64]| v.iter().map(|x| x * x).sum::<f64>();
    let den = (1.0 - sq(&pa)) * (1.0 - sq(&pb));
    if !(den > 0.0) {
        return f64::NAN;
    }
    2.0 * (du / den).sqrt().asinh()
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let doc: Value = serde_json::from_slice(&fs::read(&args[1]).unwrap()).unwrap();
    let mut out = fs::File::create(&args[2]).unwrap();
    let mut summary: std::collections::BTreeMap<String, Value> = Default::default();
    let mut worst: std::collections::BTreeMap<String, [f64; 5]> = Default::default();
    let mut fails: std::collections::BTreeMap<String, [u64; 5]> = Default::default();
    let mut count: std::collections::BTreeMap<String, u64> = Default::default();
    for f in doc["fixtures"].as_array().unwrap() {
        let m = f["m"].as_u64().unwrap() as usize;
        let w1 = parse_word(&f["w1"]);
        let w2 = parse_word(&f["w2"]);
        let truth: f64 = f["truth"].as_str().unwrap().parse().unwrap();
        let a = apply_word(&w1, m);
        let b = apply_word(&w2, m);
        let o0 = poincare_distance(&a, &b);
        let o1 = stable_distance(&a, &b);
        let mut rel_word = invert_word(&w1);
        rel_word.extend(w2.iter().cloned());
        let o2 = dist_origin(&apply_word(&rel_word, m));
        let (cw, _) = compile(&rel_word);
        let o3 = dist_origin(&apply_word(&cw, m));
        let o4 = match lightcone_pair(&w1, &w2) {
            LightConeResult::Value(d) => Some(d),
            LightConeResult::OutsideContract(_) => None,
        };
        let vals = [o0, o1, o2, o3];
        let rel: Vec<f64> = vals.iter().map(|v| ((v - truth).abs()) / truth.max(1e-300)).collect();
        let rel4 = o4.map(|v| (v - truth).abs() / truth.max(1e-300));
        let key = format!("{}-{}", f["family"].as_str().unwrap(), f["param"]);
        *count.entry(key.clone()).or_default() += 1;
        let w = worst.entry(key.clone()).or_insert([0.0; 5]);
        let fl = fails.entry(key.clone()).or_insert([0; 5]);
        for i in 0..4 {
            if !rel[i].is_finite() || rel[i] > w[i] {
                w[i] = if rel[i].is_finite() { rel[i] } else { f64::INFINITY };
            }
            if !(rel[i] <= PASS_REL) {
                fl[i] += 1;
            }
        }
        if let Some(r) = rel4 {
            if r > w[4] {
                w[4] = r;
            }
            if !(r <= PASS_REL) {
                fl[4] += 1;
            }
        }
        let line = json!({
            "id": f["family"].as_str().unwrap().to_string() + "-" + &f["param"].to_string() + "-" + &f["rep"].to_string(),
            "family": f["family"], "param": f["param"], "rep": f["rep"],
            "truth": truth,
            "O0_global_poincare": o0, "O1_global_stable": o1, "O2_direct_relative": o2,
            "O3_compiled_relative": o3, "O4_lightcone": o4,
            "rel_err": {"O0": rel[0], "O1": rel[1], "O2": rel[2], "O3": rel[3], "O4": rel4},
            "compiled_ops": cw.len(), "word_ops_in": rel_word.len(),
        });
        writeln!(out, "{}", line).unwrap();
    }
    for (k, w) in &worst {
        let fl = &fails[k];
        summary.insert(k.clone(), json!({
            "fixtures": count[k],
            "max_rel_err": {"O0_global_poincare": w[0], "O1_global_stable": w[1], "O2_direct_relative": w[2], "O3_compiled_relative": w[3], "O4_lightcone": w[4]},
            "fail_count_rel_gt_1e-6": {"O0_global_poincare": fl[0], "O1_global_stable": fl[1], "O2_direct_relative": fl[2], "O3_compiled_relative": fl[3], "O4_lightcone": fl[4]},
        }));
    }
    let doc_out = json!({
        "pass_criterion": format!("relative error <= {PASS_REL} against the 40-digit mpmath truth"),
        "families": summary,
    });
    fs::write(&args[3], serde_json::to_string_pretty(&doc_out).unwrap()).unwrap();
    println!("{}", serde_json::to_string_pretty(&doc_out).unwrap());
}
