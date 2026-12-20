//! G0 Tier-2 budget investigation: arm config-diff verification (read-only; prints one JSON object).
//!
//! Arms: A = GEN-ACQ-v02-T2off (Tier-2 cap 0), B = frozen GEN-ACQ v02 (cap 10), C = GEN-ACQ-v02-T2K24
//! (cap 24). The check passes only if every pair differs at the top level in `label` and `tier2`
//! alone, and inside `tier2` only in `slot_cap`. Exit status is non-zero otherwise.

use std::process::ExitCode;

use gen_engine::acq_v01::{AcqV01Config, Tier2Config};
use serde_json::json;

fn top_fields(c: &AcqV01Config) -> Vec<(&'static str, String)> {
    vec![
        ("label", format!("{:?}", c.label)),
        ("base", format!("{:?}", c.base)),
        ("coverage_floor_override", format!("{:?}", c.coverage_floor_override)),
        ("coverage_exponent_override", format!("{:?}", c.coverage_exponent_override)),
        ("idf_coverage", format!("{:?}", c.idf_coverage)),
        ("tier2", format!("{:?}", c.tier2.is_some())),
        ("stem", format!("{:?}", c.stem)),
        ("compound", format!("{:?}", c.compound)),
    ]
}

fn tier2_fields(t: &Option<Tier2Config>) -> Vec<(&'static str, String)> {
    match t {
        Some(t) => vec![
            ("theta_df", format!("{:?}", t.theta_df)),
            ("k_target_min", format!("{:?}", t.k_target_min)),
            ("min_visible_coverage", format!("{:?}", t.min_visible_coverage)),
            ("slot_cap", format!("{:?}", t.slot_cap)),
        ],
        None => Vec::new(),
    }
}

/// Returns (top-level fields that differ, tier2 sub-fields that differ).
fn diff(a: &AcqV01Config, b: &AcqV01Config) -> (Vec<&'static str>, Vec<&'static str>) {
    let top: Vec<&'static str> = top_fields(a)
        .into_iter()
        .zip(top_fields(b))
        .filter(|(x, y)| x.1 != y.1)
        .map(|(x, _)| x.0)
        .collect();
    let sub: Vec<&'static str> = tier2_fields(&a.tier2)
        .into_iter()
        .zip(tier2_fields(&b.tier2))
        .filter(|(x, y)| x.1 != y.1)
        .map(|(x, _)| x.0)
        .collect();
    (top, sub)
}

fn main() -> ExitCode {
    let b = AcqV01Config::gen_acq_v02();
    let a = AcqV01Config::gen_acq_v02_t2off();
    let c = AcqV01Config::gen_acq_v02_t2k24();

    let allowed_top = ["label", "tier2"];
    let allowed_sub = ["slot_cap"];

    let mut all_allowed = true;
    let mut diffs = Vec::new();
    for (pair, x, y) in [("B-A", &b, &a), ("B-C", &b, &c), ("A-C", &a, &c)] {
        let (top, sub) = diff(x, y);
        let ok = top.iter().all(|f| allowed_top.contains(f)) && sub.iter().all(|f| allowed_sub.contains(f));
        all_allowed &= ok;
        diffs.push(json!({
            "pair": pair,
            "top_level_fields_differing": top,
            "tier2_fields_differing": sub,
            "only_slot_cap_and_label": ok,
        }));
    }

    let arm = |name: &str, c: &AcqV01Config| {
        json!({
            "arm": name,
            "label": c.label,
            "base": format!("{:?}", c.base),
            "tier2_slot_cap": c.tier2.and_then(|t| t.slot_cap),
            "tier2_theta_df": c.tier2.map(|t| t.theta_df),
            "tier2_min_visible_coverage": c.tier2.and_then(|t| t.min_visible_coverage),
            "tier2_k_target_min": c.tier2.map(|t| t.k_target_min),
            "idf_coverage": format!("{:?}", c.idf_coverage),
            "compound": format!("{:?}", c.compound),
            "validate": c.validate().is_ok(),
        })
    };
    let report = json!({
        "schema": "genesis.g0_tier2.arm_config_diff/v1",
        "purpose": "Arm isolation for the G0 Tier-2 budget investigation. Read-only; no retrieval run.",
        "arms": [arm("A", &a), arm("B", &b), arm("C", &c)],
        "diffs": diffs,
        "allowed_top_level_fields": allowed_top,
        "allowed_tier2_fields": allowed_sub,
        "all_pairs_only_slot_cap_and_label": all_allowed,
    });
    println!("{}", serde_json::to_string_pretty(&report).unwrap());
    if all_allowed {
        ExitCode::SUCCESS
    } else {
        ExitCode::FAILURE
    }
}
