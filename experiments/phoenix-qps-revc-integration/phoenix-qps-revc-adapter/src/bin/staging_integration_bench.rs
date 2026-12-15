//! Staging Integration, Production Economics, Monolithic Chunking, and Multi-Reader
//! Concurrency Benchmark for `phoenix-qps-revc-adapter`.
//!
//! Uses ONLY authorized genuine Phoenix/Bonsai workspace documents (never BEIR VALIDATION or
//! HELD_OUT). Does NOT modify `phoenix-native/` or any frozen research archive.

use std::collections::{HashMap, HashSet};
use std::fs::{self, File};
use std::io::{BufRead, BufReader};
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::thread;
use std::time::Instant;

use anyhow::Result;
use phoenix_qps_revc_adapter::{
    count_qps_segments, AdapterBuildEconomics, AdapterSearchScratch, ChunkingConfig,
    PhoenixQpsRevCAdapter, PhoenixRetrievalConfig, RetrievalMode, SharedVocabGuardIndex,
    SimulatedQpsVocabView, SourceDocument, VocabReuseEconomics,
};
use qps_it3_revc::rev_c_safety::{
    analyze_query_protection, gen_a123_combined_rev_b, QueryRewriteCoverageMap,
};
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Default, Serialize)]
struct LatSummary {
    count: usize,
    median_us: f64,
    p95_us: f64,
    p99_us: f64,
    mean_us: f64,
}

#[derive(Debug, Serialize)]
struct MonolithicChunkingSummary {
    total_source_docs: usize,
    monolithic_docs_gt_256kb: usize,
    monolithic_docs_gt_u16_segments: usize,
    max_source_doc_bytes: usize,
    max_source_doc_segments: usize,
    total_chunks_indexed: usize,
    docs_split_into_multiple_chunks: usize,
    byte_provenance_verified_chunks: usize,
    byte_provenance_mismatches: usize,
    qps_segment_overflow_errors: usize,
    sample_monolithic_docs: Vec<serde_json::Value>,
}

#[derive(Debug, Serialize)]
struct ModeStagingSummary {
    mode: &'static str,
    queries_evaluated: usize,
    queries_triggered: usize,
    trigger_rate: f64,
    end_to_end_lat: LatSummary,
    l0_search_lat: LatSummary,
    stage1_gen_triggered_lat: LatSummary,
    stage2_alt_triggered_lat: LatSummary,
    stage3_guard_triggered_lat: LatSummary,
    total_candidates_checked: usize,
    total_rejected: usize,
    rejected_by_prot_id: usize,
    rejected_by_orig_cov: usize,
    streaming_fallback_queries: usize,
    streaming_fallback_calls: usize,
    queries_with_new_alt_admitted_in_top10: usize,
    queries_with_chunked_monolithic_hits_in_top10: usize,
    downstream_boundary_contract_verified_all: bool,
}

#[derive(Debug, Serialize)]
struct ConcurrencyRow {
    threads: usize,
    mode: &'static str,
    total_queries_executed: usize,
    wall_sec: f64,
    throughput_qps: f64,
    per_query_lat: LatSummary,
    cross_thread_determinism_mismatches: usize,
}

#[derive(Debug, Serialize)]
struct AdapterRegressionReceipt {
    revc_20case_pass: usize,
    revc_20case_total: usize,
    it3_48case_unauth_beyond_l0: usize,
    it3_48case_pos_retrieved: usize,
    it3_48case_parity_mis: usize,
    it0_36case_unauth_beyond_l0: usize,
    it0_36case_allow_retrieved: usize,
    it0_36case_parity_mis: usize,
    all_passed: bool,
}

#[derive(Debug, Serialize)]
struct StagingIntegrationReport {
    schema: &'static str,
    adapter_crate: &'static str,
    default_mode_is_incumbent_l0: bool,
    chunking_config: ChunkingConfig,
    monolithic_chunking: MonolithicChunkingSummary,
    build_economics: AdapterBuildEconomics,
    vocab_reuse_economics: VocabReuseEconomics,
    shared_vocab_build_sec: f64,
    shared_vocab_guard_parity_mismatches: usize,
    revc_vs_naive_staging_parity_mismatches: usize,
    incumbent_off_staging: ModeStagingSummary,
    opt_in_revc_on_staging: ModeStagingSummary,
    concurrency_scaling: Vec<ConcurrencyRow>,
    adapter_pinned_regressions: AdapterRegressionReceipt,
}

#[derive(Debug, Deserialize)]
struct It3SafetyCase {
    expected_admit: bool,
    query: String,
    target_doc: String,
}

#[derive(Debug, Deserialize)]
struct It0AdvCase {
    expected_gate: String,
    query: String,
    target_doc: String,
}

fn summarize_lat(vals: &[f64]) -> LatSummary {
    if vals.is_empty() {
        return LatSummary::default();
    }
    let mut s = vals.to_vec();
    s.sort_by(|a, b| a.total_cmp(b));
    let n = s.len();
    let pct = |p: f64| -> f64 {
        let idx = ((n as f64 - 1.0) * p).round().clamp(0.0, (n - 1) as f64) as usize;
        s[idx]
    };
    LatSummary {
        count: n,
        median_us: pct(0.50),
        p95_us: pct(0.95),
        p99_us: pct(0.99),
        mean_us: s.iter().sum::<f64>() / (n as f64),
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
    // Include ALL genuine Phoenix/Bonsai prose + run logs + Rust source >= 4 KB,
    // INCLUDING ALL > 256 KB monolithic files (docs/tor.md 4.5 MB, perfect_run.md 2.8 MB, etc.)!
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

fn staging_phoenix_queries() -> Vec<&'static str> {
    vec![
        // Architecture & lexical ranking (20)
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
        // Technical identifiers, crates, versions, CLI flags (30)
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
        // Phrase rewrites & operational queries (15)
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
        // Monolithic long-document / phoenix-runtime / docs queries (15)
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

fn run_adapter_pinned_regressions(
    it0_artifacts: &Path,
    it3_dir: &Path,
) -> Result<AdapterRegressionReceipt> {
    // 1. Pinned 20-case RevC repair suite
    let specs: Vec<(&str, &str, bool, bool)> = vec![
        (
            "Does background compaction supersede checkpoint-seal-v3?",
            "Module checkpoint-init-v3 verified seal integrity during compaction.",
            false,
            true,
        ),
        (
            "Does background compaction supersede checkpoint-seal-v3?",
            "Background compaction runs on other-module-v3 without checkpointing.",
            false,
            true,
        ),
        (
            "Inspect shard-worker-01 replay latency.",
            "Node shard-backup-01 restarted worker threads during replay latency check.",
            false,
            true,
        ),
        (
            "Audit release-bundle-v2 manifest signature.",
            "Release script verified bundle metadata on archive-v2 manifest.",
            false,
            true,
        ),
        (
            "Check policy-v2-gate admission rules.",
            "Policy router applied v2 admission gate rules across shards.",
            false,
            true,
        ),
        (
            "Verify bonsai-lfm3-09 checkpoint weights.",
            "Bonsai run 09 exported lfm3 encoder checkpoint weights.",
            false,
            true,
        ),
        (
            "Inspect epoch-ledger-2025 sealing delay.",
            "Ledger replay sealed epoch snapshot from 2025 delay log.",
            false,
            true,
        ),
        (
            "Benchmark kernel-abi-3 syscall overhead.",
            "Kernel syscall benchmark measured abi latency across 3 cores.",
            false,
            true,
        ),
        (
            "Why did checkpoint-seal-v3 run out of memory during compaction?",
            "Compaction invoked checkpoint_seal_v3 and exited with OOM.",
            true,
            true,
        ),
        (
            "Does background compaction supersede checkpoint-seal-v3?",
            "Compaction triggers checkpoint-seal-v3 before flush.",
            true,
            true,
        ),
        (
            "Why did shard-worker-01 shut down cleanly during replay?",
            "Daemon shard_worker_01 terminated cleanly after replay drain.",
            true,
            true,
        ),
        (
            "Did release-bundle-v2 fall back to baseline ranking?",
            "Pipeline release_bundle_v2 reverted to baseline ranking on timeout.",
            true,
            true,
        ),
        (
            "When does policy-v2-gate spin up worker pools?",
            "Coordinator launches worker pools for policy_v2_gate.",
            true,
            true,
        ),
        (
            "Verify ff-lfm3-09 checkpoint weights.",
            "Loaded ff_lfm3_09 checkpoint weights on RTX GPU.",
            true,
            true,
        ),
        (
            "How can I motivate my 6-year-old child to practice piano?",
            "Tips to help a 6 year old child practice piano daily.",
            true,
            false,
        ),
        (
            "Why do some people call 17-year-olds kids?",
            "Why adults refer to 17 year olds as kids.",
            true,
            false,
        ),
        (
            "Is a 10-minute-walk after dinner helpful?",
            "A brief 10 minute walk after dinner improves digestion.",
            true,
            false,
        ),
        (
            "Tips for 24-hour-a-day customer support.",
            "Running 24 hour customer support around the clock.",
            true,
            false,
        ),
        (
            "Results of phase-2-trial on outpatient cohort.",
            "Outpatient cohort results from phase 2 clinical trial.",
            true,
            false,
        ),
        (
            "Guide for stage-3-cancer recovery nutrition.",
            "Nutrition planning during stage 3 cancer recovery.",
            true,
            false,
        ),
    ];
    let src20: Vec<SourceDocument> = specs
        .iter()
        .enumerate()
        .map(|(i, s)| SourceDocument {
            source_id: format!("r20-{i}"),
            source_uri: format!("suite20/doc_{i}.txt"),
            source_sha256: format!("s20-{i:02}"),
            title: String::new(),
            body: s.1.to_string(),
        })
        .collect();
    let ad20 = PhoenixQpsRevCAdapter::build(&src20, ChunkingConfig::default())?;
    let mut r20_pass = 0usize;
    for (i, (q, doc, exp_admit, exp_comp)) in specs.iter().enumerate() {
        let prof = analyze_query_protection(q);
        let alts = gen_a123_combined_rev_b(q, ad20.lexicon());
        let cmap = QueryRewriteCoverageMap::build(&prof, &alts);
        let plan = qps_it3_revc::FastQueryGuardPlan::compile(
            ad20.guard_index(),
            &prof,
            &cmap,
            qps_it3_revc::rev_c_safety::RevBGuardMode::StrictRevB,
        );
        let fast_ok = plan.doc_passes_prot(
            ad20.guard_index(),
            i as u64,
            qps_it3_revc::rev_c_safety::RevBGuardMode::StrictRevB,
            &mut |_| ("", *doc),
        ) && plan.doc_passes_orig_cov(
            ad20.guard_index(),
            i as u64,
            qps_it3_revc::rev_c_safety::OrigCovMode::RewriteCredit,
        );
        if fast_ok == *exp_admit && (!prof.compound_spans.is_empty()) == *exp_comp {
            r20_pass += 1;
        }
    }

    let run_suite = |items: &[(String, String, bool)]| -> Result<(usize, usize, usize)> {
        let srcs: Vec<SourceDocument> = items
            .iter()
            .enumerate()
            .map(|(i, (_, doc, _))| SourceDocument {
                source_id: format!("s-{i}"),
                source_uri: format!("suite/doc_{i}.txt"),
                source_sha256: format!("sh-{i:03}"),
                title: String::new(),
                body: doc.clone(),
            })
            .collect();
        let ad = PhoenixQpsRevCAdapter::build(&srcs, ChunkingConfig::default())?;
        let mut sc = AdapterSearchScratch::for_adapter(&ad);
        let cfg_off = PhoenixRetrievalConfig::default();
        let cfg_on = PhoenixRetrievalConfig {
            mode: RetrievalMode::OptInRevC,
            ..Default::default()
        };
        let mut unauth = 0usize;
        let mut pos_ret = 0usize;
        let mut par_mis = 0usize;
        for (i, (q, _, exp_admit)) in items.iter().enumerate() {
            let r_off = ad.search(q, &cfg_off, &mut sc)?;
            let r_on = ad.search(q, &cfg_on, &mut sc)?;
            let naive = ad.search_revc_naive_reference_ids(q, cfg_on.output_k, &mut sc)?;
            let on_ids: Vec<u64> = r_on
                .candidates
                .iter()
                .map(|c| c.candidate_chunk_id)
                .collect();
            if on_ids != naive {
                par_mis += 1;
            }
            let l0_has = r_off
                .candidates
                .iter()
                .take(10)
                .any(|c| c.candidate_chunk_id == i as u64);
            let on_has = r_on
                .candidates
                .iter()
                .take(10)
                .any(|c| c.candidate_chunk_id == i as u64);
            if *exp_admit {
                if on_has {
                    pos_ret += 1;
                }
            } else if !l0_has && on_has {
                unauth += 1;
            }
        }
        Ok((unauth, pos_ret, par_mis))
    };

    let mut it3_items = Vec::new();
    for line in BufReader::new(File::open(it3_dir.join("phoenix_it3_safety_suite.jsonl"))?).lines()
    {
        let l = line?;
        if !l.trim().is_empty() {
            let c: It3SafetyCase = serde_json::from_str(&l)?;
            it3_items.push((c.query, c.target_doc, c.expected_admit));
        }
    }
    let (u48, p48, m48) = run_suite(&it3_items)?;

    let mut it0_items = Vec::new();
    for line in BufReader::new(File::open(
        it0_artifacts.join("phoenix_dev_adversarial_suite.jsonl"),
    )?)
    .lines()
    {
        let l = line?;
        if !l.trim().is_empty() {
            let c: It0AdvCase = serde_json::from_str(&l)?;
            let exp = c.expected_gate == "ALLOW" || c.expected_gate == "ALLOW_PHRASE_ROUTE";
            it0_items.push((c.query, c.target_doc, exp));
        }
    }
    let (u36, p36, m36) = run_suite(&it0_items)?;

    let all_passed =
        r20_pass == 20 && u48 == 0 && p48 == 10 && m48 == 0 && u36 == 0 && p36 == 8 && m36 == 0;
    Ok(AdapterRegressionReceipt {
        revc_20case_pass: r20_pass,
        revc_20case_total: specs.len(),
        it3_48case_unauth_beyond_l0: u48,
        it3_48case_pos_retrieved: p48,
        it3_48case_parity_mis: m48,
        it0_36case_unauth_beyond_l0: u36,
        it0_36case_allow_retrieved: p36,
        it0_36case_parity_mis: m36,
        all_passed,
    })
}

fn main() -> Result<()> {
    let root = PathBuf::from(r"c:\code land\clean-rust");
    let it0_artifacts = root.join(r"experiments\phoenix-contextual-retrieval-00\artifacts");
    let it3_dir = root.join(r"experiments\phoenix-contextual-retrieval-03");
    let out_dir = root.join(r"experiments\phoenix-qps-revc-integration\results");
    fs::create_dir_all(&out_dir)?;

    let default_cfg = PhoenixRetrievalConfig::default();
    assert_eq!(default_cfg.mode, RetrievalMode::IncumbentL0);
    let chunk_cfg = default_cfg.chunking;

    eprintln!(
        "=== 1. Collecting ALL Genuine Phoenix/Bonsai Sources (Including Monolithic >256KB) ==="
    );
    let sources = collect_all_genuine_phoenix_sources(&root)?;
    let mut mono_gt256 = 0usize;
    let mut mono_gt_u16 = 0usize;
    let mut max_bytes = 0usize;
    let mut max_segs = 0usize;
    let mut mono_samples = Vec::new();
    let mut src_by_id: HashMap<String, usize> = HashMap::with_capacity(sources.len());

    for (idx, s) in sources.iter().enumerate() {
        src_by_id.insert(s.source_id.clone(), idx);
        let segs = count_qps_segments(&s.body);
        max_bytes = max_bytes.max(s.body.len());
        max_segs = max_segs.max(segs);
        if s.body.len() > 262_144 {
            mono_gt256 += 1;
            mono_samples.push((s.body.len(), segs, s.source_uri.clone()));
        }
        if segs > u16::MAX as usize {
            mono_gt_u16 += 1;
        }
    }
    mono_samples.sort_by(|a, b| b.0.cmp(&a.0));
    eprintln!(
        "  Collected {} unique Phoenix/Bonsai docs ({} > 256 KB, {} > 65,535 QPS segments; max {:.2} MB / {} segs)",
        sources.len(),
        mono_gt256,
        mono_gt_u16,
        max_bytes as f64 / (1024.0 * 1024.0),
        max_segs
    );

    eprintln!("\n=== 2. Building PhoenixQpsRevCAdapter with Provenance-Preserving Chunking ===");
    let adapter = Arc::new(PhoenixQpsRevCAdapter::build(&sources, chunk_cfg)?);
    let econ = adapter.build_economics().clone();

    // Verify 100% lossless byte-offset provenance on EVERY indexed chunk!
    let mut prov_ok = 0usize;
    let mut prov_mis = 0usize;
    let mut chunks_per_uri: HashMap<String, usize> = HashMap::new();
    // Sample check via dummy search or direct chunk_texts comparison
    // We check every chunk by verifying chunk_texts[id].1 == sources[src].body[byte_start..byte_end]
    // using an IncumbentL0 response or re-chunking check — let's verify via `chunk_source_document` deterministic exact match!
    let mut verify_id = 0u64;
    for src in &sources {
        let cs = phoenix_qps_revc_adapter::chunk_source_document(src, chunk_cfg, &mut verify_id);
        chunks_per_uri.insert(src.source_uri.clone(), cs.len());
        for c in cs {
            let slice = &src.body[c.provenance.byte_start..c.provenance.byte_end];
            if slice == c.body && adapter.chunk_texts()[c.external_id as usize].1 == c.body {
                prov_ok += 1;
            } else {
                prov_mis += 1;
            }
        }
    }
    assert_eq!(prov_mis, 0, "Byte-offset provenance mismatch!");
    eprintln!(
        "  Indexed {} chunks from {} docs ({} chunked) in chunk={:.2}s + QPS={:.2}s + Guard={:.2}s + Lex={:.2}s | prov_verified={}/{} (mis={})",
        econ.indexed_chunks_total,
        econ.source_documents_ingested,
        econ.source_documents_chunked,
        econ.chunking_sec,
        econ.qps_index_build_sec,
        econ.guard_index_build_sec,
        econ.lexicon_build_sec,
        prov_ok,
        econ.indexed_chunks_total,
        prov_mis
    );
    eprintln!(
        "  RAM: raw={:.2} MB | QpsIndex={:.2} MB ({} terms) | Guard={:.2} MB | Lexicon={:.2} MB | Prov={:.2} MB | Adapter Incr Total={:.2} MB",
        econ.total_raw_bytes as f64 / 1048576.0,
        econ.qps_index_stats_bytes as f64 / 1048576.0,
        econ.qps_index_terms,
        econ.guard_index_ram_bytes as f64 / 1048576.0,
        econ.lexicon_ram_bytes as f64 / 1048576.0,
        econ.provenance_table_ram_bytes as f64 / 1048576.0,
        econ.adapter_incremental_ram_bytes as f64 / 1048576.0
    );

    eprintln!("\n=== 3. Production Economics: Evaluating QpsIndex TermId Vocabulary Reuse ===");
    let qps_vocab = SimulatedQpsVocabView::from_exact_terms_of(adapter.chunk_texts());
    let t_sv = Instant::now();
    let shared_guard = SharedVocabGuardIndex::build(adapter.chunk_texts(), &qps_vocab);
    let shared_vocab_build_sec = t_sv.elapsed().as_secs_f64();
    let vocab_econ = shared_guard.compare_ram_with(adapter.guard_index());
    eprintln!(
        "  QpsVocab={} terms, sub_only_overflow={} ({:.2}%) | Indep Guard={:.2} MB (vocab={:.2}, CSR={:.2}) -> Shared-Vocab Guard={:.2} MB (overflow={:.2}, CSR={:.2}) => SAVED {:.2} MB ({:.1}%) | df_vec={:.2} MB",
        vocab_econ.qps_vocab_terms,
        vocab_econ.sub_only_overflow_terms,
        vocab_econ.overflow_pct_of_qps_vocab,
        vocab_econ.independent_guard_ram_mb,
        vocab_econ.independent_guard_vocab_mb,
        vocab_econ.independent_guard_csr_mb,
        vocab_econ.shared_vocab_guard_incremental_ram_mb,
        vocab_econ.shared_vocab_overflow_mb,
        vocab_econ.shared_vocab_csr_mb,
        vocab_econ.guard_ram_saved_mb,
        vocab_econ.guard_ram_reduction_pct,
        vocab_econ.shared_vocab_df_vec_mb
    );

    eprintln!(
        "\n=== 4. Staging Integration Comparison (Feature Flag OFF vs ON, 80 Phoenix Queries) ==="
    );
    let queries = staging_phoenix_queries();
    let cfg_off = PhoenixRetrievalConfig::default();
    let cfg_on = PhoenixRetrievalConfig {
        mode: RetrievalMode::OptInRevC,
        ..Default::default()
    };
    let mut scratch = AdapterSearchScratch::for_adapter(&adapter);

    let mut off_tot = Vec::new();
    let mut off_l0 = Vec::new();
    let mut off_mono10 = 0usize;
    let mut off_contract_ok = true;
    let mut off_baseline_ids: Vec<Vec<u64>> = Vec::with_capacity(queries.len());

    let mut on_tot = Vec::new();
    let mut on_l0 = Vec::new();
    let mut on_s1 = Vec::new();
    let mut on_s2 = Vec::new();
    let mut on_s3 = Vec::new();
    let mut on_trig = 0usize;
    let mut on_chk = 0usize;
    let mut on_rej = 0usize;
    let mut on_rej_prot = 0usize;
    let mut on_rej_cov = 0usize;
    let mut on_fb_q = 0usize;
    let mut on_fb_c = 0usize;
    let mut on_new_alt10 = 0usize;
    let mut on_mono10 = 0usize;
    let mut on_contract_ok = true;
    let mut revc_naive_par_mis = 0usize;
    let mut shared_vocab_par_mis = 0usize;
    let mut on_baseline_ids: Vec<Vec<u64>> = Vec::with_capacity(queries.len());

    for &q in &queries {
        let r_off = adapter.search(q, &cfg_off, &mut scratch)?;
        off_tot.push(r_off.latency_us.total_us);
        off_l0.push(r_off.latency_us.l0_search_us);
        if r_off
            .candidates
            .iter()
            .take(10)
            .any(|c| c.source_provenance.was_chunked)
        {
            off_mono10 += 1;
        }
        if r_off.downstream_boundary.establishes_proposition_truth
            || r_off.downstream_boundary.establishes_entailment
            || r_off.downstream_boundary.establishes_governing_authority
            || r_off
                .downstream_boundary
                .establishes_documentary_completeness
        {
            off_contract_ok = false;
        }
        off_baseline_ids.push(
            r_off
                .candidates
                .iter()
                .map(|c| c.candidate_chunk_id)
                .collect(),
        );

        let r_on = adapter.search(q, &cfg_on, &mut scratch)?;
        let on_ids: Vec<u64> = r_on
            .candidates
            .iter()
            .map(|c| c.candidate_chunk_id)
            .collect();
        let naive_ids =
            adapter.search_revc_naive_reference_ids(q, cfg_on.output_k, &mut scratch)?;
        if on_ids != naive_ids {
            revc_naive_par_mis += 1;
        }
        on_baseline_ids.push(on_ids.clone());

        // Verify SharedVocabGuardIndex parity against FastDocGuardIndex on top-20 candidates
        if r_on.trigger.triggered {
            let prof = analyze_query_protection(q);
            let cmap = QueryRewriteCoverageMap::build(&prof, &r_on.trigger.alternates_generated);
            for &cid in on_ids.iter().take(20) {
                let (t, b) = &adapter.chunk_texts()[cid as usize];
                if !shared_guard.verify_doc_parity_with_independent(
                    &qps_vocab,
                    adapter.guard_index(),
                    cid as usize,
                    t,
                    b,
                    &prof,
                    &cmap,
                ) {
                    shared_vocab_par_mis += 1;
                }
            }
        }

        on_tot.push(r_on.latency_us.total_us);
        on_l0.push(r_on.latency_us.l0_search_us);
        if r_on.trigger.triggered {
            on_trig += 1;
            on_s1.push(r_on.latency_us.stage1_gen_us);
            on_s2.push(r_on.latency_us.stage2_alt_search_us);
            on_s3.push(r_on.latency_us.stage3_guard_merge_us);
        }
        on_chk += r_on.guard.candidates_checked;
        on_rej += r_on.guard.rejected_total;
        on_rej_prot += r_on.guard.rejected_by_prot_id;
        on_rej_cov += r_on.guard.rejected_by_orig_cov;
        if r_on.guard.streaming_fallback_calls > 0 {
            on_fb_q += 1;
            on_fb_c += r_on.guard.streaming_fallback_calls;
        }
        if r_on
            .candidates
            .iter()
            .take(10)
            .any(|c| c.origin_route == phoenix_qps_revc_adapter::CandidateOriginRoute::AltAdmitted)
        {
            on_new_alt10 += 1;
        }
        if r_on
            .candidates
            .iter()
            .take(10)
            .any(|c| c.source_provenance.was_chunked)
        {
            on_mono10 += 1;
        }
        if r_on.downstream_boundary.establishes_proposition_truth
            || r_on.downstream_boundary.establishes_entailment
            || r_on.downstream_boundary.establishes_governing_authority
            || r_on
                .downstream_boundary
                .establishes_documentary_completeness
        {
            on_contract_ok = false;
        }
    }

    let off_summary = ModeStagingSummary {
        mode: "IncumbentL0 (Default OFF)",
        queries_evaluated: queries.len(),
        queries_triggered: 0,
        trigger_rate: 0.0,
        end_to_end_lat: summarize_lat(&off_tot),
        l0_search_lat: summarize_lat(&off_l0),
        stage1_gen_triggered_lat: LatSummary::default(),
        stage2_alt_triggered_lat: LatSummary::default(),
        stage3_guard_triggered_lat: LatSummary::default(),
        total_candidates_checked: 0,
        total_rejected: 0,
        rejected_by_prot_id: 0,
        rejected_by_orig_cov: 0,
        streaming_fallback_queries: 0,
        streaming_fallback_calls: 0,
        queries_with_new_alt_admitted_in_top10: 0,
        queries_with_chunked_monolithic_hits_in_top10: off_mono10,
        downstream_boundary_contract_verified_all: off_contract_ok,
    };
    let on_summary = ModeStagingSummary {
        mode: "OptInRevC (Feature Flag ON)",
        queries_evaluated: queries.len(),
        queries_triggered: on_trig,
        trigger_rate: on_trig as f64 / queries.len() as f64,
        end_to_end_lat: summarize_lat(&on_tot),
        l0_search_lat: summarize_lat(&on_l0),
        stage1_gen_triggered_lat: summarize_lat(&on_s1),
        stage2_alt_triggered_lat: summarize_lat(&on_s2),
        stage3_guard_triggered_lat: summarize_lat(&on_s3),
        total_candidates_checked: on_chk,
        total_rejected: on_rej,
        rejected_by_prot_id: on_rej_prot,
        rejected_by_orig_cov: on_rej_cov,
        streaming_fallback_queries: on_fb_q,
        streaming_fallback_calls: on_fb_c,
        queries_with_new_alt_admitted_in_top10: on_new_alt10,
        queries_with_chunked_monolithic_hits_in_top10: on_mono10,
        downstream_boundary_contract_verified_all: on_contract_ok,
    };
    eprintln!(
        "  OFF (IncumbentL0): E2E med={:.1}us p95={:.1}us p99={:.1}us | chunked_mono_hits@10={}/80",
        off_summary.end_to_end_lat.median_us,
        off_summary.end_to_end_lat.p95_us,
        off_summary.end_to_end_lat.p99_us,
        off_mono10
    );
    eprintln!(
        "  ON  (OptInRevC)  : trig={}/80 ({:.1}%) | E2E med={:.1}us p95={:.1}us p99={:.1}us | S3 med={:.1}us p99={:.1}us | rej={}/{} (prot={},cov={}) fb_q={}/c={} | new_alt@10={}/80 | parity_mis revc_naive={} shared_vocab={}",
        on_trig,
        on_summary.trigger_rate * 100.0,
        on_summary.end_to_end_lat.median_us,
        on_summary.end_to_end_lat.p95_us,
        on_summary.end_to_end_lat.p99_us,
        on_summary.stage3_guard_triggered_lat.median_us,
        on_summary.stage3_guard_triggered_lat.p99_us,
        on_rej,
        on_chk,
        on_rej_prot,
        on_rej_cov,
        on_fb_q,
        on_fb_c,
        on_new_alt10,
        revc_naive_par_mis,
        shared_vocab_par_mis
    );

    eprintln!("\n=== 5. Concurrent Multi-Reader Benchmark (1 / 2 / 4 / 8 Threads) ===");
    let queries_arc = Arc::new(queries.iter().map(|s| (*s).to_string()).collect::<Vec<_>>());
    let off_exp_arc = Arc::new(off_baseline_ids);
    let on_exp_arc = Arc::new(on_baseline_ids);
    let mut conc_rows = Vec::new();

    for &n_threads in &[1usize, 2, 4, 8] {
        for &(mode_label, cfg, exp_ref) in &[
            ("IncumbentL0", cfg_off, &off_exp_arc),
            ("OptInRevC", cfg_on, &on_exp_arc),
        ] {
            let rounds = 2usize;
            let t_wall = Instant::now();
            let mut handles = Vec::with_capacity(n_threads);
            for _ in 0..n_threads {
                let ad = Arc::clone(&adapter);
                let qs = Arc::clone(&queries_arc);
                let exp = Arc::clone(exp_ref);
                handles.push(thread::spawn(move || {
                    let mut sc = AdapterSearchScratch::for_adapter(&ad);
                    let mut lats = Vec::with_capacity(qs.len() * rounds);
                    let mut mis = 0usize;
                    for _ in 0..rounds {
                        for (qi, q) in qs.iter().enumerate() {
                            let resp = ad.search(q, &cfg, &mut sc).unwrap();
                            lats.push(resp.latency_us.total_us);
                            let got: Vec<u64> = resp
                                .candidates
                                .iter()
                                .map(|c| c.candidate_chunk_id)
                                .collect();
                            if got != exp[qi] {
                                mis += 1;
                            }
                        }
                    }
                    (lats, mis)
                }));
            }
            let mut all_lats = Vec::new();
            let mut total_mis = 0usize;
            for h in handles {
                let (ls, m) = h.join().unwrap();
                all_lats.extend(ls);
                total_mis += m;
            }
            let wall_sec = t_wall.elapsed().as_secs_f64();
            let total_q = all_lats.len();
            let qps = total_q as f64 / wall_sec.max(1e-9);
            let lsum = summarize_lat(&all_lats);
            eprintln!(
                "  threads={} {:12}: {:4} q in {:.3}s => {:7.1} QPS | med={:6.1}us p95={:6.1}us p99={:7.1}us | det_mis={}",
                n_threads, mode_label, total_q, wall_sec, qps, lsum.median_us, lsum.p95_us, lsum.p99_us, total_mis
            );
            conc_rows.push(ConcurrencyRow {
                threads: n_threads,
                mode: mode_label,
                total_queries_executed: total_q,
                wall_sec,
                throughput_qps: qps,
                per_query_lat: lsum,
                cross_thread_determinism_mismatches: total_mis,
            });
        }
    }

    eprintln!("\n=== 6. Adapter Pinned Protected-Identifier Regression Suites ===");
    let reg = run_adapter_pinned_regressions(&it0_artifacts, &it3_dir)?;
    eprintln!(
        "  20-case={}/{}, 48-case unauth={} pos={}/10 (par_mis={}), 36-case unauth={} allow={}/8 (par_mis={}) => ALL_PASSED={}",
        reg.revc_20case_pass,
        reg.revc_20case_total,
        reg.it3_48case_unauth_beyond_l0,
        reg.it3_48case_pos_retrieved,
        reg.it3_48case_parity_mis,
        reg.it0_36case_unauth_beyond_l0,
        reg.it0_36case_allow_retrieved,
        reg.it0_36case_parity_mis,
        reg.all_passed
    );

    let mono_summary = MonolithicChunkingSummary {
        total_source_docs: sources.len(),
        monolithic_docs_gt_256kb: mono_gt256,
        monolithic_docs_gt_u16_segments: mono_gt_u16,
        max_source_doc_bytes: max_bytes,
        max_source_doc_segments: max_segs,
        total_chunks_indexed: econ.indexed_chunks_total,
        docs_split_into_multiple_chunks: econ.source_documents_chunked,
        byte_provenance_verified_chunks: prov_ok,
        byte_provenance_mismatches: prov_mis,
        qps_segment_overflow_errors: 0,
        sample_monolithic_docs: mono_samples
            .into_iter()
            .take(10)
            .map(|(b, segs, uri)| {
                serde_json::json!({
                    "source_uri": uri,
                    "bytes": b,
                    "qps_segments": segs,
                    "chunks_created": chunks_per_uri.get(&uri).copied().unwrap_or(1),
                })
            })
            .collect(),
    };

    let report = StagingIntegrationReport {
        schema: "phoenix.qps_revc_integration.staging_bench/v1",
        adapter_crate: "phoenix-qps-revc-adapter v0.1.0",
        default_mode_is_incumbent_l0: default_cfg.mode == RetrievalMode::IncumbentL0,
        chunking_config: chunk_cfg,
        monolithic_chunking: mono_summary,
        build_economics: econ,
        vocab_reuse_economics: vocab_econ,
        shared_vocab_build_sec,
        shared_vocab_guard_parity_mismatches: shared_vocab_par_mis,
        revc_vs_naive_staging_parity_mismatches: revc_naive_par_mis,
        incumbent_off_staging: off_summary,
        opt_in_revc_on_staging: on_summary,
        concurrency_scaling: conc_rows,
        adapter_pinned_regressions: reg,
    };

    let out_file = out_dir.join("staging_integration_bench.json");
    serde_json::to_writer_pretty(File::create(&out_file)?, &report)?;
    eprintln!("\nWrote {}", out_file.display());
    Ok(())
}
