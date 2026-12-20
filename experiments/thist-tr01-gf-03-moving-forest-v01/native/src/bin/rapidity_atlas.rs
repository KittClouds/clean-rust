//! R02-C v2 · Observer atlas against the exact rational reference (results/fixtures-v2.json).
//!
//! Every observer reports d(o, W·o) for the relative word W = W1⁻¹W2. Each outcome has exactly one status:
//!   ok               a finite estimate; the relative error is recorded
//!   nonfinite        the evaluation produced inf or NaN (numerical failure, preserved)
//!   refused:<reason> the observer refused the input (overflow boundary, invalid transform)
//!   outside_contract the observer's admission contract does not cover the word (light-cone, collinear-only)
//!
//! Observers:
//!   O2    direct relative FP64, p-chart, no compilation, naive norm.
//!   O3    p-chart compiled relative (collinear merge in the Poincaré radius; refused at the boundary), naive norm.
//!   O3R   rapidity-compiled relative, scaled norm (the proposed observer).
//!   O3Rn  rapidity-compiled relative, naive norm (control: isolates the norm overflow).
//!   O3Ru  rapidity evaluation without compilation, scaled norm (control: isolates compilation).
//!   O4    fixed-axis light-cone observer (collinear words only).
//!
//! Pass criterion (declared before the v2 run): relative error <= 1e-6 against the exact reference.
//! usage: rapidity_atlas <fixtures-v2.json> <out.jsonl> <summary.json>

use std::collections::BTreeMap;
use std::fs;
use std::io::Write;

use serde_json::{json, Value};
use thist_gf03::compile::{apply_word, compile, invert_word, Gen};
use thist_gf03::frame::{dist_origin, dist_origin_scaled};
use thist_gf03::lightcone::{lightcone_pair, LightConeResult};
use thist_gf03::rapidity::{rapidity_distance, rapidity_distance_naive_norm, RapidityError};

const PASS_REL: f64 = 1e-6;
const OBS: [&str; 6] = ["O2", "O3", "O3R", "O3Rn", "O3Ru", "O4"];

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

/// Outcome of one observer on one fixture.
#[derive(Clone)]
struct Outcome {
    status: String,
    estimate: Option<f64>,
    rel_err: Option<f64>,
}

fn outcome(est: Result<f64, String>, truth: f64) -> Outcome {
    match est {
        Err(reason) => Outcome { status: reason, estimate: None, rel_err: None },
        Ok(v) if !v.is_finite() => Outcome { status: "nonfinite".into(), estimate: None, rel_err: None },
        Ok(v) => Outcome { status: "ok".into(), estimate: Some(v), rel_err: Some((v - truth).abs() / truth) },
    }
}

fn rapid_err(e: RapidityError) -> String {
    match e {
        RapidityError::Overflow { tau } => format!("refused:overflow(tau={tau:.3})"),
        RapidityError::Frame(f) => format!("refused:{f}"),
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    let doc: Value = serde_json::from_slice(&fs::read(&args[1]).unwrap()).unwrap();
    let mut out = fs::File::create(&args[2]).unwrap();
    // group -> observer index -> counts
    let mut count: BTreeMap<String, u64> = BTreeMap::new();
    let mut ok_n: BTreeMap<String, [u64; 6]> = BTreeMap::new();
    let mut pass_n: BTreeMap<String, [u64; 6]> = BTreeMap::new();
    let mut worst: BTreeMap<String, [f64; 6]> = BTreeMap::new();
    let mut nonfin: BTreeMap<String, [u64; 6]> = BTreeMap::new();
    let mut refused: BTreeMap<String, [u64; 6]> = BTreeMap::new();
    for f in doc["fixtures"].as_array().unwrap() {
        let m = f["m"].as_u64().unwrap() as usize;
        let w1 = parse_word(&f["w1"]);
        let w2 = parse_word(&f["w2"]);
        let truth: f64 = f["exact_distance"].as_str().unwrap().parse().unwrap();
        let mut rel = invert_word(&w1);
        rel.extend(w2.iter().cloned());
        let raw = f["param"].as_str().map(|s| s.to_string()).unwrap_or_else(|| f["param"].to_string());
        let group = format!("{}-{}", f["family"].as_str().unwrap(), raw.split("-n").next().unwrap());
        let o2 = outcome(Ok(dist_origin(&apply_word(&rel, m))), truth);
        let (cw, _) = compile(&rel);
        let o3 = outcome(Ok(dist_origin(&apply_word(&cw, m))), truth);
        let o3r = outcome(rapidity_distance(&rel, m).map_err(rapid_err), truth);
        let o3rn = outcome(rapidity_distance_naive_norm(&rel, m).map_err(rapid_err), truth);
        // O3Ru: uncompiled rapidity evaluation with the scaled norm (compilation is the only difference from O3R).
        let o3ru_res: Result<f64, String> = (|| {
            let mut v = vec![0.0; m + 1];
            v[0] = 1.0;
            for g in rel.iter().rev() {
                v = thist_gf03::rapidity::from_gen(g).to_frame().map_err(rapid_err)?.apply(&v);
            }
            Ok(dist_origin_scaled(&v))
        })();
        let o3ru = outcome(o3ru_res, truth);
        let o4 = match lightcone_pair(&w1, &w2) {
            LightConeResult::Value(d) => outcome(Ok(d), truth),
            LightConeResult::OutsideContract(_) => Outcome { status: "outside_contract".into(), estimate: None, rel_err: None },
        };
        let outs = [o2, o3, o3r, o3rn, o3ru, o4];
        *count.entry(group.clone()).or_default() += 1;
        let w = worst.entry(group.clone()).or_insert([0.0; 6]);
        let ok = ok_n.entry(group.clone()).or_insert([0; 6]);
        let ps = pass_n.entry(group.clone()).or_insert([0; 6]);
        let nf = nonfin.entry(group.clone()).or_insert([0; 6]);
        let rf = refused.entry(group.clone()).or_insert([0; 6]);
        for (i, o) in outs.iter().enumerate() {
            match o.rel_err {
                Some(e) => {
                    ok[i] += 1;
                    if e <= PASS_REL {
                        ps[i] += 1;
                    }
                    if e > w[i] {
                        w[i] = e;
                    }
                }
                None if o.status == "nonfinite" => nf[i] += 1,
                None => rf[i] += 1,
            }
        }
        let row = json!({
            "id": format!("{}-{}-{}", f["family"].as_str().unwrap(), raw, f["rep"]),
            "family": f["family"], "param": raw, "group": group, "truth_exact": truth,
            "observers": OBS.iter().zip(outs.iter()).map(|(n, o)| (n.to_string(), json!({
                "status": o.status, "estimate": o.estimate, "rel_err": o.rel_err}))).collect::<serde_json::Map<_, _>>(),
            "word_in": rel.len(), "O3_ops_out": cw.len(),
        });
        writeln!(out, "{}", row).unwrap();
    }
    let mut groups = serde_json::Map::new();
    for (g, c) in &count {
        let mut per = serde_json::Map::new();
        for (i, n) in OBS.iter().enumerate() {
            per.insert(
                n.to_string(),
                json!({
                    "ok": ok_n[g][i], "pass_rel_le_1e-6": pass_n[g][i],
                    "nonfinite": nonfin[g][i], "refused_or_outside": refused[g][i],
                    "max_rel_err_over_ok": worst[g][i],
                }),
            );
        }
        groups.insert(g.clone(), json!({"fixtures": c, "observers": per}));
    }
    let summary = json!({
        "pass_criterion": format!("relative error <= {PASS_REL} against the exact rational reference"),
        "observers": OBS,
        "groups": groups,
    });
    fs::write(&args[3], serde_json::to_string_pretty(&summary).unwrap()).unwrap();
    println!("groups: {}", count.len());
}

