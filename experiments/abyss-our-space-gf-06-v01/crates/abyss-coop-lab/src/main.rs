use abyss_coop_core::{
    read_population_index, run_bounded_controls, run_common, run_independent,
    run_shared_acquisition, RunReceipt,
};
use serde::Serialize;
use std::fs::{self, File};
use std::io::{BufWriter, Write};
use std::path::{Path, PathBuf};

#[derive(Serialize)]
struct ComparisonRow {
    trial: u32,
    role: String,
    generation: u32,
    source_sha256: String,
    independent_sha256: String,
    shared_scan_sha256: String,
    common_sha256: String,
    exact_parity: bool,
    independent_acquisitions: u64,
    shared_scan_acquisitions: u64,
    common_acquisitions: u64,
    independent_logical_source_bytes: u64,
    shared_scan_logical_source_bytes: u64,
    common_logical_source_bytes: u64,
    independent_coordinate_products: u64,
    shared_scan_coordinate_products: u64,
    common_coordinate_products: u64,
    independent_reachable_candidates: u64,
    shared_scan_reachable_candidates: u64,
    common_reachable_candidates: u64,
    common_unique_reachable_objects: u64,
    independent_evidence_bytes: u64,
    common_evidence_bytes: u64,
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = std::env::current_dir()?;
    let index_path = root.join("data/fixtures/POPULATION-INDEX-GF06-V01.jsonl");
    let entries = read_population_index(&index_path)?;
    let results = root.join("results");
    fs::create_dir_all(&results)?;
    let bounded = run_bounded_controls();
    if bounded["verification"]["native_invariants_passed"] != true {
        return Err("bounded native mathematical control failed".into());
    }
    write_json(
        &results.join("GF06-BOUNDED-NATIVE-CONTROLS-V02.json"),
        &bounded,
    )?;
    let mut rows = Vec::new();
    for entry in entries.iter().filter(|e| e.generation.as_u64().is_some()) {
        let generation = entry
            .generation
            .as_u64()
            .ok_or("generation is not numeric")? as u32;
        for trial in 1..=5 {
            let independent = run_independent(&root, entry)?;
            let shared_scan = run_shared_acquisition(&root, entry)?;
            let common = run_common(&root, entry)?;
            let exact_parity = independent.canonical_sha256 == common.canonical_sha256
                && independent.canonical_sha256 == shared_scan.canonical_sha256;
            write_receipt(&results, &independent, trial)?;
            write_receipt(&results, &shared_scan, trial)?;
            write_receipt(&results, &common, trial)?;
            rows.push(comparison(
                &independent,
                &shared_scan,
                &common,
                exact_parity,
                generation,
                trial,
            ));
            if !exact_parity {
                write_json(
                    &results.join(format!(
                        "GF06-{}-G{}-T{}-PARITY-FAILURE.json",
                        entry.role, generation, trial
                    )),
                    &rows,
                )?;
                return Err(format!(
                    "zero-mismatch gate failed for {} generation {} trial {}",
                    entry.role, generation, trial
                )
                .into());
            }
        }
    }
    write_json(&results.join("GF06-INTEGRATED-COMPARISON-V08.json"), &rows)?;
    println!("{}", serde_json::to_string(&rows)?);
    Ok(())
}

fn comparison(
    direct: &RunReceipt,
    shared_scan: &RunReceipt,
    common: &RunReceipt,
    exact_parity: bool,
    generation: u32,
    trial: u32,
) -> ComparisonRow {
    ComparisonRow {
        trial,
        role: direct.identity.role.clone(),
        generation,
        source_sha256: direct.identity.source_sha256.clone(),
        independent_sha256: direct.canonical_sha256.clone(),
        shared_scan_sha256: shared_scan.canonical_sha256.clone(),
        common_sha256: common.canonical_sha256.clone(),
        exact_parity,
        independent_acquisitions: direct.costs.logical_acquisitions,
        shared_scan_acquisitions: shared_scan.costs.logical_acquisitions,
        common_acquisitions: common.costs.logical_acquisitions,
        independent_logical_source_bytes: direct.costs.logical_source_bytes,
        shared_scan_logical_source_bytes: shared_scan.costs.logical_source_bytes,
        common_logical_source_bytes: common.costs.logical_source_bytes,
        independent_coordinate_products: direct.costs.coordinate_products,
        shared_scan_coordinate_products: shared_scan.costs.coordinate_products,
        common_coordinate_products: common.costs.coordinate_products,
        independent_reachable_candidates: direct.costs.reachable_candidates,
        shared_scan_reachable_candidates: shared_scan.costs.reachable_candidates,
        common_reachable_candidates: common.costs.reachable_candidates,
        common_unique_reachable_objects: common.costs.unique_reachable_objects,
        independent_evidence_bytes: direct.costs.evidence_bytes,
        common_evidence_bytes: common.costs.evidence_bytes,
    }
}

fn write_receipt(
    directory: &Path,
    receipt: &RunReceipt,
    trial: u32,
) -> Result<(), Box<dyn std::error::Error>> {
    let name = format!(
        "GF06-{}-G{}-{}-T{:02}-V08.json",
        receipt.identity.role,
        receipt.identity.generation,
        receipt.strategy.to_ascii_uppercase().replace('-', "_"),
        trial
    );
    let mut value = serde_json::to_value(receipt)?;
    value["trial"] = serde_json::json!(trial);
    write_json(&directory.join(name), &value)
}

fn write_json<T: Serialize>(path: &PathBuf, value: &T) -> Result<(), Box<dyn std::error::Error>> {
    let file = File::create(path)?;
    let mut writer = BufWriter::new(file);
    serde_json::to_writer_pretty(&mut writer, value)?;
    writer.write_all(b"\n")?;
    writer.flush()?;
    Ok(())
}
