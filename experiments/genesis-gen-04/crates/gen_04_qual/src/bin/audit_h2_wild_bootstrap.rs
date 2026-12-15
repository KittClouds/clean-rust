//! Isolated synthetic-only calibration of the rejected GEN-04 V02.2 H2 candidate.
//! This executable does not load project datasets, custody material, or prospective inputs.

use anyhow::{Context, Result};
use serde::Serialize;
use std::fs;
use std::path::PathBuf;

#[path = "../stats_lock_v02_2.rs"]
#[allow(dead_code)]
mod candidate;
mod shared {
    #[inline]
    pub fn round6(value: f64) -> f64 {
        (value * 1_000_000.0).round() / 1_000_000.0
    }
}

#[derive(Serialize)]
struct CalibrationReceipt {
    schema: &'static str,
    audit_id: &'static str,
    status: &'static str,
    scope: &'static str,
    method: &'static str,
    nominal_alpha: f64,
    null_replicates_per_fixture: usize,
    wild_draws_per_test: usize,
    prospective_consumed: bool,
    canonical_v02_1_modified: bool,
    fixtures: Vec<candidate::NullCalibrationSummary>,
}

fn main() -> Result<()> {
    let args: Vec<_> = std::env::args_os().collect();
    let output = args.get(1).map(PathBuf::from).unwrap_or_else(|| {
        PathBuf::from("results/gen04_h2_wild_bootstrap_candidate_audit_v01.json")
    });

    // These inputs only satisfy the diagnostic API; all calibration outcomes are generated
    // from the six deterministic synthetic null fixtures inside the candidate module.
    let dev: Vec<f64> = (0..32).map(|i| i as f64 / 31.0).collect();
    let fixtures = candidate::validate_dev_null_calibration(&dev, &dev, 1_000)
        .context("run synthetic null calibration")?;
    let failed = fixtures.iter().any(|row| !row.calibration_pass);
    let receipt = CalibrationReceipt {
        schema: "genesis_gen.gen04_h2_wild_bootstrap_candidate_audit/v01",
        audit_id: "GEN04-H2-WILD-BOOTSTRAP-CANDIDATE-001",
        status: if failed {
            "REJECTED_SYNTHETIC_CALIBRATION_FAILURE"
        } else {
            "CALIBRATION_SCREEN_PASSED_NOT_QUALIFIED"
        },
        scope: "Synthetic null fixtures only; no benchmark, custody, protected, or prospective inputs.",
        method: "Paired studentized Mammen wild multiplier over candidate CVaR influence values; 999 draws per test.",
        nominal_alpha: 0.05,
        null_replicates_per_fixture: 1_000,
        wild_draws_per_test: 999,
        prospective_consumed: false,
        canonical_v02_1_modified: false,
        fixtures,
    };
    let parent = output.parent().unwrap_or_else(|| std::path::Path::new("."));
    fs::create_dir_all(parent).context("create receipt directory")?;
    fs::write(&output, serde_json::to_vec_pretty(&receipt)?)
        .context("write calibration receipt")?;
    println!("{}", output.display());
    println!("{}", receipt.status);
    Ok(())
}
