//! GEN-P1-DIAG-00B observational replay (isolated instrumented tree; read-only exports).
//!
//! Replays S01 (40 queries) and the exposed R23 population (60 questions) through GEN-ACQ v02,
//! V3-0, V3-A and V3-AB, and exports, per query: candidate tiers, touched set, V3 inventory and
//! selection, menu and delivery, the G0 admission ledger rows, and the P1B positional observations
//! (document lengths, per-group winners, canonical token occurrences). Nothing here changes a
//! retrieval decision; the export is taken after acquisition and before menu selection.
//!
//! Output: gen-p1-diag-00b/raw/P1B_<POP>_<ARM>.json (per query) and P1B_<POP>_<ARM>_POS.csv
//! (one row per matched occurrence). Relevance judgments are not read by this binary.

use std::fs::{self, File};
use std::io::{BufReader, BufWriter, Write};
use std::path::{Path, PathBuf};

use anyhow::{ensure, Context, Result};
use gen_engine::{
    AcqV01Config, CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan,
    TelemetryOff, V3Config,
};
use serde::Deserialize;
use serde_json::{json, Value};

const ROOT: &str = r"C:\code land\clean-rust";
const OUT_DIR: &str = r"experiments\genesis-gen-04\gen-engine\gen-p1-diag-00b\raw";
const S01_CORPUS: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_corpus.json";
const S01_QUERIES: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_queries.json";
const R23_CORPUS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\selection_v02\G4V2_CORPUS_V01.json";
const R23_QUESTIONS: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02\questions_v02\QUESTION_SET_R23_FROZEN.json";

const TOP_K: usize = 24;
const BYTE_BUDGET: usize = 32_768;
const CANDIDATE_LIMIT: usize = 150;

#[derive(Deserialize)]
struct Corpus {
    docs: Vec<CDoc>,
}
#[derive(Deserialize)]
struct CDoc {
    title: String,
    text: String,
}
#[derive(Deserialize)]
struct QFile {
    #[serde(alias = "questions")]
    queries: Option<Vec<QRow>>,
    #[serde(default)]
    questions: Option<Vec<QRow>>,
}
#[derive(Deserialize, Clone)]
struct QRow {
    query_id: String,
    query_text: String,
}

fn load_passages(path: &Path) -> Result<(Vec<PassageRecord>, Vec<String>)> {
    let c: Corpus = serde_json::from_reader(BufReader::new(File::open(path).context("corpus")?))?;
    let mut titles = Vec::new();
    let passages = c
        .docs
        .iter()
        .enumerate()
        .map(|(i, d)| {
            titles.push(d.title.clone());
            PassageRecord {
                id: i as u64,
                title: d.title.clone(),
                text: d.text.clone(),
                attachment_bytes: 0,
                validity_from_ms: None,
                validity_to_ms: None,
                revision_group: None,
                is_stale_revision: false,
            }
        })
        .collect();
    Ok((passages, titles))
}

fn plan(query: &str, tokens: Option<usize>) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: TOP_K,
        budget: DeliveryBudget { items: TOP_K, bytes: BYTE_BUDGET, tokens },
    }
}

fn build(arm: &str, passages: &[PassageRecord]) -> Result<GenEngine> {
    Ok(match arm {
        "GEN-ACQ-v02" => GenEngine::build_acq(passages, true, AcqV01Config::gen_acq_v02()).map_err(anyhow::Error::msg)?,
        "V3-0" => GenEngine::build_v3(passages, true, V3Config::v3_0()).map_err(anyhow::Error::msg)?,
        "V3-A" => GenEngine::build_v3(passages, true, V3Config::v3_a()).map_err(anyhow::Error::msg)?,
        "V3-AB" => GenEngine::build_v3(passages, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?,
        other => anyhow::bail!("unknown arm {other}"),
    })
}

fn run_population(pop: &str, passages: &[PassageRecord], queries: &[QRow], tokens: Option<usize>, out_dir: &Path) -> Result<()> {
    for arm in ["GEN-ACQ-v02", "V3-0", "V3-A", "V3-AB"] {
        let engine = build(arm, passages)?;
        let is_v3 = arm.starts_with("V3");
        let mut ws = engine.workspace();
        let mut off = TelemetryOff;
        let mut rows_json = Vec::with_capacity(queries.len());
        let mut csv = BufWriter::new(File::create(out_dir.join(format!("P1B_{pop}_{arm}_POS.csv")))?);
        writeln!(csv, "query_id,ext_id,group,kind,field,seg,pos")?;
        let mut gcsv = BufWriter::new(File::create(out_dir.join(format!("P1B_{pop}_{arm}_GROUPS.csv")))?);
        writeln!(gcsv, "query_id,ext_id,group,kind,term_id,score")?;
        let mut dcsv = BufWriter::new(File::create(out_dir.join(format!("P1B_{pop}_{arm}_DOCS.csv")))?);
        writeln!(dcsv, "query_id,ext_id,token_count,text_bytes,attachment_bytes")?;
        for q in queries {
            let scored = match engine.acquire_score(plan(&q.query_text, tokens), &mut ws, &mut off) {
                Ok(s) => s,
                Err(reason) => {
                    rows_json.push(json!({"query_id": q.query_id, "refusal": reason}));
                    continue;
                }
            };
            let mut tiers = Vec::new();
            scored.candidate_tiers_into(&mut tiers);
            let mut touched = Vec::new();
            scored.touched_coverage_into(&mut touched);
            let counters = scored.acq_counters();
            let group_count = scored.group_count();
            let mut ledger = Vec::new();
            scored.touched_ledger_into(&mut ledger);
            let (mut docs, mut groups, mut pos) = (Vec::new(), Vec::new(), Vec::new());
            scored.touched_positional_into(&mut docs, &mut groups, &mut pos);
            for d in &docs {
                dcsv.write_all(format!("{},{},{},{},{}\n", q.query_id, d.ext_id, d.token_count, d.text_bytes, d.attachment_bytes).as_bytes())?;
            }
            for g in &groups {
                gcsv.write_all(format!("{},{},{},{},{},{}\n", q.query_id, g.ext_id, g.group, g.kind, g.term_id, g.score).as_bytes())?;
            }
            for p in &pos {
                csv.write_all(format!("{},{},{},{},{},{},{}\n", q.query_id, p.ext_id, p.group, p.kind, p.field, p.seg, p.pos).as_bytes())?;
            }
            let mut inv = Vec::new();
            let mut sel = Vec::new();
            let out = scored.select_menu(&mut off).pack(&[], &[], &mut off);
            let menu: Vec<u64> = out.menu_ids().to_vec();
            let delivered: Vec<u64> = out.packed_ids().to_vec();
            drop(out);
            if is_v3 {
                engine.v3_inventory_into(&ws, &mut inv);
                engine.v3_selected_into(&ws, &mut sel);
            }
            rows_json.push(json!({
                "query_id": q.query_id,
                "group_count": group_count,
                "candidate_tiers": tiers.iter().map(|&(id, cov, t)| json!([id, cov, t])).collect::<Vec<_>>(),
                "touched": touched.iter().map(|&(id, cov)| json!([id, cov])).collect::<Vec<_>>(),
                "ledger": ledger.iter().map(|r| json!([r.ext_id, r.cov_admit, r.cov_uniform, r.cov_visible, r.min_winner_df, r.matched_groups, r.tier, r.pool_key])).collect::<Vec<_>>(),
                "v3_inventory": if is_v3 { json!(inv) } else { Value::Null },
                "v3_selected": if is_v3 { json!(sel) } else { Value::Null },
                "menu": menu,
                "delivered": delivered,
                "acq_counters": format!("{:?}", counters),
            }));
        }
        csv.flush()?;
        gcsv.flush()?;
        dcsv.flush()?;
        let doc = json!({"schema": "genesis.p1b.observations/v1", "population": pop, "arm": arm,
                         "tokens_budget": tokens, "candidate_limit": CANDIDATE_LIMIT, "top_k": TOP_K,
                         "byte_budget": BYTE_BUDGET, "queries": rows_json});
        fs::write(out_dir.join(format!("P1B_{pop}_{arm}.json")), serde_json::to_vec(&doc)?)?;
        println!("{pop} {arm}: {} queries", queries.len());
    }
    Ok(())
}

fn main() -> Result<()> {
    let root = PathBuf::from(ROOT);
    let out_dir = root.join(OUT_DIR);
    fs::create_dir_all(&out_dir)?;

    // S01: exposed developmental population, 40 queries, replayed with its registered budgets (no token budget).
    let (s01_passages, _) = load_passages(&root.join(S01_CORPUS))?;
    ensure!(s01_passages.len() == 150, "S01 corpus must hold 150 documents");
    let s01q: serde_json::Value = serde_json::from_reader(BufReader::new(File::open(root.join(S01_QUERIES))?))?;
    let s01_queries: Vec<QRow> = serde_json::from_value(s01q["queries"].clone()).context("S01 queries")?;
    ensure!(s01_queries.len() == 40, "S01 must hold 40 queries");
    run_population("S01", &s01_passages, &s01_queries, None, &out_dir)?;

    // R23: exposed Gate 4 V02 population, 60 questions, with the R23 token budget (1,500).
    let (r23_passages, _) = load_passages(&root.join(R23_CORPUS))?;
    ensure!(r23_passages.len() == 200, "R23 corpus must hold 200 excerpts");
    let qf: QFile = serde_json::from_reader(BufReader::new(File::open(root.join(R23_QUESTIONS))?))?;
    let r23_queries: Vec<QRow> = qf.questions.or(qf.queries).context("R23 questions")?;
    ensure!(r23_queries.len() == 60, "R23 must hold 60 questions");
    run_population("R23", &r23_passages, &r23_queries, Some(1_500), &out_dir)?;
    println!("done");
    Ok(())
}
