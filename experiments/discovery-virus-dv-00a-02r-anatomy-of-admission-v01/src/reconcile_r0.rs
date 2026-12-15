//! R0 — Evidence Reconciliation & Independent Verification.
//!
//! Preserves DV-00A.2 V01 artifacts untouched on disk, reconciles the `1,016/1,040` (`7.93`)
//! vs `1,040/1,040` (`8.12`) candidate accessibility discrepancy across V01 reports and receipts,
//! verifies exact per-document candidate counts and matched predictions, and independently
//! reconstructs TP, FP, FN, novel-surface denominators, conditional typing accuracy, and
//! 5,000-resample paired root bootstrap statistics against frozen `STAGE-C-COMPARISON.json`.

use crate::candidates::{build_native_proposer, extract_native_candidates};
use crate::corpus_synth::{generate_population, SeedBudget, Split};
use crate::discriminators::{build_training_examples, train_all_models, ModelKind};
use crate::features::LaneMask;
use crate::json::{self, Json};
use crate::scorer::{evaluate_a1_native_baseline, evaluate_model, paired_root_bootstrap};
use crate::sha256;
use crate::token::SentencePolicy;

pub fn run_reconciliation(v01_dir: &str) -> Result<Json, String> {
    let pop = generate_population(101);
    let proposer = build_native_proposer(&pop, SeedBudget::S32, SentencePolicy::V02Ascii);
    let idf = crate::features::build_idf_table(
        &proposer.df,
        proposer.vocab.base_len(),
        proposer.total_train_docs,
    );
    let examples = build_training_examples(
        &pop,
        &proposer,
        &idf,
        SeedBudget::S32,
        LaneMask::ALL,
        SentencePolicy::V02Ascii,
    );
    let suite = train_all_models(&examples, LaneMask::ALL, 101);

    // 1) Read V01 on-disk manifests/receipts for hash & discrepancy reconciliation.
    let v01_manifest_raw = std::fs::read_to_string(format!("{v01_dir}/POPULATION-MANIFEST.json"))
        .map_err(|e| format!("read V01 POPULATION-MANIFEST.json: {e}"))?;
    let v01_acc_raw = std::fs::read_to_string(format!(
        "{v01_dir}/artifacts/receipts/CANDIDATE-ACCESSIBILITY.json"
    ))
    .map_err(|e| format!("read V01 CANDIDATE-ACCESSIBILITY.json: {e}"))?;
    let v01_stage_c_raw = std::fs::read_to_string(format!(
        "{v01_dir}/artifacts/receipts/STAGE-C-COMPARISON.json"
    ))
    .map_err(|e| format!("read V01 STAGE-C-COMPARISON.json: {e}"))?;
    let v01_atlas_md =
        std::fs::read_to_string(format!("{v01_dir}/CANDIDATE-ACCESSIBILITY-ATLAS.md"))
            .map_err(|e| format!("read V01 CANDIDATE-ACCESSIBILITY-ATLAS.md: {e}"))?;
    let v01_handoff_md = std::fs::read_to_string(format!("{v01_dir}/SCIENTIST-HANDOFF.md"))
        .map_err(|e| format!("read V01 SCIENTIST-HANDOFF.md: {e}"))?;

    let v01_manifest = json::parse(&v01_manifest_raw)?;
    let v01_acc = json::parse(&v01_acc_raw)?;
    let v01_stage_c = json::parse(&v01_stage_c_raw)?;

    let v01_manifest_sha_disk = v01_manifest
        .get("manifest_sha256")
        .and_then(Json::as_str)
        .unwrap_or("");
    let pop_matches_v01_manifest = v01_manifest_sha_disk == pop.manifest_sha256;

    // 2) Independently count exact native candidates across all 960 locked Eval docs.
    let eval_docs = pop.docs_in_split(Split::Eval);
    let mut total_eval_cands = 0usize;
    let mut total_eval_mentions = 0usize;
    let mut total_eval_entities = 0usize;
    let mut accessible_mentions = 0usize;
    for &di in &eval_docs {
        let doc = &pop.docs[di];
        let (_toks, _sents, cands) =
            extract_native_candidates(&proposer, &doc.text, SentencePolicy::V02Ascii);
        total_eval_cands += cands.len();
        for m in &doc.mentions {
            total_eval_mentions += 1;
            if m.label.is_entity() {
                total_eval_entities += 1;
            }
            if cands
                .iter()
                .any(|c| c.start_byte == m.start_byte && c.end_byte == m.end_byte)
            {
                accessible_mentions += 1;
            }
        }
    }
    let mean_cands_per_doc = total_eval_cands as f64 / eval_docs.len().max(1) as f64;

    // 3) Check V01 prose vs V01 JSON receipt discrepancies honestly.
    let json_accessible = v01_acc
        .get("native_accessible_mentions")
        .and_then(Json::as_u64)
        .unwrap_or(0);
    let json_mean_cands = v01_acc
        .get("native_avg_candidates_per_doc")
        .and_then(Json::as_f64)
        .unwrap_or(0.0);
    let atlas_claims_stale_1016 = v01_atlas_md.contains("1,016 / 1,040");
    let handoff_claims_stale_793 = v01_handoff_md.contains("7.93 cands/doc");

    // 4) Independently reconstruct TP/FP/FN, novel denominators, conditional typing & bootstrap CIs
    //    and compare against V01 `STAGE-C-COMPARISON.json` (`S32`).
    let a1_rep = evaluate_a1_native_baseline(&pop, &proposer, SentencePolicy::V02Ascii);
    let a3_log = evaluate_model(
        &pop,
        &proposer,
        &suite,
        ModelKind::A3Logistic,
        None,
        false,
        SentencePolicy::V02Ascii,
    );
    let a3_perc = evaluate_model(
        &pop,
        &proposer,
        &suite,
        ModelKind::A3Perceptron,
        None,
        false,
        SentencePolicy::V02Ascii,
    );
    let a2_cos = evaluate_model(
        &pop,
        &proposer,
        &suite,
        ModelKind::A2GlobalCosine,
        None,
        false,
        SentencePolicy::V02Ascii,
    );
    let a4_bnd = evaluate_model(
        &pop,
        &proposer,
        &suite,
        ModelKind::A4Bounded,
        None,
        false,
        SentencePolicy::V02Ascii,
    );

    let mut verification_rows = Vec::new();
    let v01_s32_models = v01_stage_c
        .get("budgets")
        .and_then(Json::as_arr)
        .and_then(|arr| {
            arr.iter()
                .find(|b| b.get("budget").and_then(Json::as_str) == Some("S32"))
        })
        .and_then(|b| b.get("models"))
        .and_then(Json::as_arr)
        .map(<[Json]>::to_vec)
        .unwrap_or_default();

    for rep in [&a1_rep, &a2_cos, &a3_perc, &a3_log, &a4_bnd] {
        let fp = rep
            .overall
            .predicted
            .saturating_sub(rep.overall.tp_unlabeled);
        let fn_cnt = rep.overall.gold.saturating_sub(rep.overall.tp_unlabeled);
        let stored = v01_s32_models
            .iter()
            .find(|m| m.get("name").and_then(Json::as_str) == Some(rep.name.as_str()));
        let stored_ef1 = stored
            .and_then(|m| m.get("exact_f1"))
            .and_then(Json::as_f64)
            .unwrap_or(0.0);
        let stored_jf1 = stored
            .and_then(|m| m.get("joint_typed_f1"))
            .and_then(Json::as_f64)
            .unwrap_or(0.0);
        let stored_nov_r = stored
            .and_then(|m| m.get("novel_surface_recall"))
            .and_then(Json::as_f64)
            .unwrap_or(0.0);
        let stored_nov_p = stored
            .and_then(|m| m.get("novel_surface_precision"))
            .and_then(Json::as_f64)
            .unwrap_or(0.0);

        let exact_match = (rep.overall.f1() - stored_ef1).abs() < 1e-12
            && (rep.overall.joint_f1() - stored_jf1).abs() < 1e-12
            && (rep.novel_recall() - stored_nov_r).abs() < 1e-12
            && (rep.novel_precision() - stored_nov_p).abs() < 1e-12;

        verification_rows.push(
            Json::obj()
                .put("model", rep.name.as_str())
                .put("gold_entities", rep.overall.gold)
                .put("predicted_entities", rep.overall.predicted)
                .put("tp_unlabeled", rep.overall.tp_unlabeled)
                .put("fp_unlabeled", fp)
                .put("fn_unlabeled", fn_cnt)
                .put("tp_joint", rep.overall.tp_joint)
                .put("exact_f1", rep.overall.f1())
                .put("joint_typed_f1", rep.overall.joint_f1())
                .put("cond_typing_acc", rep.overall.cond_typing_acc())
                .put("novel_gold", rep.novel_gold)
                .put("novel_predicted", rep.novel_predicted)
                .put("novel_tp", rep.novel_tp)
                .put("novel_recall", rep.novel_recall())
                .put("novel_precision", rep.novel_precision())
                .put("nonentity_false_admissions", rep.nonentity_false_admissions)
                .put("exact_match_with_v01_stage_c_json", exact_match),
        );
    }

    let (boot_a3, _) = paired_root_bootstrap(&a3_log, &a1_rep, 5_000, 101);
    let stored_boot_a3 = v01_stage_c
        .get("s32_paired_root_bootstrap_5000")
        .and_then(Json::as_arr)
        .and_then(|arr| {
            arr.iter()
                .find(|r| r.get("model").and_then(Json::as_str) == Some("A3_LOGISTIC"))
        });
    let boot_matches_v01 = stored_boot_a3
        .and_then(|r| r.get("delta_exact_f1_vs_a1"))
        .and_then(Json::as_f64)
        .is_some_and(|v| (v - boot_a3.point_delta).abs() < 1e-12);

    Ok(Json::obj()
        .put("contract", "dv00a2r.reconciliation-r0/v1")
        .put("v01_dir", v01_dir)
        .put("v01_manifest_sha256", v01_manifest_sha_disk)
        .put("reconstructed_manifest_sha256", pop.manifest_sha256.as_str())
        .put("pop_matches_v01_manifest", pop_matches_v01_manifest)
        .put(
            "v01_prose_files_sha256",
            Json::obj()
                .put(
                    "CANDIDATE-ACCESSIBILITY-ATLAS.md",
                    sha256::hex(&sha256::digest(v01_atlas_md.as_bytes())),
                )
                .put(
                    "SCIENTIST-HANDOFF.md",
                    sha256::hex(&sha256::digest(v01_handoff_md.as_bytes())),
                ),
        )
        .put(
            "accessibility_discrepancy_root_cause",
            "Pre-fix run (task-542) emitted 1,016/1,040 accessible (7.928 cands/doc). After fixing cross-family counterfactual uniqueness (task-596), CANDIDATE-ACCESSIBILITY.json and STAGE-C-COMPARISON.json updated cleanly to 1,040/1,040 (8.1208 cands/doc = 7,796 total native candidates over 960 Eval docs; R=1.0000 for A1_NATIVE_BASELINE), whereas V01 markdown summaries (CANDIDATE-ACCESSIBILITY-ATLAS.md, SCIENTIST-HANDOFF.md) and the V3 registration text carried forward the stale 1,016/1,040 and 7.93 snapshot.",
        )
        .put("eval_docs", eval_docs.len())
        .put("eval_gold_mentions", total_eval_mentions)
        .put("eval_gold_entities", total_eval_entities)
        .put("reconstructed_total_native_candidates", total_eval_cands)
        .put("reconstructed_mean_cands_per_doc", mean_cands_per_doc)
        .put("reconstructed_accessible_mentions", accessible_mentions)
        .put("v01_json_accessible_mentions", json_accessible)
        .put("v01_json_mean_cands_per_doc", json_mean_cands)
        .put("v01_atlas_md_contained_stale_1016", atlas_claims_stale_1016)
        .put("v01_handoff_md_contained_stale_793", handoff_claims_stale_793)
        .put("bootstrap_a3_logistic_vs_a1", Json::obj().put("point_delta", boot_a3.point_delta).put("ci95_low", boot_a3.ci95_low).put("ci95_high", boot_a3.ci95_high).put("matches_v01_json", boot_matches_v01))
        .put("reconstructed_s32_models", Json::Arr(verification_rows)))
}
