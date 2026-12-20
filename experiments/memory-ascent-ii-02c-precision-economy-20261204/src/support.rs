use std::path::Path;

use crate::model::{
    PARENT_A_MANIFEST_SHA256, PARENT_B_EXECUTABLE_SHA256, PARENT_B_MANIFEST_SHA256, ParentPins,
    sha256_file,
};

const II02A_ROOT: &str = "experiments/memory-ascent-ii-02a-vector-anatomy-20261204";
const II02B_ROOT: &str = "experiments/memory-ascent-ii-02b-persistent-geometry-20261204";
const II02A_NUMERICAL: &str = "runs/ii-02a-dev-v03/measured/results/II-02A-NUMERICAL-FIDELITY.json";

pub fn verify_parents(repo_root: &Path) -> Result<ParentPins, Box<dyn std::error::Error>> {
    let a_root = repo_root.join(II02A_ROOT);
    let b_root = repo_root.join(II02B_ROOT);
    let a_manifest = a_root.join("II-02A-EVIDENCE-MANIFEST.json");
    let b_manifest = b_root.join("II-02B-EVIDENCE-MANIFEST.json");
    let a_observed = sha256_file(&a_manifest)?;
    let b_observed = sha256_file(&b_manifest)?;
    if a_observed != PARENT_A_MANIFEST_SHA256 || b_observed != PARENT_B_MANIFEST_SHA256 {
        return Err("frozen II-02A or II-02B manifest pin mismatch".into());
    }
    let a_manifest_value: serde_json::Value = serde_json::from_slice(&std::fs::read(&a_manifest)?)?;
    let b_manifest_value: serde_json::Value = serde_json::from_slice(&std::fs::read(&b_manifest)?)?;
    let a_source_files_verified = verify_file_entries(
        repo_root,
        a_manifest_value["source_repository"]["source_file_hashes"]
            .as_array()
            .ok_or("II-02A source hash inventory missing")?,
    )?;
    let b_files_verified = verify_file_entries(
        repo_root,
        b_manifest_value["files"]
            .as_array()
            .ok_or("II-02B evidence manifest file list missing")?,
    )?;
    if b_files_verified != b_manifest_value["file_count"].as_u64().unwrap_or(0) as usize {
        return Err("II-02B evidence manifest count does not match verified files".into());
    }
    let b_pins = &b_manifest_value["parent_pins"];
    if b_pins["ii02a"].as_str() != Some(PARENT_A_MANIFEST_SHA256) {
        return Err("II-02B does not bind the registered II-02A manifest".into());
    }
    let bc103_manifest =
        repo_root.join("experiments/memory-ascent-bc1-03-20261204/BC1-03-SHA256SUMS.txt");
    let bc103_sha256 = sha256_file(&bc103_manifest)?;
    let bc101_receipt: serde_json::Value = serde_json::from_slice(&std::fs::read(
        repo_root.join("experiments/memory-ascent-bc1-02-20261204/BC1-02-PARENT-PIN-RECEIPT.json"),
    )?)?;
    let bc101_sha256 = bc101_receipt["manifest_sha256_observed"]
        .as_str()
        .ok_or("BC1-01 parent pin missing from BC1-02 receipt")?
        .to_owned();
    let bc103_expected = b_pins["bc103"].as_str().ok_or("BC1-03 pin missing")?;
    let bc101_expected = b_pins["bc101"].as_str().ok_or("BC1-01 pin missing")?;
    if bc103_sha256 != bc103_expected || bc101_sha256 != bc101_expected {
        return Err("Base Camp I parent identity mismatch".into());
    }
    let executable = b_root.join("runs/ii-02b-dev-v05/bin/ii-02b-dev-v05.exe");
    let executable_sha256 = sha256_file(&executable)?;
    if executable_sha256 != PARENT_B_EXECUTABLE_SHA256 {
        return Err("measured II-02B V05 executable hash mismatch".into());
    }
    let large_fixture_count = verify_large_fixtures(repo_root)?;
    let numerical_receipt = a_root.join(II02A_NUMERICAL);
    Ok(ParentPins {
        ii02b_manifest_expected: PARENT_B_MANIFEST_SHA256.into(),
        ii02b_manifest_observed: b_observed,
        ii02a_manifest_expected: PARENT_A_MANIFEST_SHA256.into(),
        ii02a_manifest_observed: a_observed,
        ii02a_source_files_verified: a_source_files_verified,
        ii02a_large_fixture_artifacts_verified: large_fixture_count,
        ii02a_numerical_receipt_sha256: sha256_file(&numerical_receipt)?,
        ii02b_v05_executable_sha256: executable_sha256,
        bc103_manifest_sha256: bc103_sha256,
        bc101_manifest_sha256: bc101_sha256,
    })
}

pub fn verify_large_fixtures(repo_root: &Path) -> Result<usize, Box<dyn std::error::Error>> {
    let receipt_path = repo_root.join(II02A_ROOT).join(II02A_NUMERICAL);
    let receipt: serde_json::Value = serde_json::from_slice(&std::fs::read(&receipt_path)?)?;
    let base = receipt_path
        .parent()
        .ok_or("II-02A receipt directory missing")?
        .parent()
        .ok_or("II-02A results directory missing")?;
    let mut checked = 0;
    let mut unique = std::collections::BTreeSet::new();
    for case in receipt["cases"].as_array().ok_or("II-02A cases missing")? {
        if case["rows"].as_u64() != Some(4096) {
            continue;
        }
        for (path_field, digest_field) in [
            ("source_page_path", "source_page_sha256"),
            ("quantized_path", "quantized_sha256"),
        ] {
            let relative = case[path_field].as_str().ok_or("artifact path missing")?;
            let expected = case[digest_field]
                .as_str()
                .ok_or("artifact digest missing")?;
            let path = base.join(relative);
            if !unique.insert(path.clone()) {
                continue;
            }
            if sha256_file(&path)? != expected {
                return Err(
                    format!("II-02A large fixture digest mismatch: {}", path.display()).into(),
                );
            }
            checked += 1;
        }
    }
    if checked != 12 {
        return Err(format!("expected 12 unique large fixtures, verified {checked}").into());
    }
    Ok(checked)
}

fn verify_file_entries(
    repo_root: &Path,
    entries: &[serde_json::Value],
) -> Result<usize, Box<dyn std::error::Error>> {
    let mut checked = 0;
    for entry in entries {
        let relative = entry["path"].as_str().ok_or("manifest path missing")?;
        let path = repo_root.join(relative);
        if !path.is_file() {
            return Err(format!("pinned file missing: {}", path.display()).into());
        }
        let expected_bytes = entry["bytes"]
            .as_u64()
            .ok_or("manifest byte length missing")?;
        if std::fs::metadata(&path)?.len() != expected_bytes {
            return Err(format!("pinned byte length mismatch: {}", path.display()).into());
        }
        let expected_hash = entry["sha256"].as_str().ok_or("manifest hash missing")?;
        if sha256_file(&path)? != expected_hash {
            return Err(format!("pinned digest mismatch: {}", path.display()).into());
        }
        checked += 1;
    }
    Ok(checked)
}
