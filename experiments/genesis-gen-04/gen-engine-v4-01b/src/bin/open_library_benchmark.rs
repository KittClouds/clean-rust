use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs::{self, File};
use std::io::BufReader;
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{ensure, Context, Result};
use gen_engine::{
    CandidatePoolPolicy, DeliveryBudget, FrozenProfile, GenEngine, PassageRecord, QueryPlan,
    TelemetryOff,
};
use phoenix_lexical_qps::{DocumentInput, FieldConfig, QpsBuilder, QpsConfig, SearchScratch};
use rusqlite::{params, Connection};
use serde::{Deserialize, Serialize};

const CORPUS_REL: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_corpus.json";
const QUERIES_REL: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_queries.json";
const QRELS_REL: &str = r"experiments\neon-standalone\instrument\s01_exhaustive_qrels_frozen.json";
const OUTPUT_REL: &str =
    r"experiments\genesis-gen-04\gen-engine\results\ARMORFORGE_OPEN_LIBRARY_BENCH_V01.json";
const TOP_K: usize = 24;
const BYTE_BUDGET: usize = 32_768;

#[derive(Deserialize)]
struct CorpusFile {
    docs: Vec<CorpusDoc>,
}

#[derive(Clone, Deserialize)]
struct CorpusDoc {
    doc_id: String,
    title: String,
    text: String,
}

#[derive(Deserialize)]
struct QueryFile {
    queries: Vec<QueryRow>,
}

#[derive(Deserialize)]
struct QueryRow {
    query_id: String,
    primary_stratum: String,
    query_text: String,
}

#[derive(Deserialize)]
struct QrelsFile {
    judgments: Vec<Judgment>,
    complementary_requirements: BTreeMap<String, ComplementaryRequirement>,
}

#[derive(Deserialize)]
struct Judgment {
    query_id: String,
    doc_id: String,
    grade: i32,
}

#[derive(Deserialize)]
struct ComplementaryRequirement {
    required_components: Vec<Vec<String>>,
}

#[derive(Serialize)]
struct QueryResult {
    query_id: String,
    stratum: String,
    top10_doc_ids: Vec<String>,
    delivered_doc_ids: Vec<String>,
    candidate_count: usize,
    menu_count: usize,
    delivered_items: usize,
    delivered_bytes: usize,
    hit_at_10: bool,
    relevant_recall_at_10: f64,
    ndcg_at_10: f64,
    complete_components_delivered: Option<bool>,
}

#[derive(Serialize)]
struct SystemResult {
    system: String,
    index_build_ms: f64,
    estimated_index_bytes: usize,
    query_latency_p50_us: f64,
    query_latency_p95_us: f64,
    hit_at_10_queries: usize,
    relevant_recall_at_10_macro: f64,
    ndcg_at_10_macro: f64,
    delivered_relevant_hits: usize,
    complete_component_queries: usize,
    complete_component_sets_delivered: usize,
    deterministic_replays: usize,
    per_query: Vec<QueryResult>,
}

#[derive(Serialize)]
struct BenchmarkResult {
    schema: &'static str,
    run_id: &'static str,
    disposition: &'static str,
    exposure: &'static str,
    scope_note: &'static str,
    source_hashes: BTreeMap<String, String>,
    corpus_documents: usize,
    queries: usize,
    pair_judgments: usize,
    retrieval_depth: usize,
    delivery_item_budget: usize,
    delivery_byte_budget: usize,
    systems: Vec<SystemResult>,
}

fn main() -> Result<()> {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .ancestors()
        .nth(3)
        .context("resolve repository root from crate path")?
        .to_path_buf();
    let corpus_path = root.join(CORPUS_REL);
    let queries_path = root.join(QUERIES_REL);
    let qrels_path = root.join(QRELS_REL);
    let output_path = root.join(OUTPUT_REL);

    let corpus: CorpusFile = serde_json::from_reader(BufReader::new(File::open(&corpus_path)?))?;
    let queries: QueryFile = serde_json::from_reader(BufReader::new(File::open(&queries_path)?))?;
    let qrels: QrelsFile = serde_json::from_reader(BufReader::new(File::open(&qrels_path)?))?;
    ensure!(corpus.docs.len() == 150, "unexpected open corpus size");
    ensure!(queries.queries.len() == 40, "unexpected open query size");
    ensure!(
        qrels.judgments.len() == 6_000,
        "unexpected frozen qrel size"
    );

    let id_to_index: HashMap<String, usize> = corpus
        .docs
        .iter()
        .enumerate()
        .map(|(i, doc)| (doc.doc_id.clone(), i))
        .collect();
    let grades = grade_map(&qrels, &id_to_index);

    let fts_started = Instant::now();
    let (fts, fts_index_bytes) = build_fts(&corpus.docs)?;
    let fts_build_ms = fts_started.elapsed().as_secs_f64() * 1000.0;
    let _ = run_fts(&fts, &queries.queries)?;
    let (fts_rows, fts_latencies) = run_fts(&fts, &queries.queries)?;
    let (fts_replay, _) = run_fts(&fts, &queries.queries)?;
    ensure!(fts_replay == fts_rows, "SQLite FTS5 nondeterministic order");
    let fts_result = score_system_with_latency(
        "SQLite FTS5",
        fts_build_ms,
        fts_index_bytes,
        &corpus.docs,
        &queries.queries,
        &fts_rows,
        &fts_latencies,
        &grades,
        &qrels.complementary_requirements,
    );

    let qps_started = Instant::now();
    let mut qps_cfg = QpsConfig::default();
    qps_cfg.maximum_query_groups = 128;
    qps_cfg.maximum_candidate_pool = 256;
    let fields = [
        FieldConfig::new("title", 2.0, 0.35, 0.35),
        FieldConfig::new("body", 1.0, 0.75, 0.10),
    ];
    let mut qps_builder = QpsBuilder::new(Vec::from(fields).into_boxed_slice(), qps_cfg)?;
    for (i, doc) in corpus.docs.iter().enumerate() {
        qps_builder.insert(DocumentInput {
            external_id: i as u64,
            fields: &[doc.title.as_str(), doc.text.as_str()],
        })?;
    }
    let qps_index = qps_builder.build()?;
    let qps_build_ms = qps_started.elapsed().as_secs_f64() * 1000.0;
    let qps_index_bytes = qps_index.stats().estimated_bytes;
    let mut qps_scratch = SearchScratch::with_document_capacity(corpus.docs.len(), 128);
    let mut qps_hits = Vec::with_capacity(TOP_K);
    for query in &queries.queries {
        qps_index.search_into(&query.query_text, TOP_K, &mut qps_scratch, &mut qps_hits)?;
    }
    let mut qps_rows = Vec::with_capacity(queries.queries.len());
    let mut qps_latencies = Vec::with_capacity(queries.queries.len());
    for query in &queries.queries {
        let start = Instant::now();
        qps_index.search_into(&query.query_text, TOP_K, &mut qps_scratch, &mut qps_hits)?;
        qps_latencies.push(start.elapsed().as_secs_f64() * 1e6);
        qps_rows.push(
            qps_hits
                .iter()
                .map(|hit| hit.external_id as usize)
                .collect(),
        );
    }
    let qps_rows =
        deterministic_replay_qps(&qps_index, &queries.queries, qps_rows, &mut qps_scratch)?;
    let qps_result = score_system_with_latency(
        "Canonical Phoenix QPS V2.01",
        qps_build_ms,
        qps_index_bytes,
        &corpus.docs,
        &queries.queries,
        &qps_rows,
        &qps_latencies,
        &grades,
        &qrels.complementary_requirements,
    );

    let passages: Vec<PassageRecord> = corpus
        .docs
        .iter()
        .enumerate()
        .map(|(i, doc)| PassageRecord {
            id: i as u64,
            title: doc.title.clone(),
            text: doc.text.clone(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        })
        .collect();

    let pooled = run_gen_profile(
        FrozenProfile::Pooled,
        "GEN POOLED",
        &passages,
        &corpus.docs,
        &queries.queries,
        &grades,
        &qrels.complementary_requirements,
    )?;
    let gen = run_gen_profile(
        FrozenProfile::Gen,
        "GEN",
        &passages,
        &corpus.docs,
        &queries.queries,
        &grades,
        &qrels.complementary_requirements,
    )?;

    let source_hashes = BTreeMap::from([
        ("corpus_sha256".into(), sha256_file(&corpus_path)?),
        ("queries_sha256".into(), sha256_file(&queries_path)?),
        ("qrels_sha256".into(), sha256_file(&qrels_path)?),
    ]);
    let result = BenchmarkResult {
        schema: "gen_engine.open_library_benchmark/v1",
        run_id: "ARMORFORGE-OPEN-LIBRARY-BENCH-V01",
        disposition: "DEVELOPMENTAL_OPEN_MATERIAL_REUSE",
        exposure: "DEV_OPEN; query/qrel material was previously exposed in NEON S01; no protected or held-out material accessed",
        scope_note: "Matched 150-document corpus, 40 existing open queries, and 6,000 frozen judgments. This is a fresh engineering run, not a fresh independent evaluation. The existing 3-way hybrid service is globally scoped and cannot be matched to this corpus; its separate live smoke is excluded from comparative metrics.",
        source_hashes,
        corpus_documents: corpus.docs.len(),
        queries: queries.queries.len(),
        pair_judgments: qrels.judgments.len(),
        retrieval_depth: TOP_K,
        delivery_item_budget: TOP_K,
        delivery_byte_budget: BYTE_BUDGET,
        systems: vec![fts_result, qps_result, pooled, gen],
    };
    fs::write(&output_path, serde_json::to_vec_pretty(&result)?)
        .with_context(|| format!("write benchmark result to {}", output_path.display()))?;
    println!("{}", serde_json::to_string(&result)?);
    Ok(())
}

fn grade_map(qrels: &QrelsFile, id_to_index: &HashMap<String, usize>) -> HashMap<String, Vec<i32>> {
    let mut output: HashMap<String, Vec<i32>> = HashMap::new();
    for judgment in &qrels.judgments {
        let row = output
            .entry(judgment.query_id.clone())
            .or_insert_with(|| vec![0; id_to_index.len()]);
        row[id_to_index[&judgment.doc_id]] = judgment.grade;
    }
    output
}

fn build_fts(docs: &[CorpusDoc]) -> Result<(Connection, usize)> {
    let connection = Connection::open_in_memory()?;
    connection.execute_batch(
        "CREATE VIRTUAL TABLE docs USING fts5(doc_id UNINDEXED, title, body, tokenize='unicode61');",
    )?;
    let transaction = connection.unchecked_transaction()?;
    {
        let mut insert =
            transaction.prepare("INSERT INTO docs(doc_id,title,body) VALUES (?1,?2,?3)")?;
        for (i, doc) in docs.iter().enumerate() {
            insert.execute(params![i as i64, doc.title, doc.text])?;
        }
    }
    transaction.commit()?;
    connection.execute_batch("INSERT INTO docs(docs) VALUES('optimize');")?;
    let page_count: usize = connection.query_row("PRAGMA page_count", [], |row| row.get(0))?;
    let page_size: usize = connection.query_row("PRAGMA page_size", [], |row| row.get(0))?;
    Ok((connection, page_count.saturating_mul(page_size)))
}

fn run_fts(connection: &Connection, queries: &[QueryRow]) -> Result<(Vec<Vec<usize>>, Vec<f64>)> {
    let mut statement = connection.prepare(
        "SELECT CAST(doc_id AS INTEGER) FROM docs WHERE docs MATCH ?1 ORDER BY bm25(docs, 2.0, 1.0), CAST(doc_id AS INTEGER) LIMIT ?2",
    )?;
    let mut rows = Vec::with_capacity(queries.len());
    let mut latencies = Vec::with_capacity(queries.len());
    for query in queries {
        let started = Instant::now();
        let fts_query = fts_or_query(&query.query_text);
        let mut hits = Vec::with_capacity(TOP_K);
        if !fts_query.is_empty() {
            let mapped = statement.query_map(params![fts_query, TOP_K as i64], |row| {
                row.get::<_, usize>(0)
            })?;
            for hit in mapped {
                hits.push(hit?);
            }
        }
        rows.push(hits);
        latencies.push(started.elapsed().as_secs_f64() * 1e6);
    }
    Ok((rows, latencies))
}

fn fts_or_query(query: &str) -> String {
    let mut tokens = Vec::new();
    let mut current = String::new();
    for ch in query.chars() {
        if ch.is_alphanumeric() || ch == '_' {
            current.extend(ch.to_lowercase());
        } else if !current.is_empty() {
            tokens.push(std::mem::take(&mut current));
        }
    }
    if !current.is_empty() {
        tokens.push(current);
    }
    tokens.dedup();
    tokens
        .into_iter()
        .map(|t| format!("\"{t}\"*"))
        .collect::<Vec<_>>()
        .join(" OR ")
}

fn deterministic_replay_qps(
    index: &phoenix_lexical_qps::QpsIndex,
    queries: &[QueryRow],
    first: Vec<Vec<usize>>,
    scratch: &mut SearchScratch,
) -> Result<Vec<Vec<usize>>> {
    let mut output = first.clone();
    let mut hits = Vec::with_capacity(TOP_K);
    for (i, query) in queries.iter().enumerate() {
        index.search_into(&query.query_text, TOP_K, scratch, &mut hits)?;
        let replay: Vec<usize> = hits.iter().map(|hit| hit.external_id as usize).collect();
        ensure!(
            replay == first[i],
            "QPS nondeterministic order on {}",
            query.query_id
        );
        output[i] = replay;
    }
    Ok(output)
}

fn run_gen_profile(
    profile: FrozenProfile,
    name: &str,
    passages: &[PassageRecord],
    docs: &[CorpusDoc],
    queries: &[QueryRow],
    grades: &HashMap<String, Vec<i32>>,
    complementary: &BTreeMap<String, ComplementaryRequirement>,
) -> Result<SystemResult> {
    let build_start = Instant::now();
    let engine = GenEngine::build(passages, true, profile);
    let build_ms = build_start.elapsed().as_secs_f64() * 1000.0;
    let footprint = engine.index_footprint().total_index_bytes;
    let mut workspace = engine.workspace();
    for query in queries {
        engine
            .run(
                QueryPlan {
                    query: &query.query_text,
                    pool: CandidatePoolPolicy::ExactLimit(docs.len()),
                    menu_depth: TOP_K,
                    budget: DeliveryBudget {
                        items: TOP_K,
                        bytes: BYTE_BUDGET,
                        tokens: None,
                    },
                },
                &mut workspace,
                &[],
                &[],
                &mut TelemetryOff,
            )
            .map_err(anyhow::Error::msg)?;
    }
    let mut first_rows: Vec<(Vec<usize>, Vec<usize>)> = Vec::with_capacity(queries.len());
    let mut latencies = Vec::with_capacity(queries.len());
    for query in queries {
        let start = Instant::now();
        let outcome = engine
            .run(
                QueryPlan {
                    query: &query.query_text,
                    pool: CandidatePoolPolicy::ExactLimit(docs.len()),
                    menu_depth: TOP_K,
                    budget: DeliveryBudget {
                        items: TOP_K,
                        bytes: BYTE_BUDGET,
                        tokens: None,
                    },
                },
                &mut workspace,
                &[],
                &[],
                &mut TelemetryOff,
            )
            .map_err(anyhow::Error::msg)?;
        latencies.push(start.elapsed().as_secs_f64() * 1e6);
        first_rows.push((
            outcome.menu_ids().iter().map(|id| *id as usize).collect(),
            outcome.packed_ids().iter().map(|id| *id as usize).collect(),
        ));
    }

    let mut deterministic_replays = 0;
    for (i, query) in queries.iter().enumerate() {
        let outcome = engine
            .run(
                QueryPlan {
                    query: &query.query_text,
                    pool: CandidatePoolPolicy::ExactLimit(docs.len()),
                    menu_depth: TOP_K,
                    budget: DeliveryBudget {
                        items: TOP_K,
                        bytes: BYTE_BUDGET,
                        tokens: None,
                    },
                },
                &mut workspace,
                &[],
                &[],
                &mut TelemetryOff,
            )
            .map_err(anyhow::Error::msg)?;
        let menu: Vec<usize> = outcome.menu_ids().iter().map(|id| *id as usize).collect();
        let packed: Vec<usize> = outcome.packed_ids().iter().map(|id| *id as usize).collect();
        ensure!(
            menu == first_rows[i].0 && packed == first_rows[i].1,
            "GEN non-deterministic output on {}",
            query.query_id
        );
        deterministic_replays += 1;
    }
    let menus: Vec<Vec<usize>> = first_rows.iter().map(|row| row.0.clone()).collect();
    let delivered: Vec<Vec<usize>> = first_rows.iter().map(|row| row.1.clone()).collect();
    Ok(score_system_with_delivery(
        name,
        build_ms,
        footprint,
        docs,
        queries,
        &menus,
        &delivered,
        &latencies,
        grades,
        complementary,
        deterministic_replays,
    ))
}

fn score_system_with_latency(
    name: &str,
    build_ms: f64,
    index_bytes: usize,
    docs: &[CorpusDoc],
    queries: &[QueryRow],
    menus: &[Vec<usize>],
    latencies: &[f64],
    grades: &HashMap<String, Vec<i32>>,
    complementary: &BTreeMap<String, ComplementaryRequirement>,
) -> SystemResult {
    let delivered: Vec<Vec<usize>> = menus.iter().map(|menu| pack_ranked(menu, docs)).collect();
    score_system_with_delivery(
        name,
        build_ms,
        index_bytes,
        docs,
        queries,
        menus,
        &delivered,
        latencies,
        grades,
        complementary,
        queries.len(),
    )
}

#[allow(clippy::too_many_arguments)]
fn score_system_with_delivery(
    name: &str,
    build_ms: f64,
    index_bytes: usize,
    docs: &[CorpusDoc],
    queries: &[QueryRow],
    menus: &[Vec<usize>],
    delivered: &[Vec<usize>],
    latencies: &[f64],
    grades: &HashMap<String, Vec<i32>>,
    complementary: &BTreeMap<String, ComplementaryRequirement>,
    deterministic_replays: usize,
) -> SystemResult {
    let mut per_query = Vec::with_capacity(queries.len());
    let mut latency_sorted = latencies.to_vec();
    latency_sorted.sort_by(f64::total_cmp);
    let mut hit_at_10_queries = 0;
    let mut recall_sum = 0.0;
    let mut ndcg_sum = 0.0;
    let mut delivered_relevant_hits = 0;
    let mut component_queries = 0;
    let mut complete_components = 0;

    for (i, query) in queries.iter().enumerate() {
        let grade_row = &grades[&query.query_id];
        let top10: Vec<usize> = menus[i].iter().take(10).copied().collect();
        let delivered_set: HashSet<usize> = delivered[i].iter().copied().collect();
        let relevant_total = grade_row.iter().filter(|&&grade| grade > 0).count();
        let relevant_at_10 = top10.iter().filter(|&&id| grade_row[id] > 0).count();
        let relevant_delivered = delivered[i].iter().filter(|&&id| grade_row[id] > 0).count();
        let hit = relevant_at_10 > 0;
        hit_at_10_queries += usize::from(hit);
        delivered_relevant_hits += usize::from(relevant_delivered > 0);
        recall_sum += if relevant_total == 0 {
            0.0
        } else {
            relevant_at_10 as f64 / relevant_total as f64
        };
        let ndcg = ndcg_at_10(&top10, grade_row);
        ndcg_sum += ndcg;
        let component_complete = complementary.get(&query.query_id).map(|requirements| {
            requirements.required_components.iter().all(|component| {
                component
                    .iter()
                    .filter_map(|doc_id| parse_doc_index(doc_id))
                    .any(|id| delivered_set.contains(&id))
            })
        });
        if let Some(is_complete) = component_complete {
            component_queries += 1;
            complete_components += usize::from(is_complete);
        }
        let delivered_bytes = delivered[i]
            .iter()
            .map(|&id| docs[id].text.len())
            .sum::<usize>();
        per_query.push(QueryResult {
            query_id: query.query_id.clone(),
            stratum: query.primary_stratum.clone(),
            top10_doc_ids: top10.iter().map(|&id| docs[id].doc_id.clone()).collect(),
            delivered_doc_ids: delivered[i]
                .iter()
                .map(|&id| docs[id].doc_id.clone())
                .collect(),
            candidate_count: menus[i].len(),
            menu_count: menus[i].len(),
            delivered_items: delivered[i].len(),
            delivered_bytes,
            hit_at_10: hit,
            relevant_recall_at_10: if relevant_total == 0 {
                0.0
            } else {
                relevant_at_10 as f64 / relevant_total as f64
            },
            ndcg_at_10: ndcg,
            complete_components_delivered: component_complete,
        });
    }
    SystemResult {
        system: name.into(),
        index_build_ms: build_ms,
        estimated_index_bytes: index_bytes,
        query_latency_p50_us: percentile(&latency_sorted, 0.50),
        query_latency_p95_us: percentile(&latency_sorted, 0.95),
        hit_at_10_queries,
        relevant_recall_at_10_macro: recall_sum / queries.len().max(1) as f64,
        ndcg_at_10_macro: ndcg_sum / queries.len().max(1) as f64,
        delivered_relevant_hits,
        complete_component_queries: component_queries,
        complete_component_sets_delivered: complete_components,
        deterministic_replays,
        per_query,
    }
}

fn pack_ranked(menu: &[usize], docs: &[CorpusDoc]) -> Vec<usize> {
    let mut output = Vec::with_capacity(TOP_K);
    let mut bytes = 0usize;
    for &id in menu.iter().take(TOP_K) {
        let cost = docs[id].text.len();
        if bytes.saturating_add(cost) <= BYTE_BUDGET {
            output.push(id);
            bytes += cost;
        }
    }
    output
}

fn ndcg_at_10(top10: &[usize], grades: &[i32]) -> f64 {
    let dcg: f64 = top10
        .iter()
        .enumerate()
        .map(|(rank, &id)| (2_f64.powi(grades[id].max(0)) - 1.0) / ((rank + 2) as f64).log2())
        .sum();
    let mut ideal: Vec<i32> = grades.iter().copied().filter(|&grade| grade > 0).collect();
    ideal.sort_unstable_by(|a, b| b.cmp(a));
    let idcg: f64 = ideal
        .iter()
        .take(10)
        .enumerate()
        .map(|(rank, &grade)| (2_f64.powi(grade) - 1.0) / ((rank + 2) as f64).log2())
        .sum();
    if idcg == 0.0 {
        0.0
    } else {
        dcg / idcg
    }
}

fn parse_doc_index(doc_id: &str) -> Option<usize> {
    doc_id
        .strip_prefix("DOC-")?
        .parse::<usize>()
        .ok()?
        .checked_sub(1)
}

fn percentile(sorted: &[f64], quantile: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    let idx = ((sorted.len() as f64 - 1.0) * quantile).round() as usize;
    sorted[idx.min(sorted.len() - 1)]
}

fn sha256_file(path: &std::path::Path) -> Result<String> {
    use sha2::{Digest, Sha256};
    let bytes = fs::read(path)?;
    Ok(format!("{:x}", Sha256::digest(bytes)))
}
