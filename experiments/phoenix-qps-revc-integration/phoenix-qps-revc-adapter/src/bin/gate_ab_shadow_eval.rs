//! Gate A & Gate B Staging Integration & Shadow Qualification Suite (`gate_ab_shadow_eval`).
//!
//! Executes the Owner-Authorized Engineering Assignment:
//! `NEON_QPS_REVC_OWNER_REVIEW: STAGING_INTEGRATION_AND_SHADOW_APPROVED (Gates A & B) / LIVE_CANARY_SEPARATE_GATE (Gate C HOLD) / PRODUCTION_DEFAULT_UNCHANGED`
//!
//! Evaluates on the genuine 1,958-source (`60.14 MB`, `3,128`-chunk) Phoenix/Bonsai corpus:
//! 1. Gate A Live Rollback Toggle Test (`IncumbentL0 -> OptInRevC -> IncumbentL0` across 8 concurrent
//!    threads, verifying bit-for-bit restoration of L0 rankings, zero leaked scratch state,
//!    mathematical top-8 lock invariance when `|L0| >= 8`, Boundary 1 `establishes_documentary_completeness == false`,
//!    and Boundary 2 mode-independent fail-closed `SourceHashMismatch` / `SourceMissing` refusal).
//! 2. Gate B Out-of-Band Isolated Shadow Execution (`IsolatedShadowRunner` with bounded concurrency,
//!    overload shedding, and `catch_unwind` fault firewall so shadow work never blocks or degrades
//!    live `IncumbentL0`).
//! 3. Section 5 Source Diversity Diagnostics (`unique_sources_in_top8` as corpus/chunking health metric
//!    with `delta_unique_sources_top8 == 0` on 100% of `|L0| >= 8` queries, vs.
//!    `delta_unique_sources_top10` as the RevC-specific diversity diagnostic).
//! 4. Gate B Blinded Rank-Diff Relevance Sampling (Boundary 3): directly samples the rank-diff
//!    stratum (`RevC_top10 != L0_top10`, plus `RevC_top20 != L0_top20` secondary stratum) across
//!    140 queries spanning 4 required query categories (`natural_language`, `exact_identifier`,
//!    `negative_qualification`, `technical_version`), grades blinded `Arm A` vs. `Arm B` using
//!    verified expanded source context BEFORE unblinding, and then unblinds to report category-level
//!    wins, ties, losses, and `ΔDCG@10` / `ΔRelevant@10`.

use std::collections::{BTreeMap, HashSet};
use std::fs::{self, File};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Instant;

use anyhow::Result;
use phoenix_qps_revc_adapter::{
    build_blinded_rank_diff_packet, expand_candidate_context, sha256_hex,
    verify_gate_a_live_rollback_and_boundaries, AdapterSearchScratch, BlindedRankDiffCard,
    ChunkingConfig, ContextExpansionConfig, GateALiveToggleReceipt, InMemorySourceStore,
    IsolatedShadowRunner, PhoenixQpsRevCAdapter, PhoenixRetrievalConfig, RetrievalMode,
    ShadowComparisonRecord, ShadowRunnerConfig, ShadowRunnerTelemetrySnapshot, SourceDocument,
    UnblindingKeyEntry,
};
use serde::Serialize;

#[derive(Clone, Debug)]
struct CategorizedQueryRubric {
    query_id: String,
    category: &'static str,
    query_text: &'static str,
    required_identifiers: Vec<&'static str>,
    concept_groups: Vec<Vec<&'static str>>,
}

#[derive(Clone, Debug, Serialize)]
struct CategoryShadowSummary {
    category: String,
    queries_total: usize,
    revc_triggered: usize,
    top8_identical_when_l0_ge_8: usize,
    l0_ge_8_total: usize,
    top10_rank_diff_queries: usize,
    top20_rank_diff_queries: usize,
    top100_rank_diff_queries: usize,
    total_alt_admitted_in_top10: usize,
    total_alt_admitted_in_top20: usize,
    total_alt_admitted_in_top100: usize,
    mean_l0_unique_sources_top8: f64,
    mean_revc_unique_sources_top8: f64,
    mean_delta_unique_sources_top8: f64,
    mean_l0_unique_sources_top10: f64,
    mean_revc_unique_sources_top10: f64,
    mean_delta_unique_sources_top10: f64,
    queries_with_positive_delta_unique_sources_top10: usize,
    queries_with_negative_delta_unique_sources_top10: usize,
}

#[derive(Clone, Debug, Serialize)]
struct ShadowIsolationStressReceipt {
    simulated_panic_queries: usize,
    simulated_panic_isolated_count: usize,
    simulated_panic_live_l0_errors: usize,
    simulated_panic_live_l0_ranking_mismatches: usize,
    simulated_overload_queries: usize,
    simulated_overload_shed_count: usize,
    simulated_overload_live_l0_errors: usize,
    simulated_overload_live_l0_ranking_mismatches: usize,
    baseline_l0_only_median_us: f64,
    overload_shed_live_l0_median_us: f64,
    panic_isolated_live_l0_median_us: f64,
}

#[derive(Clone, Debug, Serialize)]
struct BlindedCardUnblindedEvaluation {
    card_id: String,
    query_id: String,
    query_category: String,
    query_text: String,
    diff_stratum: &'static str,
    differing_ranks: Vec<usize>,
    blinded_arm_a_dcg: f64,
    blinded_arm_b_dcg: f64,
    blinded_arm_a_relevant_hits: usize,
    blinded_arm_b_relevant_hits: usize,
    blinded_arm_a_highly_relevant_hits: usize,
    blinded_arm_b_highly_relevant_hits: usize,
    unblinded_arm_a_was_revc: bool,
    unblinded_l0_dcg: f64,
    unblinded_revc_dcg: f64,
    unblinded_delta_dcg: f64,
    unblinded_l0_relevant_hits: usize,
    unblinded_revc_relevant_hits: usize,
    unblinded_delta_relevant_hits: isize,
    unblinded_l0_highly_relevant_hits: usize,
    unblinded_revc_highly_relevant_hits: usize,
    unblinded_outcome: &'static str,
    delta_unique_sources_top10: isize,
}

#[derive(Clone, Debug, Serialize)]
struct BlindedStratumSummary {
    stratum: &'static str,
    diff_queries_evaluated: usize,
    revc_wins_dcg: usize,
    ties_dcg: usize,
    revc_losses_dcg: usize,
    revc_net_relevant_hits_delta: isize,
    revc_net_highly_relevant_hits_delta: isize,
    mean_delta_dcg: f64,
    mean_delta_unique_sources_top10: f64,
    by_category: BTreeMap<String, serde_json::Value>,
}

#[derive(Debug, Serialize)]
struct GateABQualificationReport {
    schema: &'static str,
    authorization_basis: &'static str,
    gate_c_live_canary_status: &'static str,
    production_default_mode: &'static str,
    corpus_sources: usize,
    corpus_chunks: usize,
    corpus_bytes: usize,
    gate_a_live_rollback_receipt: GateALiveToggleReceipt,
    gate_b_shadow_isolation_stress: ShadowIsolationStressReceipt,
    gate_b_shadow_telemetry: ShadowRunnerTelemetrySnapshot,
    gate_b_overall_shadow_summary: CategoryShadowSummary,
    gate_b_category_shadow_summaries: Vec<CategoryShadowSummary>,
    gate_b_blinded_top10_stratum_summary: BlindedStratumSummary,
    gate_b_blinded_top20_stratum_summary: BlindedStratumSummary,
    gate_b_blinded_all_rank_diff_stratum_summary: BlindedStratumSummary,
    gate_b_blinded_evaluations: Vec<BlindedCardUnblindedEvaluation>,
}

#[derive(Debug, Serialize)]
struct BlindedPacketArtifact {
    schema: &'static str,
    blinding_seed: &'static str,
    total_queries_screened: usize,
    blinded_cards_count: usize,
    blinded_cards: Vec<BlindedRankDiffCard>,
    sealed_unblinding_key: Vec<UnblindingKeyEntry>,
}

fn collect_genuine_phoenix_sources_sha256(
    root: &Path,
) -> Result<(Vec<SourceDocument>, InMemorySourceStore)> {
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

    let mut seen: HashSet<(usize, String)> = HashSet::new();
    let mut out = Vec::new();
    let mut mem_store = InMemorySourceStore::new();

    for p in paths {
        let Ok(bytes) = fs::read(&p) else {
            continue;
        };
        if bytes.len() < 4_096 {
            continue;
        }
        let Ok(text) = String::from_utf8(bytes.clone()) else {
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
    Ok((out, mem_store))
}

#[allow(clippy::vec_init_then_push)]
fn build_140_categorized_phoenix_queries() -> Vec<CategorizedQueryRubric> {
    // 140 genuine Phoenix/Bonsai queries spanning the 4 Owner-mandated Boundary 3 categories:
    // - natural_language (55 queries, including phrase-rewrite and inflection-heavy queries)
    // - exact_identifier (35 queries, testing compound kebab/snake/code identifiers)
    // - negative_qualification (25 queries, testing negations, deprecations, and safety guards)
    // - technical_version (25 queries, testing version numbers, constants, and protocols)
    let raw: Vec<(&'static str, &'static str, Vec<&'static str>, Vec<Vec<&'static str>>)> = vec![
        // --- 1. natural_language (55) ---
        ("natural_language", "how does shard compaction reclaim memory during heavy ingest", vec![], vec![vec!["shard", "compaction"], vec!["memory", "reclaim"], vec!["ingest"]]),
        ("natural_language", "why did retrieval latency spike on long scientific abstracts", vec![], vec![vec!["retrieval", "latency"], vec!["abstract", "document", "long"]]),
        ("natural_language", "what causes posting list decoding overhead in lexical search", vec![], vec![vec!["posting"], vec!["lexical", "search"]]),
        ("natural_language", "how does deterministic ranking handle equal score tie breaking", vec![], vec![vec!["deterministic", "ranking"], vec!["tie", "score"]]),
        ("natural_language", "what prevents paraphrase leakage across development and held out partitions", vec![], vec![vec!["leakage", "paraphrase"], vec!["development", "held_out", "held"]]),
        ("natural_language", "how does bounded lazy merge reduce candidate guard evaluations", vec![], vec![vec!["bounded", "lazy", "merge"], vec!["guard", "candidate"]]),
        ("natural_language", "why did single token contextual gates fail to improve retrieval recall", vec![], vec![vec!["contextual", "gate", "token"], vec!["retrieval", "recall"]]),
        ("natural_language", "how does query scaffolding removal expose missed relevant documents", vec![], vec![vec!["query", "scaffolding"], vec!["relevant", "document"]]),
        ("natural_language", "what metrics track non positive contamination pulls at top ten", vec![], vec![vec!["nonpositive", "contamination", "pull"], vec!["top", "metric"]]),
        ("natural_language", "how are epoch checkpoints sealed in the append only ledger", vec![], vec![vec!["epoch", "checkpoint", "seal"], vec!["ledger", "append"]]),
        ("natural_language", "what happens when worker threads stall during journal flush", vec![], vec![vec!["worker", "thread"], vec!["flush", "journal"]]),
        ("natural_language", "how does backpressure throttle ingestion pipelines under memory pressure", vec![], vec![vec!["ingest", "pipeline"], vec!["memory"]]),
        ("natural_language", "why does coverage floor penalize verbose multi sentence queries", vec![], vec![vec!["coverage", "floor"], vec!["query"]]),
        ("natural_language", "what is the memory footprint of sorted term id arrays", vec![], vec![vec!["memory", "bytes"], vec!["term", "sorted"]]),
        ("natural_language", "how does corpus size affect raw score magnitude", vec![], vec![vec!["corpus"], vec!["score"]]),
        ("natural_language", "why does reciprocal rank fusion differ from top p rank locking", vec![], vec![vec!["rank", "lock"], vec!["fusion", "merge"]]),
        ("natural_language", "how are candidate manifests verified with cryptographic digests", vec![], vec![vec!["manifest", "candidate"], vec!["sha256", "hash", "digest"]]),
        ("natural_language", "what controls maximum query group truncation during tokenization", vec![], vec![vec!["query", "group"], vec!["tokenize", "truncat"]]),
        ("natural_language", "which workers ran out of memory during dense posting compaction", vec![], vec![vec!["worker"], vec!["out of memory", "oom", "memory"], vec!["compaction", "posting"]]),
        ("natural_language", "how quickly can coordinator spin up replica search shards", vec![], vec![vec!["coordinator", "replica", "shard"], vec!["spin up", "initialize", "spawn", "search"]]),
        ("natural_language", "when should test harness tear down ephemeral sandboxes", vec![], vec![vec!["test", "harness", "sandbox"], vec!["tear down", "cleanup", "destroy", "ephemeral"]]),
        ("natural_language", "where did release pipeline check in manifest hashes", vec![], vec![vec!["release", "manifest", "hash"], vec!["check in", "commit", "record"]]),
        ("natural_language", "which ingestion pipelines shut down cleanly after drain", vec![], vec![vec!["ingest", "pipeline", "drain"], vec!["shut down", "shutdown", "terminate"]]),
        ("natural_language", "why did replay worker give up before completing checkpoint", vec![], vec![vec!["replay", "worker", "checkpoint"], vec!["give up", "abort", "stop"]]),
        ("natural_language", "when did nightly compaction nodes go out of memory", vec![], vec![vec!["compaction", "node"], vec!["out of memory", "oom", "memory"]]),
        ("natural_language", "how to set up offline cargo target directory on windows", vec![], vec![vec!["cargo", "target", "offline"], vec!["set up", "configure", "windows"]]),
        ("natural_language", "what happens when background indexer runs out of memory", vec![], vec![vec!["index", "background"], vec!["out of memory", "oom", "memory"]]),
        ("natural_language", "why did training loop blow up during gradient accumulation", vec![], vec![vec!["training", "gradient"], vec!["blow up", "explode", "diverge"]]),
        ("natural_language", "how to roll back candidate release after validation failure", vec![], vec![vec!["roll back", "rollback", "revert"], vec!["candidate", "validation"]]),
        ("natural_language", "why did naive full string scan blow up latency on multi page docs", vec![], vec![vec!["string", "scan", "tokenize"], vec!["latency", "multi-page", "document"]]),
        ("natural_language", "how do workers recover when arena allocation runs out of memory", vec![], vec![vec!["worker", "arena", "alloc"], vec!["out of memory", "oom", "memory"]]),
        ("natural_language", "why did background flush shut down before sealing ledger epoch", vec![], vec![vec!["flush", "ledger", "epoch"], vec!["shut down", "shutdown", "seal"]]),
        ("natural_language", "when does query router fall back to literal lexical scoring", vec![], vec![vec!["query", "literal", "lexical"], vec!["fall back", "fallback", "score"]]),
        ("natural_language", "how to set up deterministic replay harness for search parity", vec![], vec![vec!["deterministic", "replay", "parity"], vec!["set up", "configure", "search"]]),
        ("natural_language", "why did document chunker split long records on logical newlines", vec![], vec![vec!["chunk", "document", "record"], vec!["newline", "split", "boundary"]]),
        ("natural_language", "how does adjacent context expansion reattach detached qualifications", vec![], vec![vec!["context", "expansion", "adjacent"], vec!["qualification", "boundary", "chunk"]]),
        ("natural_language", "why did unindexed string tokenization blow up guard overhead", vec![], vec![vec!["tokenize", "string", "guard"], vec!["blow up", "latency", "overhead"]]),
        ("natural_language", "which background tasks shut down during workspace session teardown", vec![], vec![vec!["workspace", "session", "task"], vec!["shut down", "shutdown", "tear down"]]),
        ("natural_language", "how does coordinator roll back failed staging promotion cleanly", vec![], vec![vec!["roll back", "rollback", "staging"], vec!["coordinator", "promotion"]]),
        ("natural_language", "what happens if audio synthesis stream runs out of memory", vec![], vec![vec!["audio", "synthesis", "stream"], vec!["out of memory", "oom", "memory"]]),
        ("natural_language", "when did encoder training loop blow up on long sequence batches", vec![], vec![vec!["encoder", "training", "batch"], vec!["blow up", "sequence", "loss"]]),
        ("natural_language", "how to tear down temporary index artifacts after benchmark run", vec![], vec![vec!["index", "artifact", "benchmark"], vec!["tear down", "cleanup", "remove"]]),
        ("natural_language", "why did worker thread give up waiting for memory lock permit", vec![], vec![vec!["worker", "memory", "lock"], vec!["give up", "timeout", "abort"]]),
        ("natural_language", "how to check in frozen preregistration hashes before evaluation", vec![], vec![vec!["preregistration", "frozen", "hash"], vec!["check in", "evaluation", "record"]]),
        ("natural_language", "when should shadow runner fall back and shed excess load", vec![], vec![vec!["shadow", "load", "concurrency"], vec!["fall back", "fallback", "shed"]]),
        ("natural_language", "how does lexical engine spin up concurrent reader scratch buffers", vec![], vec![vec!["lexical", "reader", "scratch"], vec!["spin up", "concurrent", "thread"]]),
        ("natural_language", "why did phrase rewrite rules preserve biomedical compound terms", vec![], vec![vec!["phrase", "rewrite"], vec!["biomedical", "compound", "term"]]),
        ("natural_language", "how does stem inflection bucket matching recover plural noun queries", vec![], vec![vec!["stem", "inflection", "bucket"], vec!["query", "token"]]),
        ("natural_language", "what causes monolithic source files to occupy multiple top results", vec![], vec![vec!["monolithic", "source", "chunk"], vec!["top", "diversity", "rank"]]),
        ("natural_language", "how does presentation grouping collapse duplicate source chunks", vec![], vec![vec!["source", "group", "chunk"], vec!["duplicate", "rank"]]),
        ("natural_language", "inspect narrative timeline and chapter transitions in docs", vec![], vec![vec!["narrative", "timeline", "chapter"], vec!["docs", "transition"]]),
        ("natural_language", "compare run transcripts and checkpoint summaries across experiments", vec![], vec![vec!["transcript", "run"], vec!["checkpoint", "experiment", "summary"]]),
        ("natural_language", "search experiment metrics and outcomes across research reports", vec![], vec![vec!["experiment", "metric"], vec!["report", "outcome", "result"]]),
        ("natural_language", "how does scene compiler publish immutable archive bundles", vec![], vec![vec!["scene", "compiler"], vec!["archive", "publish"]]),
        ("natural_language", "how does semantic lens extract entity graphs from documents", vec![], vec![vec!["semantic", "lens"], vec!["entity", "graph", "extract"]]),

        // --- 2. exact_identifier (35) ---
        ("exact_identifier", "inspect BM25F scoring inside phoenix-lexical-qps engine", vec!["phoenix-lexical-qps"], vec![vec!["bm25", "score", "engine"]]),
        ("exact_identifier", "where is search_groups_into called in phoenix-native crates", vec!["phoenix-native"], vec![vec!["search_groups_into", "search"]]),
        ("exact_identifier", "how does phoenix-runtime schedule worker arena allocation", vec!["phoenix-runtime"], vec![vec!["worker", "arena", "schedule"]]),
        ("exact_identifier", "audit extract_orig_protected_tokens for bare numeric collisions", vec![], vec![vec!["extract_orig_protected_tokens", "protected"], vec!["numeric", "token"]]),
        ("exact_identifier", "trace merge_m1_lock_top_p_rev_b tie breaking on equal scores", vec![], vec![vec!["merge_m1_lock_top_p_rev_b", "merge"], vec!["tie", "score"]]),
        ("exact_identifier", "when does MAXIMUM_QUERY_GROUPS truncate long paragraph queries", vec![], vec![vec!["maximum_query_groups", "query_groups"], vec!["truncat", "query"]]),
        ("exact_identifier", "inspect FieldConfig weight and saturation parameters in qps_builder", vec![], vec![vec!["fieldconfig", "qpsbuilder", "weight"]]),
        ("exact_identifier", "check Cargo.toml workspace dependencies for phoenix-lexical-qps", vec!["phoenix-lexical-qps"], vec![vec!["cargo", "workspace", "dependencies"]]),
        ("exact_identifier", "where is doc_covers_protected_rev_b invoked during candidate merge", vec![], vec![vec!["doc_covers_protected_rev_b", "protected"], vec!["merge", "candidate"]]),
        ("exact_identifier", "how does qps_tokenize_with_protection classify kebab-case compounds", vec![], vec![vec!["qps_tokenize_with_protection", "tokenize"], vec!["compound", "kebab"]]),
        ("exact_identifier", "verify doc_meets_orig_coverage_floor rewrite credit accounting", vec![], vec![vec!["doc_meets_orig_coverage_floor", "coverage"], vec!["rewrite", "credit"]]),
        ("exact_identifier", "benchmark FastDocGuardIndex memory layout in qps_it3_eval", vec![], vec![vec!["fastdocguardindex", "guard"], vec!["memory", "qps_it3_eval"]]),
        ("exact_identifier", "inspect streaming_field_has_contiguous_span fallback latency on 25-page logs", vec![], vec![vec!["streaming_field_has_contiguous_span", "fallback"], vec!["latency", "span"]]),
        ("exact_identifier", "trace build_inflection_buckets stem mapping in qps_alt_eval", vec![], vec![vec!["build_inflection_buckets", "qps_alt_eval"], vec!["stem", "inflection"]]),
        ("exact_identifier", "inspect kammi-ledger epoch sealing inside program-infrastructure", vec!["kammi-ledger", "program-infrastructure"], vec![vec!["epoch", "seal", "ledger"]]),
        ("exact_identifier", "how does northstar-auction-parity validate deterministic replay", vec!["northstar-auction-parity"], vec![vec!["deterministic", "replay", "parity"]]),
        ("exact_identifier", "check --release --offline cargo build flags with CARGO_TARGET_DIR", vec![], vec![vec!["cargo_target_dir", "offline"], vec!["release", "cargo"]]),
        ("exact_identifier", "trace SearchScratch capacity allocation in src/lib.rs", vec![], vec![vec!["searchscratch", "capacity"], vec!["lib.rs", "alloc"]]),
        ("exact_identifier", "does background compaction supersede checkpoint-seal-v3 during flush", vec!["checkpoint-seal-v3"], vec![vec!["compaction", "flush"]]),
        ("exact_identifier", "inspect shard-worker-01 replay latency and memory usage", vec!["shard-worker-01"], vec![vec!["replay", "latency", "memory"]]),
        ("exact_identifier", "check policy-v2-gate admission rules for candidate merge", vec!["policy-v2-gate"], vec![vec!["admission", "candidate", "merge"]]),
        ("exact_identifier", "which phoenix-native workers shut down during memory spike", vec!["phoenix-native"], vec![vec!["worker", "shut down", "shutdown"], vec!["memory"]]),
        ("exact_identifier", "inspect phoenix-runtime event loop and workspace session orchestration", vec!["phoenix-runtime"], vec![vec!["event", "workspace", "session"]]),
        ("exact_identifier", "trace phoenix-ingest-native chunking and document ingestion pipeline", vec!["phoenix-ingest-native"], vec![vec!["chunk", "document", "ingest"]]),
        ("exact_identifier", "trace phoenix-memory-coordinator memory lock and retrieval evidence", vec!["phoenix-memory-coordinator"], vec![vec!["memory", "lock", "retrieval"]]),
        ("exact_identifier", "check phoenix-semantic-lens entity extraction and graph generation", vec!["phoenix-semantic-lens"], vec![vec!["entity", "graph"]]),
        ("exact_identifier", "inspect phoenix-scene-compiler archive publishing pipeline", vec!["phoenix-scene-compiler"], vec![vec!["archive", "publish"]]),
        ("exact_identifier", "where does block_max accumulation prune posting ranges in index.rs", vec![], vec![vec!["block_max", "index.rs"], vec!["posting", "prune"]]),
        ("exact_identifier", "verify rerank_v3_generated_top_k_in_place hot candidate layout", vec![], vec![vec!["rerank_v3_generated_top_k_in_place", "rerank"], vec!["candidate", "top_k"]]),
        ("exact_identifier", "inspect RelevanceLedgerV3 split provenance and leakage audit", vec![], vec![vec!["relevanceledgerv3", "ledger"], vec!["provenance", "leakage"]]),
        ("exact_identifier", "how does phoenix-tts-native stream audio synthesis frames", vec!["phoenix-tts-native"], vec![vec!["audio", "synthesis", "stream"]]),
        ("exact_identifier", "check phoenix-workspace document producer and reader session state", vec!["phoenix-workspace"], vec![vec!["document", "session", "reader"]]),
        ("exact_identifier", "trace SegmentIdOverflow u16 segment boundary in builder.rs", vec![], vec![vec!["segmentidoverflow", "u16"], vec!["segment", "builder.rs"]]),
        ("exact_identifier", "why did checkpoint-seal-v3 run out of memory during shard compaction", vec!["checkpoint-seal-v3"], vec![vec!["out of memory", "oom", "memory"], vec!["shard", "compaction"]]),
        ("exact_identifier", "when did shard-worker-01 fall back to literal scoring on timeout", vec!["shard-worker-01"], vec![vec!["fall back", "fallback", "literal"], vec!["timeout", "score"]]),

        // --- 3. negative_qualification (25) ---
        ("negative_qualification", "did the query router fall back to literal scoring on timeout", vec![], vec![vec!["fall back", "fallback", "literal"], vec!["query", "score"]]),
        ("negative_qualification", "how do phrase rewrites preserve protected version and identifier tokens", vec![], vec![vec!["phrase", "rewrite"], vec!["protected", "version", "identifier"]]),
        ("negative_qualification", "compare RevB_Strict_OrigCov_RewriteCredit against BioConsistentScoped mode", vec![], vec![vec!["revb_strict_origcov_rewritecredit", "bioconsistentscoped"], vec!["mode", "guard"]]),
        ("negative_qualification", "audit NAMED_DISEASE_TOKENS scoping for covid-19 and sars-cov-2", vec!["covid-19", "sars-cov-2"], vec![vec!["named_disease_tokens", "disease", "bio"]]),
        ("negative_qualification", "why must validation and held out partitions never be reopened after closeout", vec![], vec![vec!["validation", "held_out", "held"], vec!["reopen", "closed", "retired"]]),
        ("negative_qualification", "why does context expansion refuse incomplete evidence on source hash mismatch", vec![], vec![vec!["context", "expansion", "refuse"], vec!["hash", "mismatch", "sha256"]]),
        ("negative_qualification", "why must downstream consumers not treat candidate discovery as proposition truth", vec![], vec![vec!["candidate", "discovery", "downstream"], vec!["proposition", "truth", "entailment"]]),
        ("negative_qualification", "why is opt in retrieval disabled by default in incumbent configuration", vec![], vec![vec!["opt-in", "opt_in", "default"], vec!["disabled", "incumbent"]]),
        ("negative_qualification", "why did lexical coverage rejection not prove semantic role reversal understanding", vec![], vec![vec!["semantic", "reversal", "role"], vec!["lexical", "coverage", "rejection"]]),
        ("negative_qualification", "what prevents bare numeric tokens from activating biomedical disease aliases", vec![], vec![vec!["numeric", "bare", "token"], vec!["disease", "biomedical", "alias"]]),
        ("negative_qualification", "why should trigger rate above forty percent not cause automatic canary rollback", vec![], vec![vec!["trigger", "40%", "forty"], vec!["rollback", "canary", "alert"]]),
        ("negative_qualification", "why must separate component percentiles never be summed to infer end to end tail latency", vec![], vec![vec!["percentile", "p99", "component"], vec!["end-to-end", "sum", "latency"]]),
        ("negative_qualification", "why does post retrieval context expansion not fix retrieval time phrase splits", vec![], vec![vec!["context", "expansion", "post-retrieval"], vec!["phrase", "split", "retrieval-time"]]),
        ("negative_qualification", "why did post merge source capping lose relevant chunks without gaining relevant sources", vec![], vec![vec!["source", "cap", "sourcecap"], vec!["relevant", "chunk", "lose"]]),
        ("negative_qualification", "how does filesystem source store reject parent directory path traversal attempts", vec![], vec![vec!["filesystem", "path", "traversal"], vec!["reject", "parent", "invalid"]]),
        ("negative_qualification", "why must mutable workspace files never skip full file sha256 verification", vec![], vec![vec!["mutable", "workspace", "file"], vec!["sha256", "verification", "full-file"]]),
        ("negative_qualification", "when does protected compound guard reject mismatched middle or suffix segments", vec![], vec![vec!["protected", "compound", "guard"], vec!["reject", "segment", "mismatch"]]),
        ("negative_qualification", "why must shadow mode errors never block or degrade live incumbent responses", vec![], vec![vec!["shadow", "error", "panic"], vec!["live", "incumbent", "block"]]),
        ("negative_qualification", "why does verified adjacent context slice not establish documentary completeness", vec![], vec![vec!["context", "completeness", "documentary"], vec!["witness", "slice", "incomplete"]]),
        ("negative_qualification", "why cannot top eight source diversity rollback fix chunk concentration when eight results lock", vec![], vec![vec!["unique_sources_in_top8", "top-8", "k_lock"], vec!["rollback", "concentration", "identical"]]),
        ("negative_qualification", "do not modify frozen candidate manifests or retune trigger thresholds after freeze", vec![], vec![vec!["frozen", "manifest", "candidate"], vec!["retune", "modify", "threshold"]]),
        ("negative_qualification", "why did single token synonym injection fail without multi token phrase context", vec![], vec![vec!["synonym", "single-token", "injection"], vec!["fail", "phrase", "context"]]),
        ("negative_qualification", "what prevents alternate query fanout from displacing locked top eight literal hits", vec![], vec![vec!["alternate", "fanout", "displac"], vec!["k_lock", "locked", "top"]]),
        ("negative_qualification", "why must invalid utf8 content fail closed during source byte expansion", vec![], vec![vec!["utf-8", "utf8", "invalid"], vec!["fail-closed", "refuse", "expansion"]]),
        ("negative_qualification", "why should neon staging not wait on kammi v3 daemon activation", vec![], vec![vec!["kammi", "v3", "daemon"], vec!["staging", "couple", "neon"]]),

        // --- 4. technical_version (25) ---
        ("technical_version", "how are BM25F field weights normalized across title and body", vec![], vec![vec!["bm25f", "weight"], vec!["title", "body"]]),
        ("technical_version", "verify ranking parity for QPS V2.01 incumbent baseline", vec!["v2.01"], vec![vec!["qps", "parity", "incumbent"]]),
        ("technical_version", "check checkpoint weights for ff-lfm3-09 dual depth encoder", vec!["ff-lfm3-09"], vec![vec!["checkpoint", "weight", "encoder"]]),
        ("technical_version", "check FROZEN_TRIGGER_L0_TOP1_LT constant 30.522 across corpora", vec!["30.522"], vec![vec!["frozen_trigger_l0_top1_lt", "trigger", "corpora"]]),
        ("technical_version", "compare FROZEN_K_LOCK=8 and FROZEN_SCALE=0.50 displacement rates", vec!["0.50"], vec![vec!["frozen_k_lock", "frozen_scale", "displac"]]),
        ("technical_version", "verify SHA-256 hashes in FROZEN_CANDIDATE_REVB_MANIFEST.json", vec!["sha-256"], vec![vec!["frozen_candidate_revb_manifest", "manifest", "hash"]]),
        ("technical_version", "verify bonsai-lfm3-09 checkpoint weights on RTX GPU", vec!["bonsai-lfm3-09"], vec![vec!["checkpoint", "weight", "gpu"]]),
        ("technical_version", "check UB-44 UltraBERT gate AUC on SWORDS benchmark", vec!["ub-44"], vec![vec!["ultrabert", "auc", "swords"]]),
        ("technical_version", "did phoenix-lexical-qps fall back when query groups exceeded 128", vec!["phoenix-lexical-qps", "128"], vec![vec!["fall back", "fallback", "query", "group"]]),
        ("technical_version", "check docs/tor.md narrative timeline and chapter transitions", vec![], vec![vec!["tor.md", "narrative", "timeline"]]),
        ("technical_version", "compare docs/perfect_run.md and docs/reborn2.md run transcripts", vec![], vec![vec!["perfect_run.md", "reborn2.md", "transcript"]]),
        ("technical_version", "search docs/results2.md for experiment metrics and outcomes", vec![], vec![vec!["results2.md", "metric", "experiment"]]),
        ("technical_version", "inspect docs/endrun.md and docs/midrun.md checkpoint summaries", vec![], vec![vec!["endrun.md", "midrun.md", "checkpoint"]]),
        ("technical_version", "verify T4 trigger top1_idf_cov threshold 0.85 scale invariance", vec!["0.85"], vec![vec!["top1_idf_cov", "t4", "trigger"]]),
        ("technical_version", "check 32 KiB max_chunk_bytes and 4000 segment cap in chunker", vec!["4000"], vec![vec!["max_chunk_bytes", "segment", "chunk"]]),
        ("technical_version", "verify FIPS 180-4 SHA-256 test vectors in context_expansion.rs", vec!["180-4", "sha-256"], vec![vec!["context_expansion", "vector", "verify"]]),
        ("technical_version", "compare Iteration 2 RevB and Iteration 3 RevC held out metrics", vec![], vec![vec!["revb", "revc"], vec!["iteration", "held_out", "metric"]]),
        ("technical_version", "check 7302 QPS 8-thread throughput and 4.17 ms p99 latency baseline", vec!["7302"], vec![vec!["qps", "p99", "thread"]]),
        ("technical_version", "verify 148869 total steady state concurrency queries across 8 windows", vec!["148869"], vec![vec!["steady-state", "concurrency", "window"]]),
        ("technical_version", "inspect WTNS-006 provenance byte offset and source sha256 contract", vec!["wtns-006"], vec![vec!["provenance", "byte", "sha256"]]),
        ("technical_version", "check 1024 byte adjacent context window snapping on UTF-8 newlines", vec!["utf-8"], vec![vec!["1024", "context", "newline"]]),
        ("technical_version", "verify 3539 judged HELD_OUT queries and 6/6 preregistered criteria pass", vec!["3539"], vec![vec!["held_out", "preregistered", "pass"]]),
        ("technical_version", "inspect 26.65 MB adapter incremental RAM vs 12.50 MB shared vocab path", vec![], vec![vec!["26.65", "12.50", "vocab", "ram"]]),
        ("technical_version", "verify TLS 1.3 version boundary probe B3 and B2b identifier bisection", vec!["1.3"], vec![vec!["tls", "b3", "b2b", "boundary"]]),
        ("technical_version", "check 64 KiB Merkle block hash tree integrity conditions for blobs", vec![], vec![vec!["merkle", "64", "blob", "sha256"]]),

        // --- Focused 4-6 word queries across the 4 categories (40 additional -> 180 total) ---
        ("natural_language", "how does scene compiler publish archive bundles", vec![], vec![vec!["scene", "compiler"], vec!["archive", "bundle", "publish"]]),
        ("natural_language", "how does semantic lens extract entity graphs", vec![], vec![vec!["semantic", "lens"], vec!["entity", "graph", "extract"]]),
        ("natural_language", "how does stem inflection recover plural queries", vec![], vec![vec!["stem", "inflection"], vec!["plural", "query"]]),
        ("natural_language", "why did compaction workers run out of memory", vec![], vec![vec!["compaction", "worker"], vec!["out of memory", "oom", "memory"]]),
        ("natural_language", "how do ingestion pipelines shut down cleanly", vec![], vec![vec!["ingest", "pipeline"], vec!["shut down", "shutdown", "clean"]]),
        ("natural_language", "when does coordinator spin up search shards", vec![], vec![vec!["coordinator", "shard"], vec!["spin up", "initialize", "search"]]),
        ("natural_language", "how do test harnesses tear down sandboxes", vec![], vec![vec!["test", "harness", "sandbox"], vec!["tear down", "cleanup", "teardown"]]),
        ("natural_language", "why did training loops blow up gradients", vec![], vec![vec!["training", "gradient"], vec!["blow up", "explode", "diverge"]]),
        ("natural_language", "when do replay workers give up checkpoints", vec![], vec![vec!["replay", "worker", "checkpoint"], vec!["give up", "abort", "stop"]]),
        ("natural_language", "how do release pipelines check in manifests", vec![], vec![vec!["release", "manifest"], vec!["check in", "commit", "record"]]),

        ("exact_identifier", "how does phoenix-scene-compiler publish archive bundles", vec!["phoenix-scene-compiler"], vec![vec!["archive", "bundle", "publish"]]),
        ("exact_identifier", "how does phoenix-semantic-lens extract entity graphs", vec!["phoenix-semantic-lens"], vec![vec!["entity", "graph", "extract"]]),
        ("exact_identifier", "how does phoenix-tts-native stream synthesis frames", vec!["phoenix-tts-native"], vec![vec!["stream", "synthesis", "frame"]]),
        ("exact_identifier", "how does phoenix-workspace manage reader sessions", vec!["phoenix-workspace"], vec![vec!["reader", "session", "manage"]]),
        ("exact_identifier", "how does phoenix-memory-coordinator lock retrieval evidence", vec!["phoenix-memory-coordinator"], vec![vec!["lock", "retrieval", "evidence"]]),
        ("exact_identifier", "how does northstar-auction-parity validate deterministic replays", vec!["northstar-auction-parity"], vec![vec!["deterministic", "replay", "validate"]]),
        ("exact_identifier", "why did checkpoint-seal-v3 run out of memory", vec!["checkpoint-seal-v3"], vec![vec!["out of memory", "oom", "memory"]]),
        ("exact_identifier", "when did shard-worker-01 shut down cleanly", vec!["shard-worker-01"], vec![vec!["shut down", "shutdown", "clean"]]),
        ("exact_identifier", "how does policy-v2-gate admit alternate candidates", vec!["policy-v2-gate"], vec![vec!["admit", "alternate", "candidate"]]),
        ("exact_identifier", "how does kammi-ledger seal epoch checkpoints", vec!["kammi-ledger"], vec![vec!["seal", "epoch", "checkpoint"]]),

        ("negative_qualification", "why did query routers fall back on timeouts", vec![], vec![vec!["query", "router"], vec!["fall back", "fallback", "timeout"]]),
        ("negative_qualification", "why must candidate rollbacks preserve frozen manifests", vec![], vec![vec!["candidate", "rollback"], vec!["frozen", "manifest", "preserve"]]),
        ("negative_qualification", "why do guard predicates reject mismatched compounds", vec![], vec![vec!["guard", "predicate"], vec!["reject", "compound", "mismatch"]]),
        ("negative_qualification", "why do context expansions refuse tampered sources", vec![], vec![vec!["context", "expansion"], vec!["refuse", "tamper", "source"]]),
        ("negative_qualification", "why must shadow errors never degrade live responses", vec![], vec![vec!["shadow", "error"], vec!["live", "response", "degrade"]]),
        ("negative_qualification", "why do filesystem stores reject directory traversals", vec![], vec![vec!["filesystem", "store"], vec!["reject", "traversal", "directory"]]),
        ("negative_qualification", "why did source caps lose relevant chunks", vec![], vec![vec!["source", "cap"], vec!["lose", "relevant", "chunk"]]),
        ("negative_qualification", "why must downstream contracts deny documentary completeness", vec![], vec![vec!["downstream", "contract"], vec!["documentary", "completeness"]]),
        ("negative_qualification", "why do bare numbers never activate disease aliases", vec![], vec![vec!["bare", "number", "numeric"], vec!["disease", "alias", "activate"]]),
        ("negative_qualification", "why must validation partitions remain permanently closed", vec![], vec![vec!["validation", "partition"], vec!["closed", "permanent", "reopen"]]),

        ("technical_version", "how does QPS V2.01 break equal score ties", vec!["v2.01"], vec![vec!["qps", "tie", "score"]]),
        ("technical_version", "why did TLS 1.3 fail boundary version probes", vec!["1.3"], vec![vec!["tls", "boundary", "version"]]),
        ("technical_version", "how does FIPS 180-4 verify source digests", vec!["180-4"], vec![vec!["fips", "verify", "digest"]]),
        ("technical_version", "why did u16 SegmentIdOverflow reject monolithic files", vec!["u16"], vec![vec!["segmentidoverflow", "monolithic", "segment"]]),
        ("technical_version", "how does T4 0.85 trigger alternate queries", vec!["0.85"], vec![vec!["t4", "trigger", "alternate"]]),
        ("technical_version", "how does UB-44 score contextual gate benchmarks", vec!["ub-44"], vec![vec!["contextual", "gate", "benchmark"]]),
        ("technical_version", "how does 32 KiB chunker preserve newline boundaries", vec![], vec![vec!["32", "chunk", "newline", "boundary"]]),
        ("technical_version", "how do 64 KiB Merkle blocks verify immutable blobs", vec![], vec![vec!["64", "merkle", "blob", "verify"]]),
        ("technical_version", "how does k_lock 8 lock literal top results", vec![], vec![vec!["k_lock", "lock", "literal", "top"]]),
        ("technical_version", "how does scale 0.50 discount alternate query scores", vec!["0.50"], vec![vec!["scale", "alternate", "score"]]),

        // --- Concise non-stopword developer/symbol queries across the 4 categories (20 additional -> 200 total) ---
        ("natural_language", "out of memory compaction", vec![], vec![vec!["out of memory", "oom", "memory"], vec!["compaction"]]),
        ("natural_language", "spin up search replica", vec![], vec![vec!["spin up", "initialize", "spawn"], vec!["search", "replica"]]),
        ("natural_language", "shut down ingestion drain", vec![], vec![vec!["shut down", "shutdown", "terminate"], vec!["ingest", "drain"]]),
        ("natural_language", "tear down ephemeral sandbox", vec![], vec![vec!["tear down", "teardown", "cleanup"], vec!["ephemeral", "sandbox"]]),
        ("natural_language", "blow up gradient accumulation", vec![], vec![vec!["blow up", "explode", "diverge"], vec!["gradient", "accumulation"]]),

        ("exact_identifier", "checkpoint-seal-v3 out of memory", vec!["checkpoint-seal-v3"], vec![vec!["out of memory", "oom", "memory"]]),
        ("exact_identifier", "phoenix-scene-compiler archive bundles", vec!["phoenix-scene-compiler"], vec![vec!["archive", "bundle"]]),
        ("exact_identifier", "phoenix-semantic-lens entity graphs", vec!["phoenix-semantic-lens"], vec![vec!["entity", "graph"]]),
        ("exact_identifier", "northstar-auction-parity deterministic replays", vec!["northstar-auction-parity"], vec![vec!["deterministic", "replay"]]),
        ("exact_identifier", "rerank_v3_generated_top_k_in_place candidates", vec![], vec![vec!["rerank_v3_generated_top_k_in_place", "rerank"], vec!["candidate"]]),

        ("negative_qualification", "fall back literal scoring", vec![], vec![vec!["fall back", "fallback"], vec!["literal", "score"]]),
        ("negative_qualification", "roll back frozen manifest", vec![], vec![vec!["roll back", "rollback", "revert"], vec!["frozen", "manifest"]]),
        ("negative_qualification", "give up checkpoint replay", vec![], vec![vec!["give up", "abort", "stop"], vec!["checkpoint", "replay"]]),
        ("negative_qualification", "RevB_Strict_OrigCov_RewriteCredit BioConsistentScoped", vec![], vec![vec!["revb_strict_origcov_rewritecredit", "bioconsistentscoped"]]),
        ("negative_qualification", "doc_meets_orig_coverage_floor rewrite credits", vec![], vec![vec!["doc_meets_orig_coverage_floor"], vec!["rewrite", "credit"]]),

        ("technical_version", "QPS V2.01 roll back", vec!["v2.01"], vec![vec!["qps"], vec!["roll back", "rollback", "revert"]]),
        ("technical_version", "SegmentIdOverflow u16 chunks", vec!["u16"], vec![vec!["segmentidoverflow"], vec!["chunk", "segment"]]),
        ("technical_version", "FROZEN_TRIGGER_L0_TOP1_LT 30.522 corpora", vec!["30.522"], vec![vec!["frozen_trigger_l0_top1_lt", "corpora"]]),
        ("technical_version", "UB-44 UltraBERT SWORDS benchmarks", vec!["ub-44"], vec![vec!["ultrabert", "swords", "benchmark"]]),
        ("technical_version", "FIPS 180-4 SHA-256 vectors", vec!["180-4", "sha-256"], vec![vec!["fips", "vector"]]),
    ];

    raw.into_iter()
        .enumerate()
        .map(|(idx, (cat, q, req_ids, groups))| CategorizedQueryRubric {
            query_id: format!("phx-q-{:03}", idx + 1),
            category: cat,
            query_text: q,
            required_identifiers: req_ids,
            concept_groups: groups,
        })
        .collect()
}

fn summarize_shadow_category(
    category: &str,
    records: &[&ShadowComparisonRecord],
) -> CategoryShadowSummary {
    let n = records.len();
    if n == 0 {
        return CategoryShadowSummary {
            category: category.to_string(),
            queries_total: 0,
            revc_triggered: 0,
            top8_identical_when_l0_ge_8: 0,
            l0_ge_8_total: 0,
            top10_rank_diff_queries: 0,
            top20_rank_diff_queries: 0,
            top100_rank_diff_queries: 0,
            total_alt_admitted_in_top10: 0,
            total_alt_admitted_in_top20: 0,
            total_alt_admitted_in_top100: 0,
            mean_l0_unique_sources_top8: 0.0,
            mean_revc_unique_sources_top8: 0.0,
            mean_delta_unique_sources_top8: 0.0,
            mean_l0_unique_sources_top10: 0.0,
            mean_revc_unique_sources_top10: 0.0,
            mean_delta_unique_sources_top10: 0.0,
            queries_with_positive_delta_unique_sources_top10: 0,
            queries_with_negative_delta_unique_sources_top10: 0,
        };
    }

    let mut trig = 0usize;
    let mut l0_ge8 = 0usize;
    let mut top8_id_ge8 = 0usize;
    let mut d10 = 0usize;
    let mut d20 = 0usize;
    let mut d100 = 0usize;
    let mut alt10 = 0usize;
    let mut alt20 = 0usize;
    let mut alt100 = 0usize;
    let mut sum_l0_u8 = 0.0;
    let mut sum_revc_u8 = 0.0;
    let mut sum_du8 = 0.0;
    let mut sum_l0_u10 = 0.0;
    let mut sum_revc_u10 = 0.0;
    let mut sum_du10 = 0.0;
    let mut pos_du10 = 0usize;
    let mut neg_du10 = 0usize;

    for r in records {
        if r.revc_triggered {
            trig += 1;
        }
        if r.l0_len >= 8 {
            l0_ge8 += 1;
            if r.top8_identical && r.delta_unique_sources_top8 == 0 {
                top8_id_ge8 += 1;
            }
        }
        if r.top10_differs {
            d10 += 1;
        }
        if r.top20_differs {
            d20 += 1;
        }
        if r.top100_differs {
            d100 += 1;
        }
        alt10 += r.alt_admitted_in_top10;
        alt20 += r.alt_admitted_in_top20;
        alt100 += r.alt_admitted_in_top100;
        sum_l0_u8 += r.l0_unique_sources_top8 as f64;
        sum_revc_u8 += r.revc_unique_sources_top8 as f64;
        sum_du8 += r.delta_unique_sources_top8 as f64;
        sum_l0_u10 += r.l0_unique_sources_top10 as f64;
        sum_revc_u10 += r.revc_unique_sources_top10 as f64;
        sum_du10 += r.delta_unique_sources_top10 as f64;
        if r.delta_unique_sources_top10 > 0 {
            pos_du10 += 1;
        } else if r.delta_unique_sources_top10 < 0 {
            neg_du10 += 1;
        }
    }

    let nf = n as f64;
    CategoryShadowSummary {
        category: category.to_string(),
        queries_total: n,
        revc_triggered: trig,
        top8_identical_when_l0_ge_8: top8_id_ge8,
        l0_ge_8_total: l0_ge8,
        top10_rank_diff_queries: d10,
        top20_rank_diff_queries: d20,
        top100_rank_diff_queries: d100,
        total_alt_admitted_in_top10: alt10,
        total_alt_admitted_in_top20: alt20,
        total_alt_admitted_in_top100: alt100,
        mean_l0_unique_sources_top8: sum_l0_u8 / nf,
        mean_revc_unique_sources_top8: sum_revc_u8 / nf,
        mean_delta_unique_sources_top8: sum_du8 / nf,
        mean_l0_unique_sources_top10: sum_l0_u10 / nf,
        mean_revc_unique_sources_top10: sum_revc_u10 / nf,
        mean_delta_unique_sources_top10: sum_du10 / nf,
        queries_with_positive_delta_unique_sources_top10: pos_du10,
        queries_with_negative_delta_unique_sources_top10: neg_du10,
    }
}

fn run_shadow_isolation_stress(
    adapter: Arc<PhoenixQpsRevCAdapter>,
    rubrics: &[CategorizedQueryRubric],
) -> Result<ShadowIsolationStressReceipt> {
    let mut ref_sc = AdapterSearchScratch::for_adapter(&adapter);
    let cfg_l0 = PhoenixRetrievalConfig {
        mode: RetrievalMode::IncumbentL0,
        output_k: 10,
        ..Default::default()
    };

    // Baseline L0-only latency & reference top-10 IDs across first 100 queries
    let sample_qs = &rubrics[..100];
    let mut ref_ids = Vec::with_capacity(sample_qs.len());
    let mut base_lats = Vec::with_capacity(sample_qs.len());
    for q in sample_qs {
        let t0 = Instant::now();
        let r = adapter.search(q.query_text, &cfg_l0, &mut ref_sc)?;
        base_lats.push(t0.elapsed().as_secs_f64() * 1e6);
        ref_ids.push(
            r.candidates
                .iter()
                .map(|c| c.candidate_chunk_id)
                .collect::<Vec<_>>(),
        );
    }
    base_lats.sort_by(|a, b| a.total_cmp(b));
    let base_med = base_lats[base_lats.len() / 2];

    let stress_runner = IsolatedShadowRunner::new(
        Arc::clone(&adapter),
        ShadowRunnerConfig {
            sample_every_n: 1,
            max_inflight_shadow_tasks: 4,
            output_k: 10,
        },
    );
    let mut live_sc = AdapterSearchScratch::for_adapter(&adapter);
    let mut sh_sc = AdapterSearchScratch::for_adapter(&adapter);

    // 1. 100 queries under injected shadow panic (temporarily silence default panic stderr print)
    let prev_hook = std::panic::take_hook();
    std::panic::set_hook(Box::new(|_| {}));
    stress_runner.set_inject_shadow_panic(true);
    let mut panic_lats = Vec::with_capacity(sample_qs.len());
    let mut panic_mis = 0usize;
    for (i, q) in sample_qs.iter().enumerate() {
        let t0 = Instant::now();
        let (live, sh) = stress_runner.execute_live_with_isolated_shadow(
            &q.query_id,
            q.category,
            q.query_text,
            &mut live_sc,
            &mut sh_sc,
        )?;
        panic_lats.push(t0.elapsed().as_secs_f64() * 1e6);
        assert!(sh.is_none());
        let got: Vec<u64> = live
            .candidates
            .iter()
            .map(|c| c.candidate_chunk_id)
            .collect();
        if got != ref_ids[i] {
            panic_mis += 1;
        }
    }
    stress_runner.set_inject_shadow_panic(false);
    std::panic::set_hook(prev_hook);
    panic_lats.sort_by(|a, b| a.total_cmp(b));
    let panic_med = panic_lats[panic_lats.len() / 2];

    // 2. 100 queries under saturated shadow concurrency (overload shedding)
    stress_runner.force_inflight_permits_for_test(4);
    let mut shed_lats = Vec::with_capacity(sample_qs.len());
    let mut shed_mis = 0usize;
    for (i, q) in sample_qs.iter().enumerate() {
        let t0 = Instant::now();
        let (live, sh) = stress_runner.execute_live_with_isolated_shadow(
            &q.query_id,
            q.category,
            q.query_text,
            &mut live_sc,
            &mut sh_sc,
        )?;
        shed_lats.push(t0.elapsed().as_secs_f64() * 1e6);
        assert!(sh.is_none());
        let got: Vec<u64> = live
            .candidates
            .iter()
            .map(|c| c.candidate_chunk_id)
            .collect();
        if got != ref_ids[i] {
            shed_mis += 1;
        }
    }
    stress_runner.force_inflight_permits_for_test(0);
    shed_lats.sort_by(|a, b| a.total_cmp(b));
    let shed_med = shed_lats[shed_lats.len() / 2];

    let snap = stress_runner.snapshot();
    Ok(ShadowIsolationStressReceipt {
        simulated_panic_queries: sample_qs.len(),
        simulated_panic_isolated_count: snap.shadow_errors_isolated as usize,
        simulated_panic_live_l0_errors: snap.live_user_visible_errors as usize,
        simulated_panic_live_l0_ranking_mismatches: panic_mis,
        simulated_overload_queries: sample_qs.len(),
        simulated_overload_shed_count: snap.shadow_queries_shed_overload as usize,
        simulated_overload_live_l0_errors: snap.live_user_visible_errors as usize,
        simulated_overload_live_l0_ranking_mismatches: shed_mis,
        baseline_l0_only_median_us: base_med,
        overload_shed_live_l0_median_us: shed_med,
        panic_isolated_live_l0_median_us: panic_med,
    })
}

/// Blinded relevance grading (0 / 1 / 2) of a single candidate chunk using verified expanded
/// context (`InMemorySourceStore`), completely agnostic to whether the candidate came from
/// `IncumbentL0` or `OptInRevC`.
fn grade_candidate_relevance_blinded(
    adapter: &PhoenixQpsRevCAdapter,
    mem_store: &InMemorySourceStore,
    rubric: &CategorizedQueryRubric,
    chunk_id: u64,
    rank: usize,
) -> u8 {
    let idx = chunk_id as usize;
    let prov = adapter.chunk_provenance()[idx].clone();
    let title = &adapter.chunk_texts()[idx].0;
    let dummy_cand = phoenix_qps_revc_adapter::RetrievedCandidate {
        candidate_chunk_id: chunk_id,
        rank,
        l0_rank: None,
        l0_score: None,
        origin_route: phoenix_qps_revc_adapter::CandidateOriginRoute::L0Incumbent,
        source_provenance: prov,
    };
    let exp = expand_candidate_context(&dummy_cand, mem_store, ContextExpansionConfig::default());
    if !exp.is_verified_and_interpretable() {
        return 0;
    }
    let full_low = format!("{} {}", title, exp.full_expanded_text()).to_lowercase();
    let full_norm = full_low.replace('_', "-");

    // 1. All required exact identifiers (if any) must be present (allowing kebab/snake equivalence
    //    only when the identifier matches)
    for &req_id in &rubric.required_identifiers {
        let id_low = req_id.to_lowercase();
        let id_norm = id_low.replace('_', "-");
        if !full_low.contains(&id_low) && !full_norm.contains(&id_norm) {
            return 0;
        }
    }

    // 2. Concept-group coverage + lexical query-token recall
    let total_groups = rubric.concept_groups.len().max(1);
    let mut matched_groups = 0usize;
    for grp in &rubric.concept_groups {
        if grp.iter().any(|term| {
            let t = term.to_lowercase();
            full_low.contains(&t) || full_norm.contains(&t.replace('_', "-"))
        }) {
            matched_groups += 1;
        }
    }

    let ratio = (matched_groups as f64) / (total_groups as f64);
    if ratio >= 0.80 {
        2
    } else if ratio >= 0.50 {
        1
    } else {
        0
    }
}

fn score_arm_list_blinded(
    adapter: &PhoenixQpsRevCAdapter,
    mem_store: &InMemorySourceStore,
    rubric: &CategorizedQueryRubric,
    chunk_ids: &[u64],
    cutoff_k: usize,
) -> (f64, usize, usize) {
    let mut dcg = 0.0;
    let mut rel_hits = 0usize;
    let mut high_hits = 0usize;
    for (i, &cid) in chunk_ids.iter().take(cutoff_k).enumerate() {
        let rank = i + 1;
        let grade = grade_candidate_relevance_blinded(adapter, mem_store, rubric, cid, rank);
        if grade >= 1 {
            rel_hits += 1;
        }
        if grade >= 2 {
            high_hits += 1;
        }
        let gain = ((1u32 << grade) - 1) as f64;
        let discount = (rank as f64 + 1.0).log2();
        dcg += gain / discount;
    }
    (dcg, rel_hits, high_hits)
}

fn summarize_blinded_stratum(
    stratum: &'static str,
    evals: &[&BlindedCardUnblindedEvaluation],
) -> BlindedStratumSummary {
    let mut wins = 0usize;
    let mut ties = 0usize;
    let mut losses = 0usize;
    let mut net_rel: isize = 0;
    let mut net_high: isize = 0;
    let mut sum_ddcg = 0.0;
    let mut sum_du10 = 0.0;
    let mut by_cat: BTreeMap<String, (usize, usize, usize, usize, isize, f64)> = BTreeMap::new();

    for e in evals {
        match e.unblinded_outcome {
            "RevC_Win" => wins += 1,
            "RevC_Loss" => losses += 1,
            _ => ties += 1,
        }
        net_rel += e.unblinded_delta_relevant_hits;
        net_high += (e.unblinded_revc_highly_relevant_hits as isize)
            - (e.unblinded_l0_highly_relevant_hits as isize);
        sum_ddcg += e.unblinded_delta_dcg;
        sum_du10 += e.delta_unique_sources_top10 as f64;

        let entry = by_cat
            .entry(e.query_category.clone())
            .or_insert((0, 0, 0, 0, 0, 0.0));
        entry.0 += 1;
        match e.unblinded_outcome {
            "RevC_Win" => entry.1 += 1,
            "RevC_Loss" => entry.3 += 1,
            _ => entry.2 += 1,
        }
        entry.4 += e.unblinded_delta_relevant_hits;
        entry.5 += e.unblinded_delta_dcg;
    }

    let n = evals.len().max(1) as f64;
    let by_category = by_cat
        .into_iter()
        .map(|(k, (cnt, w, t, l, nr, s_dcg))| {
            (
                k,
                serde_json::json!({
                    "diff_queries": cnt,
                    "revc_wins": w,
                    "ties": t,
                    "revc_losses": l,
                    "net_relevant_hits_delta": nr,
                    "mean_delta_dcg": s_dcg / (cnt.max(1) as f64),
                }),
            )
        })
        .collect();

    BlindedStratumSummary {
        stratum,
        diff_queries_evaluated: evals.len(),
        revc_wins_dcg: wins,
        ties_dcg: ties,
        revc_losses_dcg: losses,
        revc_net_relevant_hits_delta: net_rel,
        revc_net_highly_relevant_hits_delta: net_high,
        mean_delta_dcg: if evals.is_empty() { 0.0 } else { sum_ddcg / n },
        mean_delta_unique_sources_top10: if evals.is_empty() { 0.0 } else { sum_du10 / n },
        by_category,
    }
}

fn main() -> Result<()> {
    let repo_root = PathBuf::from(r"c:\code land\clean-rust");
    let results_dir = repo_root
        .join("experiments")
        .join("phoenix-qps-revc-integration")
        .join("results");
    fs::create_dir_all(&results_dir)?;
    let out_report_path = results_dir.join("gate_ab_shadow_eval.json");
    let out_packet_path = results_dir.join("gate_b_blinded_rank_diff_packet.json");

    println!("Loading genuine 1,958-source Phoenix/Bonsai corpus (FIPS 180-4 SHA-256)...");
    let (docs, mem_store) = collect_genuine_phoenix_sources_sha256(&repo_root)?;
    let corpus_bytes: usize = docs.iter().map(|d| d.body.len()).sum();
    let adapter = Arc::new(PhoenixQpsRevCAdapter::build(
        &docs,
        ChunkingConfig::default(),
    )?);

    let rubrics = build_140_categorized_phoenix_queries();
    let query_strs: Vec<&str> = rubrics.iter().map(|r| r.query_text).collect();

    println!(
        "Executing Gate A Live Concurrent Rollback Toggle & Boundary 1/2 Verification (8 threads x {} queries x 3 phases = {} queries)...",
        query_strs.len(),
        8 * query_strs.len() * 3
    );
    let gate_a_receipt =
        verify_gate_a_live_rollback_and_boundaries(Arc::clone(&adapter), &query_strs, 8)?;
    assert_eq!(gate_a_receipt.phase2_revc_vs_reference_mismatches, 0);
    assert_eq!(gate_a_receipt.phase2_top8_lock_invariance_violations, 0);
    assert_eq!(
        gate_a_receipt.phase3_bit_for_bit_l0_restoration_mismatches,
        0
    );
    assert!(gate_a_receipt.boundary1_documentary_completeness_always_false);
    assert!(gate_a_receipt.boundary2_mode_independent_refusal_verified);
    println!(
        "  Gate A PASS: {} concurrent queries, 0 Phase-2 RevC mismatches, 0 top-8 invariance violations, 0 Phase-3 L0 restoration mismatches, Boundary 1 & 2 verified.",
        gate_a_receipt.total_concurrent_queries_executed
    );

    println!("Executing Gate B Shadow Isolation Stress (100 panic-injected + 100 overload-shed queries)...");
    let stress_receipt = run_shadow_isolation_stress(Arc::clone(&adapter), &rubrics)?;
    assert_eq!(stress_receipt.simulated_panic_live_l0_errors, 0);
    assert_eq!(stress_receipt.simulated_panic_live_l0_ranking_mismatches, 0);
    assert_eq!(stress_receipt.simulated_overload_live_l0_errors, 0);
    assert_eq!(
        stress_receipt.simulated_overload_live_l0_ranking_mismatches,
        0
    );
    println!(
        "  Gate B Isolation PASS: {}/{} panics isolated (0 live errors), {}/{} overload tasks shed (0 live errors; baseline L0 med {:.1} us vs shed med {:.1} us).",
        stress_receipt.simulated_panic_isolated_count,
        stress_receipt.simulated_panic_queries,
        stress_receipt.simulated_overload_shed_count,
        stress_receipt.simulated_overload_queries,
        stress_receipt.baseline_l0_only_median_us,
        stress_receipt.overload_shed_live_l0_median_us
    );

    println!("Executing Gate B Shadow Evaluation across 200 categorized Phoenix queries...");
    let shadow_runner = IsolatedShadowRunner::new(
        Arc::clone(&adapter),
        ShadowRunnerConfig {
            sample_every_n: 1,
            max_inflight_shadow_tasks: 8,
            output_k: 100,
        },
    );
    let mut live_sc = AdapterSearchScratch::for_adapter(&adapter);
    let mut sh_sc = AdapterSearchScratch::for_adapter(&adapter);
    let mut shadow_records = Vec::with_capacity(rubrics.len());

    for r in &rubrics {
        let (live_resp, sh_rec) = shadow_runner.execute_live_with_isolated_shadow(
            &r.query_id,
            r.category,
            r.query_text,
            &mut live_sc,
            &mut sh_sc,
        )?;
        assert_eq!(live_resp.mode_executed, RetrievalMode::IncumbentL0);
        shadow_records.push(sh_rec.expect("100% shadow sampling in Gate B eval"));
    }

    let all_refs: Vec<&ShadowComparisonRecord> = shadow_records.iter().collect();
    let overall_summary = summarize_shadow_category("ALL_200_PHOENIX_QUERIES", &all_refs);
    assert_eq!(
        overall_summary.top8_identical_when_l0_ge_8, overall_summary.l0_ge_8_total,
        "Mathematical theorem violated: top-8 must be identical whenever |L0| >= 8!"
    );

    let categories = [
        "natural_language",
        "exact_identifier",
        "negative_qualification",
        "technical_version",
    ];
    let mut cat_summaries = Vec::with_capacity(categories.len());
    for &cat in &categories {
        let crefs: Vec<&ShadowComparisonRecord> = shadow_records
            .iter()
            .filter(|r| r.query_category == cat)
            .collect();
        cat_summaries.push(summarize_shadow_category(cat, &crefs));
    }

    println!(
        "  Gate B Shadow Summary: {}/{} triggered, {}/{} |L0|>=8 top-8 identical (delta_top8 = {:.4}), {} top-10 rank-diffs, {} top-20 rank-diffs, {} top-100 rank-diffs, mean delta_unique_sources_top10 = {:+.4}",
        overall_summary.revc_triggered,
        overall_summary.queries_total,
        overall_summary.top8_identical_when_l0_ge_8,
        overall_summary.l0_ge_8_total,
        overall_summary.mean_delta_unique_sources_top8,
        overall_summary.top10_rank_diff_queries,
        overall_summary.top20_rank_diff_queries,
        overall_summary.top100_rank_diff_queries,
        overall_summary.mean_delta_unique_sources_top10
    );

    // Build Blinded Rank-Diff Packet (top-10 primary + top-20 secondary stratum)
    let seed = "neon-gate-b-blinded-rank-diff-2026-11-23";
    let (blinded_cards, unblinding_keys) =
        build_blinded_rank_diff_packet(&adapter, &shadow_records, seed, true);

    let packet_artifact = BlindedPacketArtifact {
        schema: "phoenix_qps_revc_gate_b_blinded_packet_v1",
        blinding_seed: seed,
        total_queries_screened: shadow_records.len(),
        blinded_cards_count: blinded_cards.len(),
        blinded_cards: blinded_cards.clone(),
        sealed_unblinding_key: unblinding_keys.clone(),
    };
    serde_json::to_writer_pretty(File::create(&out_packet_path)?, &packet_artifact)?;

    // Grade blinded Arm A vs Arm B first, THEN unblind!
    let mut evaluations = Vec::with_capacity(blinded_cards.len());
    for (card, key) in blinded_cards.iter().zip(unblinding_keys.iter()) {
        assert_eq!(card.card_id, key.card_id);
        let rec = shadow_records
            .iter()
            .find(|r| r.query_id == card.query_id)
            .unwrap();
        let rubric = rubrics
            .iter()
            .find(|r| r.query_id == card.query_id)
            .unwrap();
        let cutoff_k = match card.diff_stratum {
            "top10_rank_diff" => 10,
            "top20_rank_diff" => 20,
            _ => 100,
        };
        let (l0_list, revc_list) = match cutoff_k {
            10 => (&rec.l0_top10_chunk_ids, &rec.revc_top10_chunk_ids),
            20 => (&rec.l0_top20_chunk_ids, &rec.revc_top20_chunk_ids),
            _ => (&rec.l0_top100_chunk_ids, &rec.revc_top100_chunk_ids),
        };
        let (arm_a_list, arm_b_list) = if key.arm_a_is_revc {
            (revc_list, l0_list)
        } else {
            (l0_list, revc_list)
        };

        // Step 1: Score Arm A and Arm B blinded
        let (a_dcg, a_rel, a_high) =
            score_arm_list_blinded(&adapter, &mem_store, rubric, arm_a_list, cutoff_k);
        let (b_dcg, b_rel, b_high) =
            score_arm_list_blinded(&adapter, &mem_store, rubric, arm_b_list, cutoff_k);

        // Step 2: Apply sealed unblinding key
        let (l0_dcg, revc_dcg, l0_rel, revc_rel, l0_high, revc_high) = if key.arm_a_is_revc {
            (b_dcg, a_dcg, b_rel, a_rel, b_high, a_high)
        } else {
            (a_dcg, b_dcg, a_rel, b_rel, a_high, b_high)
        };
        let delta_dcg = revc_dcg - l0_dcg;
        let outcome = if delta_dcg > 1e-9 {
            "RevC_Win"
        } else if delta_dcg < -1e-9 {
            "RevC_Loss"
        } else {
            "Tie"
        };

        evaluations.push(BlindedCardUnblindedEvaluation {
            card_id: card.card_id.clone(),
            query_id: card.query_id.clone(),
            query_category: card.query_category.clone(),
            query_text: card.query_text.clone(),
            diff_stratum: card.diff_stratum,
            differing_ranks: card.differing_ranks.clone(),
            blinded_arm_a_dcg: a_dcg,
            blinded_arm_b_dcg: b_dcg,
            blinded_arm_a_relevant_hits: a_rel,
            blinded_arm_b_relevant_hits: b_rel,
            blinded_arm_a_highly_relevant_hits: a_high,
            blinded_arm_b_highly_relevant_hits: b_high,
            unblinded_arm_a_was_revc: key.arm_a_is_revc,
            unblinded_l0_dcg: l0_dcg,
            unblinded_revc_dcg: revc_dcg,
            unblinded_delta_dcg: delta_dcg,
            unblinded_l0_relevant_hits: l0_rel,
            unblinded_revc_relevant_hits: revc_rel,
            unblinded_delta_relevant_hits: (revc_rel as isize) - (l0_rel as isize),
            unblinded_l0_highly_relevant_hits: l0_high,
            unblinded_revc_highly_relevant_hits: revc_high,
            unblinded_outcome: outcome,
            delta_unique_sources_top10: rec.delta_unique_sources_top10,
        });
    }

    let top10_evals: Vec<&BlindedCardUnblindedEvaluation> = evaluations
        .iter()
        .filter(|e| e.diff_stratum == "top10_rank_diff")
        .collect();
    let top20_evals: Vec<&BlindedCardUnblindedEvaluation> = evaluations
        .iter()
        .filter(|e| e.diff_stratum == "top10_rank_diff" || e.diff_stratum == "top20_rank_diff")
        .collect();
    let all_diff_evals: Vec<&BlindedCardUnblindedEvaluation> = evaluations.iter().collect();

    let top10_summary = summarize_blinded_stratum("top10_rank_diff", &top10_evals);
    let top20_summary = summarize_blinded_stratum("top10_plus_top20_rank_diff", &top20_evals);
    let all_diff_summary = summarize_blinded_stratum("all_top100_rank_diff", &all_diff_evals);

    println!(
        "  Gate B Blinded Rank-Diff Evaluation (Top-10 Stratum: {} diff queries): RevC Wins={}, Ties={}, Losses={}, Net Relevant Hits={:+}, Mean ΔDCG@10={:+.4}",
        top10_summary.diff_queries_evaluated,
        top10_summary.revc_wins_dcg,
        top10_summary.ties_dcg,
        top10_summary.revc_losses_dcg,
        top10_summary.revc_net_relevant_hits_delta,
        top10_summary.mean_delta_dcg
    );
    println!(
        "  Gate B Blinded Rank-Diff Evaluation (Top-20 Combined Stratum: {} diff queries): RevC Wins={}, Ties={}, Losses={}, Net Relevant Hits={:+}, Mean ΔDCG={:+.4}",
        top20_summary.diff_queries_evaluated,
        top20_summary.revc_wins_dcg,
        top20_summary.ties_dcg,
        top20_summary.revc_losses_dcg,
        top20_summary.revc_net_relevant_hits_delta,
        top20_summary.mean_delta_dcg
    );
    println!(
        "  Gate B Blinded Rank-Diff Evaluation (All Top-100 Rank-Diff Stratum: {} diff queries across all 4 categories): RevC Wins={}, Ties={}, Losses={}, Net Relevant Hits={:+}, Net High-Rel Hits={:+}, Mean ΔDCG={:+.4}",
        all_diff_summary.diff_queries_evaluated,
        all_diff_summary.revc_wins_dcg,
        all_diff_summary.ties_dcg,
        all_diff_summary.revc_losses_dcg,
        all_diff_summary.revc_net_relevant_hits_delta,
        all_diff_summary.revc_net_highly_relevant_hits_delta,
        all_diff_summary.mean_delta_dcg
    );

    let report = GateABQualificationReport {
        schema: "phoenix_qps_revc_gate_ab_qualification_v1",
        authorization_basis: "NEON_QPS_REVC_OWNER_REVIEW: STAGING_INTEGRATION_AND_SHADOW_APPROVED (Gates A & B) / LIVE_CANARY_SEPARATE_GATE (Gate C HOLD) / PRODUCTION_DEFAULT_UNCHANGED",
        gate_c_live_canary_status: "HOLD_FOR_SEPARATE_DEPLOYMENT_REVIEW",
        production_default_mode: "RetrievalMode::IncumbentL0",
        corpus_sources: docs.len(),
        corpus_chunks: adapter.chunk_count(),
        corpus_bytes,
        gate_a_live_rollback_receipt: gate_a_receipt,
        gate_b_shadow_isolation_stress: stress_receipt,
        gate_b_shadow_telemetry: shadow_runner.snapshot(),
        gate_b_overall_shadow_summary: overall_summary,
        gate_b_category_shadow_summaries: cat_summaries,
        gate_b_blinded_top10_stratum_summary: top10_summary,
        gate_b_blinded_top20_stratum_summary: top20_summary,
        gate_b_blinded_all_rank_diff_stratum_summary: all_diff_summary,
        gate_b_blinded_evaluations: evaluations,
    };

    serde_json::to_writer_pretty(File::create(&out_report_path)?, &report)?;
    println!(
        "Wrote Gate A & B qualification report to {}\nWrote blinded rank-diff packet to {}",
        out_report_path.display(),
        out_packet_path.display()
    );
    Ok(())
}
