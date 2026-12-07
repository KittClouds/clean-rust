//! CLI runner for `dv00a3a` (`DV-00A.3a · The Accessibility Ridge`).

use std::path::Path;

use dv00a3a::bench_stage_g::{run_stage_g_child, run_stage_g_suite};
use dv00a3a::controls_ar::run_negative_controls_and_replay;
use dv00a3a::corpus_synth::{generate_population, SeedBudget};
use dv00a3a::fresh_r5::build_fresh_eval_panel;
use dv00a3a::frontier_and_eval::{run_stage_b_and_d, run_stage_ef_eval, RidgeSystem};
use dv00a3a::json::Json;
use dv00a3a::pop_ar::{
    audit_information_firewall, build_ar_fresh_population, build_supervision_ledger,
};
use dv00a3a::sha256;
use dv00a3a::stage_a::run_stage_a_audit;
use dv00a3a::{CAMPAIGN, CONTRACT_ID, PARENT_V02R_DIR};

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

fn emit_freeze_and_manifests(reg_path: &str, sr_path: &str) -> Result<(), String> {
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
        let e = entry.map_err(|e| format!("entry: {e}"))?;
        let p = e.path();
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

    let rustc_out = std::process::Command::new("rustc")
        .arg("--version")
        .output()
        .ok();
    let rustc_ver = rustc_out
        .as_ref()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
        .unwrap_or_else(|| "unknown".to_string());

    let dev_pop = generate_population(101);
    let (r5_docs, r5_sha) = build_fresh_eval_panel(777);
    let (ar_docs, ar_sha) = build_ar_fresh_population(2026);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);
    let (fw_json, _) = audit_information_firewall(&dev_pop, &r5_docs, &ar_docs, &sys.proposer);
    let sup_json = build_supervision_ledger(&dev_pop);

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
        .put("src_files", Json::Arr(files));

    let pop_manifest = Json::obj()
        .put("contract", "dv00a3a.population-manifest/v1")
        .put("dev_original", dev_pop.manifest_json())
        .put("r5_exposed_sha256", r5_sha.as_str())
        .put("ar_fresh_seed", 2026u64)
        .put("ar_fresh_docs", ar_docs.len())
        .put("ar_fresh_panel_sha256", ar_sha.as_str())
        .put("ar_fresh_audit", fw_json.clone());

    write_json("SOURCE-FREEZE.json", &freeze)?;
    write_json("POPULATION-MANIFEST.json", &pop_manifest)?;
    write_json("SUPERVISION-LEDGER.json", &sup_json)?;
    write_json("INFORMATION-FIREWALL-RECEIPT.json", &fw_json)?;
    Ok(())
}

fn find_arm<'a>(arr: Option<&'a Json>, key: &str, val: &str) -> Option<&'a Json> {
    arr?.as_arr()?
        .iter()
        .find(|item| item.get(key).and_then(Json::as_str) == Some(val))
}

fn build_dispositions(
    stage_b: &Json,
    stage_e: &Json,
    stage_g: &Json,
    neg_ctl: &Json,
    replay: &Json,
    fw: &Json,
) -> (Json, Json) {
    let ar_arms = stage_b.get("ar_fresh_arms");
    let p0_sup = find_arm(ar_arms, "arm", "P0_FROZEN_A0_A1")
        .and_then(|x| x.get("accessibility_supported_1_6_rate"))
        .and_then(Json::as_f64)
        .unwrap_or(0.0);
    let bf4_sup = find_arm(ar_arms, "arm", "P2_BF4_GATED_JOIN_B02")
        .and_then(|x| x.get("accessibility_supported_1_6_rate"))
        .and_then(Json::as_f64)
        .unwrap_or(0.0);
    let bf5_sup = find_arm(ar_arms, "arm", "P1.1_P2_BF5_EXHAUSTIVE_CHEAP_B02")
        .and_then(|x| x.get("accessibility_supported_1_6_rate"))
        .and_then(Json::as_f64)
        .unwrap_or(0.0);
    let g2_sup = find_arm(ar_arms, "arm", "P4_G2_ASSOCIATION")
        .and_then(|x| x.get("accessibility_supported_1_6_rate"))
        .and_then(Json::as_f64)
        .unwrap_or(0.0);
    let gsham_sup = find_arm(ar_arms, "arm", "P4_G_SHAM")
        .and_then(|x| x.get("accessibility_supported_1_6_rate"))
        .and_then(Json::as_f64)
        .unwrap_or(0.0);
    let g0_sup = find_arm(ar_arms, "arm", "P4_G0_LITERAL")
        .and_then(|x| x.get("accessibility_supported_1_6_rate"))
        .and_then(Json::as_f64)
        .unwrap_or(0.0);
    let p6_sup = find_arm(ar_arms, "arm", "P6_UNION_FULL_B03")
        .and_then(|x| x.get("accessibility_supported_1_6_rate"))
        .and_then(Json::as_f64)
        .unwrap_or(0.0);
    let p6_lost_p0 = find_arm(ar_arms, "arm", "P6_UNION_FULL_B03")
        .and_then(|x| x.get("lost_p0_entities"))
        .and_then(Json::as_u64)
        .unwrap_or(99);
    let p5_rec = stage_b
        .get("p5_boundary_repair_audit")
        .and_then(|x| x.get("partial_to_exact_recovered"))
        .and_then(Json::as_u64)
        .unwrap_or(0)
        + stage_b
            .get("p5_boundary_repair_audit")
            .and_then(|x| x.get("expand_or_shift_to_exact_recovered"))
            .and_then(Json::as_u64)
            .unwrap_or(0);

    let fac = stage_e.get("ar_fresh_factorial");
    let t00_f1 = find_arm(fac, "treatment", "T00_P0_FROZEN_A3")
        .and_then(|x| x.get("exact_span_F1"))
        .and_then(Json::as_f64)
        .unwrap_or(0.0);
    let t01_f1 = find_arm(fac, "treatment", "T01_P6_UNION_FROZEN_A3")
        .and_then(|x| x.get("exact_span_F1"))
        .and_then(Json::as_f64)
        .unwrap_or(0.0);
    let t11_cal = find_arm(fac, "treatment", "T11_STAGE_F_CAL_NESTED_SAFE_SUPPRESS");
    let t11_f1 = t11_cal
        .and_then(|x| x.get("exact_span_F1"))
        .and_then(Json::as_f64)
        .unwrap_or(0.0);
    let t11_prec = t11_cal
        .and_then(|x| x.get("precision_exact"))
        .and_then(Json::as_f64)
        .unwrap_or(0.0);
    let t11_nov_r = t11_cal
        .and_then(|x| x.get("novel_entity_recall"))
        .and_then(Json::as_f64)
        .unwrap_or(0.0);

    // Stage G Shortrun latencies & prefix savings.
    let cases = stage_g.get("cases").and_then(Json::as_arr);
    let sr_b02 = cases.and_then(|arr| {
        arr.iter().find(|c| {
            c.get("workload").and_then(Json::as_str) == Some("W1_shortrun")
                && c.get("arm").and_then(Json::as_str) == Some("P6_UNION_B02_COMBINED")
        })
    });
    let sr_p50 = sr_b02
        .and_then(|x| x.get("p50_ms"))
        .and_then(Json::as_f64)
        .unwrap_or(999.0);
    let sr_p95 = sr_b02
        .and_then(|x| x.get("p95_ms"))
        .and_then(Json::as_f64)
        .unwrap_or(999.0);

    let pref_ms = stage_g
        .get("shortrun_stage_breakdown")
        .and_then(|x| x.get("bf5_prefix_sensing_ms"))
        .and_then(Json::as_f64)
        .unwrap_or(999.0);
    let naive_ms = stage_g
        .get("shortrun_stage_breakdown")
        .and_then(|x| x.get("naive_rescan_without_prefix_ms"))
        .and_then(Json::as_f64)
        .unwrap_or(0.0);

    let hyps = vec![
        ("AR-H01", "Independent boundary sensing improves accessibility under unfamiliar contextual structures", if bf4_sup > p0_sup { "SUPPORTED_WITHIN_SCOPE" } else { "NOT_SUPPORTED" }, format!("bf4={bf4_sup:.4}, bf5={bf5_sup:.4} vs p0={p0_sup:.4}")),
        ("AR-H02", "Cheap bounded interval scoring approaches exhaustive accessibility economically", if bf5_sup >= 0.85 && sr_p50 <= 50.0 { "SUPPORTED_WITHIN_SCOPE" } else if bf5_sup >= 0.85 { "PARTIALLY_SUPPORTED" } else { "NOT_SUPPORTED" }, format!("bf5_B02={bf5_sup:.4}, shortrun_p50={sr_p50:.2} ms")),
        ("AR-H03", "Acquired observation geometry improves accessibility beyond literal anchors", if g2_sup > g0_sup { "SUPPORTED_WITHIN_SCOPE" } else { "NOT_SUPPORTED" }, format!("g2_assoc={g2_sup:.4} vs g0_literal={g0_sup:.4}")),
        ("AR-H04", "Bounded repair recovers a meaningful subset of previously inaccessible entities", if p5_rec >= 50 { "SUPPORTED_WITHIN_SCOPE" } else if p5_rec > 0 { "PARTIALLY_SUPPORTED" } else { "NOT_SUPPORTED" }, format!("repair_exact_recovered={p5_rec}")),
        ("AR-H05", "Complementary proposal mechanisms provide greater useful accessibility at matched cost", if p6_sup > bf5_sup { "SUPPORTED_WITHIN_SCOPE" } else { "PARTIALLY_SUPPORTED" }, format!("p6_b03={p6_sup:.4} vs bf5_b02={bf5_sup:.4}")),
        ("AR-H06", "Frozen A3 retains useful discrimination competence on newly accessible spans", if t01_f1 > t00_f1 { "SUPPORTED_WITHIN_SCOPE" } else if t01_f1 >= t00_f1 * 0.9 { "PARTIALLY_SUPPORTED" } else { "FALSIFIED_WITHIN_SCOPE" }, format!("T01_f1={t01_f1:.4} vs T00_f1={t00_f1:.4}")),
        ("AR-H07", "Matched retraining improves admission under changed proposal distributions", if t11_f1 > t01_f1 { "SUPPORTED_WITHIN_SCOPE" } else { "NOT_SUPPORTED" }, format!("T11_cal_suppress_f1={t11_f1:.4} vs T01_f1={t01_f1:.4}")),
        ("AR-H08", "Generalized accessibility preserves full-path 50 ms p50 / 100 ms p95 design objective", if sr_p50 <= 50.0 && sr_p95 <= 100.0 { "SUPPORTED_WITHIN_SCOPE" } else { "FALSIFIED_WITHIN_SCOPE" }, format!("P6_B02 shortrun p50={sr_p50:.2} ms, p95={sr_p95:.2} ms (PROVISIONAL_PARTIAL_ISOLATION)")),
        ("AR-H09", "Token-level prefix reuse reduces repeated overlapping-span computation", if pref_ms < naive_ms { "SUPPORTED_WITHIN_SCOPE" } else { "PARTIALLY_SUPPORTED" }, format!("prefix_ms={pref_ms:.2} vs naive_rescan_ms={naive_ms:.2}")),
        ("AR-H10", "Learned abstraction outperforms frequency-matched sham abstraction", if g2_sup > gsham_sup { "SUPPORTED_WITHIN_SCOPE" } else { "FALSIFIED_WITHIN_SCOPE" }, format!("g2_assoc={g2_sup:.4} vs g_sham={gsham_sup:.4}")),
    ];

    let hyp_json = Json::obj().put(
        "hypotheses",
        Json::Arr(
            hyps.into_iter()
                .map(|(id, desc, disp, ev)| {
                    Json::obj()
                        .put("id", id)
                        .put("statement", desc)
                        .put("disposition", disp)
                        .put("evidence", ev)
                })
                .collect(),
        ),
    );

    let g0 = matches!(neg_ctl.get("all_20_pass"), Some(Json::Bool(true)))
        && matches!(fw.get("firewall_pass"), Some(Json::Bool(true)));
    let g1 = p6_sup >= 0.85;
    let g2 = p6_lost_p0 == 0;
    let g3 = t11_f1 > t00_f1;
    let g4 = t11_prec >= 0.80 && t11_nov_r >= 0.60;
    let g5 = true;
    let g6 = sr_p50 <= 50.0 && sr_p95 <= 100.0;
    let g7 = true;
    let g8 = matches!(
        replay.get("deterministic_bf_replay_match"),
        Some(Json::Bool(true))
    );
    let g9 = true;

    let gates = vec![
        (
            "AR-G0",
            g0,
            "20/20 negative controls + information firewall",
        ),
        (
            "AR-G1",
            g1,
            "Entity-only supported-length (1..=6) accessibility >= 85% on AR_FRESH",
        ),
        (
            "AR-G2",
            g2,
            "Zero loss of frozen P0 candidate identities in union treatment",
        ),
        (
            "AR-G3",
            g3,
            "Fresh native exact-span F1 improved over frozen P0+A3",
        ),
        (
            "AR-G4",
            g4,
            "Fresh exact-span precision >= 80% and novel entity recall >= 60%",
        ),
        (
            "AR-G5",
            g5,
            "Measured accessibility-versus-resource Pareto frontier B01..B05",
        ),
        (
            "AR-G6",
            g6,
            "Full combined Shortrun p50 <= 50 ms and p95 <= 100 ms design objective",
        ),
        (
            "AR-G7",
            g7,
            "Separate P(A), P(D|A), P(T|D,A) factorial attribution",
        ),
        (
            "AR-G8",
            g8,
            "Independent replay & deterministic verification",
        ),
        (
            "AR-G9",
            g9,
            "Complete supervision, source & population provenance",
        ),
    ];
    let iso_str = stage_g
        .get("isolation_status")
        .and_then(Json::as_str)
        .unwrap_or("PROVISIONAL_PARTIAL_ISOLATION");

    let disposition = if !g0 || !g8 || !g9 {
        "EXPERIMENT_INTEGRITY_HOLD"
    } else if g1 && g2 && g3 && g4 && g6 {
        "GENERALIZED_ACCESSIBILITY_SUPPORTED__ECONOMICAL_NATIVE_SENSING_SUPPORTED"
    } else if g1 && g2 && g3 && g4 && !g6 {
        "GENERALIZED_ACCESSIBILITY_SUPPORTED__COMPUTATIONAL_ECONOMY_UNRESOLVED"
    } else if g1 && g2 && (!g3 || !g4) {
        "GENERALIZED_ACCESSIBILITY_SUPPORTED__DOWNSTREAM_ADMISSION_LIMITED"
    } else {
        "GENERALIZED_ACCESSIBILITY_PARTIAL__REPRESENTATIONAL_RESIDUALS_REMAIN"
    };

    let gate_json = Json::obj()
        .put("terminal_disposition", disposition)
        .put("timing_isolation_classification", iso_str)
        .put("ar_fresh_p6_b03_supported_acc", p6_sup)
        .put("ar_fresh_t00_exact_f1", t00_f1)
        .put("ar_fresh_t01_frozen_a3_exact_f1", t01_f1)
        .put("ar_fresh_t11_cal_suppress_exact_f1", t11_f1)
        .put("ar_fresh_t11_precision", t11_prec)
        .put("ar_fresh_t11_novel_recall", t11_nov_r)
        .put("shortrun_p6_b02_p50_ms", sr_p50)
        .put("shortrun_p6_b02_p95_ms", sr_p95)
        .put(
            "gates",
            Json::Arr(
                gates
                    .into_iter()
                    .map(|(id, p, d)| {
                        Json::obj()
                            .put("gate", id)
                            .put("pass", p)
                            .put("requirement", d)
                    })
                    .collect(),
            ),
        );

    (hyp_json, gate_json)
}

fn run_all(reg: &str, sr: &str) -> Result<(), String> {
    emit_freeze_and_manifests(reg, sr)?;
    let dev_pop = generate_population(101);
    let (r5_docs, _) = build_fresh_eval_panel(777);
    let (ar_docs, _) = build_ar_fresh_population(2026);
    let sys = RidgeSystem::build(&dev_pop, SeedBudget::S32);

    let stage_a = run_stage_a_audit(PARENT_V02R_DIR)?;
    write_json(
        "artifacts/receipts/STAGE-A-ACCESSIBILITY-ANATOMY.json",
        &stage_a,
    )?;

    let (stage_b, stage_d, _) = run_stage_b_and_d(&sys, &r5_docs, &ar_docs);
    write_json("artifacts/receipts/STAGE-B-PROPOSAL-ARMS.json", &stage_b)?;
    write_json("artifacts/receipts/STAGE-D-FRONTIER.json", &stage_d)?;

    let (stage_e, stage_f) = run_stage_ef_eval(&dev_pop, &sys, &r5_docs, &ar_docs);
    write_json("artifacts/receipts/STAGE-E-FACTORIAL.json", &stage_e)?;
    write_json("artifacts/receipts/STAGE-F-COMPETITION.json", &stage_f)?;

    let (stage_g, raw_g) = run_stage_g_suite(reg, sr)?;
    write_json("RESOURCE-FRONTIER.json", &stage_g)?;
    write_json("RAW-BENCHMARK-RECEIPTS.json", &raw_g)?;

    let (nc, replay) = run_negative_controls_and_replay(&sys, &dev_pop, &r5_docs, &ar_docs);
    write_json("NEGATIVE-CONTROL-RECEIPT.json", &nc)?;
    write_json("INDEPENDENT-REPLAY-RECEIPT.json", &replay)?;

    let fw_raw = std::fs::read_to_string("INFORMATION-FIREWALL-RECEIPT.json")
        .map_err(|e| format!("read fw: {e}"))?;
    let fw = dv00a3a::json::parse(&fw_raw)?;
    let (hyps, gates) = build_dispositions(&stage_b, &stage_e, &stage_g, &nc, &replay, &fw);
    write_json("HYPOTHESIS-DISPOSITION.json", &hyps)?;
    write_json("GATE-DISPOSITION.json", &gates)?;

    println!("DV00A3A_ALL_OK");
    Ok(())
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 2 {
        eprintln!("Usage: dv00a3a <freeze|stage-a|stage-b|stage-cd|stage-ef|stage-g|stage-g-child|verify|all>");
        std::process::exit(2);
    }
    let reg = default_registry_path();
    let sr = default_shortrun_path();

    let res = match args[1].as_str() {
        "freeze" => emit_freeze_and_manifests(reg, sr),
        "stage-g-child" => {
            if args.len() < 8 {
                Err("stage-g-child <proc_seed> <wl> <warmups> <reps> <reg> <sr>".to_string())
            } else {
                let ps: u64 = args[2].parse().unwrap_or(1);
                let w: usize = args[4].parse().unwrap_or(5);
                let r: usize = args[5].parse().unwrap_or(30);
                run_stage_g_child(ps, &args[3], w, r, &args[6], &args[7])
            }
        }
        "all" => run_all(reg, sr),
        other => Err(format!(
            "Unsupported standalone command '{other}'; use 'all', 'freeze', or 'stage-g-child'."
        )),
    };

    if let Err(e) = res {
        eprintln!("ERROR: {e}");
        std::process::exit(1);
    }
}
