//! G0 admission diagnostic over the exposed Gate 4 V02 population (protocol R2.3, discovery only).
//!
//! Re-runs the two Gen-family engine profiles that the admission question concerns, GEN (frozen)
//! and GEN-ACQ v02, over the frozen 200-excerpt corpus and the 60 frozen questions, with the same
//! plans and budgets as `gate4_v02_run.rs`. For every touched document it writes the G0 admission
//! ledger (`DenseIndex::touched_ledger_into`, read-only): Tier-1 coverage, uniform and visible-IDF
//! coverage, the smallest winner df over matched groups, and pool membership with tier.
//!
//! Identity: each profile is run twice, once with the ledger read and once without. Both passes,
//! and the menus, deliveries, candidate tiers and touched lists, must equal the frozen R23 raw run
//! (`results/GATE4_V02_RUN_R23_RAW.json`) on every question before any ledger output is used. The
//! original raw run is never written. The output path must not exist, so no receipt is overwritten.
//!
//! Scoring is not done here. Stage classification and the loss table are computed by
//! `G0_ADMISSION_ANALYSIS_R23.py` from the ledger.

use std::fs::{self, File};
use std::io::BufReader;
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{ensure, Context, Result};
use gen_engine::direct_runtime::TouchedLedgerRow;
use gen_engine::{
    AcqV01Config, CandidatePoolPolicy, DeliveryBudget, FrozenProfile, GenEngine, PassageRecord,
    QueryPlan, TelemetryOff,
};
use serde::Deserialize;
use serde_json::{json, Value};

const ROOT: &str = r"C:\code land\clean-rust";
const GEN_ENGINE_REL: &str = r"experiments\genesis-gen-04\gen-engine";
const CORPUS_REL: &str = r"gate4-v02\selection_v02\G4V2_CORPUS_V01.json";
const QUESTIONS_REL: &str = r"gate4-v02\questions_v02\QUESTION_SET_R23_FROZEN.json";
const RAW_REL: &str = r"gate4-v02\results\GATE4_V02_RUN_R23_RAW.json";
const OUT_REL: &str = r"gate4-v02\results\G0_INSTR_ADMISSION_LEDGER_REPRO_V01.json";

const CANDIDATE_LIMIT: usize = 150;
const TOP_K: usize = 24;
const BYTE_BUDGET: usize = 32_768;
const TOKEN_BUDGET: usize = 1_500;

#[derive(Deserialize)]
struct CorpusFile {
    docs: Vec<CorpusDoc>,
}
#[derive(Deserialize)]
struct CorpusDoc {
    #[allow(dead_code)]
    doc_id: String,
    title: String,
    text: String,
}
#[derive(Deserialize)]
struct QuestionFile {
    questions: Vec<QuestionRow>,
}
#[derive(Deserialize)]
struct QuestionRow {
    query_id: String,
    query_text: String,
    primary_stratum: String,
}

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: TOP_K,
        budget: DeliveryBudget {
            items: TOP_K,
            bytes: BYTE_BUDGET,
            tokens: Some(TOKEN_BUDGET),
        },
    }
}

fn ledger_row_json(r: &TouchedLedgerRow) -> Value {
    json!([
        r.ext_id,
        r.cov_admit,
        r.cov_uniform,
        r.cov_visible,
        if r.min_winner_df == u32::MAX {
            Value::Null
        } else {
            json!(r.min_winner_df)
        },
        r.matched_groups,
        r.tier,
        r.pool_key
    ])
}

/// One pass over the questions. `with_ledger` controls whether the read-only ledger is taken.
/// Returns per-query records and the wall time spent inside the ledger read (ns).
fn run_pass(
    engine: &GenEngine,
    qs: &[QuestionRow],
    with_ledger: bool,
) -> Result<(Vec<Value>, u128)> {
    let mut ws = engine.workspace();
    let mut off = TelemetryOff;
    let mut out = Vec::with_capacity(qs.len());
    let (mut tiers, mut touched) = (Vec::new(), Vec::new());
    let mut ledger: Vec<TouchedLedgerRow> = Vec::new();
    let mut ledger_ns: u128 = 0;
    for q in qs {
        let scored = match engine.acquire_score(plan(&q.query_text), &mut ws, &mut off) {
            Ok(s) => s,
            Err(reason) => {
                out.push(json!({
                    "query_id": q.query_id,
                    "primary_stratum": q.primary_stratum,
                    "refusal": reason,
                    "menu": Vec::<u64>::new(),
                    "delivered": Vec::<u64>::new(),
                    "candidate_tiers": Vec::<Value>::new(),
                    "touched": Vec::<u64>::new(),
                    "acq_counters": Value::Null,
                    "ledger": Value::Null,
                }));
                continue;
            }
        };
        scored.candidate_tiers_into(&mut tiers);
        scored.touched_coverage_into(&mut touched);
        let counters = scored.acq_counters();
        let ledger_json = if with_ledger {
            let t0 = Instant::now();
            scored.touched_ledger_into(&mut ledger);
            ledger_ns += t0.elapsed().as_nanos();
            Value::Array(ledger.iter().map(ledger_row_json).collect())
        } else {
            Value::Null
        };
        let selected = scored.select_menu(&mut off);
        let delivered_out = selected.pack(&[], &[], &mut off);
        let menu: Vec<u64> = delivered_out.menu_ids().to_vec();
        let delivered: Vec<u64> = delivered_out.packed_ids().to_vec();
        drop(delivered_out);
        out.push(json!({
            "query_id": q.query_id,
            "primary_stratum": q.primary_stratum,
            "refusal": Value::Null,
            "menu": menu,
            "delivered": delivered,
            "candidate_tiers": tiers.iter().map(|&(id, _, t)| json!([id, t])).collect::<Vec<_>>(),
            "touched": touched.iter().map(|&(id, _)| id).collect::<Vec<_>>(),
            "acq_counters": {
                "tier1_admitted": counters.tier1_admitted,
                "tier2_backfilled": counters.tier2_backfilled,
                "idf_floor_rescues": counters.idf_floor_rescues,
                "backfill_df_suppressed": counters.backfill_df_suppressed,
                "backfill_quality_suppressed": counters.backfill_quality_suppressed,
                "oov_groups": counters.oov_groups,
                "unmet_oov_demand": counters.unmet_oov_demand,
                "zero_visible_query": counters.zero_visible_query,
            },
            "ledger": ledger_json,
        }));
    }
    Ok((out, ledger_ns))
}

fn same_as_raw(ours: &[Value], raw_profile: &Value) -> (usize, Vec<String>) {
    let raw = raw_profile["per_query"].as_array().expect("raw per_query");
    let mut mismatches = 0;
    let mut which = Vec::new();
    for (a, b) in ours.iter().zip(raw.iter()) {
        let qid = a["query_id"].as_str().unwrap_or("?").to_string();
        let mut bad = false;
        for key in ["menu", "delivered", "candidate_tiers", "touched"] {
            if a[key] != b[key] {
                bad = true;
            }
        }
        if a["refusal"] != b.get("refusal").cloned().unwrap_or(Value::Null) {
            bad = true;
        }
        if bad {
            mismatches += 1;
            which.push(qid);
        }
    }
    (mismatches, which)
}

fn main() -> Result<()> {
    let base = PathBuf::from(ROOT).join(GEN_ENGINE_REL);
    let out_path = base.join(OUT_REL);
    ensure!(!out_path.exists(), "refusing to overwrite {}", out_path.display());

    let corpus: CorpusFile = serde_json::from_reader(BufReader::new(
        File::open(base.join(CORPUS_REL)).context("corpus")?,
    ))?;
    ensure!(corpus.docs.len() == 200, "corpus must hold 200 excerpts");
    let questions: QuestionFile = serde_json::from_reader(BufReader::new(
        File::open(base.join(QUESTIONS_REL)).context("questions")?,
    ))?;
    ensure!(questions.questions.len() == 60, "question set must hold 60 questions");
    let raw: Value = serde_json::from_reader(BufReader::new(
        File::open(base.join(RAW_REL)).context("raw run")?,
    ))?;

    let passages: Vec<PassageRecord> = corpus
        .docs
        .iter()
        .enumerate()
        .map(|(i, d)| PassageRecord {
            id: i as u64,
            title: d.title.clone(),
            text: d.text.clone(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect();

    let mut profiles = serde_json::Map::new();
    let mut identity = serde_json::Map::new();
    for (label, raw_name) in [("GEN", "GEN"), ("GEN-ACQ v02", "GEN-ACQ v02")] {
        let build_start = Instant::now();
        let engine = match label {
            "GEN" => GenEngine::build(&passages, true, FrozenProfile::Gen),
            _ => GenEngine::build_acq(&passages, true, AcqV01Config::gen_acq_v02())
                .map_err(anyhow::Error::msg)?,
        };
        let build_ms = build_start.elapsed().as_secs_f64() * 1e3;
        let cfg = engine.config();
        let tier2 = engine.acq_config().and_then(|a| a.tier2);

        let t_plain = Instant::now();
        let (plain, _) = run_pass(&engine, &questions.questions, false)?;
        let plain_ms = t_plain.elapsed().as_secs_f64() * 1e3;

        let t_ledger = Instant::now();
        let (with_ledger, ledger_ns) = run_pass(&engine, &questions.questions, true)?;
        let ledger_pass_ms = t_ledger.elapsed().as_secs_f64() * 1e3;

        let raw_profile = &raw["profiles"][raw_name];
        let (mm_plain, which_plain) = same_as_raw(&plain, raw_profile);
        let (mm_ledger, which_ledger) = same_as_raw(&with_ledger, raw_profile);
        identity.insert(
            label.to_string(),
            json!({
                "raw_profile": raw_name,
                "queries": plain.len(),
                "mismatches_without_ledger": mm_plain,
                "mismatched_queries_without_ledger": which_plain,
                "mismatches_with_ledger": mm_ledger,
                "mismatched_queries_with_ledger": which_ledger,
            }),
        );
        println!(
            "{label}: identity without ledger {mm_plain} mismatches, with ledger {mm_ledger} mismatches; \
             build {build_ms:.1} ms; plain pass {plain_ms:.1} ms; ledger pass {ledger_pass_ms:.1} ms (ledger read {:.3} ms)",
            ledger_ns as f64 / 1e6
        );

        profiles.insert(
            label.to_string(),
            json!({
                "engine_config": {
                    "coverage_floor": cfg.coverage_floor,
                    "coverage_exponent": cfg.coverage_exponent,
                    "tier2_theta_df": tier2.map(|t| t.theta_df),
                    "tier2_min_visible_coverage": tier2.and_then(|t| t.min_visible_coverage),
                    "tier2_slot_cap": tier2.and_then(|t| t.slot_cap),
                    "tier2_k_target_min": tier2.map(|t| t.k_target_min),
                    "document_count": engine.document_count(),
                },
                "build_ms": build_ms,
                "timing": {
                    "plain_pass_ms": plain_ms,
                    "ledger_pass_ms": ledger_pass_ms,
                    "ledger_read_total_ms": ledger_ns as f64 / 1e6,
                    "host": "single host, diagnostic only, not a benchmark"
                },
                "per_query": with_ledger,
            }),
        );
    }

    let result = json!({
        "schema": "genesis.gate4_v02.admission_ledger/v1",
        "protocol": "R2.3",
        "purpose": "G0 admission diagnostic over the exposed R23 population; discovery only, not scoring",
        "source_raw_run": RAW_REL,
        "budgets": {"items": TOP_K, "bytes": BYTE_BUDGET, "tokens": TOKEN_BUDGET, "candidate_limit": CANDIDATE_LIMIT, "menu_depth": TOP_K},
        "identity_check": identity,
        "profiles": Value::Object(profiles),
    });
    fs::create_dir_all(out_path.parent().unwrap())?;
    fs::write(&out_path, serde_json::to_vec_pretty(&result)?)?;
    println!("wrote {}", out_path.display());
    Ok(())
}
