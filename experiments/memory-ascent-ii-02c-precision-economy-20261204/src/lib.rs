pub mod fixture;
pub mod integrity;
pub mod memory;
pub mod model;
pub mod precision;
pub mod retention;
pub mod support;

use std::path::Path;

use model::{RunReceipt, sha256_file, write_json_new};

pub fn execute(repo_root: &Path, run_id: &str) -> Result<RunReceipt, Box<dyn std::error::Error>> {
    let workspace = Path::new(env!("CARGO_MANIFEST_DIR"));
    let run_dir = workspace.join("runs").join(run_id);
    if run_id.is_empty()
        || !run_id
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || byte == b'-')
        || run_dir.exists()
    {
        return Err("invalid or previously used run identity".into());
    }
    std::fs::create_dir_all(&run_dir)?;
    let pins = support::verify_parents(repo_root)?;
    let started = std::time::Instant::now();
    let precision = precision::run_precision(repo_root, &run_dir)?;
    write_json_new(
        &run_dir.join("II-02C-NUMERICAL-RECEIPT.json"),
        &precision.receipt,
    )?;
    write_json_new(
        &run_dir.join("II-02C-CANDIDATE-TRACES.json"),
        &precision.trace_export,
    )?;
    let integrity = integrity::run_integrity_probe(repo_root, &run_dir, &precision.geometries)?;
    write_json_new(&run_dir.join("II-02C-INTEGRITY-RECEIPT.json"), &integrity)?;
    let retention = retention::run_retention_probe(
        repo_root,
        &run_dir,
        &precision.geometries,
        &precision.receipt,
        &integrity,
    )?;
    write_json_new(&run_dir.join("II-02C-RETENTION-RECEIPT.json"), &retention)?;
    let receipt = RunReceipt {
        schema: "memory-ascent-ii-02c-run/v1".into(),
        identity: run_id.to_ascii_uppercase(),
        status: "BOUNDED_DEVELOPMENT_EXECUTED".into(),
        workspace: workspace.display().to_string(),
        parents: pins,
        precision: precision.receipt,
        integrity,
        retention,
        elapsed_us: started.elapsed().as_micros().min(u128::from(u64::MAX)) as u64,
    };
    write_json_new(&run_dir.join("II-02C-RUN-RECEIPT.json"), &receipt)?;
    let receipt_hash = sha256_file(&run_dir.join("II-02C-RUN-RECEIPT.json"))?;
    println!("receipt_sha256={receipt_hash}");
    println!(
        "receipt_path={}",
        run_dir.join("II-02C-RUN-RECEIPT.json").display()
    );
    Ok(receipt)
}
