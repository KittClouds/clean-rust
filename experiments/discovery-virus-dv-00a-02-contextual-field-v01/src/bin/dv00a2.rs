//! CLI entry point for Discovery Virus DV-00A.2 (`dv00a2`).

use std::collections::BTreeSet;
use std::path::Path;

use dv00a2::audit::{build_supervision_ledger, run_leakage_audit};
use dv00a2::bench::{
    run_bench_child, run_full_bench_suite, run_independent_replay, run_resource_and_economics,
};
use dv00a2::calibration::{calibrate_model, calibration_to_json};
use dv00a2::candidates::build_native_proposer;
use dv00a2::collision::{analyze_collisions, collisions_to_json};
use dv00a2::corpus_synth::{generate_population, SeedBudget};
use dv00a2::discriminators::{
    build_training_examples, test_algebraic_equivalence, train_all_models, ModelKind,
};
use dv00a2::features::{build_idf_table, FeatureLane, LaneMask};
use dv00a2::json::Json;
use dv00a2::negctl::{controls_to_json, run_negative_controls};
use dv00a2::scorer::{
    eval_report_to_json, evaluate_a1_native_baseline, evaluate_model, measure_accessibility,
    paired_root_bootstrap,
};
use dv00a2::sentence_audit::{report_to_json, run_sentence_geometry_audit};
use dv00a2::sha256;
use dv00a2::token::SentencePolicy;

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
        eprintln!("Usage: dv00a2 <freeze|stage-a|stage-b|stage-c|bench|bench-child|all>");
        std::process::exit(2);
    }

    let reg_path = default_registry_path();
    let shortrun_path = default_shortrun_path();

    let res = match args[1].as_str() {
        "bench-child" => {
            if args.len() < 8 {
                Err(
                    "bench-child <arm> <workload> <warmups> <reps> <registry> <shortrun>"
                        .to_string(),
                )
            } else {
                let warmups: usize = args[4].parse().unwrap_or(5);
                let reps: usize = args[5].parse().unwrap_or(30);
                run_bench_child(&args[2], &args[3], warmups, reps, &args[6], &args[7])
            }
        }
        "freeze" => emit_source_freeze(reg_path, shortrun_path),
        "stage-a" => run_stage_a(reg_path),
        "stage-b" => run_stage_b(shortrun_path),
        "stage-c" => run_stage_c(),
        "bench" => run_stage_bench(reg_path, shortrun_path),
        "all" => emit_source_freeze(reg_path, shortrun_path)
            .and_then(|_| run_stage_a(reg_path))
            .and_then(|_| run_stage_b(shortrun_path))
            .and_then(|_| run_stage_c())
            .and_then(|_| run_stage_bench(reg_path, shortrun_path)),
        other => Err(format!("unknown subcommand: {other}")),
    };

    if let Err(err) = res {
        eprintln!("ERROR: {err}");
        std::process::exit(1);
    }
}

fn emit_source_freeze(reg_path: &str, shortrun_path: &str) -> Result<(), String> {
    let exe_path = std::env::current_exe().map_err(|e| format!("current_exe: {e}"))?;
    let exe_bytes = std::fs::read(&exe_path).map_err(|e| format!("read exe: {e}"))?;
    let exe_sha = sha256::hex(&sha256::digest(&exe_bytes));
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
        .put("contract", dv00a2::CONTRACT_ID)
        .put("campaign", dv00a2::CAMPAIGN)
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

    write_json("artifacts/receipts/SOURCE-FREEZE.json", &out)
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

fn run_stage_a(reg_path: &str) -> Result<(), String> {
    let pop101 = generate_population(101);
    let reg_sha = sha256::hex(&sha256::digest(
        &std::fs::read(reg_path).map_err(|e| format!("registry: {e}"))?,
    ));
    let proposer = build_native_proposer(&pop101, SeedBudget::S32, SentencePolicy::V02Ascii);
    let mut train_vocab_toks = BTreeSet::new();
    for i in 0..proposer.vocab.base_len() {
        if let Some(t) = proposer.vocab.token(i) {
            train_vocab_toks.insert(t.to_string());
        }
    }
    let audit = run_leakage_audit(&pop101, &train_vocab_toks);
    let mut manifest = pop101.manifest_json();
    let pop202 = generate_population(202);
    let pop303 = generate_population(303);
    manifest = manifest
        .put(
            "secondary_seed_202_manifest_sha256",
            pop202.manifest_sha256.as_str(),
        )
        .put(
            "secondary_seed_303_manifest_sha256",
            pop303.manifest_sha256.as_str(),
        );
    write_json("artifacts/receipts/POPULATION-MANIFEST.json", &manifest)?;

    let ledger = build_supervision_ledger(&pop101, &audit, &reg_sha);
    write_json("artifacts/receipts/SUPERVISION-LEDGER.json", &ledger)?;

    let acc = measure_accessibility(&pop101, &proposer, SentencePolicy::V02Ascii);
    let acc_json = Json::obj()
        .put("contract", "dv00a2.accessibility/v1")
        .put("seed", 101u64)
        .put("budget", "S32")
        .put("total_gold_mentions", acc.total_gold_mentions)
        .put("total_gold_entities", acc.total_gold_entities)
        .put("native_accessible_mentions", acc.native_accessible_mentions)
        .put(
            "native_slot_only_accessible",
            acc.native_slot_only_accessible,
        )
        .put("train_lex_accessible", acc.train_lex_accessible)
        .put(
            "exhaustive_1_to_6_accessible",
            acc.exhaustive_accessible_mentions,
        )
        .put(
            "native_recall",
            acc.native_accessible_mentions as f64 / acc.total_gold_mentions.max(1) as f64,
        )
        .put(
            "exhaustive_recall",
            acc.exhaustive_accessible_mentions as f64 / acc.total_gold_mentions.max(1) as f64,
        )
        .put(
            "native_avg_candidates_per_doc",
            acc.native_avg_candidates_per_doc,
        )
        .put(
            "exhaustive_avg_candidates_per_doc",
            acc.exhaustive_avg_candidates_per_doc,
        )
        .put(
            "per_cohort",
            Json::Arr(
                acc.per_cohort
                    .iter()
                    .map(|&(c, g, n, e)| {
                        Json::obj()
                            .put("cohort", c.as_str())
                            .put("gold", g)
                            .put("native", n)
                            .put("exhaustive", e)
                            .put("native_rate", n as f64 / g.max(1) as f64)
                    })
                    .collect(),
            ),
        )
        .put(
            "per_family",
            Json::Arr(
                acc.per_family
                    .iter()
                    .map(|(f, g, n, e)| {
                        Json::obj()
                            .put("family", f.as_str())
                            .put("gold", *g)
                            .put("native", *n)
                            .put("exhaustive", *e)
                            .put("native_rate", *n as f64 / (*g).max(1) as f64)
                    })
                    .collect(),
            ),
        );
    write_json("artifacts/receipts/CANDIDATE-ACCESSIBILITY.json", &acc_json)?;

    let neg = run_negative_controls(&pop101, &audit, SentencePolicy::V02Ascii);
    write_json(
        "artifacts/receipts/NEGATIVE-CONTROL-RECEIPT.json",
        &controls_to_json(&neg),
    )
}

fn run_stage_b(shortrun_path: &str) -> Result<(), String> {
    let pop = generate_population(101);
    let proposer = build_native_proposer(&pop, SeedBudget::S32, SentencePolicy::V02Ascii);
    let idf = build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );

    // 1. Contextual Collision Atlas across progressive and standalone representations.
    let masks = [
        LaneMask::C0_SHAPE,
        LaneMask::C0_SURFACE,
        LaneMask::C1,
        LaneMask::C1.union(LaneMask::C2),
        LaneMask::CONTEXT_ONLY,
        LaneMask::CONTEXT_PLUS_SHAPE,
        LaneMask::ALL,
    ];
    let col_summaries = analyze_collisions(&pop, SeedBudget::S32, SentencePolicy::V02Ascii, &masks);
    write_json(
        "artifacts/receipts/CONTEXTUAL-COLLISION-ATLAS.json",
        &collisions_to_json(&col_summaries),
    )?;

    // 2. Sentence-boundary geometry (`V02Ascii` vs `UnicodeClosingQuotes`).
    let shortrun_text =
        std::fs::read_to_string(shortrun_path).map_err(|e| format!("read shortrun: {e}"))?;
    let geom = run_sentence_geometry_audit(&shortrun_text, &pop, SeedBudget::S32);
    let mut geom_json = report_to_json(&geom);

    // Also measure downstream Stage C delta between `V02Ascii` and `UnicodeClosingQuotes` on `A3_LOGISTIC`!
    let mut policy_eval_rows = Vec::new();
    for policy in [
        SentencePolicy::V02Ascii,
        SentencePolicy::UnicodeClosingQuotes,
    ] {
        let p_prop = build_native_proposer(&pop, SeedBudget::S32, policy);
        let p_idf = build_idf_table(&p_prop.df, p_prop.vocab.base_len(), p_prop.total_train_docs);
        let p_ex = build_training_examples(
            &pop,
            &p_prop,
            &p_idf,
            SeedBudget::S32,
            LaneMask::ALL,
            policy,
        );
        let p_suite = train_all_models(&p_ex, LaneMask::ALL, 101);
        let rep = evaluate_model(
            &pop,
            &p_prop,
            &p_suite,
            ModelKind::A3Logistic,
            None,
            false,
            policy,
        );
        let f06 = rep
            .families
            .iter()
            .find(|(f, _, _, _)| f == "F06_boundaries_quotes")
            .map(|(_, c, _, _)| (c.f1(), c.joint_f1()))
            .unwrap_or((0.0, 0.0));
        policy_eval_rows.push(
            Json::obj()
                .put("policy", policy.as_str())
                .put("overall_exact_f1", rep.overall.f1())
                .put("overall_joint_f1", rep.overall.joint_f1())
                .put("f06_exact_f1", f06.0)
                .put("f06_joint_f1", f06.1),
        );
    }
    geom_json = geom_json.put("downstream_a3_logistic_eval", Json::Arr(policy_eval_rows));
    write_json("artifacts/receipts/CONTEXT-GEOMETRY-ATLAS.json", &geom_json)?;

    // 3. Marginal Feature Utility Ablations (`standalone`, `cumulative`, `leave-one-out`, `context-only`).
    let ablation_masks: Vec<(&str, LaneMask)> = vec![
        ("standalone_C0_SHAPE", LaneMask::C0_SHAPE),
        ("standalone_C0_SURFACE", LaneMask::C0_SURFACE),
        ("standalone_C1", LaneMask::C1),
        ("standalone_C2", LaneMask::C2),
        ("standalone_C3", LaneMask::C3),
        ("standalone_C4", LaneMask::C4),
        ("cumulative_C0_SHAPE", LaneMask::C0_SHAPE),
        (
            "cumulative_C0_plus_C1",
            LaneMask::C0_SHAPE.union(LaneMask::C1),
        ),
        (
            "cumulative_C0_to_C2",
            LaneMask::C0_SHAPE.union(LaneMask::C1).union(LaneMask::C2),
        ),
        (
            "cumulative_C0_to_C3",
            LaneMask::C0_SHAPE
                .union(LaneMask::C1)
                .union(LaneMask::C2)
                .union(LaneMask::C3),
        ),
        (
            "cumulative_CONTEXT_PLUS_SHAPE",
            LaneMask::CONTEXT_PLUS_SHAPE,
        ),
        ("context_only_C1_to_C4", LaneMask::CONTEXT_ONLY),
        ("full_ALL", LaneMask::ALL),
        (
            "leave_out_C0_SURFACE",
            LaneMask::ALL.without(FeatureLane::C0Surface),
        ),
        (
            "leave_out_C0_SHAPE",
            LaneMask::ALL.without(FeatureLane::C0Shape),
        ),
        ("leave_out_C1", LaneMask::ALL.without(FeatureLane::C1Window)),
        ("leave_out_C2", LaneMask::ALL.without(FeatureLane::C2Frame)),
        (
            "leave_out_C3",
            LaneMask::ALL.without(FeatureLane::C3Sentence),
        ),
        (
            "leave_out_C4",
            LaneMask::ALL.without(FeatureLane::C4Section),
        ),
    ];

    let mut ablation_rows = Vec::new();
    for &(ab_name, mask) in &ablation_masks {
        let ex = build_training_examples(
            &pop,
            &proposer,
            &idf,
            SeedBudget::S32,
            mask,
            SentencePolicy::V02Ascii,
        );
        let suite = train_all_models(&ex, mask, 101);
        let rep_log = evaluate_model(
            &pop,
            &proposer,
            &suite,
            ModelKind::A3Logistic,
            None,
            false,
            SentencePolicy::V02Ascii,
        );
        let rep_a2 = evaluate_model(
            &pop,
            &proposer,
            &suite,
            ModelKind::A2GlobalCosine,
            None,
            false,
            SentencePolicy::V02Ascii,
        );
        let rep_a4 = evaluate_model(
            &pop,
            &proposer,
            &suite,
            ModelKind::A4Bounded,
            None,
            false,
            SentencePolicy::V02Ascii,
        );
        ablation_rows.push(
            Json::obj()
                .put("ablation", ab_name)
                .put("mask_label", mask.label())
                .put("feature_dim", suite.feature_dim)
                .put("a3_logistic_exact_f1", rep_log.overall.f1())
                .put("a3_logistic_joint_f1", rep_log.overall.joint_f1())
                .put("a3_logistic_novel_recall", rep_log.novel_recall())
                .put("a3_logistic_nonentity_far", rep_log.nonentity_far())
                .put("a2_cosine_joint_f1", rep_a2.overall.joint_f1())
                .put("a4_bounded_joint_f1", rep_a4.overall.joint_f1()),
        );
    }

    write_json(
        "artifacts/receipts/MARGINAL-FEATURE-UTILITY.json",
        &Json::obj()
            .put("contract", "dv00a2.marginal-feature-utility/v1")
            .put("budget", "S32")
            .put("ablations", Json::Arr(ablation_rows)),
    )
}

fn run_stage_c() -> Result<(), String> {
    let pop = generate_population(101);
    let mut budget_rows = Vec::new();
    let mut primary_equivalence_json = Json::Null;
    let mut primary_cal_json = Json::Null;
    let mut primary_bootstrap_json = Json::Arr(Vec::new());
    let mut gold_oracle_rows = Vec::new();

    for budget in SeedBudget::ALL {
        let proposer = build_native_proposer(&pop, budget, SentencePolicy::V02Ascii);
        let idf = build_idf_table(
            &proposer.df,
            proposer.vocab.base_len(),
            proposer.total_train_docs,
        );
        let examples = build_training_examples(
            &pop,
            &proposer,
            &idf,
            budget,
            LaneMask::ALL,
            SentencePolicy::V02Ascii,
        );
        let suite = train_all_models(&examples, LaneMask::ALL, 101);

        let a1_base = evaluate_a1_native_baseline(&pop, &proposer, SentencePolicy::V02Ascii);
        let mut cal_list = Vec::new();
        for model in ModelKind::ALL {
            cal_list.push(calibrate_model(
                &suite,
                model,
                &pop,
                &proposer,
                SentencePolicy::V02Ascii,
            ));
        }

        let mut model_reports = Vec::new();
        let mut a2_global_rep = None;
        for (idx, &model) in ModelKind::ALL.iter().enumerate() {
            let rep = evaluate_model(
                &pop,
                &proposer,
                &suite,
                model,
                Some(&cal_list[idx]),
                false,
                SentencePolicy::V02Ascii,
            );
            if model == ModelKind::A2GlobalLinear {
                a2_global_rep = Some(rep.clone());
            }
            model_reports.push(rep);
        }

        if budget == SeedBudget::S32 {
            // Algebraic equivalence tests on primary S32 budget.
            let eqs = test_algebraic_equivalence(&suite, &pop, &proposer, SentencePolicy::V02Ascii);
            primary_equivalence_json = Json::Arr(
                eqs.into_iter()
                    .map(|e| {
                        Json::obj()
                            .put("model", e.model)
                            .put("reduces_to_linear", e.reduces_to_linear)
                            .put("max_abs_diff", e.max_abs_diff)
                            .put("decision_agreement_rate", e.decision_agreement_rate)
                            .put("note", e.note)
                    })
                    .collect(),
            );
            primary_cal_json = calibration_to_json(&cal_list);

            // 5,000-resample paired root bootstrap vs A1 baseline (and vs A2 global).
            let mut boot_arr = Vec::new();
            let a2_ref = a2_global_rep.as_ref().expect("A2Global present");
            for rep in &model_reports {
                let (ci_vs_a1, _) = paired_root_bootstrap(rep, &a1_base, 5_000, 101);
                let (_, ci_vs_a2_jf1) = paired_root_bootstrap(rep, a2_ref, 5_000, 202);
                boot_arr.push(
                    Json::obj()
                        .put("model", rep.name.as_str())
                        .put("delta_exact_f1_vs_a1", ci_vs_a1.point_delta)
                        .put("ci95_exact_f1_vs_a1_low", ci_vs_a1.ci95_low)
                        .put("ci95_exact_f1_vs_a1_high", ci_vs_a1.ci95_high)
                        .put("delta_joint_f1_vs_a2_global", ci_vs_a2_jf1.point_delta)
                        .put("ci95_joint_f1_vs_a2_low", ci_vs_a2_jf1.ci95_low)
                        .put("ci95_joint_f1_vs_a2_high", ci_vs_a2_jf1.ci95_high),
                );
            }
            primary_bootstrap_json = Json::Arr(boot_arr);

            // Gold-span oracle comparison separating segmentation vs classification error cleanly!
            for model in [
                ModelKind::A2GlobalCosine,
                ModelKind::A2Clustered,
                ModelKind::A3Perceptron,
                ModelKind::A3Logistic,
                ModelKind::A4Global,
                ModelKind::A4Backoff,
                ModelKind::A4Bounded,
            ] {
                let oracle_rep = evaluate_model(
                    &pop,
                    &proposer,
                    &suite,
                    model,
                    None,
                    true,
                    SentencePolicy::V02Ascii,
                );
                gold_oracle_rows.push(eval_report_to_json(&oracle_rep));
            }
        }

        let mut models_json = vec![eval_report_to_json(&a1_base)];
        models_json.extend(model_reports.iter().map(eval_report_to_json));
        budget_rows.push(
            Json::obj()
                .put("budget", budget.as_str())
                .put("feature_dim", suite.feature_dim)
                .put("models", Json::Arr(models_json)),
        );
    }

    // Secondary seed check (`seed = 202`, `S32`, verifying reproducibility across generator seeds).
    let pop202 = generate_population(202);
    let prop202 = build_native_proposer(&pop202, SeedBudget::S32, SentencePolicy::V02Ascii);
    let idf202 = build_idf_table(
        &prop202.df,
        prop202.vocab.base_len(),
        prop202.total_train_docs,
    );
    let ex202 = build_training_examples(
        &pop202,
        &prop202,
        &idf202,
        SeedBudget::S32,
        LaneMask::ALL,
        SentencePolicy::V02Ascii,
    );
    let suite202 = train_all_models(&ex202, LaneMask::ALL, 202);
    let mut seed202_rows = Vec::new();
    for m in [
        ModelKind::A2GlobalCosine,
        ModelKind::A3Perceptron,
        ModelKind::A3Logistic,
        ModelKind::A4Bounded,
    ] {
        let r = evaluate_model(
            &pop202,
            &prop202,
            &suite202,
            m,
            None,
            false,
            SentencePolicy::V02Ascii,
        );
        seed202_rows.push(
            Json::obj()
                .put("model", m.as_str())
                .put("exact_f1", r.overall.f1())
                .put("joint_typed_f1", r.overall.joint_f1())
                .put("novel_recall", r.novel_recall())
                .put("novel_precision", r.novel_precision()),
        );
    }

    let comp_json = Json::obj()
        .put("contract", "dv00a2.stage-c-comparison/v1")
        .put("budgets", Json::Arr(budget_rows))
        .put("s32_gold_oracle_diagnostic", Json::Arr(gold_oracle_rows))
        .put("s32_paired_root_bootstrap_5000", primary_bootstrap_json)
        .put("s32_algebraic_equivalence", primary_equivalence_json)
        .put("seed_202_reproducibility_check", Json::Arr(seed202_rows));
    write_json("artifacts/receipts/STAGE-C-COMPARISON.json", &comp_json)?;
    write_json(
        "artifacts/receipts/CALIBRATION-REPORT.json",
        &Json::obj()
            .put("contract", "dv00a2.calibration/v1")
            .put("budget", "S32")
            .put("models", primary_cal_json),
    )
}

fn run_stage_bench(reg_path: &str, shortrun_path: &str) -> Result<(), String> {
    let (bench_summary, bench_raw) = run_full_bench_suite(reg_path, shortrun_path)?;
    write_json("artifacts/receipts/bench-summary.json", &bench_summary)?;
    write_json("artifacts/receipts/raw/bench-raw.json", &bench_raw)?;

    let res = run_resource_and_economics(reg_path, shortrun_path)?;
    write_json("artifacts/receipts/RESOURCE-FRONTIER.json", &res)?;

    let replay = run_independent_replay(&bench_summary, reg_path, shortrun_path)?;
    write_json(
        "artifacts/receipts/INDEPENDENT-REPLAY-RECEIPT.json",
        &replay,
    )
}
