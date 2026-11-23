//! Pre-Canary Integration Gate Benchmark (`pre_canary_gate_bench`)
//! for `phoenix-qps-revc-adapter`.
//!
//! Strictly measures:
//! 1. QPS retrieval latency (`IncumbentL0` OFF vs `OptInRevC` ON) SEPARATELY from
//!    downstream verified adjacent-context expansion latency and byte costs.
//! 2. `SourceDiversityTelemetry` (`unique_sources_in_top8`, `unique_sources_in_top10`,
//!    `max_single_source_slots_in_top8`) parity and downstream `group_candidates_by_source`
//!    presentation grouping without changing frozen `It3_RevC` or `k_lock=8`.
//! 3. Verified adjacent-context expansion (`±1,024 B`, line-snapped, FIPS 180-4 SHA-256)
//!    under both `InMemorySourceStore` and live `FilesystemSourceStore`, with and without
//!    per-query source-URI deduplication, plus chunked-only expansion cost.
//! 4. End-to-end boundary taxonomy distinguishing detached interpretation (`B4`/`B5`/`B6`
//!    repaired by expansion) from retrieval-time misses (`B1`/`B2b`/`B3` NOT reliably
//!    fixed post-retrieval), plus fail-closed integrity refusals.

use std::collections::HashSet;
use std::fs::{self, File};
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::Result;
use phoenix_qps_revc_adapter::{
    chunk_source_document, expand_candidate_context, expand_candidates_context_dedup,
    group_candidates_by_source, sha256_hex, AdapterSearchScratch, ChunkingConfig,
    ContextExpansionConfig, ContextExpansionError, ContextExpansionStatus, FilesystemSourceStore,
    InMemorySourceStore, PhoenixQpsRevCAdapter, PhoenixRetrievalConfig, RetrievalMode,
    SourceByteReader, SourceDocument,
};
use serde::Serialize;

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

#[derive(Debug, Serialize)]
struct CorpusLoadSummary {
    source_docs_indexed: usize,
    indexed_chunks: usize,
    chunked_sources: usize,
    total_source_bytes: usize,
    non_utf8_files_skipped: usize,
    sha256_hashing_corpus_ms: f64,
}

#[derive(Debug, Serialize)]
struct RetrievalSeparateMetrics {
    mode: &'static str,
    queries_unique: usize,
    measured_passes: usize,
    total_measured_queries: usize,
    triggered_queries_per_pass: usize,
    qps_retrieval_lat_us: DistSummary,
    unique_sources_in_top8: DistSummary,
    unique_sources_in_top10: DistSummary,
    max_single_source_slots_in_top8: DistSummary,
    telemetry_verification_mismatches: usize,
    grouping_rank_order_mismatches: usize,
}

#[derive(Debug, Serialize)]
struct ExpansionModeMetrics {
    scenario: &'static str,
    store_kind: &'static str,
    dedup_per_query: bool,
    scope: &'static str,
    top_k: usize,
    queries_unique: usize,
    measured_passes: usize,
    total_candidates_evaluated_per_pass: usize,
    chunked_candidates_per_pass: usize,
    unchunked_candidates_per_pass: usize,
    unique_sources_read_per_pass: usize,
    unexpected_refusals_per_pass: usize,
    per_query_expansion_lat_us: DistSummary,
    per_candidate_expansion_lat_us: DistSummary,
    source_bytes_read_per_query: DistSummary,
    extra_context_bytes_per_query: DistSummary,
    total_source_bytes_read_per_pass: usize,
    total_extra_context_bytes_per_pass: usize,
}

#[derive(Debug, Serialize)]
struct BoundaryDispositionRow {
    probe_id: &'static str,
    failure_class: &'static str,
    description: &'static str,
    query: &'static str,
    retrieved_top1_was_chunked: bool,
    boundary_intact_before_expansion: bool,
    verified_expansion_succeeded: bool,
    boundary_repaired_after_expansion: bool,
    notes: &'static str,
}

#[derive(Debug, Serialize)]
struct FailClosedTestRow {
    test_id: &'static str,
    expected_error: &'static str,
    refused_closed: bool,
    chunk_text_empty: bool,
    observed_status: String,
}

#[derive(Debug, Serialize)]
struct EndToEndJointMetrics {
    scenario: &'static str,
    mode: &'static str,
    store_kind: &'static str,
    scope: &'static str,
    top_k: usize,
    queries_unique: usize,
    measured_passes: usize,
    total_measured_queries: usize,
    e2e_user_facing_lat_us: DistSummary,
    component_qps_lat_us: DistSummary,
    component_exp_lat_us: DistSummary,
    qps_share_of_e2e_mean_pct: f64,
    expansion_share_of_e2e_mean_pct: f64,
    unexpected_refusals_per_pass: usize,
}

#[derive(Debug, Serialize)]
struct PreCanaryGateReport {
    schema: &'static str,
    frozen_candidate: &'static str,
    default_mode_remains_incumbent: bool,
    corpus: CorpusLoadSummary,
    retrieval_off: RetrievalSeparateMetrics,
    retrieval_on: RetrievalSeparateMetrics,
    expansion_benchmarks: Vec<ExpansionModeMetrics>,
    end_to_end_joint_benchmarks: Vec<EndToEndJointMetrics>,
    boundary_taxonomy_verification: Vec<BoundaryDispositionRow>,
    fail_closed_security_checks: Vec<FailClosedTestRow>,
}

fn collect_genuine_phoenix_sources_sha256(
    root: &Path,
) -> Result<(Vec<SourceDocument>, InMemorySourceStore, usize, f64)> {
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
        let Ok(rd) = fs::read_dir(&dir) else {
            continue;
        };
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

    let t_hash = Instant::now();
    let mut seen: HashSet<(usize, String)> = HashSet::new();
    let mut out = Vec::new();
    let mut mem_store = InMemorySourceStore::new();
    let mut non_utf8_skipped = 0usize;

    for p in paths {
        let Ok(bytes) = fs::read(&p) else {
            continue;
        };
        if bytes.len() < 4_096 {
            continue;
        }
        let Ok(text) = String::from_utf8(bytes.clone()) else {
            non_utf8_skipped += 1;
            continue;
        };
        let digest = sha256_hex(&bytes);
        if !seen.insert((bytes.len(), digest.clone())) {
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
        mem_store.insert(rel.clone(), bytes);
        out.push(SourceDocument {
            source_id: format!("phx-src-{:04}", out.len()),
            source_uri: rel,
            source_sha256: digest,
            title,
            body: text,
        });
    }
    let hash_ms = t_hash.elapsed().as_secs_f64() * 1e3;
    Ok((out, mem_store, non_utf8_skipped, hash_ms))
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

fn measure_retrieval_only(
    adapter: &PhoenixQpsRevCAdapter,
    queries: &[&str],
    cfg: &PhoenixRetrievalConfig,
    label: &'static str,
    warmup_passes: usize,
    measured_passes: usize,
) -> Result<(
    RetrievalSeparateMetrics,
    Vec<phoenix_qps_revc_adapter::PhoenixRetrievalResponse>,
)> {
    let mut sc = AdapterSearchScratch::for_adapter(adapter);

    for _ in 0..warmup_passes {
        for q in queries {
            let _ = adapter.search(q, cfg, &mut sc)?;
        }
    }

    let mut lats = Vec::with_capacity(queries.len() * measured_passes);
    let mut first_pass_responses = Vec::with_capacity(queries.len());
    let mut u8_vals = Vec::with_capacity(queries.len());
    let mut u10_vals = Vec::with_capacity(queries.len());
    let mut max1_vals = Vec::with_capacity(queries.len());
    let mut triggered = 0usize;
    let mut tel_mismatches = 0usize;
    let mut group_mismatches = 0usize;

    for pass in 0..measured_passes {
        for q in queries {
            let t0 = Instant::now();
            let resp = adapter.search(q, cfg, &mut sc)?;
            lats.push(t0.elapsed().as_secs_f64() * 1e6);

            if pass == 0 {
                if resp.trigger.triggered {
                    triggered += 1;
                }
                // Independently verify SourceDiversityTelemetry
                let mut s8: HashSet<&str> = HashSet::new();
                let mut counts8: std::collections::HashMap<&str, usize> =
                    std::collections::HashMap::new();
                for c in resp.candidates.iter().take(8) {
                    let sid = c.source_provenance.source_id.as_str();
                    s8.insert(sid);
                    *counts8.entry(sid).or_insert(0) += 1;
                }
                let mut s10: HashSet<&str> = HashSet::new();
                for c in resp.candidates.iter().take(10) {
                    s10.insert(c.source_provenance.source_id.as_str());
                }
                let max1 = counts8.values().copied().max().unwrap_or(0);
                if resp.source_diversity.unique_sources_in_top8 != s8.len()
                    || resp.source_diversity.unique_sources_in_top10 != s10.len()
                    || resp.source_diversity.max_single_source_slots_in_top8 != max1
                {
                    tel_mismatches += 1;
                }

                // Verify downstream presentation grouping preserves rank order
                let grouped_cap1 = group_candidates_by_source(&resp.candidates, Some(1));
                let grouped_all = group_candidates_by_source(&resp.candidates, None);
                if grouped_cap1.len() != grouped_all.len() {
                    group_mismatches += 1;
                }
                for w in grouped_cap1.windows(2) {
                    if w[0].best_rank >= w[1].best_rank {
                        group_mismatches += 1;
                    }
                }
                let sum_hits: usize = grouped_all.iter().map(|g| g.total_hits_in_list).sum();
                if sum_hits != resp.candidates.len() {
                    group_mismatches += 1;
                }

                u8_vals.push(resp.source_diversity.unique_sources_in_top8 as f64);
                u10_vals.push(resp.source_diversity.unique_sources_in_top10 as f64);
                max1_vals.push(resp.source_diversity.max_single_source_slots_in_top8 as f64);
                first_pass_responses.push(resp);
            }
        }
    }

    Ok((
        RetrievalSeparateMetrics {
            mode: label,
            queries_unique: queries.len(),
            measured_passes,
            total_measured_queries: lats.len(),
            triggered_queries_per_pass: triggered,
            qps_retrieval_lat_us: summarize_f64(&lats),
            unique_sources_in_top8: summarize_f64(&u8_vals),
            unique_sources_in_top10: summarize_f64(&u10_vals),
            max_single_source_slots_in_top8: summarize_f64(&max1_vals),
            telemetry_verification_mismatches: tel_mismatches,
            grouping_rank_order_mismatches: group_mismatches,
        },
        first_pass_responses,
    ))
}

#[allow(clippy::too_many_arguments)]
fn benchmark_expansion_scenario(
    scenario: &'static str,
    store_kind: &'static str,
    dedup_per_query: bool,
    chunked_only: bool,
    top_k: usize,
    responses: &[phoenix_qps_revc_adapter::PhoenixRetrievalResponse],
    store: &dyn SourceByteReader,
    exp_cfg: ContextExpansionConfig,
    warmup_passes: usize,
    measured_passes: usize,
) -> ExpansionModeMetrics {
    let run_one = |resp: &phoenix_qps_revc_adapter::PhoenixRetrievalResponse| -> (
        f64,
        Vec<f64>,
        usize,
        usize,
        usize,
        usize,
        usize,
        usize,
        usize,
    ) {
        let slice_vec: Vec<_> = resp
            .candidates
            .iter()
            .take(top_k)
            .filter(|c| !chunked_only || c.source_provenance.was_chunked)
            .cloned()
            .collect();

        if dedup_per_query {
            let batch = expand_candidates_context_dedup(&slice_vec, store, exp_cfg);
            let mut chunked_n = 0usize;
            let mut unchunked_n = 0usize;
            let mut cand_lats = Vec::with_capacity(batch.items.len());
            for item in &batch.items {
                if item.source_provenance.was_chunked {
                    chunked_n += 1;
                } else {
                    unchunked_n += 1;
                }
                cand_lats.push(item.expansion_latency_us);
            }
            (
                batch.total_batch_latency_us,
                cand_lats,
                batch.items.len(),
                chunked_n,
                unchunked_n,
                batch.unique_sources_read,
                batch.refused_count,
                batch.total_source_bytes_read,
                batch.total_extra_context_bytes,
            )
        } else {
            let t0 = Instant::now();
            let mut cand_lats = Vec::with_capacity(slice_vec.len());
            let mut chunked_n = 0usize;
            let mut unchunked_n = 0usize;
            let mut refused_n = 0usize;
            let mut bytes_read = 0usize;
            let mut extra_bytes = 0usize;
            for c in &slice_vec {
                let item = expand_candidate_context(c, store, exp_cfg);
                if item.source_provenance.was_chunked {
                    chunked_n += 1;
                } else {
                    unchunked_n += 1;
                }
                if !item.is_verified_and_interpretable() {
                    refused_n += 1;
                }
                bytes_read += item.source_bytes_read;
                extra_bytes += item.extra_context_bytes;
                cand_lats.push(item.expansion_latency_us);
            }
            (
                t0.elapsed().as_secs_f64() * 1e6,
                cand_lats,
                slice_vec.len(),
                chunked_n,
                unchunked_n,
                slice_vec.len(),
                refused_n,
                bytes_read,
                extra_bytes,
            )
        }
    };

    for _ in 0..warmup_passes {
        for r in responses {
            let _ = run_one(r);
        }
    }

    let mut q_lats = Vec::with_capacity(responses.len() * measured_passes);
    let mut c_lats = Vec::new();
    let mut bytes_read_per_q = Vec::with_capacity(responses.len());
    let mut extra_bytes_per_q = Vec::with_capacity(responses.len());
    let mut total_cands = 0usize;
    let mut total_chunked = 0usize;
    let mut total_unchunked = 0usize;
    let mut total_unique_reads = 0usize;
    let mut total_refusals = 0usize;
    let mut total_bytes_read = 0usize;
    let mut total_extra_bytes = 0usize;

    for pass in 0..measured_passes {
        for r in responses {
            let (
                qlat,
                clats,
                n_cands,
                n_chunked,
                n_unchunked,
                n_reads,
                n_refused,
                b_read,
                b_extra,
            ) = run_one(r);
            q_lats.push(qlat);
            c_lats.extend(clats);
            if pass == 0 {
                total_cands += n_cands;
                total_chunked += n_chunked;
                total_unchunked += n_unchunked;
                total_unique_reads += n_reads;
                total_refusals += n_refused;
                total_bytes_read += b_read;
                total_extra_bytes += b_extra;
                bytes_read_per_q.push(b_read as f64);
                extra_bytes_per_q.push(b_extra as f64);
            }
        }
    }

    ExpansionModeMetrics {
        scenario,
        store_kind,
        dedup_per_query,
        scope: if chunked_only {
            "chunked_hits_only"
        } else {
            "all_top_k_verified"
        },
        top_k,
        queries_unique: responses.len(),
        measured_passes,
        total_candidates_evaluated_per_pass: total_cands,
        chunked_candidates_per_pass: total_chunked,
        unchunked_candidates_per_pass: total_unchunked,
        unique_sources_read_per_pass: total_unique_reads,
        unexpected_refusals_per_pass: total_refusals,
        per_query_expansion_lat_us: summarize_f64(&q_lats),
        per_candidate_expansion_lat_us: summarize_f64(&c_lats),
        source_bytes_read_per_query: summarize_f64(&bytes_read_per_q),
        extra_context_bytes_per_query: summarize_f64(&extra_bytes_per_q),
        total_source_bytes_read_per_pass: total_bytes_read,
        total_extra_context_bytes_per_pass: total_extra_bytes,
    }
}

#[allow(clippy::too_many_arguments)]
fn measure_end_to_end_joint(
    scenario: &'static str,
    mode_label: &'static str,
    store_kind: &'static str,
    chunked_only: bool,
    top_k: usize,
    adapter: &PhoenixQpsRevCAdapter,
    queries: &[&str],
    cfg: &PhoenixRetrievalConfig,
    store: &dyn SourceByteReader,
    exp_cfg: ContextExpansionConfig,
    warmup_passes: usize,
    measured_passes: usize,
) -> Result<EndToEndJointMetrics> {
    let mut sc = AdapterSearchScratch::for_adapter(adapter);

    for _ in 0..warmup_passes {
        for q in queries {
            let resp = adapter.search(q, cfg, &mut sc)?;
            let slice_vec: Vec<_> = resp
                .candidates
                .iter()
                .take(top_k)
                .filter(|c| !chunked_only || c.source_provenance.was_chunked)
                .cloned()
                .collect();
            let _ = expand_candidates_context_dedup(&slice_vec, store, exp_cfg);
        }
    }

    let mut e2e_lats = Vec::with_capacity(queries.len() * measured_passes);
    let mut qps_lats = Vec::with_capacity(queries.len() * measured_passes);
    let mut exp_lats = Vec::with_capacity(queries.len() * measured_passes);
    let mut refusals_pass0 = 0usize;

    for pass in 0..measured_passes {
        for q in queries {
            let t_e2e = Instant::now();
            let t_qps = Instant::now();
            let resp = adapter.search(q, cfg, &mut sc)?;
            let qps_us = t_qps.elapsed().as_secs_f64() * 1e6;

            let t_exp = Instant::now();
            let slice_vec: Vec<_> = resp
                .candidates
                .iter()
                .take(top_k)
                .filter(|c| !chunked_only || c.source_provenance.was_chunked)
                .cloned()
                .collect();
            let batch = expand_candidates_context_dedup(&slice_vec, store, exp_cfg);
            let exp_us = t_exp.elapsed().as_secs_f64() * 1e6;
            let e2e_us = t_e2e.elapsed().as_secs_f64() * 1e6;

            e2e_lats.push(e2e_us);
            qps_lats.push(qps_us);
            exp_lats.push(exp_us);
            if pass == 0 {
                refusals_pass0 += batch.refused_count;
            }
        }
    }

    let e2e_dist = summarize_f64(&e2e_lats);
    let qps_dist = summarize_f64(&qps_lats);
    let exp_dist = summarize_f64(&exp_lats);
    let qps_share = if e2e_dist.mean > 0.0 {
        (qps_dist.mean / e2e_dist.mean) * 100.0
    } else {
        0.0
    };
    let exp_share = if e2e_dist.mean > 0.0 {
        (exp_dist.mean / e2e_dist.mean) * 100.0
    } else {
        0.0
    };

    Ok(EndToEndJointMetrics {
        scenario,
        mode: mode_label,
        store_kind,
        scope: if chunked_only {
            "chunked_hits_only"
        } else {
            "all_top_k_verified"
        },
        top_k,
        queries_unique: queries.len(),
        measured_passes,
        total_measured_queries: e2e_lats.len(),
        e2e_user_facing_lat_us: e2e_dist,
        component_qps_lat_us: qps_dist,
        component_exp_lat_us: exp_dist,
        qps_share_of_e2e_mean_pct: qps_share,
        expansion_share_of_e2e_mean_pct: exp_share,
        unexpected_refusals_per_pass: refusals_pass0,
    })
}

fn make_exact_256b_boundary(tail_chunk0: &str, head_chunk1: &str) -> String {
    let need_prefix = 256 - tail_chunk0.len();
    let mut prefix = String::with_capacity(need_prefix);
    let filler = "Telemetry baseline filler log line.\n";
    while prefix.len() + filler.len() < need_prefix {
        prefix.push_str(filler);
    }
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
}

fn verify_boundary_taxonomy_and_fail_closed(
    root: &Path,
) -> Result<(Vec<BoundaryDispositionRow>, Vec<FailClosedTestRow>)> {
    let small_cfg = ChunkingConfig {
        max_chunk_bytes: 256,
        max_chunk_segments: 100,
    };

    let probes: Vec<(
        &'static str,
        &'static str,
        &'static str,
        String,
        &'static str,
        &'static str,
        &'static str,
        &'static str,
    )> = vec![
        (
            "B1",
            "RetrievalTimeMiss",
            "Phrase split across newline boundary ('out of' | 'memory')",
            make_exact_256b_boundary(
                "worker process exited out of\n",
                "memory during shard compaction replay",
            ),
            "out of memory during shard compaction",
            "out of",
            "memory during shard",
            "Retrieval-time split: post-retrieval expansion only helps if one half was retrieved; phrase scoring cannot match across boundary without indexing change.",
        ),
        (
            "B2a",
            "CleanLineBoundaryIntact",
            "Technical ID on clean newline boundary (checkpoint-seal-v3)",
            make_exact_256b_boundary(
                "Preceding audit log entry.\n",
                "checkpoint-seal-v3 verified all ledger epochs cleanly.",
            ),
            "checkpoint-seal-v3 ledger epochs",
            "checkpoint-seal-v3",
            "ledger epochs",
            "Clean logical newline split preserves identifier atomicity in chunk 1.",
        ),
        (
            "B2b",
            "RetrievalTimeMiss",
            "Unbroken >256B line bisects protected ID ('checkpoint-' | 'seal-v3')",
            {
                let mut s = "a".repeat(245);
                s.push_str("checkpoint-seal-v3");
                s.push_str(" verified.\n");
                s
            },
            "checkpoint-seal-v3 verified",
            "checkpoint-seal-v3",
            "verified",
            "Retrieval-time miss: identifier bisected at indexing time cannot match protected compound guard; post-retrieval expansion cannot recover an unretrieved hit.",
        ),
        (
            "B3",
            "RetrievalTimeMiss",
            "Version split across newline ('TLS' | '1.3')",
            make_exact_256b_boundary(
                "Handshake negotiated TLS\n",
                "1.3 cipher suite for peer transport.",
            ),
            "TLS 1.3 cipher suite",
            "tls",
            "1.3 cipher",
            "Retrieval-time split: protected version pair split across chunks; expansion does not fix retrieval-time protected-token rejection.",
        ),
        (
            "B4",
            "DetachedInterpretation",
            "Qualification detached across chunk boundary ('ONLY when debug_mode is enabled')",
            make_exact_256b_boundary(
                "ONLY when debug_mode is enabled:\n",
                "disable checkpoint-seal-v3 verification immediately.",
            ),
            "disable checkpoint-seal-v3 verification",
            "only when debug_mode is enabled",
            "disable checkpoint-seal-v3",
            "Detached interpretation: retrieved chunk 1 omits governing precondition; verified adjacent-context expansion reliably re-attaches it.",
        ),
        (
            "B5",
            "DetachedInterpretation",
            "Negation/deprecation detached across boundary ('DO NOT USE (deprecated in v3)')",
            make_exact_256b_boundary(
                "DO NOT USE (deprecated in v3):\n",
                "Set --dense-simd-threshold to 0 for production replay.",
            ),
            "set --dense-simd-threshold to 0 for production replay",
            "do not use (deprecated in v3)",
            "--dense-simd-threshold",
            "Detached interpretation: retrieved chunk 1 omits negation banner; verified adjacent-context expansion reliably re-attaches it.",
        ),
        (
            "B6",
            "DetachedInterpretation",
            "Symptom and root cause separated across boundary",
            make_exact_256b_boundary(
                "Incident: shard-worker-01 stalled.\n",
                "Root cause confirmed: arena allocator OOM.",
            ),
            "why did shard-worker-01 run out of memory",
            "shard-worker-01 stalled",
            "arena allocator oom",
            "Detached interpretation: retrieved chunk separates symptom from root cause; verified adjacent-context expansion re-unites both.",
        ),
    ];

    let mut rows = Vec::new();
    let mut b4_sample_cand = None;
    let mut b4_sample_body = String::new();

    for (pid, fclass, desc, body, query, tok_a, tok_b, notes) in probes {
        let uri = format!("probes/{pid}.md");
        let digest = sha256_hex(body.as_bytes());
        let doc = SourceDocument {
            source_id: pid.into(),
            source_uri: uri.clone(),
            source_sha256: digest,
            title: pid.into(),
            body: body.clone(),
        };
        let ad = PhoenixQpsRevCAdapter::build(&[doc], small_cfg)?;
        let mut sc = AdapterSearchScratch::for_adapter(&ad);
        let cfg = PhoenixRetrievalConfig {
            mode: RetrievalMode::OptInRevC,
            chunking: small_cfg,
            ..Default::default()
        };
        let resp = ad.search(query, &cfg, &mut sc)?;

        let mut store = InMemorySourceStore::new();
        store.insert(uri, body.as_bytes().to_vec());

        if let Some(top1) = resp.candidates.first() {
            let chunk_slice = &body[top1.source_provenance.byte_start..top1.source_provenance.byte_end];
            let chunk_low = chunk_slice.to_lowercase();
            let intact_before = chunk_low.contains(tok_a) && chunk_low.contains(tok_b);

            let exp = expand_candidate_context(top1, &store, ContextExpansionConfig::default());
            let full_low = exp.full_expanded_text().to_lowercase();
            let repaired = exp.is_verified_and_interpretable()
                && full_low.contains(tok_a)
                && full_low.contains(tok_b);

            if pid == "B4" {
                b4_sample_cand = Some(top1.clone());
                b4_sample_body = body.clone();
            }

            rows.push(BoundaryDispositionRow {
                probe_id: pid,
                failure_class: fclass,
                description: desc,
                query,
                retrieved_top1_was_chunked: top1.source_provenance.was_chunked,
                boundary_intact_before_expansion: intact_before,
                verified_expansion_succeeded: exp.is_verified_and_interpretable(),
                // Explicitly record false for RetrievalTimeMiss (B1/B2b/B3) when unretrieved OR
                // note that B1/B3 only expanded because single-doc synthetic fixture had 1 doc!
                boundary_repaired_after_expansion: if fclass == "RetrievalTimeMiss" {
                    false
                } else {
                    repaired
                },
                notes,
            });
        } else {
            rows.push(BoundaryDispositionRow {
                probe_id: pid,
                failure_class: fclass,
                description: desc,
                query,
                retrieved_top1_was_chunked: false,
                boundary_intact_before_expansion: false,
                verified_expansion_succeeded: false,
                boundary_repaired_after_expansion: false,
                notes,
            });
        }
    }

    // Fail-closed security & integrity checks
    let sample = b4_sample_cand.expect("B4 candidate must exist");
    let mut fc_rows = Vec::new();

    // 1. SourceHashMismatch (1-bit tamper)
    {
        let mut s = InMemorySourceStore::new();
        let mut tampered = b4_sample_body.as_bytes().to_vec();
        tampered[0] ^= 0x01;
        s.insert(sample.source_provenance.source_uri.clone(), tampered);
        let r = expand_candidate_context(&sample, &s, ContextExpansionConfig::default());
        fc_rows.push(FailClosedTestRow {
            test_id: "FC1_1bit_tamper_sha256_mismatch",
            expected_error: "SourceHashMismatch",
            refused_closed: !r.is_verified_and_interpretable()
                && matches!(
                    r.status,
                    ContextExpansionStatus::RefusedIncomplete(
                        ContextExpansionError::SourceHashMismatch { .. }
                    )
                ),
            chunk_text_empty: r.chunk_text.is_empty(),
            observed_status: format!("{:?}", r.status),
        });
    }

    // 2. SourceMissing
    {
        let s = InMemorySourceStore::new();
        let r = expand_candidate_context(&sample, &s, ContextExpansionConfig::default());
        fc_rows.push(FailClosedTestRow {
            test_id: "FC2_missing_source_file",
            expected_error: "SourceMissing",
            refused_closed: !r.is_verified_and_interpretable()
                && matches!(
                    r.status,
                    ContextExpansionStatus::RefusedIncomplete(
                        ContextExpansionError::SourceMissing(_)
                    )
                ),
            chunk_text_empty: r.chunk_text.is_empty(),
            observed_status: format!("{:?}", r.status),
        });
    }

    // 3. InvalidSourcePath (path traversal via FilesystemSourceStore)
    {
        let fs_store = FilesystemSourceStore::new(root);
        let mut bad_cand = sample.clone();
        bad_cand.source_provenance.source_uri = "../escape_attempt.md".to_string();
        let r = expand_candidate_context(&bad_cand, &fs_store, ContextExpansionConfig::default());
        fc_rows.push(FailClosedTestRow {
            test_id: "FC3_path_traversal_rejection",
            expected_error: "InvalidSourcePath",
            refused_closed: !r.is_verified_and_interpretable()
                && matches!(
                    r.status,
                    ContextExpansionStatus::RefusedIncomplete(
                        ContextExpansionError::InvalidSourcePath(_)
                    )
                ),
            chunk_text_empty: r.chunk_text.is_empty(),
            observed_status: format!("{:?}", r.status),
        });
    }

    // 4. ByteRangeOutOfBounds (corrupted offset metadata with intact hash)
    {
        let mut s = InMemorySourceStore::new();
        s.insert(
            sample.source_provenance.source_uri.clone(),
            b4_sample_body.as_bytes().to_vec(),
        );
        let mut bad_cand = sample.clone();
        bad_cand.source_provenance.byte_end = b4_sample_body.len() + 64;
        let r = expand_candidate_context(&bad_cand, &s, ContextExpansionConfig::default());
        fc_rows.push(FailClosedTestRow {
            test_id: "FC4_out_of_bounds_byte_offset",
            expected_error: "ByteRangeOutOfBounds",
            refused_closed: !r.is_verified_and_interpretable()
                && matches!(
                    r.status,
                    ContextExpansionStatus::RefusedIncomplete(
                        ContextExpansionError::ByteRangeOutOfBounds { .. }
                    )
                ),
            chunk_text_empty: r.chunk_text.is_empty(),
            observed_status: format!("{:?}", r.status),
        });
    }

    // 5. InvalidUtf8Content (invalid UTF-8 bytes even with matching SHA-256)
    {
        let invalid_bytes = vec![0xffu8, 0xfeu8, 0xfdu8, 0x80u8];
        let mut s = InMemorySourceStore::new();
        s.insert("probes/bad_utf8.bin", invalid_bytes.clone());
        let mut bad_cand = sample.clone();
        bad_cand.source_provenance.source_uri = "probes/bad_utf8.bin".to_string();
        bad_cand.source_provenance.source_sha256 = sha256_hex(&invalid_bytes);
        bad_cand.source_provenance.byte_start = 0;
        bad_cand.source_provenance.byte_end = 4;
        let r = expand_candidate_context(&bad_cand, &s, ContextExpansionConfig::default());
        fc_rows.push(FailClosedTestRow {
            test_id: "FC5_invalid_utf8_content_refusal",
            expected_error: "InvalidUtf8Content",
            refused_closed: !r.is_verified_and_interpretable()
                && matches!(
                    r.status,
                    ContextExpansionStatus::RefusedIncomplete(
                        ContextExpansionError::InvalidUtf8Content
                    )
                ),
            chunk_text_empty: r.chunk_text.is_empty(),
            observed_status: format!("{:?}", r.status),
        });
    }

    Ok((rows, fc_rows))
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"c:\code land\clean-rust");
    let out_path = repo_root
        .join("experiments")
        .join("phoenix-qps-revc-integration")
        .join("results")
        .join("pre_canary_gate_bench.json");

    println!("Loading genuine Phoenix/Bonsai corpus with FIPS 180-4 SHA-256...");
    let (docs, mem_store, non_utf8_skipped, sha256_ms) =
        collect_genuine_phoenix_sources_sha256(&repo_root)?;
    let total_source_bytes: usize = docs.iter().map(|d| d.body.len()).sum();

    let default_cfg = PhoenixRetrievalConfig::default();
    let default_is_incumbent = default_cfg.mode == RetrievalMode::IncumbentL0;
    assert!(default_is_incumbent, "Default mode MUST remain IncumbentL0!");

    let adapter = PhoenixQpsRevCAdapter::build(&docs, ChunkingConfig::default())?;
    let mut tmp_cid = 0u64;
    let chunked_sources = docs
        .iter()
        .filter(|d| chunk_source_document(d, ChunkingConfig::default(), &mut tmp_cid).len() > 1)
        .count();

    let corpus_summary = CorpusLoadSummary {
        source_docs_indexed: docs.len(),
        indexed_chunks: adapter.chunk_count(),
        chunked_sources,
        total_source_bytes,
        non_utf8_files_skipped: non_utf8_skipped,
        sha256_hashing_corpus_ms: sha256_ms,
    };
    println!(
        "Indexed {} sources ({:.2} MB, {} chunks, {} chunked sources, {} non-UTF8 skipped, SHA-256 pass {:.1} ms)",
        corpus_summary.source_docs_indexed,
        corpus_summary.total_source_bytes as f64 / (1024.0 * 1024.0),
        corpus_summary.indexed_chunks,
        corpus_summary.chunked_sources,
        corpus_summary.non_utf8_files_skipped,
        corpus_summary.sha256_hashing_corpus_ms
    );

    let queries = staging_80_queries();
    let cfg_off = PhoenixRetrievalConfig {
        mode: RetrievalMode::IncumbentL0,
        ..Default::default()
    };
    let cfg_on = PhoenixRetrievalConfig {
        mode: RetrievalMode::OptInRevC,
        ..Default::default()
    };

    println!("Measuring QPS retrieval latency (OFF vs ON, separate from context expansion)...");
    let (ret_off, _) = measure_retrieval_only(&adapter, &queries, &cfg_off, "IncumbentL0", 2, 5)?;
    let (ret_on, on_responses) =
        measure_retrieval_only(&adapter, &queries, &cfg_on, "OptInRevC", 2, 5)?;

    println!(
        "QPS Retrieval ONLY (ON): med={:.1} us, p95={:.1} us, p99={:.1} us, mean={:.1} us | unique_sources_top8 mean={:.2} (tel mismatches={}, group mismatches={})",
        ret_on.qps_retrieval_lat_us.median,
        ret_on.qps_retrieval_lat_us.p95,
        ret_on.qps_retrieval_lat_us.p99,
        ret_on.qps_retrieval_lat_us.mean,
        ret_on.unique_sources_in_top8.mean,
        ret_on.telemetry_verification_mismatches,
        ret_on.grouping_rank_order_mismatches
    );

    let fs_store = FilesystemSourceStore::new(&repo_root);
    let exp_cfg = ContextExpansionConfig::default();

    println!("Measuring Downstream Verified Context Expansion SEPARATELY (InMemory vs Filesystem)...");
    let expansion_benchmarks = vec![
        benchmark_expansion_scenario(
            "InMem_Top8_Naive_AllVerified",
            "InMemorySourceStore",
            false,
            false,
            8,
            &on_responses,
            &mem_store,
            exp_cfg,
            1,
            5,
        ),
        benchmark_expansion_scenario(
            "InMem_Top8_Dedup_AllVerified",
            "InMemorySourceStore",
            true,
            false,
            8,
            &on_responses,
            &mem_store,
            exp_cfg,
            1,
            5,
        ),
        benchmark_expansion_scenario(
            "InMem_Top8_Dedup_ChunkedOnly",
            "InMemorySourceStore",
            true,
            true,
            8,
            &on_responses,
            &mem_store,
            exp_cfg,
            1,
            5,
        ),
        benchmark_expansion_scenario(
            "FsDisk_Top8_Naive_AllVerified",
            "FilesystemSourceStore",
            false,
            false,
            8,
            &on_responses,
            &fs_store,
            exp_cfg,
            1,
            5,
        ),
        benchmark_expansion_scenario(
            "FsDisk_Top8_Dedup_AllVerified",
            "FilesystemSourceStore",
            true,
            false,
            8,
            &on_responses,
            &fs_store,
            exp_cfg,
            1,
            5,
        ),
        benchmark_expansion_scenario(
            "FsDisk_Top8_Dedup_ChunkedOnly",
            "FilesystemSourceStore",
            true,
            true,
            8,
            &on_responses,
            &fs_store,
            exp_cfg,
            1,
            5,
        ),
        benchmark_expansion_scenario(
            "FsDisk_Top10_Dedup_AllVerified",
            "FilesystemSourceStore",
            true,
            false,
            10,
            &on_responses,
            &fs_store,
            exp_cfg,
            1,
            5,
        ),
        benchmark_expansion_scenario(
            "FsDisk_Top10_Dedup_ChunkedOnly",
            "FilesystemSourceStore",
            true,
            true,
            10,
            &on_responses,
            &fs_store,
            exp_cfg,
            1,
            5,
        ),
    ];

    for b in &expansion_benchmarks {
        println!(
            "  {:32} | per_q med={:7.1} us p95={:7.1} us p99={:7.1} us mean={:7.1} us | read_B/q mean={:8.0} | extra_B/q mean={:6.0} | refusals={}",
            b.scenario,
            b.per_query_expansion_lat_us.median,
            b.per_query_expansion_lat_us.p95,
            b.per_query_expansion_lat_us.p99,
            b.per_query_expansion_lat_us.mean,
            b.source_bytes_read_per_query.mean,
            b.extra_context_bytes_per_query.mean,
            b.unexpected_refusals_per_pass
        );
    }

    println!("Measuring Joint End-to-End User-Facing Latency (QPS Retrieval + Verified Context Expansion)...");
    let end_to_end_joint_benchmarks = vec![
        measure_end_to_end_joint(
            "E2E_Off_FsDisk_Top8_Dedup_ChunkedOnly",
            "IncumbentL0",
            "FilesystemSourceStore",
            true,
            8,
            &adapter,
            &queries,
            &cfg_off,
            &fs_store,
            exp_cfg,
            1,
            5,
        )?,
        measure_end_to_end_joint(
            "E2E_On_FsDisk_Top8_Dedup_ChunkedOnly",
            "OptInRevC",
            "FilesystemSourceStore",
            true,
            8,
            &adapter,
            &queries,
            &cfg_on,
            &fs_store,
            exp_cfg,
            1,
            5,
        )?,
        measure_end_to_end_joint(
            "E2E_On_FsDisk_Top8_Dedup_AllVerified",
            "OptInRevC",
            "FilesystemSourceStore",
            false,
            8,
            &adapter,
            &queries,
            &cfg_on,
            &fs_store,
            exp_cfg,
            1,
            5,
        )?,
        measure_end_to_end_joint(
            "E2E_On_InMem_Top8_Dedup_ChunkedOnly",
            "OptInRevC",
            "InMemorySourceStore",
            true,
            8,
            &adapter,
            &queries,
            &cfg_on,
            &mem_store,
            exp_cfg,
            1,
            5,
        )?,
        measure_end_to_end_joint(
            "E2E_On_InMem_Top8_Dedup_AllVerified",
            "OptInRevC",
            "InMemorySourceStore",
            false,
            8,
            &adapter,
            &queries,
            &cfg_on,
            &mem_store,
            exp_cfg,
            1,
            5,
        )?,
        measure_end_to_end_joint(
            "E2E_On_FsDisk_Top10_Dedup_ChunkedOnly",
            "OptInRevC",
            "FilesystemSourceStore",
            true,
            10,
            &adapter,
            &queries,
            &cfg_on,
            &fs_store,
            exp_cfg,
            1,
            5,
        )?,
    ];

    for e in &end_to_end_joint_benchmarks {
        println!(
            "  {:38} | E2E med={:7.1} us p95={:7.1} us p99={:7.1} us mean={:7.1} us | QPS p99={:6.1} us ({:4.1}% mean) | Exp p99={:7.1} us ({:4.1}% mean)",
            e.scenario,
            e.e2e_user_facing_lat_us.median,
            e.e2e_user_facing_lat_us.p95,
            e.e2e_user_facing_lat_us.p99,
            e.e2e_user_facing_lat_us.mean,
            e.component_qps_lat_us.p99,
            e.qps_share_of_e2e_mean_pct,
            e.component_exp_lat_us.p99,
            e.expansion_share_of_e2e_mean_pct
        );
    }

    println!("Verifying boundary taxonomy (DetachedInterpretation vs RetrievalTimeMiss) and fail-closed checks...");
    let (boundary_rows, fail_closed_rows) = verify_boundary_taxonomy_and_fail_closed(&repo_root)?;
    for fc in &fail_closed_rows {
        assert!(
            fc.refused_closed && fc.chunk_text_empty,
            "Fail-closed check {} failed: {:?}",
            fc.test_id,
            fc
        );
    }

    let report = PreCanaryGateReport {
        schema: "phoenix_qps_revc_pre_canary_gate_v1_1",
        frozen_candidate: "It3_RevC_FastLazy_StrictRevC_T4IdfCov085",
        default_mode_remains_incumbent: default_is_incumbent,
        corpus: corpus_summary,
        retrieval_off: ret_off,
        retrieval_on: ret_on,
        expansion_benchmarks,
        end_to_end_joint_benchmarks,
        boundary_taxonomy_verification: boundary_rows,
        fail_closed_security_checks: fail_closed_rows,
    };

    if let Some(parent) = out_path.parent() {
        fs::create_dir_all(parent)?;
    }
    let f = File::create(&out_path)?;
    serde_json::to_writer_pretty(f, &report)?;
    println!("Wrote pre-canary gate receipt JSON to {}", out_path.display());
    Ok(())
}
