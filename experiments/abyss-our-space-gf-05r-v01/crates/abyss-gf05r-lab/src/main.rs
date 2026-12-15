use abyss_gf05_lab::ranking::{evaluate_fixture, RankingFixture};
use abyss_gf05r_lab::frontier::{capacities, oracle_trace, run_policy, Policy, PolicyResult};
use abyss_gf05r_lab::horizon::{evaluate_small_horizons, HorizonCell};
use abyss_gf05r_lab::io::{load_population, LoadReceipt};
use abyss_gf05r_lab::lifecycle::{run_lifecycle, LifecycleReceipt};
use abyss_gf05r_lab::{estimate_working_set_bytes, validate_fixture, PopulationFixture};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

#[derive(Debug, Serialize)]
struct PopulationReceipt {
    role: String,
    input: LoadReceipt,
    modeled_working_set_bytes_lower_bound: u64,
    oracle_ns: u128,
    oracle_score_evaluations: u64,
    strategy_results: Vec<PolicyResult>,
    exact_mismatch_total: u64,
}

#[derive(Debug, Serialize)]
struct InheritedRegression {
    role: String,
    source_bytes: u64,
    source_sha256: String,
    updates: u64,
    exact_mismatches: u64,
    reserve_fallbacks: u64,
    frontier_fallbacks: u64,
    elapsed_ns: u128,
}

#[derive(Debug, Serialize)]
struct RunReceipt {
    schema: &'static str,
    run_id: &'static str,
    run_date: &'static str,
    status: &'static str,
    qualification: &'static str,
    input_population_manifest_sha256: String,
    populations: Vec<PopulationReceipt>,
    inherited_gf05_regression: Vec<InheritedRegression>,
    deletion_horizon_cells: Vec<HorizonCell>,
    lifecycle: LifecycleReceipt,
    attribution: Vec<&'static str>,
    limitations: Vec<&'static str>,
}

fn main() {
    if let Err(err) = run() {
        eprintln!("GF-05R run refused: {err}");
        std::process::exit(1);
    }
}

fn run() -> Result<(), String> {
    let root = std::env::args_os()
        .nth(1)
        .map(PathBuf::from)
        .unwrap_or(std::env::current_dir().map_err(|e| e.to_string())?);
    let population_dir = root.join("data/gf05r-populations");
    let manifest_path = population_dir.join("POPULATION-MANIFEST-GF05R-V02.json");
    let population_manifest_sha256 = sha_file(&manifest_path)?;
    let roles = ["dev", "select", "stress", "burst-deletion-control"];
    let mut populations = Vec::with_capacity(roles.len());
    for role in roles {
        let path = population_dir.join(format!("ranking-{role}.json"));
        let (fixture, input) = load_population(&path)?;
        validate_fixture(&fixture).map_err(str::to_owned)?;
        populations.push(run_population(
            &fixture,
            input,
            estimate_working_set_bytes(&fixture),
        )?);
    }
    let inherited_gf05_regression = run_inherited_regressions(&root)?;
    let deletion_horizon_cells = evaluate_small_horizons();
    if deletion_horizon_cells
        .iter()
        .any(|cell| !cell.equivalence_verified)
    {
        return Err("finite deletion-horizon enumeration mismatch".into());
    }
    let child = std::env::current_exe()
        .map_err(|e| e.to_string())?
        .with_file_name(format!("gf05r_fault_child{}", std::env::consts::EXE_SUFFIX));
    if !child.exists() {
        return Err(format!("fault child binary missing: {}", child.display()));
    }
    let lifecycle = run_lifecycle(&child, 12)?;
    if populations.iter().any(|p| p.exact_mismatch_total != 0)
        || inherited_gf05_regression
            .iter()
            .any(|r| r.exact_mismatches != 0)
        || populations
            .iter()
            .flat_map(|p| &p.strategy_results)
            .any(|r| !r.matches_independent_oracle)
    {
        return Err("zero-mismatch gate failed".into());
    }
    let receipt = RunReceipt {
        schema: "gf05r.computational-receipt.v1",
        run_id: "gf05r-continuity-reckoning-v01-a002",
        run_date: "2026-12-12",
        status: "COMPLETE_SYNTHETIC_RECONCILIATION",
        qualification: "HOLD",
        input_population_manifest_sha256: population_manifest_sha256,
        populations,
        inherited_gf05_regression,
        deletion_horizon_cells,
        lifecycle,
        attribution: vec![
            "CPU-only synthetic run; immutable GF-05 source and V03 fixtures are regression inputs.",
            "Source JSON is read-only mmapped and hashed before parse; typed vectors are materialized.",
            "Exact scores use wide SIMD in the i8 domain and checked i128 fallback outside it.",
            "Independent Rust scalar oracle controls all new policy outputs; Python control receipt is separate.",
            "Five repeated warm in-process timings; no cold-cache or physical-I/O assertion.",
        ],
        limitations: vec![
            "No real ORRAENIX archive census or production source authority test.",
            "Process-exit fault injection is not OS crash or power-loss durability evidence.",
            "Reclamation leaves committed history and orphan manifests/staging files conservatively.",
            "Host peak private bytes and physical reads were not measured; reported state bytes are lower bounds.",
            "Synthetic disclosure lock does not establish external permission linearization or TOCTOU safety.",
            "No GF-06 execution; scientific qualification remains HOLD.",
        ],
    };
    let out_path = root.join("results/GF05R-COMPUTATIONAL-RECEIPT-V02.json");
    let mut bytes = serde_json::to_vec_pretty(&receipt).map_err(|e| e.to_string())?;
    bytes.push(b'\n');
    fs::write(&out_path, &bytes).map_err(|e| e.to_string())?;
    println!("{}", String::from_utf8_lossy(&serde_json::to_vec(&serde_json::json!({
        "run_id": "gf05r-continuity-reckoning-v01-a002",
        "receipt": out_path,
        "receipt_bytes": bytes.len(),
        "populations": receipt.populations.len(),
        "ranking_cases": receipt.populations.iter().map(|p| p.strategy_results.len()).sum::<usize>(),
        "zero_mismatch": true,
        "publication_races": receipt.lifecycle.single_winner_races,
        "crash_stages": receipt.lifecycle.crash_stages.len(),
    })).map_err(|e| e.to_string())?));
    Ok(())
}

fn run_population(
    f: &PopulationFixture,
    input: LoadReceipt,
    modeled_working_set_bytes_lower_bound: u64,
) -> Result<PopulationReceipt, String> {
    validate_fixture(f).map_err(str::to_owned)?;
    let oracle = oracle_trace(f)?;
    let mut strategy_results = Vec::new();
    strategy_results.push(run_policy(f, &oracle, Policy::FullScan, None, 5)?);
    strategy_results.push(run_policy(f, &oracle, Policy::FixedUnbounded, None, 5)?);
    if f.topk <= f.candidate_vectors.len() {
        for capacity in capacities(f) {
            strategy_results.push(run_policy(
                f,
                &oracle,
                Policy::FixedCapacityRescan,
                Some(capacity),
                5,
            )?);
            strategy_results.push(run_policy(
                f,
                &oracle,
                Policy::RisingBoundary,
                Some(capacity),
                5,
            )?);
        }
    }
    let exact_mismatch_total = strategy_results
        .iter()
        .map(|r| r.counters.exact_mismatches)
        .sum();
    Ok(PopulationReceipt {
        role: f.role.clone(),
        input,
        modeled_working_set_bytes_lower_bound,
        oracle_ns: oracle.elapsed_ns,
        oracle_score_evaluations: oracle.score_evaluations,
        strategy_results,
        exact_mismatch_total,
    })
}

fn run_inherited_regressions(root: &Path) -> Result<Vec<InheritedRegression>, String> {
    let base = root.join("data/gf05-v03-ranking");
    let mut rows = Vec::new();
    for role in ["dev", "select", "stress"] {
        let path = base.join(format!("ranking-{role}.json"));
        let bytes = fs::read(&path).map_err(|e| e.to_string())?;
        let start = Instant::now();
        let fixture: RankingFixture = serde_json::from_slice(&bytes).map_err(|e| e.to_string())?;
        let receipt = evaluate_fixture(&fixture).map_err(|e| e.to_string())?;
        rows.push(InheritedRegression {
            role: role.to_ascii_uppercase(),
            source_bytes: bytes.len() as u64,
            source_sha256: format!("{:x}", Sha256::digest(&bytes)),
            updates: receipt.updates,
            exact_mismatches: receipt.exact_order_mismatches,
            reserve_fallbacks: receipt.reserve_fallbacks,
            frontier_fallbacks: receipt.frontier_fallbacks,
            elapsed_ns: start.elapsed().as_nanos(),
        });
    }
    Ok(rows)
}

fn sha_file(path: &Path) -> Result<String, String> {
    let bytes = fs::read(path).map_err(|e| e.to_string())?;
    Ok(format!("{:x}", Sha256::digest(bytes)))
}
