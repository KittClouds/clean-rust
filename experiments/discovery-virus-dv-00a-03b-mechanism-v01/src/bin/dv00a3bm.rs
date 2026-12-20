//! CLI runner for `dv00a3bm` (`DV-00A.3b-M · The Generalization of Admission`).

use std::path::Path;

use discovery_virus_dv00a3bm::atlas_iface_m8::run_stage_m8_adapter_fixtures;
use discovery_virus_dv00a3bm::bench_m10::{run_stage_m10_child_proc, run_stage_m10_parent};
use discovery_virus_dv00a3bm::controls_m::run_all_verification;
use discovery_virus_dv00a3bm::corpus_synth::{generate_population, SeedBudget};
use discovery_virus_dv00a3bm::eval_pipeline_m::run_stages_m1_to_m9;
use discovery_virus_dv00a3bm::fresh_r5::build_fresh_eval_panel;
use discovery_virus_dv00a3bm::frontier_and_eval::RidgeSystem;
use discovery_virus_dv00a3bm::json::Json;
use discovery_virus_dv00a3bm::pop_ar::{build_ar_fresh_population, build_supervision_ledger};
use discovery_virus_dv00a3bm::pop_ga::{build_ga_suite, verify_ga_firewall};
use discovery_virus_dv00a3bm::sha256;
use discovery_virus_dv00a3bm::stage_m0::run_stage_m0;
use discovery_virus_dv00a3bm::supervision_m5::run_stage_m5_supervision_geometry;
use discovery_virus_dv00a3bm::{CAMPAIGN, CONTRACT_ID};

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

fn emit_freeze(
    reg_path: &str,
    sr_path: &str,
    dev_pop: &discovery_virus_dv00a3bm::corpus_synth::Population,
    r5_sha: &str,
    ar_sha: &str,
    fw_json: &Json,
) -> Result<(), String> {
    let exe = std::env::current_exe().map_err(|e| format!("current_exe: {e}"))?;
    let exe_bytes = std::fs::read(&exe).map_err(|e| format!("read exe: {e}"))?;
    let sr_bytes = std::fs::read(sr_path).map_err(|e| format!("read shortrun: {e}"))?;
    let reg_bytes = std::fs::read(reg_path).map_err(|e| format!("read registry: {e}"))?;
    let toml_bytes = std::fs::read("Cargo.toml").map_err(|e| format!("read Cargo.toml: {e}"))?;
    let lock_bytes = std::fs::read("Cargo.lock").unwrap_or_default();

    let mut files = Vec::new();
    let mut tree_h = sha256::Hasher::new();
    let mut paths = Vec::new();
    for entry in std::fs::read_dir("src").map_err(|e| format!("readdir src: {e}"))? {
        let p = entry.map_err(|e| format!("entry: {e}"))?.path();
        if p.extension().is_some_and(|x| x == "rs") {
            paths.push(p.to_string_lossy().replace('\\', "/"));
        } else if p.is_dir() {
            for sub in std::fs::read_dir(&p).map_err(|e| format!("readdir sub: {e}"))? {
                let sp = sub.map_err(|e| format!("sub: {e}"))?.path();
                if sp.extension().is_some_and(|x| x == "rs") {
                    paths.push(sp.to_string_lossy().replace('\\', "/"));
                }
            }
        }
    }
    paths.sort();
    for p in &paths {
        let b = std::fs::read(p).map_err(|e| format!("read {p}: {e}"))?;
        let fh = sha256::hex(&sha256::digest(&b));
        tree_h.update(p.as_bytes());
        tree_h.update(b"\0");
        tree_h.update(fh.as_bytes());
        files.push(
            Json::obj()
                .put("path", p.as_str())
                .put("bytes", b.len())
                .put("sha256", fh.as_str()),
        );
    }

    let rustc_ver = std::process::Command::new("rustc")
        .arg("--version")
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
        .unwrap_or_else(|| "unknown".to_string());

    let freeze = Json::obj()
        .put("contract", CONTRACT_ID)
        .put("campaign", CAMPAIGN)
        .put("rustc_version", rustc_ver.as_str())
        .put(
            "executable_sha256",
            sha256::hex(&sha256::digest(&exe_bytes)).as_str(),
        )
        .put(
            "cargo_toml_sha256",
            sha256::hex(&sha256::digest(&toml_bytes)).as_str(),
        )
        .put(
            "cargo_lock_sha256",
            sha256::hex(&sha256::digest(&lock_bytes)).as_str(),
        )
        .put("src_files_count", files.len())
        .put("src_tree_sha256", sha256::hex(&tree_h.finalize()).as_str())
        .put("source_shortrun_bytes", sr_bytes.len())
        .put(
            "source_shortrun_sha256",
            sha256::hex(&sha256::digest(&sr_bytes)).as_str(),
        )
        .put("registry_bytes", reg_bytes.len())
        .put(
            "registry_sha256",
            sha256::hex(&sha256::digest(&reg_bytes)).as_str(),
        )
        .put(
            "parent_v03a_executable_sha256",
            "6cdef2fd693ccd5b0c160bbcaaecf2408c8a800f929518cf59f8af20e2e48132",
        )
        .put("src_files", Json::Arr(files));

    let pop_manifest = Json::obj()
        .put("contract", "dv00a3bm.population-manifest/v1")
        .put(
            "dev_original_manifest_sha256",
            dev_pop.manifest_sha256.as_str(),
        )
        .put("r5_exposed_sha256", r5_sha)
        .put("ar_fresh_sha256", ar_sha)
        .put("ga_suite", fw_json.clone());

    let mut sup_json = build_supervision_ledger(dev_pop);
    sup_json = sup_json.put("ga_acq_pools_separate_from_eval", true);

    write_json("SOURCE-FREEZE.json", &freeze)?;
    write_json("POPULATION-MANIFEST.json", &pop_manifest)?;
    write_json("SUPERVISION-LEDGER.json", &sup_json)?;
    write_json(
        "INFORMATION-FIREWALL-RECEIPT.json",
        &Json::obj()
            .put("contract", "dv00a3bm.information-firewall/v1")
            .put("ga_firewall", fw_json.clone()),
    )?;
    Ok(())
}

fn main() -> Result<(), String> {
    let args: Vec<String> = std::env::args().collect();
    let sub = args.get(1).map(|s| s.as_str()).unwrap_or("all");
    let sr_path = default_shortrun_path();
    let reg_path = default_registry_path();

    if sub == "stage-m10-child" {
        let mut seed = 9001u64;
        let mut i = 2usize;
        while i + 1 < args.len() {
            if args[i] == "--seed" {
                seed = args[i + 1].parse().unwrap_or(9001);
            }
            i += 2;
        }
        let line = run_stage_m10_child_proc(seed, sr_path, reg_path)?;
        println!("{line}");
        return Ok(());
    }

    let exe = std::env::current_exe()
        .map_err(|e| format!("exe: {e}"))?
        .to_string_lossy()
        .to_string();

    let dev_pop = generate_population(101);
    let (r5_docs, r5_sha) = build_fresh_eval_panel(777);
    let (ar_docs, ar_sha) = build_ar_fresh_population(2026);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let ga = build_ga_suite();
    let (fw_json, _) = verify_ga_firewall(&ga, &dev_pop, &r5_docs, &ar_docs, &sys.proposer);

    emit_freeze(reg_path, sr_path, &dev_pop, &r5_sha, &ar_sha, &fw_json)?;
    if sub == "freeze" {
        println!("FREEZE_OK");
        return Ok(());
    }

    let stage_m0 = run_stage_m0(&sys, &dev_pop, &r5_docs, &ar_docs);
    write_json("artifacts/receipts/STAGE-M0-ANATOMY.json", &stage_m0)?;

    let arts = run_stages_m1_to_m9(&sys, &dev_pop, &r5_docs, &ar_docs, &ga);
    write_json(
        "artifacts/receipts/STAGE-M1-M9-RESULTS.json",
        &arts.stage_m1_m9_json,
    )?;

    let stage_m5 = run_stage_m5_supervision_geometry(
        &dev_pop,
        &ga.acq_pool,
        &ga.fresh_eval,
        &sys,
        &arts.best_model,
        &arts.best_cal,
    );
    write_json("artifacts/receipts/STAGE-M5-SUPERVISION.json", &stage_m5)?;

    let (fix_manifest, fix_receipt, _) = run_stage_m8_adapter_fixtures(&sys);
    write_json("ACQUISITION-ADAPTER-FIXTURE-MANIFEST.json", &fix_manifest)?;
    write_json("ACQUISITION-ADAPTER-VALIDATION-RECEIPT.json", &fix_receipt)?;

    let (rf_json, raw_json) = run_stage_m10_parent(&exe, sr_path, reg_path, &sys, &arts)?;
    write_json("RESOURCE-FRONTIER.json", &rf_json)?;
    write_json("RAW-BENCHMARK-RECEIPTS.json", &raw_json)?;

    let vbundle = run_all_verification(
        &sys,
        &dev_pop,
        &r5_docs,
        &ar_docs,
        &ga,
        &arts,
        &stage_m0,
        &stage_m5,
        &fix_receipt,
        &rf_json,
    );
    write_json(
        "MATHEMATICAL-VERIFICATION-RECEIPT.json",
        &vbundle.math_receipt,
    )?;
    write_json("NEGATIVE-CONTROL-RECEIPT.json", &vbundle.controls_receipt)?;
    write_json("INDEPENDENT-REPLAY-RECEIPT.json", &vbundle.replay_receipt)?;
    write_json("HYPOTHESIS-DISPOSITION.json", &vbundle.hypotheses_json)?;
    write_json("GATE-DISPOSITION.json", &vbundle.gates_json)?;

    println!("DV00A3BM_ALL_OK");
    Ok(())
}
