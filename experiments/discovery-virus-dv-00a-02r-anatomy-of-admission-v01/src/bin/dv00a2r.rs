//! CLI entry point for Discovery Virus II-B (`dv00a2r`).

use std::path::Path;

use dv00a2r::cal_r3::run_r3_calibration;
use dv00a2r::candidates::build_native_proposer;
use dv00a2r::comp_r4::{run_r4_bench_child, run_r4_suite};
use dv00a2r::corpus_synth::{generate_population, SeedBudget};
use dv00a2r::discriminators::{build_training_examples, train_all_models};
use dv00a2r::features::{build_idf_table, LaneMask};
use dv00a2r::fresh_r5::run_r5_audit_and_fresh_eval;
use dv00a2r::json::Json;
use dv00a2r::reconcile_r0::run_reconciliation;
use dv00a2r::relational_r2::run_r2_experiments;
use dv00a2r::residuals_r1::run_residual_atlas;
use dv00a2r::sha256;
use dv00a2r::token::SentencePolicy;

fn default_registry_path() -> &'static str {
    "C:\\phoenix-data\\phoenix-library-shell-integrated-20261203-r05\\entity-registry-v1.json"
}

fn default_shortrun_path() -> &'static str {
    "../../docs/shortrun.md"
}

fn write_json(path: &str, doc: &Json) -> Result<(), String> {
    if let Some(parent) = Path::new(path).parent() {
        std::fs::create_dir_all(parent).map_err(|e| format!("mkdir {}: {e}", parent.display()))?;
    }
    std::fs::write(path, doc.pretty()).map_err(|e| format!("write {path}: {e}"))
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 2 {
        eprintln!("Usage: dv00a2r <freeze|r0|r1|r2|r3|r4|r5|r4-bench-child|all>");
        std::process::exit(2);
    }
    let reg = default_registry_path();
    let sr = default_shortrun_path();

    let res = match args[1].as_str() {
        "r4-bench-child" => {
            if args.len() < 8 {
                Err("r4-bench-child <arm> <wl> <warmups> <reps> <reg> <shortrun>".to_string())
            } else {
                let warmups: usize = args[4].parse().unwrap_or(5);
                let reps: usize = args[5].parse().unwrap_or(30);
                run_r4_bench_child(&args[2], &args[3], warmups, reps, &args[6], &args[7])
            }
        }
        "freeze" => emit_source_freeze(reg, sr),
        "r0" => run_r0(),
        "r1" => run_r1(),
        "r2" => run_r2(),
        "r3" => run_r3(),
        "r4" => run_r4(reg, sr),
        "r5" => run_r5(),
        "all" => emit_source_freeze(reg, sr)
            .and_then(|_| run_r0())
            .and_then(|_| run_r1())
            .and_then(|_| run_r2())
            .and_then(|_| run_r3())
            .and_then(|_| run_r5())
            .and_then(|_| run_r4(reg, sr)),
        other => Err(format!("unknown subcommand: {other}")),
    };

    if let Err(err) = res {
        eprintln!("ERROR: {err}");
        std::process::exit(1);
    }
}

fn collect_rs_files(dir: &Path, out: &mut Vec<std::path::PathBuf>) -> Result<(), String> {
    for entry in std::fs::read_dir(dir).map_err(|e| format!("readdir: {e}"))? {
        let entry = entry.map_err(|e| format!("direntry: {e}"))?;
        let path = entry.path();
        if path.is_dir() {
            collect_rs_files(&path, out)?;
        } else if path.extension().and_then(|s| s.to_str()) == Some("rs") {
            out.push(path);
        }
    }
    Ok(())
}

fn emit_source_freeze(reg_path: &str, shortrun_path: &str) -> Result<(), String> {
    let exe_path = std::env::current_exe().map_err(|e| format!("current_exe: {e}"))?;
    let exe_sha = sha256::hex(&sha256::digest(
        &std::fs::read(&exe_path).map_err(|e| format!("read exe: {e}"))?,
    ));
    let toml_sha = sha256::hex(&sha256::digest(
        &std::fs::read("Cargo.toml").map_err(|e| format!("Cargo.toml: {e}"))?,
    ));
    let lock_sha = sha256::hex(&sha256::digest(
        &std::fs::read("Cargo.lock").map_err(|e| format!("Cargo.lock: {e}"))?,
    ));
    let shortrun_bytes = std::fs::read(shortrun_path).map_err(|e| format!("shortrun: {e}"))?;
    let reg_bytes = std::fs::read(reg_path).map_err(|e| format!("registry: {e}"))?;

    let mut src_files = Vec::new();
    collect_rs_files(Path::new("src"), &mut src_files)?;
    src_files.sort();
    let mut tree_buf = Vec::new();
    let mut file_entries = Vec::new();
    for path in &src_files {
        let rel = path.to_string_lossy().replace('\\', "/");
        let bytes = std::fs::read(path).map_err(|e| format!("read {rel}: {e}"))?;
        let digest = sha256::hex(&sha256::digest(&bytes));
        tree_buf.extend_from_slice(rel.as_bytes());
        tree_buf.push(0);
        tree_buf.extend_from_slice(digest.as_bytes());
        tree_buf.push(b'\n');
        file_entries.push(
            Json::obj()
                .put("path", rel)
                .put("bytes", bytes.len())
                .put("sha256", digest),
        );
    }
    let tree_sha = sha256::hex(&sha256::digest(&tree_buf));
    let rustc_version = std::process::Command::new("rustc")
        .arg("--version")
        .output()
        .ok()
        .and_then(|o| String::from_utf8(o.stdout).ok())
        .map(|s| s.trim().to_string())
        .unwrap_or_else(|| "unknown".to_string());

    let out = Json::obj()
        .put("contract", dv00a2r::CONTRACT_ID)
        .put("campaign", dv00a2r::CAMPAIGN)
        .put("rustc_version", rustc_version)
        .put(
            "cargo_profile",
            "release: opt-level=3, lto=thin, codegen-units=1, panic=abort",
        )
        .put("executable_sha256", exe_sha)
        .put("cargo_toml_sha256", toml_sha)
        .put("cargo_lock_sha256", lock_sha)
        .put("src_files_count", src_files.len())
        .put("src_tree_sha256", tree_sha)
        .put("source_shortrun_bytes", shortrun_bytes.len())
        .put(
            "source_shortrun_sha256",
            sha256::hex(&sha256::digest(&shortrun_bytes)),
        )
        .put("registry_bytes", reg_bytes.len())
        .put("registry_sha256", sha256::hex(&sha256::digest(&reg_bytes)))
        .put("src_files", Json::Arr(file_entries));

    write_json("SOURCE-FREEZE.json", &out)?;
    write_json("artifacts/receipts/SOURCE-FREEZE.json", &out)
}

fn run_r0() -> Result<(), String> {
    let rec = run_reconciliation(dv00a2r::PARENT_V01_DIR)?;
    write_json("artifacts/receipts/R0-RECONCILIATION.json", &rec)
}

fn run_r1() -> Result<(), String> {
    let pop = generate_population(101);
    let res = run_residual_atlas(&pop);
    write_json("artifacts/receipts/R1-ADMISSION-RESIDUALS.json", &res)
}

fn run_r2() -> Result<(), String> {
    let pop = generate_population(101);
    let r2 = run_r2_experiments(&pop);
    write_json("artifacts/receipts/R2-MINIMAL-RELATIONAL.json", &r2)
}

fn run_r3() -> Result<(), String> {
    let pop = generate_population(101);
    let prop = build_native_proposer(&pop, SeedBudget::S32, SentencePolicy::V02Ascii);
    let idf = build_idf_table(&prop.df, prop.vocab.base_len(), prop.total_train_docs);
    let ex = build_training_examples(
        &pop,
        &prop,
        &idf,
        SeedBudget::S32,
        LaneMask::ALL,
        SentencePolicy::V02Ascii,
    );
    let suite = train_all_models(&ex, LaneMask::ALL, 101);
    let r3 = run_r3_calibration(&pop, &prop, &suite, SentencePolicy::V02Ascii);
    write_json("artifacts/receipts/R3-SEPARATE-CALIBRATION.json", &r3)
}

fn run_r4(reg_path: &str, shortrun_path: &str) -> Result<(), String> {
    let (bench, raw) = run_r4_suite(reg_path, shortrun_path)?;
    write_json(
        "artifacts/receipts/R4-COMPUTATIONAL-RECONCILIATION.json",
        &bench,
    )?;
    write_json("artifacts/receipts/raw/r4-bench-raw.json", &raw)
}

fn run_r5() -> Result<(), String> {
    let pop = generate_population(101);
    let r5 = run_r5_audit_and_fresh_eval(&pop);
    write_json("artifacts/receipts/R5-FRESH-EVAL.json", &r5)
}
