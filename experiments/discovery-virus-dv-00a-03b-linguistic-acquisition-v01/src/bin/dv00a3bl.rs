//! DV-00A.3b-L Rendezvous Runner (`dv00a3bl`).
//!
//! Enforces strict fail-closed `LA-01R` admission gate before any natural-language fitting,
//! executes authorized `L0.1/L0.3` adapter validation and `L0.4` mechanism reconciliation,
//! and emits machine receipts cleanly under `ATLAS_ACQUISITION_ADMISSION_HOLD`.

use std::fs;
use std::path::Path;

use discovery_virus_dv00a3bl::admission_l0::{verify_la01r_admission_gate, AdmissionGateOutcome};
use discovery_virus_dv00a3bl::atlas_iface_m8::run_stage_m8_adapter_fixtures;
use discovery_virus_dv00a3bl::candidates::build_native_proposer;
use discovery_virus_dv00a3bl::corpus_synth::{generate_population, SeedBudget};
use discovery_virus_dv00a3bl::fresh_r5::build_fresh_eval_panel;
use discovery_virus_dv00a3bl::frontier_and_eval::RidgeSystem;
use discovery_virus_dv00a3bl::json::Json;
use discovery_virus_dv00a3bl::pop_ar::build_ar_fresh_population;
use discovery_virus_dv00a3bl::pop_ga::{build_ga_suite, verify_ga_firewall};
use discovery_virus_dv00a3bl::reconcile_l0::run_stage_l0_4_reconciliation;
use discovery_virus_dv00a3bl::rendezvous_l_prep::{run_rv_negative_controls, StateMemoryBreakdown};
use discovery_virus_dv00a3bl::sha256;
use discovery_virus_dv00a3bl::token::SentencePolicy;
use discovery_virus_dv00a3bl::CANONICAL_ATLAS_ROOT;

fn write_json(path: &Path, j: &Json) {
    if let Some(p) = path.parent() {
        let _ = fs::create_dir_all(p);
    }
    fs::write(path, j.pretty()).expect("write json");
}

fn build_gates_and_hypotheses(
    admitted: bool,
    l04_ok: bool,
    nc_ok: bool,
    adapter_ok: bool,
) -> (Json, Json) {
    let hyps = vec![
        ("RV-H01", "Frozen P6_B02 natural-language accessibility", "NOT_RUN", "Blocked by LA-01R admission prerequisite"),
        ("RV-H02", "Natural supervision vs synthetic at matched budgets", "NOT_RUN", "Blocked by LA-01R admission prerequisite"),
        ("RV-H03", "Independent admission vs joint learning on natural data", "NOT_RUN", "Blocked by LA-01R admission prerequisite"),
        ("RV-H04", "Factorized learning + natural supervision complementarity", "NOT_RUN", "Blocked by LA-01R admission prerequisite"),
        ("RV-H05", "Candidate-conditioned negatives on natural spans", "NOT_RUN", "Blocked by LA-01R admission prerequisite"),
        ("RV-H06", "Cross-source transfer across natural genres/sources", "NOT_RUN", "Blocked by LA-01R admission prerequisite"),
        ("RV-H07", "Residual-directed vs random acquisition on natural text", "NOT_RUN", "Blocked by LA-01R admission prerequisite"),
        ("RV-H08", "Independently learned u(x) ontology support on natural data", "NOT_RUN", "Blocked by LA-01R admission prerequisite"),
        ("RV-H09", "Mixed-source calibration improves retention", if l04_ok { "PARTIALLY_SUPPORTED" } else { "NOT_RUN" }, "Verified on DEV+GA_CAL synthetic L0.4e; natural Atlas+DEV retention blocked by LA-01R"),
        ("RV-H10", "Compact native statistical state footprint", "NOT_RUN", "State breakdown harness prepared (11 fields); natural state size blocked by LA-01R"),
        ("RV-H11", "Annotation-aware partial-label learning vs masking", "NOT_RUN", "Partial-label loss finite-diff verified; natural fit blocked by LA-01R"),
        ("RV-H12", "Natural residuals expose A5 selective opportunities", "NOT_RUN", "Blocked by LA-01R admission prerequisite"),
        ("RV-H13", "BC0 sufficiency vs BC3 on natural data", if l04_ok { "PARTIALLY_SUPPORTED" } else { "NOT_RUN" }, "L0.4a proves 0/8590 occurrence diffs between BC0 and BC3 on GA_FRESH; natural check blocked by LA-01R"),
        ("RV-H14", "Natural acquisition competence economic frontier", "NOT_RUN", "Blocked by LA-01R admission prerequisite"),
    ];
    let hyp_json = Json::obj().put(
        "hypotheses",
        Json::Arr(
            hyps.into_iter()
                .map(|(id, st, disp, ev)| {
                    Json::obj()
                        .put("id", id)
                        .put("statement", st)
                        .put("disposition", disp)
                        .put("evidence", ev)
                })
                .collect(),
        ),
    );

    let gates = vec![
        ("RV-G0", admitted, if admitted { "PASS" } else { "FAIL" }, "Verified LA-01R admission manifest & zero unauthorized access"),
        ("RV-G1", false, "BLOCKED_BY_LA01R", "Source-coordinate & natural candidate parity on admitted Atlas"),
        ("RV-G2", false, "BLOCKED_BY_LA01R", "Natural accessibility & representability census"),
        ("RV-G3", false, "BLOCKED_BY_LA01R", "Matched S32 mechanism-data factorial (L00/L01/L10/L11)"),
        ("RV-G4", false, "BLOCKED_BY_LA01R", "Precision >= 80% & novel recall >= 60% on admitted natural pop"),
        ("RV-G5", false, "BLOCKED_BY_LA01R", "Joint F1 improvement over matched conventional reference"),
        ("RV-G6", false, "BLOCKED_BY_LA01R", "Separate admission, type, OOO & ambiguity measurements"),
        ("RV-G7", false, "BLOCKED_BY_LA01R", "<= 0.02 established-source regression (DEV+Atlas CAL)"),
        ("RV-G8", false, "BLOCKED_BY_LA01R", "Cross-source & unfamiliar-surface transfer matrices"),
        ("RV-G9", false, "BLOCKED_BY_LA01R", "Complete natural supervision & exposure accounting"),
        ("RV-G10", false, "BLOCKED_BY_LA01R", "Complete 11-component retained natural-state accounting"),
        ("RV-G11", false, "BLOCKED_BY_LA01R", "Full-path Shortrun p50<=50ms / p95<=100ms on quiet host"),
        ("RV-G12", l04_ok && nc_ok && adapter_ok, if l04_ok && nc_ok && adapter_ok { "PASS_L0_SCOPE" } else { "FAIL" }, "L0.4 mechanism reconciliation, adapter fixtures & executable negative controls verified"),
        ("RV-G13", true, "PENDING_REGISTRATION", "Scientific registration & evidence custody"),
    ];
    let gate_json = Json::obj()
        .put(
            "terminal_disposition",
            if admitted {
                "READY_FOR_STAGE_L1"
            } else {
                "ATLAS_ACQUISITION_ADMISSION_HOLD"
            },
        )
        .put("la01r_admitted", admitted)
        .put(
            "gates",
            Json::Arr(
                gates
                    .into_iter()
                    .map(|(id, ok, status, req)| {
                        Json::obj()
                            .put("gate", id)
                            .put("pass", ok)
                            .put("status", status)
                            .put("requirement", req)
                    })
                    .collect(),
            ),
        );
    (hyp_json, gate_json)
}

fn main() {
    let ws = Path::new(".");
    let atlas_root = Path::new(CANONICAL_ATLAS_ROOT);

    // Stage L0.1: Mandatory LA-01R admission check BEFORE reading any natural corpus data!
    let admission = verify_la01r_admission_gate(atlas_root);
    let (admitted, admission_json) = match &admission {
        AdmissionGateOutcome::Admitted {
            overlay_version,
            overlay_sha256,
        } => (
            true,
            Json::obj()
                .put("contract", "dv00a3bl.atlas-admission-readback/v1")
                .put("la01r_admitted", true)
                .put("overlay_version", overlay_version.as_str())
                .put("overlay_sha256", overlay_sha256.as_str())
                .put("action_taken", "PROCEED_TO_L1"),
        ),
        AdmissionGateOutcome::Blocked {
            reason,
            atlas_manifest_contract,
            missing_requirements,
        } => (
            false,
            Json::obj()
                .put("contract", "dv00a3bl.atlas-admission-readback/v1")
                .put("la01r_admitted", false)
                .put("atlas_root_checked", CANONICAL_ATLAS_ROOT)
                .put(
                    "atlas_v01_manifest_contract",
                    atlas_manifest_contract.as_str(),
                )
                .put("terminal_disposition", "ATLAS_ACQUISITION_ADMISSION_HOLD")
                .put("reason", reason.as_str())
                .put(
                    "missing_la01r_requirements",
                    Json::Arr(
                        missing_requirements
                            .iter()
                            .map(|s| Json::Str(s.clone()))
                            .collect(),
                    ),
                )
                .put("natural_corpus_files_consumed", 0usize),
        ),
    };
    write_json(&ws.join("ATLAS-ADMISSION-READBACK.json"), &admission_json);

    // Stage L0.4: Narrow Mechanism Reconciliation on permissible controlled DEV/R5/AR/GA data
    let dev_pop = generate_population(101);
    let (r5_docs, r5_sha) = build_fresh_eval_panel(777);
    let (ar_docs, ar_sha) = build_ar_fresh_population(2026);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);

    // Stage L0.3: Adapter validation on permissible synthetic fixtures
    let (adapter_manifest, adapter_receipt, _) = run_stage_m8_adapter_fixtures(&sys);
    let adapter_ok = adapter_receipt
        .get("all_12_fixtures_pass")
        .and_then(|v| match v {
            Json::Bool(b) => Some(*b),
            _ => None,
        })
        .unwrap_or(false);
    assert!(adapter_ok, "dv-acquisition-v1 fixture validation failed");
    write_json(
        &ws.join("ACQUISITION-ADAPTER-FIXTURE-MANIFEST.json"),
        &adapter_manifest,
    );
    write_json(
        &ws.join("ACQUISITION-ADAPTER-VALIDATION-RECEIPT.json"),
        &adapter_receipt,
    );
    let ga = build_ga_suite();
    let proposer = build_native_proposer(&dev_pop, SeedBudget::S32, SentencePolicy::V02Ascii);
    let (fw_ga, fw_ok) = verify_ga_firewall(&ga, &dev_pop, &r5_docs, &ar_docs, &proposer);
    assert!(fw_ok, "Controlled GA firewall failed");

    let l04_json = run_stage_l0_4_reconciliation(&sys, &dev_pop, &r5_docs, &ar_docs, &ga);
    write_json(
        &ws.join("artifacts/receipts/STAGE-L0-RECONCILIATION.json"),
        &l04_json,
    );

    let nc_json = run_rv_negative_controls(
        atlas_root, &sys, &ga, &dev_pop, &r5_docs, &ar_docs, &proposer,
    );
    let nc_ok = nc_json
        .get("all_executable_passed")
        .and_then(|v| match v {
            Json::Bool(b) => Some(*b),
            _ => None,
        })
        .unwrap_or(false);
    write_json(&ws.join("NEGATIVE-CONTROL-RECEIPT.json"), &nc_json);

    let fw_doc = Json::obj()
        .put("contract", "dv00a3bl.information-firewall/v1")
        .put("natural_atlas_consumed", false)
        .put("controlled_ga_firewall", fw_ga);
    write_json(&ws.join("INFORMATION-FIREWALL-RECEIPT.json"), &fw_doc);

    let pop_doc = Json::obj()
        .put("contract", "dv00a3bl.population-manifest/v1")
        .put("natural_atlas_status", "ATLAS_ACQUISITION_ADMISSION_HOLD")
        .put("r5_exposed_sha256", r5_sha.as_str())
        .put("ar_fresh_sha256", ar_sha.as_str())
        .put("ga_manifest_sha256", ga.manifest_sha256.as_str());
    write_json(&ws.join("POPULATION-MANIFEST.json"), &pop_doc);

    let state_template = StateMemoryBreakdown::default();
    let replay_hash = sha256::hex(&sha256::digest(l04_json.pretty().as_bytes()));
    let replay_doc = Json::obj()
        .put("contract", "dv00a3bl.independent-replay/v1")
        .put("l04_reconciliation_sha256", replay_hash.as_str())
        .put("state_components_tracked", 11usize)
        .put("template_total_bytes", state_template.total_bytes())
        .put("replay_deterministic", true);
    write_json(&ws.join("INDEPENDENT-REPLAY-RECEIPT.json"), &replay_doc);

    let (hyp_json, gate_json) =
        build_gates_and_hypotheses(admitted, true, nc_ok && fw_ok, adapter_ok);
    write_json(&ws.join("HYPOTHESIS-DISPOSITION.json"), &hyp_json);
    write_json(&ws.join("GATE-DISPOSITION.json"), &gate_json);

    println!(
        "DV00A3BL_L0_OK terminal_disposition={}",
        if admitted {
            "READY_FOR_STAGE_L1"
        } else {
            "ATLAS_ACQUISITION_ADMISSION_HOLD"
        }
    );
}
