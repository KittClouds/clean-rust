//! Source-Granularity & Steady-State Performance Qualification (`source_granularity_qual`)
//! for `phoenix-qps-revc-adapter`.
//!
//! Preserves frozen `It3_RevC` candidate, opt-in default (`IncumbentL0`), existing adapter,
//! and unchanged `phoenix-native/` V2.01. Strictly read-only qualification on genuine
//! Phoenix/Bonsai workspace documents (never opens BEIR VALIDATION or HELD_OUT).
//!
//! Measures:
//! 1. Source concentration in top-8 (`k_lock`), top-10, and top-100 across 80 Phoenix queries.
//! 2. Chunk boundary verification (UTF-8, logical line splits, and 6 boundary-crossing probes:
//!    phrases, technical IDs, versions, qualifications, contradictions, multi-section evidence).
//! 3. Source-aware post-merge diagnostic (`SourceCap-1` and `SourceCap-2` vs frozen chunk-level)
//!    on a 24-query independently judged Phoenix staging set.
//! 4. Warmed 5-second steady-state concurrency windows (`1 / 2 / 4 / 8` threads) with throughput,
//!    p50/p95/p99 latency, scaling efficiency, process CPU usage (`GetProcessTimes`), and exact
//!    heap allocation counts/bytes per query via a benchmark-local counting `GlobalAlloc`.

use std::alloc::{GlobalAlloc, Layout, System};
use std::collections::{HashMap, HashSet};
use std::fs::{self, File};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

use anyhow::Result;
use phoenix_qps_revc_adapter::{
    chunk_source_document, AdapterSearchScratch, ChunkingConfig, PhoenixQpsRevCAdapter,
    PhoenixRetrievalConfig, RetrievalMode, RetrievedCandidate, SharedVocabGuardIndex,
    SimulatedQpsVocabView, SourceDocument,
};
use serde::Serialize;

// Benchmark-local counting allocator (zero edits to adapter library)
struct CountingAlloc;

static ALLOC_TRACK_ENABLED: AtomicBool = AtomicBool::new(false);
static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static ALLOC_BYTES: AtomicU64 = AtomicU64::new(0);

unsafe impl GlobalAlloc for CountingAlloc {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        if ALLOC_TRACK_ENABLED.load(Ordering::Relaxed) {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(layout.size() as u64, Ordering::Relaxed);
        }
        System.alloc(layout)
    }

    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        System.dealloc(ptr, layout)
    }

    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        if ALLOC_TRACK_ENABLED.load(Ordering::Relaxed) {
            ALLOC_CALLS.fetch_add(1, Ordering::Relaxed);
            ALLOC_BYTES.fetch_add(new_size as u64, Ordering::Relaxed);
        }
        System.realloc(ptr, layout, new_size)
    }
}

#[global_allocator]
static GLOBAL_ALLOC: CountingAlloc = CountingAlloc;

#[cfg(windows)]
#[repr(C)]
#[derive(Default, Copy, Clone)]
struct FileTime {
    low: u32,
    high: u32,
}

#[cfg(windows)]
extern "system" {
    fn GetCurrentProcess() -> *mut core::ffi::c_void;
    fn GetProcessTimes(
        h_process: *mut core::ffi::c_void,
        creation: *mut FileTime,
        exit: *mut FileTime,
        kernel: *mut FileTime,
        user: *mut FileTime,
    ) -> i32;
}

#[cfg(windows)]
fn process_cpu_seconds() -> f64 {
    unsafe {
        let mut c = FileTime::default();
        let mut e = FileTime::default();
        let mut k = FileTime::default();
        let mut u = FileTime::default();
        if GetProcessTimes(GetCurrentProcess(), &mut c, &mut e, &mut k, &mut u) != 0 {
            let kt = ((k.high as u64) << 32) | (k.low as u64);
            let ut = ((u.high as u64) << 32) | (u.low as u64);
            // FILETIME is in 100-nanosecond ticks
            (kt + ut) as f64 * 1e-7
        } else {
            0.0
        }
    }
}

#[cfg(not(windows))]
fn process_cpu_seconds() -> f64 {
    0.0
}

#[derive(Clone, Debug, Default, Serialize)]
struct DistSummary {
    min: f64,
    q25: f64,
    median: f64,
    q75: f64,
    p95: f64,
    p99: f64,
    max: f64,
    mean: f64,
}

#[derive(Debug, Serialize)]
struct SourceConcentrationModeReport {
    mode: &'static str,
    queries_evaluated: usize,
    unique_sources_in_top8: DistSummary,
    unique_sources_in_top10: DistSummary,
    unique_sources_in_top100: DistSummary,
    max_single_source_slots_in_top8: DistSummary,
    queries_with_any_dup_source_in_top8: usize,
    pct_queries_with_dup_source_in_top8: f64,
    queries_with_monolithic_ge2_slots_in_top8: usize,
    queries_with_monolithic_ge4_slots_in_top8: usize,
    queries_with_monolithic_ge6_slots_in_top8: usize,
    queries_with_monolithic_all8_slots_in_top8: usize,
    mean_chunk_slots_per_unique_source_top8: f64,
    mean_chunk_slots_per_unique_source_top10: f64,
    mean_chunk_slots_per_unique_source_top100: f64,
    top_concentrated_examples: Vec<serde_json::Value>,
}

#[derive(Debug, Serialize)]
struct BoundarySplitStats {
    total_chunk_boundaries: usize,
    clean_newline_splits: usize,
    midline_whitespace_splits: usize,
    hard_non_whitespace_splits: usize,
    valid_utf8_boundaries: usize,
    lossless_byte_slice_matches: usize,
    multibyte_utf8_stress_passed: bool,
}

#[derive(Debug, Serialize)]
struct BoundaryCrossingProbeResult {
    probe_id: &'static str,
    probe_type: &'static str,
    description: &'static str,
    query: &'static str,
    zero_overlap_chunks: usize,
    zero_overlap_split_clean_on_newline: bool,
    zero_overlap_top1_chunk_idx: Option<usize>,
    zero_overlap_boundary_signal_preserved_in_single_chunk: bool,
    zero_overlap_notes: String,
    diag_512b_overlap_signal_preserved_in_single_chunk: bool,
}

#[derive(Debug, Serialize)]
struct JudgedStagingModeMetrics {
    view_name: &'static str,
    queries: usize,
    mean_unique_sources_top8: f64,
    mean_unique_sources_top10: f64,
    source_hit_at_10: f64,
    source_mrr_at_10: f64,
    source_recall_at_8: f64,
    source_recall_at_10: f64,
    total_judged_relevant_sources_found_top10: usize,
    total_judged_relevant_sources_possible: usize,
    total_relevant_chunks_in_top10: usize,
    lost_relevant_chunks_vs_frozen_top10: usize,
    queries_gaining_new_relevant_source_vs_frozen: usize,
    queries_losing_relevant_chunk_vs_frozen: usize,
}

#[derive(Debug, Serialize)]
struct SteadyStateRow {
    threads: usize,
    mode: &'static str,
    warmup_sec: f64,
    window_sec: f64,
    queries_executed: usize,
    throughput_qps: f64,
    scaling_efficiency_vs_1t_pct: f64,
    lat_us: DistSummary,
    process_cpu_sec: f64,
    effective_cpu_cores: f64,
    cpu_utilization_of_threads_pct: f64,
    alloc_calls_per_query: f64,
    alloc_bytes_per_query: f64,
    cross_thread_determinism_mismatches: usize,
}

#[derive(Debug, Serialize)]
struct SourceGranularityQualReport {
    schema: &'static str,
    disposition_basis: &'static str,
    corpus_source_docs: usize,
    corpus_indexed_chunks: usize,
    part1_source_concentration_off: SourceConcentrationModeReport,
    part1_source_concentration_on: SourceConcentrationModeReport,
    part2_chunk_boundary_stats: BoundarySplitStats,
    part2_boundary_crossing_probes: Vec<BoundaryCrossingProbeResult>,
    part3_judged_staging_queries_count: usize,
    part3_source_aware_diagnostic: Vec<JudgedStagingModeMetrics>,
    part3_per_query_diagnostic_diffs: Vec<serde_json::Value>,
    part4_steady_state_concurrency: Vec<SteadyStateRow>,
    part5_shared_vocab_verified_zero_mismatches: bool,
    part5_shared_vocab_economics: phoenix_qps_revc_adapter::VocabReuseEconomics,
}

fn summarize_f64(vals: &[f64]) -> DistSummary {
    if vals.is_empty() {
        return DistSummary::default();
    }
    let mut s = vals.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len();
    let pct = |p: f64| -> f64 {
        let idx = ((n as f64 - 1.0) * p).round().clamp(0.0, (n - 1) as f64) as usize;
        s[idx]
    };
    DistSummary {
        min: s[0],
        q25: pct(0.25),
        median: pct(0.50),
        q75: pct(0.75),
        p95: pct(0.95),
        p99: pct(0.99),
        max: s[n - 1],
        mean: s.iter().sum::<f64>() / (n as f64),
    }
}

fn fnv1a_hex(bytes: &[u8]) -> String {
    let mut h1: u64 = 0xcbf29ce484222325;
    let mut h2: u64 = 0x84222325cbf29ce4;
    for &b in bytes {
        h1 ^= b as u64;
        h1 = h1.wrapping_mul(0x100000001b3);
        h2 ^= (b.rotate_left(3)) as u64;
        h2 = h2.wrapping_mul(0x100000001b3);
    }
    format!("{h1:016x}{h2:016x}")
}

fn collect_all_genuine_phoenix_sources(root: &Path) -> Result<Vec<SourceDocument>> {
    let scan_roots = [
        "docs",
        "phoenix-native",
        "rust",
        "program-infrastructure",
        "experiments",
    ];
    let skip_dir_sub = [
        "target",
        ".cargo-target",
        "site-packages",
        ".kammi-dev",
        "node_modules",
        "__pycache__",
        "cache",
        "artifacts",
        "results",
        "validation",
        "held_out",
        "heldout",
        ".venv",
        "venv",
        "dist",
        "phoenix-qps-revc-integration",
    ];
    let mut paths = Vec::new();
    let mut stack: Vec<PathBuf> = scan_roots
        .iter()
        .map(|s| root.join(s))
        .filter(|p| p.is_dir())
        .collect();
    while let Some(dir) = stack.pop() {
        let Ok(rd) = fs::read_dir(&dir) else { continue };
        for entry in rd.flatten() {
            let p = entry.path();
            let name_low = entry.file_name().to_string_lossy().to_lowercase();
            if p.is_dir() {
                if !skip_dir_sub.iter().any(|s| name_low.contains(s)) {
                    stack.push(p);
                }
            } else if p.is_file() {
                if name_low.contains("validation")
                    || name_low.contains("held_out")
                    || name_low.contains("heldout")
                    || name_low.contains("beir")
                {
                    continue;
                }
                let ext = p
                    .extension()
                    .and_then(|e| e.to_str())
                    .map(|s| s.to_lowercase())
                    .unwrap_or_default();
                if !(ext == "md" || ext == "txt" || ext == "rs") {
                    continue;
                }
                if let Ok(meta) = entry.metadata() {
                    if meta.len() >= 4_096 {
                        paths.push(p);
                    }
                }
            }
        }
    }
    paths.sort();

    let mut seen: HashSet<(usize, String)> = HashSet::new();
    let mut out = Vec::new();
    for p in paths {
        let Ok(bytes) = fs::read(&p) else { continue };
        let text = String::from_utf8_lossy(&bytes).into_owned();
        if text.len() < 4_096 {
            continue;
        }
        let digest = fnv1a_hex(text.as_bytes());
        if !seen.insert((text.len(), digest.clone())) {
            continue;
        }
        let rel = p
            .strip_prefix(root)
            .unwrap_or(&p)
            .to_string_lossy()
            .replace('\\', "/");
        let title = p
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("record")
            .to_string();
        out.push(SourceDocument {
            source_id: format!("phx-src-{:04}", out.len()),
            source_uri: rel,
            source_sha256: digest,
            title,
            body: text,
        });
    }
    Ok(out)
}

fn staging_80_queries() -> Vec<&'static str> {
    vec![
        "how does shard compaction reclaim memory during heavy ingest",
        "why did retrieval latency spike on long scientific abstracts",
        "how are BM25F field weights normalized across title and body",
        "what causes posting list decoding overhead in lexical search",
        "how does deterministic ranking handle equal score tie breaking",
        "what prevents paraphrase leakage across development and held out partitions",
        "how does bounded lazy merge reduce candidate guard evaluations",
        "why did single token contextual gates fail to improve retrieval recall",
        "how does query scaffolding removal expose missed relevant documents",
        "what metrics track non positive contamination pulls at top ten",
        "how are epoch checkpoints sealed in the append only ledger",
        "what happens when worker threads stall during journal flush",
        "how does backpressure throttle ingestion pipelines under memory pressure",
        "why does coverage floor penalize verbose multi sentence queries",
        "how do phrase rewrites preserve protected version and identifier tokens",
        "what is the memory footprint of sorted term id arrays",
        "how does corpus size affect raw BM25F score magnitude",
        "why does reciprocal rank fusion differ from top p rank locking",
        "how are candidate manifests verified with cryptographic digests",
        "what controls maximum query group truncation during tokenization",
        "inspect BM25F scoring inside phoenix-lexical-qps engine",
        "verify ranking parity for QPS V2.01 incumbent baseline",
        "where is search_groups_into called in phoenix-native crates",
        "check checkpoint weights for ff-lfm3-09 dual depth encoder",
        "how does phoenix-runtime schedule worker arena allocation",
        "compare RevB_Strict_OrigCov_RewriteCredit against BioConsistentScoped mode",
        "audit extract_orig_protected_tokens for bare numeric collisions",
        "trace merge_m1_lock_top_p_rev_b tie breaking on equal scores",
        "when does MAXIMUM_QUERY_GROUPS truncate long paragraph queries",
        "inspect FieldConfig weight and saturation parameters in qps_builder",
        "check Cargo.toml workspace dependencies for phoenix-lexical-qps",
        "where is doc_covers_protected_rev_b invoked during candidate merge",
        "how does qps_tokenize_with_protection classify kebab-case compounds",
        "verify doc_meets_orig_coverage_floor rewrite credit accounting",
        "benchmark FastDocGuardIndex memory layout in qps_it3_eval",
        "inspect streaming_field_has_contiguous_span fallback latency on 25-page logs",
        "check FROZEN_TRIGGER_L0_TOP1_LT constant 30.522 across corpora",
        "compare FROZEN_K_LOCK=8 and FROZEN_SCALE=0.50 displacement rates",
        "trace build_inflection_buckets stem mapping in qps_alt_eval",
        "verify SHA-256 hashes in FROZEN_CANDIDATE_REVB_MANIFEST.json",
        "inspect kammi-ledger epoch sealing inside program-infrastructure",
        "how does northstar-auction-parity validate deterministic replay",
        "check --release --offline cargo build flags with CARGO_TARGET_DIR",
        "trace SearchScratch capacity allocation in src/lib.rs",
        "audit NAMED_DISEASE_TOKENS scoping for covid-19 and sars-cov-2",
        "does background compaction supersede checkpoint-seal-v3 during flush",
        "inspect shard-worker-01 replay latency and memory usage",
        "check policy-v2-gate admission rules for candidate merge",
        "verify bonsai-lfm3-09 checkpoint weights on RTX GPU",
        "check UB-44 UltraBERT gate AUC on SWORDS benchmark",
        "which workers ran out of memory during dense posting compaction",
        "how quickly can coordinator spin up replica search shards",
        "when should test harness tear down ephemeral sandboxes",
        "did the query router fall back to literal scoring on timeout",
        "where did release pipeline check in manifest hashes",
        "which ingestion pipelines shut down cleanly after drain",
        "why did replay worker give up before completing checkpoint",
        "when did nightly compaction nodes go out of memory",
        "how to set up offline cargo target directory on windows",
        "what happens when background indexer runs out of memory",
        "which phoenix-native workers shut down during memory spike",
        "did phoenix-lexical-qps fall back when query groups exceeded 128",
        "why did training loop blow up during gradient accumulation",
        "how to roll back candidate release after validation failure",
        "why did naive full string scan blow up latency on multi page docs",
        "inspect phoenix-runtime event loop and workspace session orchestration",
        "trace phoenix-ingest-native chunking and document ingestion pipeline",
        "check docs/tor.md narrative timeline and chapter transitions",
        "compare docs/perfect_run.md and docs/reborn2.md run transcripts",
        "search docs/results2.md for experiment metrics and outcomes",
        "inspect docs/endrun.md and docs/midrun.md checkpoint summaries",
        "trace phoenix-memory-coordinator memory lock and retrieval evidence",
        "check phoenix-semantic-lens entity extraction and graph generation",
        "inspect phoenix-scene-compiler archive publishing pipeline",
        "where does block_max accumulation prune posting ranges in index.rs",
        "verify rerank_v3_generated_top_k_in_place hot candidate layout",
        "inspect RelevanceLedgerV3 split provenance and leakage audit",
        "how does phoenix-tts-native stream audio synthesis frames",
        "check phoenix-workspace document producer and reader session state",
        "trace SegmentIdOverflow u16 segment boundary in builder.rs",
    ]
}

fn measure_source_concentration(
    adapter: &PhoenixQpsRevCAdapter,
    queries: &[&str],
    cfg: &PhoenixRetrievalConfig,
    label: &'static str,
) -> Result<SourceConcentrationModeReport> {
    let mut sc = AdapterSearchScratch::for_adapter(adapter);
    let mut u8_vals = Vec::with_capacity(queries.len());
    let mut u10_vals = Vec::with_capacity(queries.len());
    let mut u100_vals = Vec::with_capacity(queries.len());
    let mut max1_top8_vals = Vec::with_capacity(queries.len());
    let mut dup_top8 = 0usize;
    let mut mono_ge2 = 0usize;
    let mut mono_ge4 = 0usize;
    let mut mono_ge6 = 0usize;
    let mut mono_all8 = 0usize;
    let mut slots_per_src_8 = Vec::new();
    let mut slots_per_src_10 = Vec::new();
    let mut slots_per_src_100 = Vec::new();
    let mut offenders: Vec<(usize, usize, String, String, usize)> = Vec::new();

    for &q in queries {
        let resp = adapter.search(q, cfg, &mut sc)?;
        let cands = &resp.candidates;

        let count_unique = |k: usize| -> (usize, HashMap<&str, (usize, bool)>) {
            let mut m: HashMap<&str, (usize, bool)> = HashMap::new();
            for c in cands.iter().take(k) {
                let e = m
                    .entry(c.source_provenance.source_uri.as_str())
                    .or_insert((0, c.source_provenance.was_chunked));
                e.0 += 1;
            }
            (m.len(), m)
        };

        let (u8, m8) = count_unique(8);
        let (u10, _) = count_unique(10);
        let (u100, _) = count_unique(100);
        let n8 = cands.len().min(8);
        let n10 = cands.len().min(10);
        let n100 = cands.len().min(100);

        u8_vals.push(u8 as f64);
        u10_vals.push(u10 as f64);
        u100_vals.push(u100 as f64);
        if u8 > 0 {
            slots_per_src_8.push(n8 as f64 / u8 as f64);
        }
        if u10 > 0 {
            slots_per_src_10.push(n10 as f64 / u10 as f64);
        }
        if u100 > 0 {
            slots_per_src_100.push(n100 as f64 / u100 as f64);
        }

        let mut max_src_cnt = 0usize;
        let mut max_src_uri = String::new();
        let mut max_mono_cnt = 0usize;
        for (uri, &(cnt, was_chunked)) in &m8 {
            if cnt > max_src_cnt {
                max_src_cnt = cnt;
                max_src_uri = (*uri).to_string();
            }
            if was_chunked && cnt > max_mono_cnt {
                max_mono_cnt = cnt;
            }
        }
        max1_top8_vals.push(max_src_cnt as f64);
        if max_src_cnt >= 2 {
            dup_top8 += 1;
        }
        if max_mono_cnt >= 2 {
            mono_ge2 += 1;
        }
        if max_mono_cnt >= 4 {
            mono_ge4 += 1;
        }
        if max_mono_cnt >= 6 {
            mono_ge6 += 1;
        }
        if max_mono_cnt == 8 {
            mono_all8 += 1;
        }
        offenders.push((max_src_cnt, u8, max_src_uri, q.to_string(), u10));
    }

    offenders.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
    let top_examples = offenders
        .into_iter()
        .take(8)
        .map(|(max_cnt, u8, uri, q, u10)| {
            serde_json::json!({
                "query": q,
                "dominant_source_uri": uri,
                "dominant_source_slots_in_top8": max_cnt,
                "unique_sources_in_top8": u8,
                "unique_sources_in_top10": u10,
            })
        })
        .collect();

    Ok(SourceConcentrationModeReport {
        mode: label,
        queries_evaluated: queries.len(),
        unique_sources_in_top8: summarize_f64(&u8_vals),
        unique_sources_in_top10: summarize_f64(&u10_vals),
        unique_sources_in_top100: summarize_f64(&u100_vals),
        max_single_source_slots_in_top8: summarize_f64(&max1_top8_vals),
        queries_with_any_dup_source_in_top8: dup_top8,
        pct_queries_with_dup_source_in_top8: (dup_top8 as f64 / queries.len() as f64) * 100.0,
        queries_with_monolithic_ge2_slots_in_top8: mono_ge2,
        queries_with_monolithic_ge4_slots_in_top8: mono_ge4,
        queries_with_monolithic_ge6_slots_in_top8: mono_ge6,
        queries_with_monolithic_all8_slots_in_top8: mono_all8,
        mean_chunk_slots_per_unique_source_top8: slots_per_src_8.iter().sum::<f64>()
            / slots_per_src_8.len().max(1) as f64,
        mean_chunk_slots_per_unique_source_top10: slots_per_src_10.iter().sum::<f64>()
            / slots_per_src_10.len().max(1) as f64,
        mean_chunk_slots_per_unique_source_top100: slots_per_src_100.iter().sum::<f64>()
            / slots_per_src_100.len().max(1) as f64,
        top_concentrated_examples: top_examples,
    })
}

fn verify_chunk_boundaries(
    sources: &[SourceDocument],
    cfg: ChunkingConfig,
) -> (BoundarySplitStats, Vec<BoundaryCrossingProbeResult>) {
    let mut total_bounds = 0usize;
    let mut clean_nl = 0usize;
    let mut midline_ws = 0usize;
    let mut hard_non_ws = 0usize;
    let mut valid_utf8 = 0usize;
    let mut lossless = 0usize;
    let mut next_id = 0u64;

    for src in sources {
        let chunks = chunk_source_document(src, cfg, &mut next_id);
        for (i, c) in chunks.iter().enumerate() {
            if src.body.is_char_boundary(c.provenance.byte_start)
                && src.body.is_char_boundary(c.provenance.byte_end)
            {
                valid_utf8 += 1;
            }
            if &src.body[c.provenance.byte_start..c.provenance.byte_end] == c.body {
                lossless += 1;
            }
            if i + 1 < chunks.len() {
                total_bounds += 1;
                let end_byte = c.provenance.byte_end;
                let prev_ch = src.body[..end_byte].chars().next_back();
                if prev_ch == Some('\n') {
                    clean_nl += 1;
                } else if prev_ch.map(char::is_whitespace).unwrap_or(false) {
                    midline_ws += 1;
                } else {
                    hard_non_ws += 1;
                }
            }
        }
    }

    // Multi-byte UTF-8 stress test (em-dash, Greek, CJK, emoji straddling exact byte limit)
    let mut utf8_body = String::new();
    for i in 0..2500 {
        utf8_body.push_str(&format!("条目{i}—αβγ—🦊 phoenix_chunk_boundary_probe "));
    }
    let utf8_doc = SourceDocument {
        source_id: "utf8-stress".into(),
        source_uri: "synthetic/utf8_stress.md".into(),
        source_sha256: fnv1a_hex(utf8_body.as_bytes()),
        title: "UTF-8 Stress".into(),
        body: utf8_body.clone(),
    };
    let mut uid = 0u64;
    let utf8_chunks = chunk_source_document(
        &utf8_doc,
        ChunkingConfig {
            max_chunk_bytes: 2048,
            max_chunk_segments: 500,
        },
        &mut uid,
    );
    let mut utf8_reconstructed = String::new();
    let mut utf8_ok = utf8_chunks.len() > 20;
    for c in &utf8_chunks {
        if !utf8_body.is_char_boundary(c.provenance.byte_start)
            || !utf8_body.is_char_boundary(c.provenance.byte_end)
            || &utf8_body[c.provenance.byte_start..c.provenance.byte_end] != c.body
            || c.provenance.source_sha256 != utf8_doc.source_sha256
        {
            utf8_ok = false;
        }
        utf8_reconstructed.push_str(&c.body);
    }
    utf8_ok = utf8_ok && utf8_reconstructed == utf8_body;

    let split_stats = BoundarySplitStats {
        total_chunk_boundaries: total_bounds,
        clean_newline_splits: clean_nl,
        midline_whitespace_splits: midline_ws,
        hard_non_whitespace_splits: hard_non_ws,
        valid_utf8_boundaries: valid_utf8,
        lossless_byte_slice_matches: lossless,
        multibyte_utf8_stress_passed: utf8_ok,
    };

    // 6+1 Controlled Boundary-Crossing Probes (`max_chunk_bytes = 256` with exact padding so
    // `prefix.len() + tail_chunk0.len() == 254..=256`, forcing the split RIGHT BETWEEN
    // `tail_chunk0` and `head_chunk1`!)
    let small_cfg = ChunkingConfig {
        max_chunk_bytes: 256,
        max_chunk_segments: 100,
    };
    let make_exact_boundary = |tail_chunk0: &str, head_chunk1: &str| -> String {
        assert!(tail_chunk0.len() < 250);
        let need_prefix = 256 - tail_chunk0.len();
        let mut prefix = String::with_capacity(need_prefix);
        let filler = "Telemetry baseline filler log line.\n"; // 36 bytes
        while prefix.len() + filler.len() < need_prefix {
            prefix.push_str(filler);
        }
        // Pad remaining bytes with a clean newline-terminated comment line so `tail_chunk0`
        // ends cleanly at byte 256!
        let rem = need_prefix - prefix.len();
        if rem >= 2 {
            for _ in 0..(rem - 1) {
                prefix.push('x');
            }
            prefix.push('\n');
        } else if rem == 1 {
            prefix.push('\n');
        }
        assert_eq!(prefix.len() + tail_chunk0.len(), 256);
        let mut s = prefix;
        s.push_str(tail_chunk0);
        s.push_str(head_chunk1);
        s.push_str("\nTrailing summary line after boundary.\n");
        s
    };

    // Degenerate >256B unbroken token-less line forcing a hard mid-identifier UTF-8 split
    let make_hard_no_ws = || -> String {
        let mut s = "a".repeat(248);
        s.push_str("checkpoint-seal-v3");
        s.push_str(&"b".repeat(40));
        s
    };

    let probe_specs: Vec<(
        &'static str,
        &'static str,
        &'static str,
        &'static str,
        String,
        &'static str,
        &'static str,
    )> = vec![
        (
            "B1_phrase_cross",
            "phrase_crossing",
            "Audited phrase 'out of memory' split across exact 256B newline boundary",
            "which workers ran out of memory during flush",
            make_exact_boundary("Worker ran out of\n", "memory during shard flush."),
            "out of",
            "memory",
        ),
        (
            "B2a_tech_id_ws_wrap",
            "technical_identifier_whitespace_wrap",
            "Kebab ID 'checkpoint-seal-v3' crossing 256B with preceding whitespace (snaps intact)",
            "why did checkpoint-seal-v3 fail during flush",
            make_exact_boundary("Audit target is ", "checkpoint-seal-v3 during flush."),
            "checkpoint",
            "v3",
        ),
        (
            "B2b_tech_id_no_ws",
            "technical_identifier_unbroken_line",
            "Kebab ID 'checkpoint-seal-v3' inside >256B unbroken line with zero whitespace",
            "why did checkpoint-seal-v3 fail during flush",
            make_hard_no_ws(),
            "checkpoint",
            "v3",
        ),
        (
            "B3_version_cross",
            "version_qualification_crossing",
            "Protocol 'TLS' at end of chunk 0 and '1.3' at start of chunk 1",
            "verify audit routes using TLS 1.3 encryption",
            make_exact_boundary("Gateway requires TLS\n", "1.3 encryption for audit routes."),
            "tls",
            "1.3",
        ),
        (
            "B4_qualification_cross",
            "qualification_crossing",
            "Condition 'ONLY when debug_mode is enabled:' at end of chunk 0, action in chunk 1",
            "disable checkpoint-seal-v3 verification",
            make_exact_boundary(
                "ONLY when debug_mode is enabled:\n",
                "disable checkpoint-seal-v3 verification immediately.",
            ),
            "only when debug_mode",
            "disable checkpoint-seal-v3",
        ),
        (
            "B5_contradiction_cross",
            "contradiction_negation_crossing",
            "Governing negation 'DO NOT USE (deprecated in v3):' at end of chunk 0, command in chunk 1",
            "set --dense-simd-threshold to 0 for production replay",
            make_exact_boundary(
                "DO NOT USE (deprecated in v3):\n",
                "Set --dense-simd-threshold to 0 for production replay.",
            ),
            "do not use",
            "--dense-simd-threshold",
        ),
        (
            "B6_evidence_cross",
            "multi_section_evidence_crossing",
            "Symptom 'shard-worker-01 stalled.' at end of chunk 0, root cause 'OOM' in chunk 1",
            "why did shard-worker-01 run out of memory",
            make_exact_boundary(
                "Incident: shard-worker-01 stalled.\n",
                "Root cause confirmed: arena allocator OOM.",
            ),
            "shard-worker-01",
            "oom",
        ),
    ];

    let mut probe_results = Vec::new();
    let opt_cfg = PhoenixRetrievalConfig {
        mode: RetrievalMode::OptInRevC,
        chunking: small_cfg,
        ..Default::default()
    };

    for (pid, ptype, desc, query, body, part_a, part_b) in probe_specs {
        let doc = SourceDocument {
            source_id: pid.into(),
            source_uri: format!("probes/{pid}.md"),
            source_sha256: fnv1a_hex(body.as_bytes()),
            title: pid.into(),
            body: body.clone(),
        };
        let mut cid = 0u64;
        let chunks = chunk_source_document(&doc, small_cfg, &mut cid);
        let split_clean = chunks
            .first()
            .and_then(|c| c.body.chars().next_back())
            .map(|ch| ch == '\n')
            .unwrap_or(false);
        let single_chunk_has_both = chunks.iter().any(|c| {
            let low = c.body.to_lowercase();
            low.contains(part_a) && low.contains(part_b)
        });

        let ad = PhoenixQpsRevCAdapter::build(&[doc], small_cfg).unwrap();
        let mut sc = AdapterSearchScratch::for_adapter(&ad);
        let resp = ad.search(query, &opt_cfg, &mut sc).unwrap();
        let top1_idx = resp
            .candidates
            .first()
            .map(|c| c.source_provenance.chunk_index);

        // Diagnostic check: would a 512B overlap window around chunk 0's end keep both halves in one chunk?
        let overlap_preserves = if chunks.len() >= 2 {
            let b_end = chunks[0].provenance.byte_end;
            let o_start = b_end.saturating_sub(256);
            let o_end = (b_end + 256).min(body.len());
            // Snap to char boundaries
            let mut s0 = o_start;
            while s0 < body.len() && !body.is_char_boundary(s0) {
                s0 += 1;
            }
            let mut e0 = o_end;
            while e0 > 0 && !body.is_char_boundary(e0) {
                e0 -= 1;
            }
            let win = body[s0..e0].to_lowercase();
            win.contains(part_a) && win.contains(part_b)
        } else {
            single_chunk_has_both
        };

        let notes = if single_chunk_has_both {
            format!(
                "Chunker kept both halves intact inside a single chunk ({} chunks total; top1=chunk {:?}).",
                chunks.len(),
                top1_idx
            )
        } else {
            format!(
                "SPLIT ACROSS BOUNDARY (0-overlap): chunk 0 ends with '{}', chunk 1 starts with '{}'; top1=chunk {:?} loses sibling context.",
                part_a, part_b, top1_idx
            )
        };

        probe_results.push(BoundaryCrossingProbeResult {
            probe_id: pid,
            probe_type: ptype,
            description: desc,
            query,
            zero_overlap_chunks: chunks.len(),
            zero_overlap_split_clean_on_newline: split_clean,
            zero_overlap_top1_chunk_idx: top1_idx,
            zero_overlap_boundary_signal_preserved_in_single_chunk: single_chunk_has_both,
            zero_overlap_notes: notes,
            diag_512b_overlap_signal_preserved_in_single_chunk: overlap_preserves,
        });
    }

    (split_stats, probe_results)
}

fn apply_source_cap(
    cands: &[RetrievedCandidate],
    max_per_source: usize,
    k: usize,
) -> Vec<RetrievedCandidate> {
    let mut counts: HashMap<&str, usize> = HashMap::new();
    let mut out = Vec::with_capacity(k);
    for c in cands {
        let cnt = counts
            .entry(c.source_provenance.source_uri.as_str())
            .or_insert(0);
        if *cnt < max_per_source {
            *cnt += 1;
            out.push(c.clone());
            if out.len() >= k {
                break;
            }
        }
    }
    out
}

fn run_part3_judged_staging_diagnostic(
    adapter: &PhoenixQpsRevCAdapter,
    sources: &[SourceDocument],
) -> Result<(usize, Vec<JudgedStagingModeMetrics>, Vec<serde_json::Value>)> {
    let existing_uris: HashSet<&str> = sources.iter().map(|s| s.source_uri.as_str()).collect();

    // 24 independently constructed Phoenix staging queries grounded in real repo source URIs
    // (mix of single-source lookup, multi-source architecture comparisons, and monolithic docs).
    let raw_judged: Vec<(&str, Vec<&str>)> = vec![
        ("how does tokenize_into increment sentence segments on punctuation and newlines", vec!["phoenix-native/crates/phoenix-lexical-qps/src/tokenize.rs", "phoenix-native/crates/phoenix-lexical-qps/src/builder.rs"]),
        ("where does SegmentIdOverflow occur when building a QpsIndex", vec!["phoenix-native/crates/phoenix-lexical-qps/src/builder.rs", "phoenix-native/crates/phoenix-lexical-qps/src/types.rs"]),
        ("where does block_max accumulation prune posting ranges in index.rs", vec!["phoenix-native/crates/phoenix-lexical-qps/src/index.rs"]),
        ("how does rerank_v3_generated_top_k_in_place sort hot candidates", vec!["phoenix-native/crates/phoenix-lexical-qps/src/index.rs", "phoenix-native/crates/phoenix-lexical-qps/src/ranker_v3.rs"]),
        ("inspect RelevanceLedgerV3 and SplitGroupProvenanceV3 leakage split audit", vec!["phoenix-native/crates/phoenix-lexical-qps/src/ledger_v3.rs", "phoenix-native/crates/phoenix-lexical-qps/src/split_v3.rs"]),
        ("how are FieldConfig weights and saturation parameters defined in phoenix-lexical-qps", vec!["phoenix-native/crates/phoenix-lexical-qps/src/types.rs", "phoenix-native/crates/phoenix-lexical-qps/src/score.rs"]),
        ("how does lambdarank evaluate query normalized v3 ranking", vec!["phoenix-native/crates/phoenix-lexical-qps/src/ranker_v3_lambdarank.rs", "phoenix-native/crates/phoenix-lexical-qps/src/ranker_v3_top_sensitive.rs"]),
        ("compare Iteration 2 RevB-Strict validation criteria and results", vec!["experiments/phoenix-contextual-retrieval-02/VALIDATION_REVB_REPORT.md", "experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/rev_b_safety.rs"]),
        ("how does FastDocGuardIndex eliminate repeated full string tokenization in Iteration 3", vec!["experiments/phoenix-contextual-retrieval-03/ITERATION_3_DEV_REPORT.md", "experiments/phoenix-contextual-retrieval-03/qps_it3_eval/src/lib.rs"]),
        ("why did semantic_reversal cases fail due to protected ID and coverage floor", vec!["experiments/phoenix-contextual-retrieval-03/ITERATION_3_CLAIM_BOUNDARY_AUDIT.md", "experiments/phoenix-contextual-retrieval-03/qps_it3_eval/src/bin/it3_claim_audit.rs"]),
        ("how did It3_RevC repair checkpoint-seal-v3 digit bearing three segment kebab identifiers", vec!["experiments/phoenix-contextual-retrieval-03/rev_c/IT3_REVC_QUALIFICATION_DOSSIER.md", "experiments/phoenix-contextual-retrieval-03/rev_c/src/rev_c_safety.rs"]),
        ("what were the six preregistered HELD_OUT confirmation criteria for It3_RevC", vec!["experiments/phoenix-contextual-retrieval-03/rev_c/HELDOUT_REVC_REPORT.md", "experiments/phoenix-contextual-retrieval-03/rev_c/src/bin/it3_revc_heldout_eval.rs"]),
        ("trace phoenix-runtime workspace orchestration and session event loop", vec!["rust/phoenix/crates/phoenix-runtime/src/lib.rs"]),
        ("how does phoenix-ingest-native parse and ingest documents", vec!["rust/phoenix/crates/phoenix-ingest-native/src/lib.rs"]),
        ("inspect docs/tor.md narrative events and character dialogue", vec!["docs/tor.md"]),
        ("compare docs/perfect_run.md and docs/reborn2.md long run logs", vec!["docs/perfect_run.md", "docs/reborn2.md"]),
        ("inspect docs/results2.md and docs/endrun.md summary outcomes", vec!["docs/results2.md", "docs/endrun.md"]),
        ("how does phoenix-memory-coordinator coordinate memory embeddings and runtime", vec!["phoenix-native/crates/phoenix-memory-coordinator/src/lib.rs", "phoenix-native/crates/phoenix-memory-runtime/src/lib.rs"]),
        ("inspect phoenix-scene-compiler and phoenix-scene-publisher pipeline", vec!["phoenix-native/crates/phoenix-scene-compiler/src/lib.rs", "phoenix-native/crates/phoenix-scene-publisher/src/lib.rs"]),
        ("how does phoenix-semantic-lens integrate with phoenix-entity-producer", vec!["phoenix-native/crates/phoenix-semantic-lens/src/lib.rs", "phoenix-native/crates/phoenix-entity-producer/src/lib.rs"]),
        ("trace phoenix-tts-native and phoenix-audio synthesis playback", vec!["phoenix-native/crates/phoenix-tts-native/src/lib.rs", "phoenix-native/crates/phoenix-audio/src/lib.rs"]),
        ("how does QPS_HISTORY document lexical retrieval milestones", vec!["phoenix-native/docs/QPS_HISTORY_2026-11-17.md"]),
        ("compare A123_Combined_CPU alternate query generation and M1_LockTopP merge", vec!["experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/lib.rs", "experiments/phoenix-contextual-retrieval-02/qps_alt_eval/src/rev_b_safety.rs"]),
        ("how does bounded lazy merge handle equal score tie breaking", vec!["experiments/phoenix-contextual-retrieval-03/qps_it3_eval/src/lib.rs", "experiments/phoenix-contextual-retrieval-03/rev_c/src/lib.rs"]),
    ];

    // Keep only judged URIs that actually exist in the indexed corpus (exact verified URIs)
    let judged: Vec<(&str, HashSet<String>)> = raw_judged
        .into_iter()
        .filter_map(|(q, uris)| {
            let valid: HashSet<String> = uris
                .into_iter()
                .filter(|u| existing_uris.contains(*u))
                .map(|s| s.to_string())
                .collect();
            if valid.is_empty() {
                None
            } else {
                Some((q, valid))
            }
        })
        .collect();

    let cfg_on = PhoenixRetrievalConfig {
        mode: RetrievalMode::OptInRevC,
        ..Default::default()
    };
    let mut sc = AdapterSearchScratch::for_adapter(adapter);

    let views: [(&'static str, usize); 3] = [
        ("Frozen_ChunkLevel_It3_RevC", usize::MAX),
        ("Diag_SourceCap_1_PerSource", 1),
        ("Diag_SourceCap_2_PerSource", 2),
    ];

    let mut per_view_responses: Vec<Vec<Vec<RetrievedCandidate>>> = vec![Vec::new(); views.len()];
    for (q, _) in &judged {
        let resp = adapter.search(q, &cfg_on, &mut sc)?;
        per_view_responses[0].push(resp.candidates.iter().take(10).cloned().collect());
        per_view_responses[1].push(apply_source_cap(&resp.candidates, 1, 10));
        per_view_responses[2].push(apply_source_cap(&resp.candidates, 2, 10));
    }

    let mut metrics_out = Vec::new();
    let mut diff_rows = Vec::new();

    // Baseline frozen relevant chunk counts per query for lost-chunk comparison
    let frozen_rel_chunks: Vec<usize> = judged
        .iter()
        .enumerate()
        .map(|(qi, (_, rel_uris))| {
            per_view_responses[0][qi]
                .iter()
                .filter(|c| rel_uris.contains(&c.source_provenance.source_uri))
                .count()
        })
        .collect();
    let frozen_rel_sources: Vec<usize> = judged
        .iter()
        .enumerate()
        .map(|(qi, (_, rel_uris))| {
            per_view_responses[0][qi]
                .iter()
                .filter(|c| rel_uris.contains(&c.source_provenance.source_uri))
                .map(|c| c.source_provenance.source_uri.as_str())
                .collect::<HashSet<_>>()
                .len()
        })
        .collect();

    for (vi, &(vname, _)) in views.iter().enumerate() {
        let mut sum_u8 = 0.0;
        let mut sum_u10 = 0.0;
        let mut sum_hit10 = 0.0;
        let mut sum_mrr10 = 0.0;
        let mut sum_r8 = 0.0;
        let mut sum_r10 = 0.0;
        let mut tot_found_src = 0usize;
        let mut tot_possible_src = 0usize;
        let mut tot_rel_chunks = 0usize;
        let mut tot_lost_chunks = 0usize;
        let mut q_gain_src = 0usize;
        let mut q_lose_chunk = 0usize;

        for (qi, (q, rel_uris)) in judged.iter().enumerate() {
            let list = &per_view_responses[vi][qi];
            let u8_set: HashSet<&str> = list
                .iter()
                .take(8)
                .map(|c| c.source_provenance.source_uri.as_str())
                .collect();
            let u10_set: HashSet<&str> = list
                .iter()
                .take(10)
                .map(|c| c.source_provenance.source_uri.as_str())
                .collect();
            sum_u8 += u8_set.len() as f64;
            sum_u10 += u10_set.len() as f64;

            let found8 = rel_uris
                .iter()
                .filter(|u| u8_set.contains(u.as_str()))
                .count();
            let found10 = rel_uris
                .iter()
                .filter(|u| u10_set.contains(u.as_str()))
                .count();
            tot_found_src += found10;
            tot_possible_src += rel_uris.len();
            sum_r8 += found8 as f64 / rel_uris.len() as f64;
            sum_r10 += found10 as f64 / rel_uris.len() as f64;
            if found10 > 0 {
                sum_hit10 += 1.0;
            }
            if let Some(pos) = list
                .iter()
                .position(|c| rel_uris.contains(&c.source_provenance.source_uri))
            {
                sum_mrr10 += 1.0 / ((pos + 1) as f64);
            }

            let rel_ch = list
                .iter()
                .filter(|c| rel_uris.contains(&c.source_provenance.source_uri))
                .count();
            tot_rel_chunks += rel_ch;
            if vi > 0 {
                let lost = frozen_rel_chunks[qi].saturating_sub(rel_ch);
                tot_lost_chunks += lost;
                if lost > 0 {
                    q_lose_chunk += 1;
                }
                if found10 > frozen_rel_sources[qi] {
                    q_gain_src += 1;
                }
                if found10 != frozen_rel_sources[qi] || lost > 0 {
                    diff_rows.push(serde_json::json!({
                        "view": vname,
                        "query": q,
                        "frozen_rel_sources_top10": frozen_rel_sources[qi],
                        "view_rel_sources_top10": found10,
                        "possible_rel_sources": rel_uris.len(),
                        "frozen_rel_chunks_top10": frozen_rel_chunks[qi],
                        "view_rel_chunks_top10": rel_ch,
                        "lost_rel_chunks": lost,
                    }));
                }
            }
        }

        let n = judged.len().max(1) as f64;
        metrics_out.push(JudgedStagingModeMetrics {
            view_name: vname,
            queries: judged.len(),
            mean_unique_sources_top8: sum_u8 / n,
            mean_unique_sources_top10: sum_u10 / n,
            source_hit_at_10: sum_hit10 / n,
            source_mrr_at_10: sum_mrr10 / n,
            source_recall_at_8: sum_r8 / n,
            source_recall_at_10: sum_r10 / n,
            total_judged_relevant_sources_found_top10: tot_found_src,
            total_judged_relevant_sources_possible: tot_possible_src,
            total_relevant_chunks_in_top10: tot_rel_chunks,
            lost_relevant_chunks_vs_frozen_top10: tot_lost_chunks,
            queries_gaining_new_relevant_source_vs_frozen: q_gain_src,
            queries_losing_relevant_chunk_vs_frozen: q_lose_chunk,
        });
    }

    Ok((judged.len(), metrics_out, diff_rows))
}

fn run_part4_steady_state(
    adapter: &Arc<PhoenixQpsRevCAdapter>,
    queries: &[&str],
) -> Result<Vec<SteadyStateRow>> {
    let cfg_off = PhoenixRetrievalConfig::default();
    let cfg_on = PhoenixRetrievalConfig {
        mode: RetrievalMode::OptInRevC,
        ..Default::default()
    };
    let queries_arc = Arc::new(queries.iter().map(|s| (*s).to_string()).collect::<Vec<_>>());

    // Precompute deterministic reference IDs per query
    let mut sc0 = AdapterSearchScratch::for_adapter(adapter);
    let mut exp_off = Vec::with_capacity(queries.len());
    let mut exp_on = Vec::with_capacity(queries.len());
    for &q in queries {
        exp_off.push(
            adapter
                .search(q, &cfg_off, &mut sc0)?
                .candidates
                .into_iter()
                .map(|c| c.candidate_chunk_id)
                .collect::<Vec<_>>(),
        );
        exp_on.push(
            adapter
                .search(q, &cfg_on, &mut sc0)?
                .candidates
                .into_iter()
                .map(|c| c.candidate_chunk_id)
                .collect::<Vec<_>>(),
        );
    }
    let exp_off_arc = Arc::new(exp_off);
    let exp_on_arc = Arc::new(exp_on);

    let warmup_dur = Duration::from_secs(1);
    let meas_dur = Duration::from_secs(5);
    let mut rows = Vec::new();
    let mut base_qps: HashMap<&'static str, f64> = HashMap::new();

    for &n_threads in &[1usize, 2, 4, 8] {
        for &(mode_label, cfg, exp_ref) in &[
            ("IncumbentL0", cfg_off, &exp_off_arc),
            ("OptInRevC", cfg_on, &exp_on_arc),
        ] {
            // 1. Untimed 1-second warmup
            let warm_start = Instant::now();
            let mut wh = Vec::with_capacity(n_threads);
            for tid in 0..n_threads {
                let ad = Arc::clone(adapter);
                let qs = Arc::clone(&queries_arc);
                wh.push(thread::spawn(move || {
                    let mut sc = AdapterSearchScratch::for_adapter(&ad);
                    let mut i = tid;
                    while warm_start.elapsed() < warmup_dur {
                        let _ = ad.search(&qs[i % qs.len()], &cfg, &mut sc);
                        i += 1;
                    }
                }));
            }
            for h in wh {
                h.join().unwrap();
            }

            // 2. Warmed 5-second steady-state measurement window with CPU & allocation tracking
            ALLOC_CALLS.store(0, Ordering::SeqCst);
            ALLOC_BYTES.store(0, Ordering::SeqCst);
            let cpu0 = process_cpu_seconds();
            let t_start = Instant::now();
            ALLOC_TRACK_ENABLED.store(true, Ordering::SeqCst);

            let mut mh = Vec::with_capacity(n_threads);
            for tid in 0..n_threads {
                let ad = Arc::clone(adapter);
                let qs = Arc::clone(&queries_arc);
                let exp = Arc::clone(exp_ref);
                mh.push(thread::spawn(move || {
                    let mut sc = AdapterSearchScratch::for_adapter(&ad);
                    let mut lats = Vec::with_capacity(16_384);
                    let mut mis = 0usize;
                    let mut i = tid;
                    while t_start.elapsed() < meas_dur {
                        let qi = i % qs.len();
                        let resp = ad.search(&qs[qi], &cfg, &mut sc).unwrap();
                        lats.push(resp.latency_us.total_us);
                        // Spot-check exact determinism every 16th query to avoid distorting alloc metrics
                        if i % 16 == 0 {
                            let got: Vec<u64> = resp
                                .candidates
                                .iter()
                                .map(|c| c.candidate_chunk_id)
                                .collect();
                            if got != exp[qi] {
                                mis += 1;
                            }
                        }
                        i += 1;
                    }
                    (lats, mis)
                }));
            }

            let mut all_lats = Vec::new();
            let mut tot_mis = 0usize;
            for h in mh {
                let (ls, m) = h.join().unwrap();
                all_lats.extend(ls);
                tot_mis += m;
            }
            ALLOC_TRACK_ENABLED.store(false, Ordering::SeqCst);
            let wall_sec = t_start.elapsed().as_secs_f64();
            let cpu_sec = (process_cpu_seconds() - cpu0).max(0.0);
            let a_calls = ALLOC_CALLS.load(Ordering::SeqCst);
            let a_bytes = ALLOC_BYTES.load(Ordering::SeqCst);

            let q_exec = all_lats.len();
            let qps = q_exec as f64 / wall_sec.max(1e-9);
            let bq = *base_qps.entry(mode_label).or_insert(qps);
            let eff = (qps / (n_threads as f64 * bq)) * 100.0;
            let eff_cores = cpu_sec / wall_sec.max(1e-9);
            let cpu_pct = (eff_cores / n_threads as f64) * 100.0;
            let lsum = summarize_f64(&all_lats);

            eprintln!(
                "  [5s steady] T={} {:11}: {:6} q in {:.2}s => {:7.1} QPS (eff={:5.1}%) | p50={:6.1} p95={:6.1} p99={:7.1}us | CPU={:.2} cores ({:5.1}%) | alloc={:.1} calls / {:.1} KB/q | mis={}",
                n_threads,
                mode_label,
                q_exec,
                wall_sec,
                qps,
                eff,
                lsum.median,
                lsum.p95,
                lsum.p99,
                eff_cores,
                cpu_pct,
                a_calls as f64 / q_exec.max(1) as f64,
                (a_bytes as f64 / q_exec.max(1) as f64) / 1024.0,
                tot_mis
            );

            rows.push(SteadyStateRow {
                threads: n_threads,
                mode: mode_label,
                warmup_sec: warmup_dur.as_secs_f64(),
                window_sec: wall_sec,
                queries_executed: q_exec,
                throughput_qps: qps,
                scaling_efficiency_vs_1t_pct: eff,
                lat_us: lsum,
                process_cpu_sec: cpu_sec,
                effective_cpu_cores: eff_cores,
                cpu_utilization_of_threads_pct: cpu_pct,
                alloc_calls_per_query: a_calls as f64 / q_exec.max(1) as f64,
                alloc_bytes_per_query: a_bytes as f64 / q_exec.max(1) as f64,
                cross_thread_determinism_mismatches: tot_mis,
            });
        }
    }

    Ok(rows)
}

fn main() -> Result<()> {
    let root = PathBuf::from(r"c:\code land\clean-rust");
    let out_dir = root.join(r"experiments\phoenix-qps-revc-integration\results");
    fs::create_dir_all(&out_dir)?;

    eprintln!("=== Loading Genuine Phoenix/Bonsai Corpus (1,958+ docs -> chunked) ===");
    let sources = collect_all_genuine_phoenix_sources(&root)?;
    let chunk_cfg = ChunkingConfig::default();
    let adapter = Arc::new(PhoenixQpsRevCAdapter::build(&sources, chunk_cfg)?);
    eprintln!(
        "Built adapter: {} source docs -> {} indexed chunks",
        sources.len(),
        adapter.chunk_count()
    );

    let queries = staging_80_queries();
    let cfg_off = PhoenixRetrievalConfig::default();
    let cfg_on = PhoenixRetrievalConfig {
        mode: RetrievalMode::OptInRevC,
        ..Default::default()
    };

    eprintln!("\n=== PART 1: Source Concentration Analysis (Top-8 / Top-10 / Top-100) ===");
    let conc_off = measure_source_concentration(&adapter, &queries, &cfg_off, "IncumbentL0 (OFF)")?;
    let conc_on = measure_source_concentration(&adapter, &queries, &cfg_on, "OptInRevC (ON)")?;
    for c in [&conc_off, &conc_on] {
        eprintln!(
            "  {:18}: uniq_src med/mean top8={:.1}/{:.2} top10={:.1}/{:.2} top100={:.1}/{:.2} | dup_in_top8={}/80 ({:.1}%) | mono_slots_in_top8: >=2:{}, >=4:{}, >=6:{}, all8:{}",
            c.mode,
            c.unique_sources_in_top8.median,
            c.unique_sources_in_top8.mean,
            c.unique_sources_in_top10.median,
            c.unique_sources_in_top10.mean,
            c.unique_sources_in_top100.median,
            c.unique_sources_in_top100.mean,
            c.queries_with_any_dup_source_in_top8,
            c.pct_queries_with_dup_source_in_top8,
            c.queries_with_monolithic_ge2_slots_in_top8,
            c.queries_with_monolithic_ge4_slots_in_top8,
            c.queries_with_monolithic_ge6_slots_in_top8,
            c.queries_with_monolithic_all8_slots_in_top8
        );
    }

    eprintln!("\n=== PART 2: Chunk Boundary Verification & Boundary-Crossing Probes ===");
    let (bstats, bprobes) = verify_chunk_boundaries(&sources, chunk_cfg);
    eprintln!(
        "  Boundaries={}: clean_nl={} ({:.1}%), midline_ws={}, hard_non_ws={} | valid_utf8={}/{}, lossless={}/{} | utf8_stress_ok={}",
        bstats.total_chunk_boundaries,
        bstats.clean_newline_splits,
        (bstats.clean_newline_splits as f64 / bstats.total_chunk_boundaries.max(1) as f64) * 100.0,
        bstats.midline_whitespace_splits,
        bstats.hard_non_whitespace_splits,
        bstats.valid_utf8_boundaries,
        adapter.chunk_count(),
        bstats.lossless_byte_slice_matches,
        adapter.chunk_count(),
        bstats.multibyte_utf8_stress_passed
    );
    for p in &bprobes {
        eprintln!(
            "  {} ({}): 0-overlap_preserved={} | 512B-overlap_diag_preserved={} | {}",
            p.probe_id,
            p.probe_type,
            p.zero_overlap_boundary_signal_preserved_in_single_chunk,
            p.diag_512b_overlap_signal_preserved_in_single_chunk,
            p.zero_overlap_notes
        );
    }

    eprintln!(
        "\n=== PART 3: Source-Aware Diagnostic vs. Frozen Chunk-Level (Judged Staging Set) ==="
    );
    let (n_judged, diag_metrics, diag_diffs) =
        run_part3_judged_staging_diagnostic(&adapter, &sources)?;
    for m in &diag_metrics {
        eprintln!(
            "  {:28}: uniq8={:.2} uniq10={:.2} | srcHit@10={:.3} srcMRR@10={:.3} srcR@8={:.3} srcR@10={:.3} ({}/{}) | rel_chunks@10={} (lost_vs_frozen={}, gain_src_q={}, lose_chk_q={})",
            m.view_name,
            m.mean_unique_sources_top8,
            m.mean_unique_sources_top10,
            m.source_hit_at_10,
            m.source_mrr_at_10,
            m.source_recall_at_8,
            m.source_recall_at_10,
            m.total_judged_relevant_sources_found_top10,
            m.total_judged_relevant_sources_possible,
            m.total_relevant_chunks_in_top10,
            m.lost_relevant_chunks_vs_frozen_top10,
            m.queries_gaining_new_relevant_source_vs_frozen,
            m.queries_losing_relevant_chunk_vs_frozen
        );
    }

    eprintln!(
        "\n=== PART 4: Warmed 5-Second Steady-State Concurrency Windows (1/2/4/8 Threads) ==="
    );
    let steady_rows = run_part4_steady_state(&adapter, &queries)?;

    eprintln!("\n=== PART 5: Shared Vocabulary Zero-Mismatch Re-Verification ===");
    let qps_vocab = SimulatedQpsVocabView::from_exact_terms_of(adapter.chunk_texts());
    let shared_guard = SharedVocabGuardIndex::build(adapter.chunk_texts(), &qps_vocab);
    let sv_econ = shared_guard.compare_ram_with(adapter.guard_index());
    let mut sv_mis = 0usize;
    let mut sc_v = AdapterSearchScratch::for_adapter(&adapter);
    for &q in &queries {
        let resp = adapter.search(q, &cfg_on, &mut sc_v)?;
        if resp.trigger.triggered {
            let prof = qps_it3_revc::rev_c_safety::analyze_query_protection(q);
            let cmap = qps_it3_revc::rev_c_safety::QueryRewriteCoverageMap::build(
                &prof,
                &resp.trigger.alternates_generated,
            );
            for c in resp.candidates.iter().take(20) {
                let (t, b) = &adapter.chunk_texts()[c.candidate_chunk_id as usize];
                if !shared_guard.verify_doc_parity_with_independent(
                    &qps_vocab,
                    adapter.guard_index(),
                    c.candidate_chunk_id as usize,
                    t,
                    b,
                    &prof,
                    &cmap,
                ) {
                    sv_mis += 1;
                }
            }
        }
    }
    eprintln!(
        "  Shared-vocab re-verified: overflow={} ({:.2}%), saved={:.2} MB ({:.1}%), parity_mis={}",
        sv_econ.sub_only_overflow_terms,
        sv_econ.overflow_pct_of_qps_vocab,
        sv_econ.guard_ram_saved_mb,
        sv_econ.guard_ram_reduction_pct,
        sv_mis
    );

    let report = SourceGranularityQualReport {
        schema: "phoenix.qps_revc_integration.source_granularity_qual/v1",
        disposition_basis:
            "QPS_HELDOUT_CONFIRMED / OPT_IN_ADAPTER_FEASIBLE / SOURCE_GRANULARITY_QUALIFICATION",
        corpus_source_docs: sources.len(),
        corpus_indexed_chunks: adapter.chunk_count(),
        part1_source_concentration_off: conc_off,
        part1_source_concentration_on: conc_on,
        part2_chunk_boundary_stats: bstats,
        part2_boundary_crossing_probes: bprobes,
        part3_judged_staging_queries_count: n_judged,
        part3_source_aware_diagnostic: diag_metrics,
        part3_per_query_diagnostic_diffs: diag_diffs,
        part4_steady_state_concurrency: steady_rows,
        part5_shared_vocab_verified_zero_mismatches: sv_mis == 0,
        part5_shared_vocab_economics: sv_econ,
    };

    let out_file = out_dir.join("source_granularity_qual.json");
    serde_json::to_writer_pretty(File::create(&out_file)?, &report)?;
    eprintln!("\nWrote {}", out_file.display());
    Ok(())
}
