//! Small read-only QPS workload for the Enoch B09 coexistence diagnostic.

use anyhow::{ensure, Result};
use blake3::Hasher as Blake3;
use phoenix_lexical_qps_ascii::{QpsIndex, SearchHit, SearchScratch};
use serde::Serialize;
use std::{
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Barrier,
    },
    thread,
    time::{Duration, Instant},
};

pub const QUERY_WORKERS: usize = 2;
pub const BASELINE_QUERIES_PER_WORKER: usize = 500;
pub const COEXISTENCE_INTERVAL: Duration = Duration::from_millis(20);
const TOP_K: usize = 5;

#[derive(Serialize)]
pub struct LatencySummary {
    count: usize,
    min_micros: u64,
    p50_micros: u64,
    p95_micros: u64,
    p99_micros: u64,
    max_micros: u64,
}

#[derive(Serialize)]
pub struct QueryRun {
    pub query_count: usize,
    pub expected_hit_count: usize,
    pub result_mismatches: usize,
    latency: LatencySummary,
}

pub struct QueryWorkerOutput {
    latencies: Vec<u64>,
    result_mismatches: usize,
    expected_hit_count: usize,
}

pub fn fixed_query_workers(
    index: Arc<QpsIndex>,
    queries: Arc<[String]>,
    expected: Arc<[String]>,
    repeats: usize,
) -> Result<Vec<QueryWorkerOutput>> {
    thread::scope(|scope| {
        let mut handles = Vec::with_capacity(QUERY_WORKERS);
        for worker in 0..QUERY_WORKERS {
            let index = Arc::clone(&index);
            let queries = Arc::clone(&queries);
            let expected = Arc::clone(&expected);
            handles.push(
                scope.spawn(move || query_fixed(&index, &queries, &expected, repeats, worker)),
            );
        }
        handles
            .into_iter()
            .map(|handle| {
                handle
                    .join()
                    .map_err(|_| anyhow::anyhow!("baseline query worker panicked"))?
            })
            .collect()
    })
}

pub fn query_until_stop(
    index: &QpsIndex,
    queries: &[String],
    expected: &[String],
    stop: Arc<AtomicBool>,
    barrier: Arc<Barrier>,
) -> Result<QueryWorkerOutput> {
    let stats = index.stats();
    let mut scratch = SearchScratch::with_document_capacity(stats.documents, 32);
    let mut hits = Vec::<SearchHit>::with_capacity(TOP_K);
    let mut latencies = Vec::new();
    let mut result_mismatches = 0;
    let mut expected_hit_count = 0;
    let mut query_index = 0;
    barrier.wait();
    while !stop.load(Ordering::Acquire) {
        let (elapsed, signature, has_hits) =
            timed_search(index, &queries[query_index], &mut scratch, &mut hits)?;
        latencies.push(elapsed);
        expected_hit_count += usize::from(has_hits);
        result_mismatches += usize::from(signature != expected[query_index]);
        query_index += 1;
        if query_index == queries.len() {
            query_index = 0;
        }
        thread::sleep(COEXISTENCE_INTERVAL);
    }
    Ok(QueryWorkerOutput {
        latencies,
        result_mismatches,
        expected_hit_count,
    })
}

pub fn baseline_result_signatures(
    index: &QpsIndex,
    queries: &[String],
) -> Result<(String, Vec<String>, usize)> {
    let stats = index.stats();
    let mut hasher = Blake3::new_derive_key("phoenix-forge/enoch-b08-qps-query-v1");
    for value in [
        stats.documents,
        stats.terms,
        stats.posting_rows,
        stats.positions,
        stats.estimated_bytes,
    ] {
        hasher.update(&(value as u64).to_le_bytes());
    }
    let mut scratch = SearchScratch::with_document_capacity(stats.documents, 32);
    let mut hits = Vec::<SearchHit>::with_capacity(TOP_K);
    let mut signatures = Vec::with_capacity(queries.len());
    let mut queries_with_hits = 0;
    for query in queries {
        hits.clear();
        index.search_into(query, TOP_K, &mut scratch, &mut hits)?;
        queries_with_hits += usize::from(!hits.is_empty());
        hasher.update(&(hits.len() as u64).to_le_bytes());
        for hit in &hits {
            hasher.update(&hit.document.get().to_le_bytes());
            hasher.update(&hit.external_id.to_le_bytes());
            hasher.update(&hit.score.to_bits().to_le_bytes());
            hasher.update(&hit.v2_score.to_bits().to_le_bytes());
            hasher.update(&hit.lexical_score.to_bits().to_le_bytes());
        }
        signatures.push(hits_fingerprint(&hits));
    }
    Ok((
        hex(hasher.finalize().as_bytes()),
        signatures,
        queries_with_hits,
    ))
}

pub fn signatures_fingerprint(signatures: &[String]) -> String {
    let mut hasher = Blake3::new_derive_key("phoenix-forge/enoch-b09-query-set-results-v1");
    for signature in signatures {
        hasher.update(signature.as_bytes());
    }
    hex(hasher.finalize().as_bytes())
}

pub fn summarize_workers(workers: Vec<QueryWorkerOutput>) -> Result<QueryRun> {
    let mut latencies = Vec::new();
    let mut result_mismatches = 0;
    let mut hit_count = 0;
    for worker in workers {
        latencies.extend(worker.latencies);
        result_mismatches += worker.result_mismatches;
        hit_count += worker.expected_hit_count;
    }
    ensure!(!latencies.is_empty(), "query phase collected no samples");
    Ok(QueryRun {
        query_count: latencies.len(),
        expected_hit_count: hit_count,
        result_mismatches,
        latency: latency_summary(latencies),
    })
}

pub fn query_set_fingerprint(queries: &[String]) -> String {
    let mut hasher = Blake3::new_derive_key("phoenix-forge/enoch-b09-query-input-v1");
    for query in queries {
        hasher.update(&(query.len() as u64).to_le_bytes());
        hasher.update(query.as_bytes());
    }
    hex(hasher.finalize().as_bytes())
}

fn query_fixed(
    index: &QpsIndex,
    queries: &[String],
    expected: &[String],
    repeats: usize,
    worker: usize,
) -> Result<QueryWorkerOutput> {
    let stats = index.stats();
    let mut scratch = SearchScratch::with_document_capacity(stats.documents, 32);
    let mut hits = Vec::<SearchHit>::with_capacity(TOP_K);
    let mut latencies = Vec::with_capacity(repeats);
    let mut result_mismatches = 0;
    let mut expected_hit_count = 0;
    for iteration in 0..repeats {
        let query_index = (iteration + worker) % queries.len();
        let (elapsed, signature, has_hits) =
            timed_search(index, &queries[query_index], &mut scratch, &mut hits)?;
        latencies.push(elapsed);
        expected_hit_count += usize::from(has_hits);
        result_mismatches += usize::from(signature != expected[query_index]);
    }
    Ok(QueryWorkerOutput {
        latencies,
        result_mismatches,
        expected_hit_count,
    })
}

fn timed_search(
    index: &QpsIndex,
    query: &str,
    scratch: &mut SearchScratch,
    hits: &mut Vec<SearchHit>,
) -> Result<(u64, String, bool)> {
    hits.clear();
    let started = Instant::now();
    index.search_into(query, TOP_K, scratch, hits)?;
    let elapsed = started.elapsed().as_micros().min(u64::MAX as u128) as u64;
    let signature = hits_fingerprint(hits);
    Ok((elapsed, signature, !hits.is_empty()))
}

fn hits_fingerprint(hits: &[SearchHit]) -> String {
    let mut hasher = Blake3::new_derive_key("phoenix-forge/enoch-b09-query-result-v1");
    for hit in hits {
        hasher.update(&hit.document.get().to_le_bytes());
        hasher.update(&hit.external_id.to_le_bytes());
        hasher.update(&hit.score.to_bits().to_le_bytes());
        hasher.update(&hit.v2_score.to_bits().to_le_bytes());
        hasher.update(&hit.lexical_score.to_bits().to_le_bytes());
    }
    hex(hasher.finalize().as_bytes())
}

fn latency_summary(mut values: Vec<u64>) -> LatencySummary {
    values.sort_unstable();
    LatencySummary {
        count: values.len(),
        min_micros: values[0],
        p50_micros: percentile(&values, 50),
        p95_micros: percentile(&values, 95),
        p99_micros: percentile(&values, 99),
        max_micros: *values.last().unwrap_or(&0),
    }
}

fn percentile(sorted: &[u64], percentile: usize) -> u64 {
    let index = sorted
        .len()
        .saturating_mul(percentile)
        .div_ceil(100)
        .saturating_sub(1)
        .min(sorted.len().saturating_sub(1));
    sorted.get(index).copied().unwrap_or_default()
}

fn hex(bytes: &[u8]) -> String {
    const TABLE: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(bytes.len() * 2);
    for &byte in bytes {
        output.push(TABLE[(byte >> 4) as usize] as char);
        output.push(TABLE[(byte & 0x0f) as usize] as char);
    }
    output
}

#[cfg(test)]
mod tests {
    use super::percentile;

    #[test]
    fn latency_percentiles_are_nearest_rank_and_stable() {
        let values = [10, 20, 30, 40, 50];
        assert_eq!(percentile(&values, 50), 30);
        assert_eq!(percentile(&values, 95), 50);
        assert_eq!(percentile(&values, 99), 50);
    }
}
