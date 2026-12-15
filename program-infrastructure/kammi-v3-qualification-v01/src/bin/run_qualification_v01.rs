//! CLI runner for `kammi-v3-qualification-v01` that executes the full Phase 1.5 qualification
//! test matrix and failure-injection suite and writes versioned JSON receipts to `receipts/`.

use anyhow::Result;
use kammi_v3_qualification_v01::run_full_qualification_v01;
use std::path::Path;

fn main() -> Result<()> {
    let bundle = run_full_qualification_v01()?;
    let receipts_dir = Path::new(env!("CARGO_MANIFEST_DIR")).join("receipts");
    std::fs::create_dir_all(&receipts_dir)?;

    let interop_path = receipts_dir.join("mcp-interoperability-receipt-v01.json");
    let failure_path = receipts_dir.join("failure-injection-receipt-v01.json");
    let matrix_path = receipts_dir.join("qualification-matrix-receipt-v01.json");
    let manifest_path = receipts_dir.join("phase1-frozen-daemon-manifest-v01.json");

    std::fs::write(&interop_path, serde_json::to_string_pretty(&bundle.interop)?)?;
    std::fs::write(&failure_path, serde_json::to_string_pretty(&bundle.failures)?)?;
    std::fs::write(&matrix_path, serde_json::to_string_pretty(&bundle.matrix)?)?;
    std::fs::write(
        &manifest_path,
        serde_json::to_string_pretty(&bundle.frozen_manifest)?,
    )?;

    println!(
        "DISPOSITION: {}",
        bundle.matrix.disposition
    );
    println!(
        "MATRIX: {}/{} passed",
        bundle.matrix.passed_cases, bundle.matrix.total_cases
    );
    println!(
        "FAILURE_INJECTIONS: {}/{} passed",
        bundle.failures.passed_injections, bundle.failures.total_injections
    );
    println!(
        "FROZEN_MANIFEST_SHA256: {}",
        bundle.frozen_manifest.manifest_sha256
    );
    println!("RECEIPTS_WRITTEN_TO: {}", receipts_dir.display());
    Ok(())
}
