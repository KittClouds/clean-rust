use std::fs;
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{Context, Result};
use gen_engine::{
    CandidatePoolPolicy, DeliveryBudget, GenEngine, PassageRecord, QueryPlan, TelemetryOff,
    V3Config,
};
use serde_json::json;
use sha2::{Digest, Sha256};

const VOCAB: usize = 50_000;
const CANDIDATE_LIMIT: usize = 150;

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
    let mut encoded = Vec::new();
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

fn queries(corpus: &[String], groups: usize, count: usize, seed: u64) -> Vec<String> {
    let mut rng = Rng(seed ^ 0xABCD_EF01);
    (0..count)
        .map(|_| {
            let document = (rng.next() as usize) % corpus.len();
            let words: Vec<&str> = corpus[document].split(' ').collect();
            (0..groups)
                .map(|_| words[(rng.next() as usize) % words.len()].to_owned())
                .collect::<Vec<_>>()
                .join(" ")
        })
        .collect()
}

fn plan(query: &str) -> QueryPlan<'_> {
    QueryPlan {
        query,
        pool: CandidatePoolPolicy::ExactLimit(CANDIDATE_LIMIT),
        menu_depth: 24,
        budget: DeliveryBudget {
            items: 24,
            bytes: 32_768,
            tokens: Some(1_500),
        },
    }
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

fn update_digest(hash: &mut Sha256, values: &[u64]) {
    hash.update((values.len() as u64).to_le_bytes());
    for value in values {
        hash.update(value.to_le_bytes());
    }
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let regime = args.first().context("regime")?.clone();
    let seed: u64 = args.get(1).context("seed")?.parse()?;
    let docs: usize = args.get(2).context("document count")?.parse()?;
    let query_count: usize = args.get(3).context("measured query count")?.parse()?;
    let warmup_count: usize = args.get(4).context("warmup query count")?.parse()?;
    let arm = args.get(5).context("arm label")?.clone();
    let block: usize = args.get(6).context("paired block")?.parse()?;
    let output = PathBuf::from(args.get(7).context("output path")?);

    let source_started = Instant::now();
    let texts = corpus(docs, 64, &regime, seed);
    let passages: Vec<PassageRecord> = texts
        .iter()
        .enumerate()
        .map(|(id, text)| passage(id as u64, text.clone()))
        .collect();
    let source_generation_ns = source_started.elapsed().as_nanos();
    let build_started = Instant::now();
    let mut engine = GenEngine::build_v3(&passages, true, V3Config::v3_ab())
        .map_err(anyhow::Error::msg)?;
    engine.compact_exact_capacities();
    let engine_build_ns = build_started.elapsed().as_nanos();
    let query_rows = queries(&texts, 5, query_count.max(warmup_count), seed);
    let mut workspace = engine.workspace();
    let mut telemetry = TelemetryOff;

    for query in query_rows.iter().take(warmup_count) {
        let _ = engine
            .run::<TelemetryOff>(plan(query), &mut workspace, &[], &[], &mut telemetry)
            .map_err(anyhow::Error::msg)?;
    }

    #[cfg(feature = "qs_access_counters")]
    gen_engine::qs_access::reset();
    #[cfg(feature = "ct_access_diag")]
    gen_engine::ct_access::reset();

    let mut elapsed_ns = Vec::with_capacity(query_count);
    let mut output_digest = Sha256::new();
    for (index, query) in query_rows.iter().take(query_count).enumerate() {
        #[cfg(feature = "ct_access_diag")]
        gen_engine::ct_access::begin_query(index as u64);
        let started = Instant::now();
        let result = engine
            .run::<TelemetryOff>(plan(query), &mut workspace, &[], &[], &mut telemetry)
            .map_err(anyhow::Error::msg)?;
        elapsed_ns.push(started.elapsed().as_nanos() as u64);
        output_digest.update((index as u64).to_le_bytes());
        update_digest(&mut output_digest, result.menu_ids());
        update_digest(&mut output_digest, result.packed_ids());
    }
    #[cfg(feature = "qs_access_counters")]
    let access_counters = gen_engine::qs_access::snapshot();
    #[cfg(feature = "ct_access_diag")]
    let ct_access = gen_engine::ct_access::snapshot();

    // Separate exact candidate-score/order fingerprint: diagnostic work is deliberately outside
    // the clean timing loop and uses the same plan and frozen index.
    let mut ranked_digest = Sha256::new();
    let mut candidates = Vec::with_capacity(CANDIDATE_LIMIT);
    for (index, query) in query_rows.iter().take(query_count.min(32)).enumerate() {
        let scored = engine
            .acquire_score(plan(query), &mut workspace, &mut telemetry)
            .map_err(anyhow::Error::msg)?;
        scored.candidate_snapshot_into(&mut candidates);
        ranked_digest.update((index as u64).to_le_bytes());
        ranked_digest.update((candidates.len() as u64).to_le_bytes());
        for &(id, score) in &candidates {
            ranked_digest.update(id.to_le_bytes());
            ranked_digest.update(score.to_bits().to_le_bytes());
        }
    }

    elapsed_ns.sort_unstable();
    let percentile = |p: usize| -> u64 {
        if elapsed_ns.is_empty() {
            return 0;
        }
        elapsed_ns[((elapsed_ns.len() - 1) * p).div_ceil(100)]
    };
    let mut result = json!({
        "schema": "genesis.alchemist.query-economics/v1",
        "arm": arm,
        "block": block,
        "regime": regime,
        "seed": seed,
        "docs": docs,
        "query_count": query_count,
        "warmup_count": warmup_count,
        "source_generation_ns": source_generation_ns.to_string(),
        "engine_build_and_capacity_compaction_ns": engine_build_ns.to_string(),
        "query_ns_sorted": elapsed_ns,
        "p50_ns": percentile(50),
        "p95_ns": percentile(95),
        "p99_ns": percentile(99),
        "output_sha256": format!("{:x}", output_digest.finalize()),
        "ranked_candidates_first_32_sha256": format!("{:x}", ranked_digest.finalize()),
    });
    #[cfg(feature = "qs_access_counters")]
    {
        result["access_counters"] = access_counters;
    }
    #[cfg(feature = "ct_access_diag")]
    {
        result["ct_access"] = ct_access;
    }
    fs::write(&output, serde_json::to_vec_pretty(&result)?)?;
    println!("wrote {}", output.display());
    Ok(())
}
