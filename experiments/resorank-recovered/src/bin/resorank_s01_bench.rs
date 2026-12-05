//! resorank retrieval benchmark on the frozen NEON S01 instrument.
//!
//! This is a benchmark written for this recovery, not one shipped by the upstream branch
//! (the upstream branch has no resorank retrieval benchmark; see PROVENANCE.md). It reuses
//! the frozen S01 corpus, queries and qrels, and the same metric definitions as the GEN
//! flights (Recall@10 macro, nDCG@10 macro, `unrelated` relation tag, grade-0 counts),
//! with fixed top-24 delivery under the 32 KiB budget.
//!
//! Output (append-only): results/RESORANK_S01_BENCH_V01.json

use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs::{self, File};
use std::io::BufReader;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{ensure, Context, Result};
use resorank::resorank::{
    CorpusStatistics, DocumentMetadata, FieldId, FieldOccurrence, ProximityStrategy,
    ResoRankConfig, ResoRankScorer, TokenMetadata,
};
use serde::Deserialize;
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

const CORPUS: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_corpus.json";
const QUERIES: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_queries.json";
const QRELS: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_qrels_frozen.json";
const REF_V02: &str = r"experiments\genesis-gen-04\gen-engine\results\GEN_ACQ_V02_GATE_RESULTS_V01.json";
const LOCK: &str = r"results\RESORANK_S01_BENCH_LOCK_V01.json";
const OUT: &str = r"results\RESORANK_S01_BENCH_RESULTS_V01.json";
const TOP_K: usize = 24;
const TEN: usize = 10;
const BYTE_BUDGET: usize = 32_768;
const SWEEPS: usize = 11;
const MAX_SEGMENTS: u32 = 16;
const TITLE: FieldId = 0;
const BODY: FieldId = 1;

#[derive(Deserialize)]
struct CorpusFile {
    docs: Vec<Doc>,
}
#[derive(Deserialize)]
struct Doc {
    doc_id: String,
    title: String,
    text: String,
}
#[derive(Deserialize)]
struct QueryFile {
    queries: Vec<Query>,
}
#[derive(Deserialize)]
struct Query {
    query_id: String,
    primary_stratum: String,
    query_text: String,
}
#[derive(Deserialize)]
struct Qrels {
    judgments: Vec<Judgment>,
}
#[derive(Deserialize)]
struct Judgment {
    query_id: String,
    doc_id: String,
    grade: i32,
    relation_tag: String,
}

/// Tokenizer aligned with the frozen QPS tokenizer: lowercased alphanumeric runs with `_`.
/// Returns (token, position, segment) where segment advances on sentence punctuation.
fn tokenize(text: &str) -> Vec<(String, u32, u32)> {
    let mut out = Vec::new();
    let mut tok = String::new();
    let (mut pos, mut seg) = (0_u32, 0_u32);
    for ch in text.chars() {
        if ch.is_alphanumeric() || ch == '_' {
            tok.extend(ch.to_lowercase());
            continue;
        }
        if !tok.is_empty() {
            out.push((std::mem::take(&mut tok), pos, seg));
            pos += 1;
        }
        if matches!(ch, '.' | '!' | '?' | '\n' | '\r') {
            seg += 1;
        }
    }
    if !tok.is_empty() {
        out.push((tok, pos, seg));
    }
    out
}

fn unique_terms(text: &str) -> Vec<String> {
    let mut seen = HashSet::new();
    tokenize(text)
        .into_iter()
        .map(|(t, _, _)| t)
        .filter(|t| seen.insert(t.clone()))
        .collect()
}

struct Index {
    ids: Vec<String>,
    title_len: Vec<u32>,
    body_len: Vec<u32>,
    df: HashMap<String, usize>,
    terms: Vec<HashMap<String, (u32, u32, u32)>>, // term -> (title tf, body tf, segment mask)
}

fn build_index(docs: &[Doc]) -> Index {
    let mut terms = Vec::with_capacity(docs.len());
    let mut title_len = Vec::new();
    let mut body_len = Vec::new();
    let mut df: HashMap<String, usize> = HashMap::new();
    for d in docs {
        let tt = tokenize(&d.title);
        let bt = tokenize(&d.text);
        title_len.push(tt.len() as u32);
        body_len.push(bt.len() as u32);
        let mut m: HashMap<String, (u32, u32, u32)> = HashMap::new();
        for (t, _, s) in &tt {
            let e = m.entry(t.clone()).or_insert((0, 0, 0));
            e.0 += 1;
            e.2 |= 1 << (*s).min(MAX_SEGMENTS - 1);
        }
        for (t, _, s) in &bt {
            let e = m.entry(t.clone()).or_insert((0, 0, 0));
            e.1 += 1;
            e.2 |= 1 << (*s).min(MAX_SEGMENTS - 1);
        }
        for t in m.keys() {
            *df.entry(t.clone()).or_insert(0) += 1;
        }
        terms.push(m);
    }
    Index {
        ids: docs.iter().map(|d| d.doc_id.clone()).collect(),
        title_len,
        body_len,
        df,
        terms,
    }
}

fn scorer(idx: &Index, config: ResoRankConfig, strategy: ProximityStrategy) -> ResoRankScorer {
    let n = idx.ids.len();
    let avg = |v: &[u32]| v.iter().map(|&x| f64::from(x)).sum::<f64>() / n as f64;
    let (avg_t, avg_b) = (avg(&idx.title_len), avg(&idx.body_len));
    let mut field_avg = HashMap::new();
    field_avg.insert(TITLE, avg_t as f32);
    field_avg.insert(BODY, avg_b as f32);
    let stats = CorpusStatistics {
        total_documents: n,
        average_field_lengths: field_avg,
        average_document_length: (avg_t + avg_b) as f32,
    };
    let mut s = ResoRankScorer::new(config, stats, strategy);
    for (i, id) in idx.ids.iter().enumerate() {
        let mut meta = DocumentMetadata::new();
        meta.set_field_length(TITLE, idx.title_len[i]);
        meta.set_field_length(BODY, idx.body_len[i]);
        meta.total_token_count = idx.title_len[i] + idx.body_len[i];
        let mut tokens = HashMap::new();
        for (t, &(ttf, btf, mask)) in &idx.terms[i] {
            let mut tm = TokenMetadata::new(idx.df[t]);
            if ttf > 0 {
                tm.field_occurrences.insert(TITLE, FieldOccurrence { tf: ttf, field_length: idx.title_len[i] });
            }
            if btf > 0 {
                tm.field_occurrences.insert(BODY, FieldOccurrence { tf: btf, field_length: idx.body_len[i] });
            }
            tm.set_segment_mask(mask);
            tokens.insert(t.clone(), tm);
        }
        s.index_document(id, meta, tokens, false);
    }
    s
}

#[derive(Clone)]
struct Arm {
    name: &'static str,
    config: ResoRankConfig,
    strategy: ProximityStrategy,
}

fn arms() -> Vec<Arm> {
    let d = ResoRankConfig::default;
    let mut no_prox = d();
    no_prox.proximity_alpha = 0.0;
    let mut no_phrase = d();
    no_phrase.enable_phrase_boost = false;
    vec![
        Arm { name: "resorank production (default, IdfWeighted)", config: ResoRankConfig::production(), strategy: ProximityStrategy::IdfWeighted },
        Arm { name: "resorank latency preset", config: ResoRankConfig::latency(), strategy: ProximityStrategy::IdfWeighted },
        Arm { name: "resorank BMX entropy-only preset", config: ResoRankConfig::bmx_entropy_only(), strategy: ProximityStrategy::IdfWeighted },
        Arm { name: "resorank BMX full preset", config: ResoRankConfig::bmx(), strategy: ProximityStrategy::IdfWeighted },
        Arm { name: "ablation: proximity_alpha = 0", config: no_prox, strategy: ProximityStrategy::IdfWeighted },
        Arm { name: "ablation: phrase boost off", config: no_phrase, strategy: ProximityStrategy::IdfWeighted },
        Arm { name: "ablation: proximity Global", config: d(), strategy: ProximityStrategy::Global },
        Arm { name: "ablation: proximity PerTerm", config: d(), strategy: ProximityStrategy::PerTerm },
        Arm { name: "ablation: proximity Pairwise", config: d(), strategy: ProximityStrategy::Pairwise },
    ]
}

fn ndcg(ranked: &[usize], grades: &[i32]) -> f64 {
    let dcg: f64 = ranked
        .iter()
        .take(TEN)
        .enumerate()
        .map(|(r, &d)| (2_f64.powi(grades[d].max(0)) - 1.0) / ((r + 2) as f64).log2())
        .sum();
    let mut g: Vec<i32> = grades.iter().copied().filter(|&x| x > 0).collect();
    g.sort_unstable_by(|a, b| b.cmp(a));
    let idcg: f64 = g.iter().take(TEN).enumerate().map(|(r, &x)| (2_f64.powi(x) - 1.0) / ((r + 2) as f64).log2()).sum();
    if idcg == 0.0 { 0.0 } else { dcg / idcg }
}

fn percentile(v: &[f64], q: f64) -> f64 {
    if v.is_empty() {
        return 0.0;
    }
    v[((v.len() - 1) as f64 * q).round() as usize]
}

fn sha(p: &Path) -> Result<String> {
    Ok(format!("{:x}", Sha256::digest(fs::read(p)?)))
}

struct Ctx {
    docs: Vec<Doc>,
    queries: Vec<Query>,
    grades: HashMap<String, Vec<i32>>,
    unrelated: HashMap<String, Vec<bool>>,
}

fn run_arm(ctx: &Ctx, idx: &Index, arm: &Arm) -> Result<Value> {
    let build = Instant::now();
    let mut s = scorer(idx, arm.config.clone(), arm.strategy);
    let build_ms = build.elapsed().as_secs_f64() * 1000.0;
    let id_of: HashMap<&str, usize> = idx.ids.iter().enumerate().map(|(i, s)| (s.as_str(), i)).collect();
    let n_docs = idx.ids.len();
    let (mut recall_sum, mut ndcg_sum) = (0.0, 0.0);
    let (mut slots, mut grade0, mut unrelated, mut rel_ret, mut rel_deliv, mut deliv) = (0usize, 0usize, 0usize, 0usize, 0usize, 0usize);
    let (mut collisions, mut underfilled, mut empty) = (0usize, 0usize, 0usize);
    let mut tie_order_queries = 0usize;
    let mut per_query = Vec::new();
    let mut byq: Vec<Vec<usize>> = Vec::new();
    let mut per_stratum: BTreeMap<String, (usize, f64, f64)> = BTreeMap::new();
    for q in &ctx.queries {
        let terms = unique_terms(&q.query_text);
        let res = s.search(&terms, TOP_K);
        // Determinism probe: a second call in the same process; tie order may differ.
        let again: Vec<String> = s.search(&terms, TOP_K).into_iter().map(|r| r.doc_id).collect();
        let first: Vec<String> = res.iter().map(|r| r.doc_id.clone()).collect();
        if first != again {
            tie_order_queries += 1;
        }
        let ranked: Vec<usize> = first.iter().filter_map(|id| id_of.get(id.as_str()).copied()).collect();
        let g = &ctx.grades[&q.query_id];
        let un = &ctx.unrelated[&q.query_id];
        let rel_total = g.iter().filter(|&&x| x > 0).count().max(1);
        let top10: Vec<usize> = ranked.iter().take(TEN).copied().collect();
        let r10 = top10.iter().filter(|&&d| g[d] > 0).count();
        let recall = r10 as f64 / rel_total as f64;
        let nd = ndcg(&ranked, g);
        recall_sum += recall;
        ndcg_sum += nd;
        slots += top10.len();
        grade0 += top10.iter().filter(|&&d| g[d] == 0).count();
        unrelated += top10.iter().filter(|&&d| un[d]).count();
        rel_ret += r10;
        underfilled += usize::from(top10.len() < TEN);
        empty += usize::from(top10.is_empty());
        if matches!(q.primary_stratum.as_str(), "identifier_cross_notation" | "high_overlap_distractor")
            && top10.first().is_some_and(|&d| g[d] == 0)
        {
            collisions += 1;
        }
        // Fixed delivery: top-24 under the 32 KiB byte budget (same rule as the GEN flights).
        let mut delivered = Vec::new();
        let mut bytes = 0;
        for &d in ranked.iter().take(TOP_K) {
            let len = ctx.docs[d].text.len();
            if bytes + len <= BYTE_BUDGET {
                delivered.push(d);
                bytes += len;
            }
        }
        deliv += delivered.len();
        rel_deliv += delivered.iter().filter(|&&d| g[d] > 0).count();
        let st = per_stratum.entry(q.primary_stratum.clone()).or_insert((0, 0.0, 0.0));
        st.0 += 1;
        st.1 += recall;
        st.2 += nd;
        per_query.push(json!({
            "query_id": q.query_id, "stratum": q.primary_stratum, "terms": terms.len(),
            "returned": ranked.len(), "top10": top10.iter().map(|&d| idx.ids[d].clone()).collect::<Vec<_>>(),
            "recall_at_10": recall, "ndcg_at_10": nd, "delivered": delivered.len(), "delivered_bytes": bytes,
            "relevant_delivered": delivered.iter().filter(|&&d| g[d] > 0).count(),
        }));
        byq.push(ranked);
    }
    // Latency: 11 timed sweeps over the 40 queries after a warm-up sweep.
    let term_sets: Vec<Vec<String>> = ctx.queries.iter().map(|q| unique_terms(&q.query_text)).collect();
    for t in &term_sets {
        s.search(t, TOP_K);
    }
    let mut p95s = Vec::new();
    let mut p50s = Vec::new();
    for _ in 0..SWEEPS {
        let mut lat = Vec::with_capacity(term_sets.len());
        for t in &term_sets {
            let st = Instant::now();
            std::hint::black_box(s.search(t, TOP_K));
            lat.push(st.elapsed().as_secs_f64() * 1e6);
        }
        lat.sort_by(f64::total_cmp);
        p50s.push(percentile(&lat, 0.5));
        p95s.push(percentile(&lat, 0.95));
    }
    let raw_p95 = p95s.clone();
    p95s.sort_by(f64::total_cmp);
    p50s.sort_by(f64::total_cmp);
    let nq = ctx.queries.len() as f64;
    let strata: BTreeMap<String, Value> = per_stratum
        .into_iter()
        .map(|(k, (n, r, d))| (k, json!({"n": n, "recall_at_10": r / n as f64, "ndcg_at_10": d / n as f64})))
        .collect();
    Ok(json!({
        "arm": arm.name,
        "documents": n_docs,
        "index_build_ms": build_ms,
        "recall_at_10_macro": recall_sum / nq,
        "ndcg_at_10_macro": ndcg_sum / nq,
        "returned_top10_slots": slots,
        "relevant_top10_entries": rel_ret,
        "relevant_precision_at_10": rel_ret as f64 / slots.max(1) as f64,
        "grade0_in_top10": grade0,
        "unrelated_tag_in_top10": unrelated,
        "unrelated_tag_proportion": unrelated as f64 / slots.max(1) as f64,
        "identifier_collisions_rank1_grade0": collisions,
        "underfilled_top10_queries": underfilled,
        "empty_queries": empty,
        "fixed_delivery": {
            "items": deliv,
            "relevant_delivered": rel_deliv,
            "delivered_precision_micro": rel_deliv as f64 / deliv.max(1) as f64,
            "budget_bytes": BYTE_BUDGET,
            "top_k": TOP_K,
        },
        "determinism": {"queries_with_tie_order_change_on_repeat": tie_order_queries, "of": ctx.queries.len()},
        "latency": {
            "sweeps": SWEEPS,
            "median_sweep_p50_us": p50s[SWEEPS / 2],
            "median_sweep_p95_us": p95s[SWEEPS / 2],
            "per_sweep_p95_us_in_execution_order": raw_p95,
        },
        "per_stratum": strata,
        "per_query": per_query,
    }))
}

fn main() -> Result<()> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .ancestors()
        .nth(2)
        .context("repository root")?
        .to_path_buf();
    let lock_path = Path::new(env!("CARGO_MANIFEST_DIR")).join(LOCK);
    let lock_sha = sha(&lock_path).context("lock must exist before measurement")?;
    let out_path = Path::new(env!("CARGO_MANIFEST_DIR")).join(OUT);
    ensure!(!out_path.exists(), "append-only: results already exist");
    let corpus: CorpusFile = serde_json::from_reader(BufReader::new(File::open(root.join(CORPUS))?))?;
    let queries: QueryFile = serde_json::from_reader(BufReader::new(File::open(root.join(QUERIES))?))?;
    let qrels: Qrels = serde_json::from_reader(BufReader::new(File::open(root.join(QRELS))?))?;
    ensure!(corpus.docs.len() == 150 && queries.queries.len() == 40 && qrels.judgments.len() == 6000);
    let idx_of: HashMap<&str, usize> = corpus.docs.iter().enumerate().map(|(i, d)| (d.doc_id.as_str(), i)).collect();
    let mut grades: HashMap<String, Vec<i32>> = HashMap::new();
    let mut unrelated: HashMap<String, Vec<bool>> = HashMap::new();
    for j in &qrels.judgments {
        let d = idx_of[j.doc_id.as_str()];
        grades.entry(j.query_id.clone()).or_insert_with(|| vec![0; corpus.docs.len()])[d] = j.grade;
        unrelated.entry(j.query_id.clone()).or_insert_with(|| vec![false; corpus.docs.len()])[d] = j.relation_tag == "unrelated";
    }
    let ctx = Ctx { docs: corpus.docs, queries: queries.queries, grades, unrelated };
    let idx = build_index(&ctx.docs);

    let mut results = Vec::new();
    for arm in arms() {
        // A panic inside upstream resorank is recorded as an arm outcome, not a harness abort.
        let r = match std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| run_arm(&ctx, &idx, &arm))) {
            Ok(Ok(v)) => v,
            Ok(Err(e)) => json!({"arm": arm.name, "status": "ERROR", "message": format!("{e:#}")}),
            Err(p) => {
                let msg = p.downcast_ref::<String>().cloned().or_else(|| p.downcast_ref::<&str>().map(|s| s.to_string())).unwrap_or_default();
                json!({"arm": arm.name, "status": "PANIC_IN_UPSTREAM_RESORANK", "message": msg})
            }
        };
        if r.get("status").is_some() {
            eprintln!("{:<46} {}: {}", arm.name, r["status"], r["message"]);
            results.push(r);
            continue;
        }
        eprintln!(
            "{:<46} R@10 {:.3}  nDCG@10 {:.3}  unrel {:>3}  deliv_rel {:>3}  p95 {:.1}us  tie-changes {}",
            arm.name,
            r["recall_at_10_macro"].as_f64().unwrap_or(0.0),
            r["ndcg_at_10_macro"].as_f64().unwrap_or(0.0),
            r["unrelated_tag_in_top10"],
            r["fixed_delivery"]["relevant_delivered"],
            r["latency"]["median_sweep_p95_us"].as_f64().unwrap_or(0.0),
            r["determinism"]["queries_with_tie_order_change_on_repeat"],
        );
        results.push(r);
    }
    // Recorded references from the GEN flights (read, not retyped).
    let v02: Value = serde_json::from_slice(&fs::read(root.join(REF_V02))?)?;
    let refs: Vec<Value> = v02["gate2_s01_systems"]
        .as_array()
        .context("v02 systems")?
        .iter()
        .filter(|s| matches!(s["arm"].as_str(), Some("SQLite FTS5") | Some("GEN (frozen)") | Some("GEN-ACQ-v02")))
        .map(|s| json!({"arm": s["arm"], "recall_at_10_macro": s["recall_at_10_macro"], "ndcg_at_10_macro": s["ndcg_at_10_macro"], "unrelated_tag_in_top10": s["unrelated_tag_in_top10"], "returned_top10_slots": s["returned_top10_slots"], "source": "GEN_ACQ_V02_GATE_RESULTS_V01.json (recorded)"}))
        .collect();
    let out = json!({
        "schema": "resorank.s01_bench/v1",
        "lock_sha256": lock_sha,
        "instrument": "NEON S01 frozen corpus (150 docs), queries (40), qrels (6,000); previously exposed developmental material",
        "delivery": "fixed top-24, 32 KiB byte budget (no token budget on S01)",
        "field_weights": {"title": 2.0, "body": 1.0},
        "segments": "sentence-punctuation segments folded into 16 mask bits",
        "query_terms": "unique lowercased tokens of the query text",
        "arms": results,
        "recorded_gen_references": refs,
    });
    fs::write(&out_path, serde_json::to_vec_pretty(&out)?)?;
    println!("wrote {}", out_path.display());
    Ok(())
}
