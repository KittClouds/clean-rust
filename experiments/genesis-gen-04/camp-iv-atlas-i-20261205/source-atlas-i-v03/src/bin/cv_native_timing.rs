use std::fs;
use std::path::PathBuf;
use std::time::{Instant, SystemTime, UNIX_EPOCH};

use anyhow::{bail, ensure, Context, Result};
use gen_engine::{
    CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, QueryWorkspace,
    TelemetryOff, V3Config,
};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};

const VOCAB: usize = 50_000;
const SCALE_SOURCE_SHA256: &str = "76e1c56f6b0accf7b278b257215d39409f86f8e72e02401dbdeadcc49f8f67ef";
const LP_SECTIONS_SHA256: &str = "4532a494f87fef21a7825fae0bd2ee3534796f3d798325ff350d7dde0c8356cb";
const LP_QUERIES_SHA256: &str = "cfcdd2491f33e6236080a90d9fe4b235b36be9fd82f2c980a03b9d20d708218c";

struct Rng(u64);

impl Rng {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut value = self.0;
        value = (value ^ (value >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        value = (value ^ (value >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        value ^ (value >> 31)
    }

    fn unit(&mut self) -> f64 {
        (self.next() >> 11) as f64 / (1u64 << 53) as f64
    }
}

fn term(id: usize) -> String {
    let mut value = id;
    let mut result = String::from("t");
    let digits = b"0123456789abcdefghijklmnopqrstuvwxyz";
    let mut encoded = Vec::with_capacity(4);
    loop {
        encoded.push(digits[value % 36]);
        value /= 36;
        if value == 0 {
            break;
        }
    }
    encoded.reverse();
    result.push_str(std::str::from_utf8(&encoded).expect("base36 is UTF-8"));
    result
}

fn sample_id(regime: &str, rng: &mut Rng) -> usize {
    let unit = rng.unit();
    let vocabulary = VOCAB as f64;
    match regime {
        "ubiquitous" => (100f64.powf(unit)) as usize,
        "moderate" => (100.0 * 50f64.powf(unit)) as usize,
        "rare" => 5_000 + (unit * (vocabulary - 5_000.0)) as usize,
        _ => (vocabulary.powf(unit)) as usize,
    }
    .min(VOCAB - 1)
}

fn corpus(docs: usize, len: usize, regime: &str, seed: u64) -> Vec<String> {
    let mut rng = Rng(seed);
    let mut output = Vec::with_capacity(docs);
    for document in 0..docs {
        let mut tokens: Vec<String> = (0..len)
            .map(|_| term(sample_id(regime, &mut rng)))
            .collect();
        if rng.unit() < 0.1 {
            let repeated = term(sample_id(regime, &mut rng));
            for _ in 0..4 {
                let position = (rng.next() as usize) % len;
                tokens[position] = repeated.clone();
            }
        }
        if rng.unit() < 0.05 {
            let position = (rng.next() as usize) % len;
            tokens[position] = format!("c{}-{}", document % 997, (rng.next() % 90) + 10);
        }
        output.push(tokens.join(" "));
    }
    output
}

fn scale_queries(corpus: &[String], count: usize, seed: u64) -> Vec<(String, String)> {
    let mut rng = Rng(seed ^ 0xABCD_EF01);
    (0..count)
        .map(|index| {
            let document = (rng.next() as usize) % corpus.len();
            let words: Vec<&str> = corpus[document].split(' ').collect();
            let query = (0..5)
                .map(|_| words[(rng.next() as usize) % words.len()].to_owned())
                .collect::<Vec<_>>()
                .join(" ");
            (format!("scale-s102-q{index:03}"), query)
        })
        .collect()
}

fn passage(id: u64, text: String) -> PassageRecord {
    PassageRecord {
        id,
        title: String::new(),
        text,
        attachment_bytes: 0,
        validity_from_ms: None,
        validity_to_ms: None,
        revision_group: None,
        is_stale_revision: false,
    }
}

fn passage_source_sha256(passages: &[PassageRecord]) -> String {
    let mut hash = Sha256::new();
    for row in passages {
        hash.update(row.id.to_le_bytes());
        hash.update((row.title.len() as u64).to_le_bytes());
        hash.update(row.title.as_bytes());
        hash.update((row.text.len() as u64).to_le_bytes());
        hash.update(row.text.as_bytes());
    }
    format!("{:x}", hash.finalize())
}

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(150),
        menu_depth: 24,
        budget: DeliveryBudget {
            items: 24,
            bytes: 32_768,
            tokens: Some(1_500),
        },
    }
}

fn run_query(
    engine: &GenEngine,
    workspace: &mut QueryWorkspace,
    telemetry: &mut TelemetryOff,
    query_id: &str,
    query: &str,
    pass: usize,
) -> Result<Value> {
    let query_sha256 = format!("{:x}", Sha256::digest(query.as_bytes()));
    let started = Instant::now();
    let result = engine
        .run::<TelemetryOff>(plan(query), workspace, &[], &[], telemetry)
        .map_err(anyhow::Error::msg)?;
    let elapsed_ns = started.elapsed().as_nanos().min(u64::MAX as u128) as u64;

    let menu_ids = result.menu_ids().to_vec();
    let packed_ids = result.packed_ids().to_vec();
    let mut fingerprint = Sha256::new();
    fingerprint.update((menu_ids.len() as u64).to_le_bytes());
    for id in &menu_ids {
        fingerprint.update(id.to_le_bytes());
    }
    fingerprint.update((packed_ids.len() as u64).to_le_bytes());
    for id in &packed_ids {
        fingerprint.update(id.to_le_bytes());
    }
    Ok(json!({
        "query_id": query_id,
        "pass": pass,
        "query_sha256": query_sha256,
        "elapsed_ns": elapsed_ns,
        "status": "completed",
        "menu_ids": menu_ids,
        "packed_ids": packed_ids,
        "result_fingerprint_sha256": format!("{:x}", fingerprint.finalize()),
    }))
}

fn percentile(sorted: &[u64], p: usize) -> u64 {
    if sorted.is_empty() {
        return 0;
    }
    sorted[((sorted.len() - 1) * p).div_ceil(100)]
}

fn longprose_inputs() -> Result<(Vec<PassageRecord>, Vec<(String, String)>, String, String)> {
    let root = PathBuf::from("experiments/genesis-gen-04/gen-engine/fob-v4/bench-dev");
    let sections_path = root.join("LONGPROSE_DEV_V01_SECTIONS.json");
    let queries_path = root.join("LONGPROSE_DEV_V01_SMOKE_QUERIES.json");
    let sections_bytes = fs::read(&sections_path)
        .with_context(|| format!("read {}", sections_path.display()))?;
    let queries_bytes = fs::read(&queries_path)
        .with_context(|| format!("read {}", queries_path.display()))?;
    let sections_sha256 = format!("{:x}", Sha256::digest(&sections_bytes));
    let queries_sha256 = format!("{:x}", Sha256::digest(&queries_bytes));
    ensure!(sections_sha256 == LP_SECTIONS_SHA256, "LONGPROSE section identity mismatch");
    ensure!(queries_sha256 == LP_QUERIES_SHA256, "LONGPROSE query identity mismatch");

    let sections: Value = serde_json::from_slice(&sections_bytes)?;
    let query_doc: Value = serde_json::from_slice(&queries_bytes)?;
    let section_rows = sections["sections"].as_array().context("sections array")?;
    let query_rows = query_doc["queries"].as_array().context("queries array")?;
    ensure!(section_rows.len() == 101, "LONGPROSE section count mismatch");
    ensure!(query_rows.len() == 36, "LONGPROSE query count mismatch");

    let passages = section_rows
        .iter()
        .enumerate()
        .map(|(index, row)| {
            Ok(passage(
                index as u64,
                row["text"].as_str().context("section text").map(str::to_owned)?,
            ))
        })
        .collect::<Result<Vec<_>>>()?;
    let queries = query_rows
        .iter()
        .map(|row| {
            Ok((
                row["smoke_id"].as_str().context("query smoke_id")?.to_owned(),
                row["text"].as_str().context("query text")?.to_owned(),
            ))
        })
        .collect::<Result<Vec<_>>>()?;
    Ok((passages, queries, sections_sha256, queries_sha256))
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    ensure!(args.len() == 4, "usage: cv-native-timing <scale|longprose> <block> <arm> <output.json>");
    let workload = args[0].as_str();
    let block: usize = args[1].parse()?;
    let arm = args[2].clone();
    let output_path = PathBuf::from(&args[3]);
    ensure!((1..=6).contains(&block), "block must be 1..6");

    let run_started_utc_ms = SystemTime::now().duration_since(UNIX_EPOCH)?.as_millis();
    let setup_started = Instant::now();
    let (passages, queries, warmup_count, source_binding) = match workload {
        "scale" => {
            let texts = corpus(100_000, 64, "mixed", 102);
            let passages: Vec<_> = texts
                .iter()
                .enumerate()
                .map(|(id, text)| passage(id as u64, text.clone()))
                .collect();
            let source_sha256 = passage_source_sha256(&passages);
            ensure!(source_sha256 == SCALE_SOURCE_SHA256, "SCALE100K source identity mismatch: {source_sha256}");
            let queries = scale_queries(&texts, 160, 102);
            (passages, queries, 32usize, json!({
                "source_sha256": source_sha256,
                "population": "SCALE100K-MIXED-SEED-102",
                "documents": 100_000,
                "tokens_per_document": 64,
                "query_count": 160,
            }))
        }
        "longprose" => {
            let (passages, queries, sections_sha256, queries_sha256) = longprose_inputs()?;
            (passages, queries, 36usize, json!({
                "population": "LONGPROSE-DEV-V01",
                "sections_sha256": sections_sha256,
                "queries_sha256": queries_sha256,
                "documents": 101,
                "unique_queries": 36,
            }))
        }
        _ => bail!("workload must be scale or longprose"),
    };
    let input_preparation_ns = setup_started.elapsed().as_nanos().min(u64::MAX as u128) as u64;

    let build_started = Instant::now();
    let mut engine = GenEngine::build_v3(&passages, true, V3Config::v3_ab())
        .map_err(anyhow::Error::msg)?;
    engine.compact_exact_capacities();
    let engine_build_and_compaction_ns = build_started.elapsed().as_nanos().min(u64::MAX as u128) as u64;
    let mut workspace = engine.workspace();
    let mut telemetry = TelemetryOff;

    let warmup_started = Instant::now();
    for (_, query) in queries.iter().take(warmup_count) {
        let result = engine
            .run::<TelemetryOff>(plan(query), &mut workspace, &[], &[], &mut telemetry)
            .map_err(anyhow::Error::msg)?;
        std::hint::black_box((result.menu_ids().len(), result.packed_ids().len()));
    }
    let warmup_ns = warmup_started.elapsed().as_nanos().min(u64::MAX as u128) as u64;

    let mut rows = Vec::with_capacity(if workload == "scale" { 160 } else { 180 });
    let measured_started = Instant::now();
    if workload == "scale" {
        for (index, (query_id, query)) in queries.iter().enumerate() {
            rows.push(run_query(&engine, &mut workspace, &mut telemetry, query_id, query, 0)?);
            debug_assert_eq!(index, rows.len() - 1);
        }
    } else {
        for pass in 0..5 {
            for (query_id, query) in &queries {
                let stable_id = format!("{query_id}:pass-{pass}");
                rows.push(run_query(&engine, &mut workspace, &mut telemetry, &stable_id, query, pass)?);
            }
        }
    }
    let measured_elapsed_ns = measured_started.elapsed().as_nanos().min(u64::MAX as u128) as u64;

    let mut sorted: Vec<u64> = rows
        .iter()
        .map(|row| row["elapsed_ns"].as_u64().expect("elapsed_ns is u64"))
        .collect();
    sorted.sort_unstable();
    let result = json!({
        "schema": "genesis.convergence.native-timing/v1",
        "arm": arm,
        "block": block,
        "workload": workload,
        "features": {
            "ct1_ef": cfg!(feature = "ct1_ef"),
            "idx_p2_alchemist": cfg!(feature = "idx_p2_alchemist"),
            "idx_p2_quicksilver": cfg!(feature = "idx_p2_quicksilver"),
            "qs_access_counters": cfg!(feature = "qs_access_counters"),
            "ig01m_instrument": cfg!(feature = "ig01m_instrument"),
            "timer_or_counter_features": cfg!(any(feature = "s1_timers", feature = "s1_counters", feature = "s1c_timers", feature = "s1c_counters")),
        },
        "build_identity": {
            "source_tree_sha256": env!("PHOENIX_BUILD_SOURCE_TREE_SHA256"),
            "manifest_sha256": env!("PHOENIX_BUILD_MANIFEST_SHA256"),
            "lock_sha256": env!("PHOENIX_BUILD_LOCKFILE_SHA256"),
            "source_file_count": env!("PHOENIX_BUILD_SOURCE_FILE_COUNT"),
        },
        "source_binding": source_binding,
        "execution": {
            "run_started_utc_ms": run_started_utc_ms.to_string(),
            "input_preparation_ns": input_preparation_ns.to_string(),
            "engine_build_and_compaction_ns": engine_build_and_compaction_ns.to_string(),
            "warmup_ns": warmup_ns.to_string(),
            "measured_elapsed_ns": measured_elapsed_ns.to_string(),
            "warmup_count": warmup_count,
            "measured_query_rows": rows.len(),
            "available_parallelism": std::thread::available_parallelism().map(usize::from).ok(),
        },
        "latency_ns": {
            "p50": percentile(&sorted, 50),
            "p95": percentile(&sorted, 95),
            "p99": percentile(&sorted, 99),
        },
        "rows": rows,
    });
    fs::write(&output_path, serde_json::to_vec_pretty(&result)?)
        .with_context(|| format!("write {}", output_path.display()))?;
    println!("wrote {}", output_path.display());
    Ok(())
}
