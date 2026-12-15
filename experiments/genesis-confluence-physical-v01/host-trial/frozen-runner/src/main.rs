use std::fs::{self, File};
use std::io::Read;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, ensure, Result};
use genesis_core::{CompiledQuery, DocumentInput, Index, QueryWorkspace, SearchBudget};
use serde::{Deserialize, Serialize};
use serde_json::json;
use sha2::{Digest, Sha256};

#[derive(Deserialize)]
struct LongproseFile {
    sections: Vec<LongproseSection>,
}
#[derive(Deserialize)]
struct LongproseSection {
    section_id: String,
    text: String,
}
#[derive(Deserialize)]
struct QueryFile {
    queries: Vec<QueryRow>,
}
#[derive(Deserialize)]
struct QueryRow {
    #[serde(alias = "smoke_id")]
    query_id: String,
    #[serde(alias = "text")]
    query_text: String,
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.len() < 4 {
        bail!("usage: frozen-runner <longprose|scale10k|scale100k> <work_dir> <out_json> <longprose_dir>");
    }
    let workload = args[0].as_str();
    let work_dir = PathBuf::from(&args[1]);
    let out_json = PathBuf::from(&args[2]);
    let lp_dir = PathBuf::from(&args[3]);
    fs::create_dir_all(&work_dir)?;

    let (docs, queries) = match workload {
        "longprose" => {
            let secs: LongproseFile = serde_json::from_slice(&fs::read(
                lp_dir.join("LONGPROSE_DEV_V01_SECTIONS.json"),
            )?)?;
            let qf: QueryFile = serde_json::from_slice(&fs::read(
                lp_dir.join("LONGPROSE_DEV_V01_SMOKE_QUERIES.json"),
            )?)?;
            let docs: Vec<DocumentInput> = secs
                .sections
                .into_iter()
                .enumerate()
                .map(|(i, s)| DocumentInput {
                    doc_id: i as u64,
                    revision_id: 1,
                    title: s.section_id,
                    text: s.text,
                })
                .collect();
            let queries: Vec<(String, String)> =
                qf.queries.into_iter().map(|q| (q.query_id, q.query_text)).collect();
            (docs, queries)
        }
        "scale4k" => {
            let corpus = scale_corpus(4_096, 64, 102);
            let qs = scale_queries(&corpus, 5, 64, 102);
            (
                corpus
                    .into_iter()
                    .map(|(doc_id, title, text)| DocumentInput {
                        doc_id,
                        revision_id: 1,
                        title,
                        text,
                    })
                    .collect(),
                qs,
            )
        }
        "scale10k" => {
            let corpus = scale_corpus(10_000, 64, 102);
            let qs = scale_queries(&corpus, 5, 64, 102);
            (
                corpus
                    .into_iter()
                    .map(|(doc_id, title, text)| DocumentInput {
                        doc_id,
                        revision_id: 1,
                        title,
                        text,
                    })
                    .collect(),
                qs,
            )
        }
        "scale100k" => {
            let corpus = scale_corpus(100_000, 64, 102);
            let qs = scale_queries(&corpus, 5, 64, 102);
            (
                corpus
                    .into_iter()
                    .map(|(doc_id, title, text)| DocumentInput {
                        doc_id,
                        revision_id: 1,
                        title,
                        text,
                    })
                    .collect(),
                qs,
            )
        }
        other => bail!("unknown workload {other}"),
    };

    let artifact_path = work_dir.join(format!("frozen-{workload}.genidx"));
    if artifact_path.exists() {
        fs::remove_file(&artifact_path)?;
    }

    let mem_start = memory_snapshot();
    let t_write = Instant::now();
    Index::write_artifact(&artifact_path, &docs, true)?;
    let write_ms = t_write.elapsed().as_secs_f64() * 1000.0;
    let artifact_bytes = fs::metadata(&artifact_path)?.len();
    let artifact_sha = sha256_file(&artifact_path)?;

    let t_cold = Instant::now();
    let idx = Index::open_verified(&artifact_path)?;
    let cold_open_ms = t_cold.elapsed().as_secs_f64() * 1000.0;
    let mem_after_cold_open = memory_snapshot();

    // Warm reopen inside same process to observe page-cached open cost (clearly labeled warm).
    let t_warm_open = Instant::now();
    let idx_warm = Index::open_verified(&artifact_path)?;
    let warm_open_ms = t_warm_open.elapsed().as_secs_f64() * 1000.0;
    drop(idx_warm);

    let compiled: Vec<(String, CompiledQuery)> = queries
        .iter()
        .map(|(id, q)| (id.clone(), CompiledQuery::from_text(q.clone())))
        .collect();

    let mut ws = QueryWorkspace::new(&idx);
    // Warmup
    for (_, q) in compiled.iter().take(16) {
        let _ = idx.query(&mut ws, q, SearchBudget { candidate_limit: 150 })?;
    }

    let mut query_ns: Vec<u128> = Vec::with_capacity(compiled.len() * 3);
    let mut digest_first_pass = Sha256::new();
    for pass in 0..3 {
        for (_, q) in &compiled {
            let t0 = Instant::now();
            let resp = idx.query(&mut ws, q, SearchBudget { candidate_limit: 150 })?;
            let dt = t0.elapsed().as_nanos();
            query_ns.push(dt);
            if pass == 0 {
                for h in &resp.hits {
                    digest_first_pass.update(h.source.doc_id.to_le_bytes());
                    digest_first_pass.update(h.score_bits.to_le_bytes());
                }
            }
        }
    }
    let query_digest_hex = hex(&digest_first_pass.finalize());
    let mem_end = memory_snapshot();

    ensure!(query_ns.len() > 0, "no queries timed");
    let (p50, p95, p99) = percentiles_ms(&mut query_ns);

    let out = json!({
        "engine": "Frozen GENESIS (genesis-standalone-v01)",
        "workload": workload,
        "document_count": docs.len(),
        "query_samples": query_ns.len(),
        "write_bundle_ms": write_ms,
        "artifact_bytes": artifact_bytes,
        "artifact_sha256": artifact_sha,
        "cold_first_open_ms": cold_open_ms,
        "warm_reopen_ms": warm_open_ms,
        "acquire_p50_ms": p50,
        "acquire_p95_ms": p95,
        "acquire_p99_ms": p99,
        "query_parity_sha256": query_digest_hex,
        "memory_start": mem_start,
        "memory_after_cold_open": mem_after_cold_open,
        "memory_end": mem_end
    });
    if let Some(p) = out_json.parent() {
        fs::create_dir_all(p)?;
    }
    fs::write(&out_json, serde_json::to_vec_pretty(&out)?)?;
    // Remove large temp bundle cleanly after measurement
    let _ = fs::remove_file(&artifact_path);
    println!("{}", serde_json::to_string_pretty(&out)?);
    Ok(())
}

fn percentiles_ms(samples: &mut [u128]) -> (f64, f64, f64) {
    samples.sort_unstable();
    let n = samples.len();
    let pick = |num: usize, den: usize| -> f64 {
        let idx = ((n - 1) * num) / den;
        samples[idx] as f64 / 1_000_000.0
    };
    (pick(50, 100), pick(95, 100), pick(99, 100))
}

fn sha256_file(path: &Path) -> Result<String> {
    let mut f = File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    loop {
        let n = f.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(hex(&hasher.finalize()))
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

#[derive(Clone)]
struct Rng(u64);
impl Rng {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E3779B97F4A7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58476D1CE4E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D049BB133111EB);
        z ^ (z >> 31)
    }
    fn unit(&mut self) -> f64 {
        (self.next() >> 11) as f64 / (1u64 << 53) as f64
    }
}

fn scale_corpus(docs: usize, len: usize, seed: u64) -> Vec<(u64, String, String)> {
    const VOCAB: usize = 50_000;
    let mut rng = Rng(seed);
    let mut out = Vec::with_capacity(docs);
    for doc in 0..docs {
        let mut tokens: Vec<String> = (0..len)
            .map(|_| scale_term(((VOCAB as f64).powf(rng.unit()) as usize).min(VOCAB - 1)))
            .collect();
        if rng.unit() < 0.1 {
            let repeated = scale_term(((VOCAB as f64).powf(rng.unit()) as usize).min(VOCAB - 1));
            for _ in 0..4 {
                let position = rng.next() as usize % len;
                tokens[position] = repeated.clone();
            }
        }
        if rng.unit() < 0.05 {
            let position = rng.next() as usize % len;
            tokens[position] = format!("c{}-{}", doc % 997, rng.next() % 90 + 10);
        }
        out.push((doc as u64, String::new(), tokens.join(" ")));
    }
    out
}

fn scale_term(mut id: usize) -> String {
    const BASE36: &[u8] = b"0123456789abcdefghijklmnopqrstuvwxyz";
    let mut bytes = Vec::with_capacity(8);
    loop {
        bytes.push(BASE36[id % 36]);
        id /= 36;
        if id == 0 {
            break;
        }
    }
    bytes.reverse();
    let mut term = String::with_capacity(bytes.len() + 1);
    term.push('t');
    term.push_str(std::str::from_utf8(&bytes).unwrap());
    term
}

fn scale_queries(corpus: &[(u64, String, String)], groups: usize, count: usize, seed: u64) -> Vec<(String, String)> {
    let mut rng = Rng(seed ^ 0xABCD_EF01);
    (0..count)
        .map(|i| {
            let doc = (rng.next() as usize) % corpus.len();
            let words: Vec<&str> = corpus[doc].2.split(' ').collect();
            let text = (0..groups)
                .map(|_| words[(rng.next() as usize) % words.len()])
                .collect::<Vec<_>>()
                .join(" ");
            (format!("Q-{i:05}"), text)
        })
        .collect()
}

#[derive(Serialize)]
struct MemorySnapshot {
    private_bytes: u64,
    working_set_bytes: u64,
    peak_working_set_bytes: u64,
    page_faults: u32,
}

#[cfg(windows)]
#[repr(C)]
struct ProcessMemoryCountersEx {
    cb: u32,
    page_fault_count: u32,
    peak_working_set_size: usize,
    working_set_size: usize,
    quota_peak_paged_pool_usage: usize,
    quota_paged_pool_usage: usize,
    quota_peak_non_paged_pool_usage: usize,
    quota_non_paged_pool_usage: usize,
    pagefile_usage: usize,
    peak_pagefile_usage: usize,
    private_usage: usize,
}

#[cfg(windows)]
#[link(name = "kernel32")]
unsafe extern "system" {
    fn K32GetProcessMemoryInfo(process: isize, counters: *mut ProcessMemoryCountersEx, size: u32) -> i32;
}

#[cfg(windows)]
fn memory_snapshot() -> Option<MemorySnapshot> {
    let mut c = ProcessMemoryCountersEx {
        cb: std::mem::size_of::<ProcessMemoryCountersEx>() as u32,
        page_fault_count: 0,
        peak_working_set_size: 0,
        working_set_size: 0,
        quota_peak_paged_pool_usage: 0,
        quota_paged_pool_usage: 0,
        quota_peak_non_paged_pool_usage: 0,
        quota_non_paged_pool_usage: 0,
        pagefile_usage: 0,
        peak_pagefile_usage: 0,
        private_usage: 0,
    };
    let ok = unsafe {
        K32GetProcessMemoryInfo(
            -1_isize,
            &mut c,
            std::mem::size_of::<ProcessMemoryCountersEx>() as u32,
        )
    };
    (ok != 0).then_some(MemorySnapshot {
        private_bytes: c.private_usage as u64,
        working_set_bytes: c.working_set_size as u64,
        peak_working_set_bytes: c.peak_working_set_size as u64,
        page_faults: c.page_fault_count,
    })
}

#[cfg(not(windows))]
fn memory_snapshot() -> Option<MemorySnapshot> {
    None
}
