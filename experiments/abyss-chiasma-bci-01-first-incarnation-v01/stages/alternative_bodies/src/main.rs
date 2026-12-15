use chiasma_bci01_alternative_bodies::{geometry, symbolic};
use memmap2::MmapOptions;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::fs::{File, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::Instant;

const SYMBOLIC_REFERENCE_SHA: &str =
    "26edbe77969b3747828c603aa9ddda152cdf35b14815434dd852c26b7a188ec4";
const SYMBOLIC_FRESH_SHA: &str = "4e325fcec9512da72b22324df953da6078b985eb4e58fde5d406ac1930f4469f";
const GEOMETRIC_FRESH_SHA: &str =
    "cf0900410901c93b3db20c1a104cdea176bda14db066c8a419aa84ebb9b1f471";

fn read_json<T: serde::de::DeserializeOwned>(
    path: &Path,
    expected_sha: &str,
) -> Result<(T, String), String> {
    let file = File::open(path).map_err(|e| format!("open {}: {e}", path.display()))?;
    // Frozen populations are immutable inputs; the mapping is read-only and hash-bound.
    let map = unsafe { MmapOptions::new().map(&file) }
        .map_err(|e| format!("map {}: {e}", path.display()))?;
    let digest = format!("{:x}", Sha256::digest(&map));
    if digest != expected_sha {
        return Err(format!(
            "input hash mismatch for {}: {digest}",
            path.display()
        ));
    }
    let value =
        serde_json::from_slice(&map).map_err(|e| format!("parse {}: {e}", path.display()))?;
    Ok((value, digest))
}

fn write_new<T: serde::Serialize>(path: &Path, value: &T) -> Result<String, String> {
    let bytes = serde_json::to_vec_pretty(value).map_err(|e| e.to_string())?;
    let mut file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)
        .map_err(|e| format!("create new {}: {e}", path.display()))?;
    file.write_all(&bytes).map_err(|e| e.to_string())?;
    file.write_all(b"\n").map_err(|e| e.to_string())?;
    Ok(format!(
        "{:x}",
        Sha256::digest([bytes.as_slice(), b"\n"].concat())
    ))
}

fn main() {
    if let Err(error) = run() {
        eprintln!("stage C/D failed closed: {error}");
        std::process::exit(2);
    }
}

fn run() -> Result<(), String> {
    let args: Vec<String> = std::env::args().collect();
    if args.len() != 3 {
        return Err("usage: stage_cd <workspace-root> <new-run-directory>".into());
    }
    let root = PathBuf::from(&args[1]);
    let run_dir = PathBuf::from(&args[2]);
    std::fs::create_dir(&run_dir).map_err(|e| format!("create run directory: {e}"))?;
    let (symbolic_reference, sha_reference) = read_json::<symbolic::SymbolicPopulation>(
        &root.join("data/FROZEN-SYMBOLIC-REFERENCE-POPULATION-V01.json"),
        SYMBOLIC_REFERENCE_SHA,
    )?;
    let (symbolic_fresh, sha_symbolic_fresh) = read_json::<symbolic::SymbolicPopulation>(
        &root.join("data/FROZEN-SYMBOLIC-FRESH-POPULATION-V01.json"),
        SYMBOLIC_FRESH_SHA,
    )?;
    let (geometric_fresh, sha_geometric_fresh) = read_json::<geometry::GeometryPopulation>(
        &root.join("data/FROZEN-GEOMETRIC-FRESH-POPULATION-V01.json"),
        GEOMETRIC_FRESH_SHA,
    )?;
    let symbolic_clock = Instant::now();
    let symbolic_atlas = symbolic::evaluate(&symbolic_reference, &symbolic_fresh)?;
    let symbolic_elapsed_ns = symbolic_clock.elapsed().as_nanos();
    let geometric_clock = Instant::now();
    let geometric_atlas = geometry::evaluate(&geometric_fresh)?;
    let geometric_elapsed_ns = geometric_clock.elapsed().as_nanos();
    let sym_path = run_dir.join("SYMBOLIC-NATIVE-ATLAS-V01.json");
    let geo_path = run_dir.join("GEOMETRIC-NATIVE-ATLAS-V01.json");
    let sym_hash = write_new(&sym_path, &symbolic_atlas)?;
    let geo_hash = write_new(&geo_path, &geometric_atlas)?;
    let receipt: Value = json!({
        "schema": "CHIASMA-BCI01-STAGE-CD-NATIVE-EXECUTION-RECEIPT-V01",
        "input_population_hashes": {
            "symbolic_reference": sha_reference,
            "symbolic_fresh": sha_symbolic_fresh,
            "geometric_fresh": sha_geometric_fresh
        },
        "outputs": [
            {"path": sym_path.file_name().unwrap().to_string_lossy(), "sha256": sym_hash},
            {"path": geo_path.file_name().unwrap().to_string_lossy(), "sha256": geo_hash}
        ],
        "symbolic_models": symbolic_atlas["models"],
        "symbolic_transitions": symbolic_atlas["transition_checks"],
        "symbolic_trajectory_steps": symbolic_atlas["trajectory_steps"],
        "symbolic_candidate_plus_checker_elapsed_ns": symbolic_elapsed_ns,
        "geometric_models": geometric_atlas["models"],
        "geometric_components": geometric_atlas["component_count"],
        "geometric_candidate_plus_checker_elapsed_ns": geometric_elapsed_ns,
        "symbolic_mismatches": symbolic_atlas["mismatches"],
        "geometric_mismatches": geometric_atlas["mismatches"],
        "qualification": "HOLD"
    });
    write_new(
        &run_dir.join("STAGE-CD-NATIVE-EXECUTION-RECEIPT-V01.json"),
        &receipt,
    )?;
    println!("{}", serde_json::to_string_pretty(&receipt).unwrap());
    Ok(())
}
