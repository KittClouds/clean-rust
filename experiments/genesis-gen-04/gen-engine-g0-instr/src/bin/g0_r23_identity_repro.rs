//! Gate 4 V02 scored execution runner (protocol R2.3, owner authorization 2026-11-30).
//!
//! Runs the nine frozen profiles over the frozen 200-excerpt corpus and the 60 frozen questions and
//! writes per-query rankings, delivery sets, candidate-stage observations and timing. It does not
//! score. Metrics, paired contrasts and bootstrap intervals are computed by GATE4_V02_SCORE_R23.py
//! from this output, so the scoring rules are fixed before any scored output is read.
//!
//! No engine code is changed. Profiles are constructed exactly as the registered flight code
//! constructs them: FrozenProfile::Gen, AcqV01Config::gen_acq_v02(), V3Config::{v3_0, v3_a, v3_ab,
//! v3_abc_rn}, and V3Config::entropy_arm("E3b ADD-MEAN", AddMean { mu }) with the frozen mu from
//! results/GEN_V3_ENTROPY_MU_V01.json. The canonical QPS and SQLite FTS5 references use the same
//! code paths as the registered S01 bench.
//!
//! Budgets (R2.3 section 7): 24 items, 32,768 bytes, 1,500 tokens (passage_tokens_count). Engine
//! arms use their own physical packers under these numbers; FTS5 and QPS use the same ranked-prefix
//! packer, which applies the byte and token budgets in rank order.

use std::fs::{self, File};
use std::hint::black_box;
use std::io::BufReader;
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{ensure, Context, Result};
use gen_engine::entropy_math::EntropyArm;
use gen_engine::pack_eval::passage_tokens_count;
use gen_engine::{
    AcqV01Config, CandidatePoolPolicy, DeliveryBudget, FrozenProfile, GenEngine, PassageRecord,
    QueryPlan, TelemetryOff, V3Config,
};
use phoenix_lexical_qps::{DocumentInput, FieldConfig, QpsBuilder, QpsConfig, SearchScratch};
use rusqlite::{params, Connection};
use serde::Deserialize;
use serde_json::{json, Value};

const ROOT_REL: &str = r"experiments\genesis-gen-04\gen-engine\gate4-v02";
const CORPUS_REL: &str = r"selection_v02\G4V2_CORPUS_V01.json";
const QUESTIONS_REL: &str = r"questions_v02\QUESTION_SET_R23_FROZEN.json";
const QRELS_REL: &str = r"judgments_v02\FINAL_QRELS_R23.json";
const UNRESOLVED_REL: &str = r"judgments_v02\FINAL_UNRESOLVED_R23.json";
const MU_REL: &str = r"experiments\genesis-gen-04\gen-engine\results\GEN_V3_ENTROPY_MU_V01.json";
const OUT_REL: &str = r"gate4-v02\results\G0_INSTR_R23_IDENTITY_REPRO_V01.json";

const CANDIDATE_LIMIT: usize = 150;
const TOP_K: usize = 24;
const BYTE_BUDGET: usize = 32_768;
const TOKEN_BUDGET: usize = 1_500;
const WARM_SWEEPS: usize = 1;
const TIMED_SWEEPS: usize = 3;

#[derive(Deserialize)]
struct CorpusFile {
    docs: Vec<CorpusDoc>,
}
#[derive(Deserialize, Clone)]
struct CorpusDoc {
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
}
#[derive(Deserialize)]
struct QrelsFile {
    qrels: Vec<QrelRow>,
}
#[derive(Deserialize)]
struct QrelRow {
    query_id: String,
    doc_id: String,
    grade: i64,
}

#[derive(Clone, Copy, Debug)]
enum Profile {
    Fts5,
    Qps,
    Gen,
    GenAcqV02,
    V30,
    VA,
    VAB,
    E3b,
    VAbcRn,
}

const PROFILES: [(Profile, &str); 9] = [
    (Profile::Fts5, "SQLite FTS5"),
    (Profile::Qps, "Canonical Phoenix QPS V2.01"),
    (Profile::Gen, "GEN"),
    (Profile::GenAcqV02, "GEN-ACQ v02"),
    (Profile::V30, "V3-0"),
    (Profile::VA, "V3-A"),
    (Profile::VAB, "V3-AB"),
    (Profile::E3b, "E3b ADD-MEAN"),
    (Profile::VAbcRn, "V3-ABC-RN"),
];

struct Corpus {
    docs: Vec<CorpusDoc>,
    passages: Vec<PassageRecord>,
}

/// Ranked-prefix packer for the reference profiles, in rank order: an item is delivered if it fits
/// the remaining item, byte and token budgets; otherwise it is skipped.
fn pack_ranked(ranked: &[usize], passages: &[PassageRecord]) -> Vec<usize> {
    let (mut items, mut bytes, mut tokens) = (0usize, 0usize, 0usize);
    let mut out = Vec::new();
    for &d in ranked {
        if items >= TOP_K {
            break;
        }
        let p = &passages[d];
        let b = p.title.len() + p.text.len();
        let t = passage_tokens_count(p);
        if bytes + b <= BYTE_BUDGET && tokens + t <= TOKEN_BUDGET {
            items += 1;
            bytes += b;
            tokens += t;
            out.push(d);
        }
    }
    out
}

fn fts_or_query(query: &str) -> String {
    let mut tokens = Vec::new();
    let mut cur = String::new();
    for ch in query.chars() {
        if ch.is_alphanumeric() || ch == '_' {
            cur.extend(ch.to_lowercase());
        } else if !cur.is_empty() {
            tokens.push(std::mem::take(&mut cur));
        }
    }
    if !cur.is_empty() {
        tokens.push(cur);
    }
    tokens.dedup();
    tokens
        .into_iter()
        .map(|t| format!("\"{t}\"*"))
        .collect::<Vec<_>>()
        .join(" OR ")
}

fn build_fts(docs: &[CorpusDoc]) -> Result<Connection> {
    let c = Connection::open_in_memory()?;
    c.execute_batch("CREATE VIRTUAL TABLE docs USING fts5(doc_id UNINDEXED, title, body, tokenize='unicode61');")?;
    let tx = c.unchecked_transaction()?;
    {
        let mut ins = tx.prepare("INSERT INTO docs(doc_id,title,body) VALUES (?1,?2,?3)")?;
        for (i, d) in docs.iter().enumerate() {
            ins.execute(params![i as i64, d.title, d.text])?;
        }
    }
    tx.commit()?;
    c.execute_batch("INSERT INTO docs(docs) VALUES('optimize');")?;
    Ok(c)
}

/// Output of one profile over all queries, with the observations the atlas needs.
#[derive(Default)]
struct ProfileOut {
    per_query: Vec<Value>,
    identity_mismatches: usize,
    latency_median_p95_us: f64,
    latency_pooled_p95_us: f64,
}

fn percentile(sorted: &[f64], q: f64) -> f64 {
    if sorted.is_empty() {
        return f64::NAN;
    }
    let idx = ((sorted.len() as f64 - 1.0) * q).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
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

/// One engine pass over all queries. Returns per-query observations (menu, delivered, candidate
/// tiers, touched and admitted sets, V3 inventory and selection where applicable).
fn engine_pass(engine: &GenEngine, qs: &[QuestionRow], is_v3: bool) -> Result<Vec<Value>> {
    let mut ws = engine.workspace();
    let mut off = TelemetryOff;
    let mut out = Vec::with_capacity(qs.len());
    let (mut tiers, mut touched) = (Vec::new(), Vec::new());
    let (mut inv, mut sel) = (Vec::new(), Vec::new());
    for q in qs {
        let scored = match engine.acquire_score(plan(&q.query_text), &mut ws, &mut off) {
            Ok(s) => s,
            Err(reason) => {
                // Native capacity refusal (MAX_QUERY_GROUPS = 32). Preserved, not worked around.
                out.push(json!({
                    "query_id": q.query_id,
                    "refusal": reason,
                    "menu": Vec::<usize>::new(),
                    "delivered": Vec::<usize>::new(),
                    "candidate_tiers": Vec::<Value>::new(),
                    "touched": Vec::<usize>::new(),
                    "v3_inventory": Value::Null,
                    "v3_selected": Value::Null,
                }));
                continue;
            }
        };
        scored.candidate_tiers_into(&mut tiers);
        scored.touched_coverage_into(&mut touched);
        let selected = scored.select_menu(&mut off);
        let delivered_out = selected.pack(&[], &[], &mut off);
        let menu: Vec<usize> = delivered_out.menu_ids().iter().map(|&x| x as usize).collect();
        let delivered: Vec<usize> = delivered_out.packed_ids().iter().map(|&x| x as usize).collect();
        drop(delivered_out);
        if is_v3 {
            engine.v3_inventory_into(&ws, &mut inv);
            engine.v3_selected_into(&ws, &mut sel);
        }
        out.push(json!({
            "query_id": q.query_id,
            "menu": menu,
            "delivered": delivered,
            "candidate_tiers": tiers.iter().map(|&(id, _, t)| json!([id, t])).collect::<Vec<_>>(),
            "touched": touched.iter().map(|&(id, _)| id).collect::<Vec<_>>(),
            "v3_inventory": if is_v3 { json!(inv) } else { Value::Null },
            "v3_selected": if is_v3 { json!(sel) } else { Value::Null },
        }));
    }
    Ok(out)
}

fn engine_timing(engine: &GenEngine, qs: &[QuestionRow]) -> Result<(f64, f64)> {
    let mut ws = engine.workspace();
    let mut off = TelemetryOff;
    for _ in 0..WARM_SWEEPS {
        for q in qs {
            let _ = engine.run(plan(&q.query_text), &mut ws, &[], &[], &mut off);
        }
    }
    let mut sweep_p95 = Vec::new();
    let mut pooled = Vec::new();
    for _ in 0..TIMED_SWEEPS {
        let mut lat = Vec::with_capacity(qs.len());
        for q in qs {
            let start = Instant::now();
            let out = engine.run(plan(&q.query_text), &mut ws, &[], &[], &mut off);
            if let Ok(o) = &out {
                black_box(o.packed_ids().len());
            }
            lat.push(start.elapsed().as_secs_f64() * 1e6);
        }
        lat.sort_by(f64::total_cmp);
        sweep_p95.push(percentile(&lat, 0.95));
        pooled.extend(lat);
    }
    sweep_p95.sort_by(f64::total_cmp);
    pooled.sort_by(f64::total_cmp);
    Ok((sweep_p95[sweep_p95.len() / 2], percentile(&pooled, 0.95)))
}

fn run_engine_profile(corpus: &Corpus, qs: &[QuestionRow], profile: Profile, mu: f64) -> Result<ProfileOut> {
    let p = &corpus.passages;
    let (engine, is_v3) = match profile {
        Profile::Gen => (GenEngine::build(p, true, FrozenProfile::Gen), false),
        Profile::GenAcqV02 => (
            GenEngine::build_acq(p, true, AcqV01Config::gen_acq_v02()).map_err(anyhow::Error::msg)?,
            false,
        ),
        Profile::V30 => (GenEngine::build_v3(p, true, V3Config::v3_0()).map_err(anyhow::Error::msg)?, true),
        Profile::VA => (GenEngine::build_v3(p, true, V3Config::v3_a()).map_err(anyhow::Error::msg)?, true),
        Profile::VAB => (GenEngine::build_v3(p, true, V3Config::v3_ab()).map_err(anyhow::Error::msg)?, true),
        Profile::VAbcRn => (GenEngine::build_v3(p, true, V3Config::v3_abc_rn()).map_err(anyhow::Error::msg)?, true),
        Profile::E3b => (
            GenEngine::build_v3(
                p,
                true,
                V3Config::entropy_arm("E3b ADD-MEAN", EntropyArm::AddMean { mu: mu as f32 }),
            )
            .map_err(anyhow::Error::msg)?,
            true,
        ),
        _ => unreachable!("reference profiles are not engine profiles"),
    };
    let first = engine_pass(&engine, qs, is_v3)?;
    let second = engine_pass(&engine, qs, is_v3)?;
    let mut mismatches = 0;
    for (a, b) in first.iter().zip(second.iter()) {
        if a["menu"] != b["menu"] || a["delivered"] != b["delivered"] || a["refusal"] != b["refusal"] {
            mismatches += 1;
        }
    }
    let (median_p95, pooled_p95) = engine_timing(&engine, qs)?;
    Ok(ProfileOut {
        per_query: first,
        identity_mismatches: mismatches,
        latency_median_p95_us: median_p95,
        latency_pooled_p95_us: pooled_p95,
    })
}

fn run_fts_profile(corpus: &Corpus, qs: &[QuestionRow]) -> Result<ProfileOut> {
    let fts = build_fts(&corpus.docs)?;
    let mut stmt = fts.prepare("SELECT CAST(doc_id AS INTEGER) FROM docs WHERE docs MATCH ?1 ORDER BY bm25(docs, 2.0, 1.0), CAST(doc_id AS INTEGER) LIMIT ?2")?;
    let mut per_query = Vec::new();
    let mut lat = Vec::new();
    for q in qs {
        let fq = fts_or_query(&q.query_text);
        let start = Instant::now();
        let mut hits = Vec::new();
        if !fq.is_empty() {
            for h in stmt.query_map(params![fq, CANDIDATE_LIMIT as i64], |r| r.get::<_, usize>(0))? {
                hits.push(h?);
            }
        }
        let delivered = pack_ranked(&hits, &corpus.passages);
        lat.push(start.elapsed().as_secs_f64() * 1e6);
        per_query.push(json!({"query_id": q.query_id, "menu": hits, "delivered": delivered,
                              "candidate_tiers": Value::Null, "touched": Value::Null,
                              "v3_inventory": Value::Null, "v3_selected": Value::Null}));
    }
    lat.sort_by(f64::total_cmp);
    Ok(ProfileOut { per_query, identity_mismatches: 0, latency_median_p95_us: percentile(&lat, 0.95), latency_pooled_p95_us: percentile(&lat, 0.95) })
}

fn run_qps_profile(corpus: &Corpus, qs: &[QuestionRow]) -> Result<ProfileOut> {
    let mut qcfg = QpsConfig::default();
    qcfg.maximum_query_groups = 128;
    qcfg.maximum_candidate_pool = 256;
    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let mut b = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), qcfg)?;
    for (i, d) in corpus.docs.iter().enumerate() {
        b.insert(DocumentInput { external_id: i as u64, fields: &[d.title.as_str(), d.text.as_str()] })?;
    }
    let qps = b.build()?;
    let mut scratch = SearchScratch::with_document_capacity(corpus.docs.len(), 128);
    let mut hits = Vec::with_capacity(CANDIDATE_LIMIT);
    let mut per_query = Vec::new();
    let mut lat = Vec::new();
    for q in qs {
        let start = Instant::now();
        qps.search_into(&q.query_text, CANDIDATE_LIMIT, &mut scratch, &mut hits)?;
        let ranked: Vec<usize> = hits.iter().map(|h| h.external_id as usize).collect();
        let delivered = pack_ranked(&ranked, &corpus.passages);
        lat.push(start.elapsed().as_secs_f64() * 1e6);
        per_query.push(json!({"query_id": q.query_id, "menu": ranked, "delivered": delivered,
                              "candidate_tiers": Value::Null, "touched": Value::Null,
                              "v3_inventory": Value::Null, "v3_selected": Value::Null}));
    }
    lat.sort_by(f64::total_cmp);
    Ok(ProfileOut { per_query, identity_mismatches: 0, latency_median_p95_us: percentile(&lat, 0.95), latency_pooled_p95_us: percentile(&lat, 0.95) })
}

fn main() -> Result<()> {
    let root = PathBuf::from(r"C:\code land\clean-rust");
    let base = root.join(ROOT_REL);
    let corpus_file: CorpusFile = serde_json::from_reader(BufReader::new(File::open(base.join(CORPUS_REL)).context("corpus")?))?;
    ensure!(corpus_file.docs.len() == 200, "corpus must hold 200 excerpts");
    let questions: QuestionFile = serde_json::from_reader(BufReader::new(File::open(base.join(QUESTIONS_REL))?))?;
    ensure!(questions.questions.len() == 60, "question set must hold 60 questions");
    let qrels: QrelsFile = serde_json::from_reader(BufReader::new(File::open(base.join(QRELS_REL))?))?;
    let unresolved: Value = serde_json::from_reader(BufReader::new(File::open(base.join(UNRESOLVED_REL))?))?;
    let mu_file: Value = serde_json::from_reader(BufReader::new(File::open(root.join(MU_REL))?))?;
    let mu = mu_file["mu"].as_f64().context("mu")?;
    ensure!(mu_file["mu_f32"].as_f64().context("mu_f32")? as f32 == mu as f32, "mu_f32 mismatch");
    ensure!(mu == 0.25945169846921545, "mu must be the frozen full-precision value");

    let passages: Vec<PassageRecord> = corpus_file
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
    let corpus = Corpus { docs: corpus_file.docs.clone(), passages };
    let qs: Vec<QuestionRow> = questions.questions.into_iter().collect();

    let mut profiles = serde_json::Map::new();
    for (profile, name) in PROFILES {
        let out = match profile {
            Profile::Fts5 => run_fts_profile(&corpus, &qs)?,
            Profile::Qps => run_qps_profile(&corpus, &qs)?,
            other => run_engine_profile(&corpus, &qs, other, mu)?,
        };
        println!(
            "{name}: queries={} identity_mismatches={} median_p95_us={:.1}",
            out.per_query.len(),
            out.identity_mismatches,
            out.latency_median_p95_us
        );
        profiles.insert(
            name.to_string(),
            json!({
                "identity_mismatches": out.identity_mismatches,
                "latency": {
                    "timed_sweeps": TIMED_SWEEPS,
                    "median_sweep_p95_us": out.latency_median_p95_us,
                    "pooled_p95_us": out.latency_pooled_p95_us,
                    "host": "single host, not a portable benchmark"
                },
                "per_query": out.per_query,
            }),
        );
    }

    let doc_ids: Vec<String> = corpus.docs.iter().map(|d| d.doc_id.clone()).collect();
    let grades: Vec<Value> = qrels.qrels.iter().map(|r| json!([r.query_id, r.doc_id, r.grade])).collect();
    let result = json!({
        "schema": "genesis.gate4_v02.raw_run/v1",
        "protocol": "R2.3",
        "authorization": "OWNER:GO scored execution, Gate 4 V02, under protocol 33400192... and freeze receipt 219b9236...",
        "budgets": {"items": TOP_K, "bytes": BYTE_BUDGET, "tokens": TOKEN_BUDGET, "candidate_limit": CANDIDATE_LIMIT},
        "mu": mu,
        "doc_index_to_doc_id": doc_ids,
        "qrels_grades": grades,
        "unresolved_pairs": unresolved["unresolved"],
        "profiles": Value::Object(profiles),
    });
    let out_path = root.join(r"experiments\genesis-gen-04\gen-engine").join(OUT_REL);
    ensure!(!out_path.exists(), "refusing to overwrite {}", out_path.display());
    fs::create_dir_all(out_path.parent().unwrap())?;
    fs::write(&out_path, serde_json::to_vec_pretty(&result)?)?;
    println!("wrote {}", out_path.display());
    Ok(())
}
