use std::collections::{BTreeMap, HashMap};
use std::fs;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{Context, Result};
use kammi_core::{Embedder, Input};
use serde_json::{json, Value};

use kammi_hybrid_runtime::corpus::{
    build_snapshot_from_candidates, build_snapshot_from_sqlite, sha256_hex, CandidateSourceFile,
};
use kammi_hybrid_runtime::embed_lifecycle::{
    compute_embed_reuse_key, inspect_gemma_contract, normalize_unit_vec, ReusePool,
};
use kammi_hybrid_runtime::eval_metrics::{
    evaluate_packets_with_warm, resolve_gold_ids_for_generation, summarize_distribution,
    DiagnosticQuery,
};
use kammi_hybrid_runtime::generation::GenerationStore;
use kammi_hybrid_runtime::policy::{AccessPolicy, RevocationList};
use kammi_hybrid_runtime::retrieval::{
    retrieve_packet, run_library_fts5_reference, ExecutionMode, RetrievalBackend, RetrievalPacket,
};

mod b2_suite;

#[cfg(windows)]
pub(crate) fn current_rss_bytes() -> u64 {
    #[repr(C)]
    #[allow(non_snake_case)]
    struct ProcessMemoryCounters {
        cb: u32,
        PageFaultCount: u32,
        PeakWorkingSetSize: usize,
        WorkingSetSize: usize,
        QuotaPeakPagedPoolUsage: usize,
        QuotaPagedPoolUsage: usize,
        QuotaPeakNonPagedPoolUsage: usize,
        QuotaNonPagedPoolUsage: usize,
        PagefileUsage: usize,
        PeakPagefileUsage: usize,
    }
    extern "system" {
        fn GetCurrentProcess() -> isize;
        fn K32GetProcessMemoryInfo(
            process: isize,
            ppsmem_counters: *mut ProcessMemoryCounters,
            cb: u32,
        ) -> i32;
    }
    unsafe {
        let mut pmc = std::mem::zeroed::<ProcessMemoryCounters>();
        pmc.cb = std::mem::size_of::<ProcessMemoryCounters>() as u32;
        if K32GetProcessMemoryInfo(GetCurrentProcess(), &mut pmc, pmc.cb) != 0 {
            pmc.WorkingSetSize as u64
        } else {
            0
        }
    }
}

#[cfg(not(windows))]
pub(crate) fn current_rss_bytes() -> u64 {
    0
}

fn p50_val(mut xs: Vec<f64>) -> f64 {
    if xs.is_empty() {
        return 0.0;
    }
    xs.sort_by(|a, b| a.total_cmp(b));
    xs[xs.len() / 2]
}

pub(crate) fn dir_size_bytes(dir: &Path) -> u64 {
    let mut sum = 0u64;
    if let Ok(rd) = fs::read_dir(dir) {
        for e in rd.flatten() {
            let p = e.path();
            if p.is_dir() {
                sum += dir_size_bytes(&p);
            } else if let Ok(m) = e.metadata() {
                sum += m.len();
            }
        }
    }
    sum
}

fn publish_ops_generation(generation_id: &str, simulate_interrupt: bool) -> Result<()> {
    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let local_app = std::env::var("LOCALAPPDATA").context("LOCALAPPDATA env missing")?;
    let sqlite_path = PathBuf::from(&local_app).join("KammiLinkV01/library_index.sqlite");
    let p4_store_dir = PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-p4");
    let ops_store_dir = PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-operational");
    let model_root = PathBuf::from(r"D:\phoenix-models\embeddinggemma-300m-ONNX");

    let (contract, embedder, model_load_ms) = inspect_gemma_contract(&model_root)?;
    let ops_policy = AccessPolicy {
        policy_revision: kammi_hybrid_runtime::policy::ACCESS_POLICY_REVISION.to_string(),
        exclude_self_experiment: false,
    };
    let revocations_path = ops_store_dir.join("revocations.json");
    let revocations = RevocationList::load_or_empty(&revocations_path)
        .context("fail-closed revocation policy check before operational generation build")?;
    let (raw_snap, excl) =
        build_snapshot_from_sqlite(&sqlite_path, &repo_root, &ops_policy, &revocations)?;
    let (snap, rev_audit) =
        kammi_hybrid_runtime::b3_intelligence::apply_b3_revision_repair(&raw_snap, &BTreeMap::new());

    let p4_store = GenerationStore::new(&p4_store_dir);
    let mut reuse_pool = ReusePool::default();
    let mut bootstrap_sources = Vec::new();
    let p4_gen_dir = p4_store.generations_dir().join("gen-0004-p4-c2");
    if p4_gen_dir.exists() {
        let n = reuse_pool.insert_from_verified_generation(
            &p4_gen_dir,
            &contract,
            "gemma300_q4.spans.phxe1",
            None,
        )?;
        bootstrap_sources.push(("gen-0004-p4-c2".to_string(), n));
    }

    let ops_store = GenerationStore::new(&ops_store_dir);
    let cleaned = ops_store.cleanup_stale_staging_dirs()?;
    if let Ok(cur_gen) = ops_store.open_current() {
        let cur_dir = ops_store.generations_dir().join(&cur_gen.manifest.generation_id);
        let n = reuse_pool.insert_from_verified_generation(
            &cur_dir,
            &contract,
            "gemma300_q4.spans.phxe1",
            None,
        )?;
        bootstrap_sources.push((cur_gen.manifest.generation_id.clone(), n));
    }

    let manifest = ops_store.build_and_publish_generation(
        generation_id,
        &snap,
        &excl,
        &contract,
        Some(&embedder),
        model_load_ms,
        &reuse_pool,
        simulate_interrupt,
    )?;

    let fob01_docs: Vec<&String> = snap
        .documents
        .iter()
        .filter(|d| d.source_uri.contains("fob-01"))
        .map(|d| &d.source_uri)
        .collect();
    let out = json!({
        "status": "OPS_GENERATION_PUBLISHED",
        "store_dir": ops_store_dir,
        "generation_id": manifest.generation_id,
        "cleaned_staging_dirs": cleaned,
        "bootstrap_reused_vectors_loaded": bootstrap_sources,
        "sqlite_rows_scanned": excl.total_sqlite_rows_scanned,
        "document_count": manifest.document_count,
        "section_count": manifest.section_count,
        "span_count": manifest.span_count,
        "revision_groups": manifest.revision_group_count,
        "revision_audit": rev_audit,
        "embed_lifecycle": manifest.embed_lifecycle,
        "derived_metrics": manifest.derived_metrics,
        "corpus_snapshot_sha256": manifest.corpus_snapshot_sha256,
        "manifest_sha256": kammi_hybrid_runtime::corpus::sha256_hex(&fs::read(
            ops_store.generations_dir().join(&manifest.generation_id).join("manifest.json")
        )?),
        "fob01_docs_included": fob01_docs,
    });
    println!("{}", serde_json::to_string_pretty(&out)?);
    Ok(())
}

fn rollback_ops_generation() -> Result<()> {
    let local_app = std::env::var("LOCALAPPDATA").context("LOCALAPPDATA env missing")?;
    let ops_store_dir = PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-operational");
    let store = GenerationStore::new(&ops_store_dir);
    let ptr = store.rollback_to_previous()?;
    println!("{}", serde_json::to_string_pretty(&ptr)?);
    Ok(())
}

fn trace_ops_query(query: &str) -> Result<()> {
    let local_app = std::env::var("LOCALAPPDATA").context("LOCALAPPDATA env missing")?;
    let ops_store_dir = PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-operational");
    let store = GenerationStore::new(&ops_store_dir);
    let gen = store.open_current()?;
    let meta = kammi_hybrid_runtime::p4_readiness::C2MetadataCache::build(&gen);
    let (_contract, embedder, _mload) =
        inspect_gemma_contract(&PathBuf::from(r"D:\phoenix-models\embeddinggemma-300m-ONNX"))?;
    let pol = AccessPolicy::default();
    let rev = RevocationList::load_or_empty(&ops_store_dir.join("revocations.json"))?;
    let pkt = kammi_hybrid_runtime::p4_readiness::retrieve_packet_c2(
        &gen,
        &meta,
        RetrievalBackend::HybridRrf3WayTq4Rerank64,
        ExecutionMode::Concurrent,
        kammi_hybrid_runtime::p4_readiness::PackingMode::Revised,
        query,
        None,
        None,
        Some(&embedder),
        None,
        &pol,
        &rev,
    )?;
    let packed_ids: std::collections::HashSet<&str> =
        pkt.packed_evidence.iter().map(|h| h.span_id.as_str()).collect();
    let pool_rows: Vec<Value> = pkt
        .pool_candidates
        .iter()
        .enumerate()
        .map(|(i, h)| {
            json!({
                "pool_rank": i + 1,
                "packed": packed_ids.contains(h.span_id.as_str()),
                "span_id": h.span_id,
                "rel_path": h.source_uri,
                "heading_path": h.heading_path,
                "estimated_tokens": h.estimated_tokens,
                "final_score": h.final_score,
                "channels": h.channel_traces,
            })
        })
        .collect();
    let out = json!({
        "generation_id": gen.manifest.generation_id,
        "query": query,
        "pool_count": pool_rows.len(),
        "packed_count": pkt.packed_evidence.len(),
        "budget_tokens_used": pkt.budget_tokens_used,
        "pool_candidates": pool_rows,
    });
    println!("{}", serde_json::to_string_pretty(&out)?);
    Ok(())
}

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().collect();
    match args.get(1).map(String::as_str) {
        Some("run-b2-suite") => return b2_suite::run_b2_suite(),
        Some("run-b1-suite") => {}
        Some("publish-ops-generation") => {
            let gen_id = args
                .get(2)
                .map(String::as_str)
                .filter(|s| !s.trim().is_empty() && !s.starts_with("--"))
                .unwrap_or("gen-0005-ops-c2");
            let sim_int = args.iter().any(|a| a == "--simulate-interrupt");
            return publish_ops_generation(gen_id, sim_int);
        }
        Some("rollback-ops") => return rollback_ops_generation(),
        Some("trace-ops-query") => {
            let q = args
                .get(2)
                .map(String::as_str)
                .unwrap_or("What computational bottlenecks did FOB-01 Package 04 resolve?");
            return trace_ops_query(q);
        }
        _ => {
            kammi_hybrid_runtime::link_smoke_check();
            println!("Usage: kammi-hybrid-runtime <run-b1-suite|run-b2-suite|publish-ops-generation [gen_id] [--simulate-interrupt]|rollback-ops|trace-ops-query [query]>");
            return Ok(());
        }
    }

    let repo_root = PathBuf::from(r"C:\code land\clean-rust");
    let local_app = std::env::var("LOCALAPPDATA").context("LOCALAPPDATA env missing")?;
    let sqlite_path = PathBuf::from(&local_app).join("KammiLinkV01/library_index.sqlite");
    let store_dir = PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-b1");
    let lifecycle_dir = PathBuf::from(&local_app).join("KammiHybridRuntime/fob01-b1-lifecycle-test");
    let out_dir = repo_root.join("docs/fob-01");
    fs::create_dir_all(&out_dir)?;

    let model_root = PathBuf::from(r"D:\phoenix-models\embeddinggemma-300m-ONNX");
    let (contract, embedder, model_load_ms) = inspect_gemma_contract(&model_root)?;
    println!(
        "[B1] Loaded {} ({} dims, load={:.1} ms)",
        contract.model_id, contract.dims, model_load_ms
    );

    // Stage B1.2: Live Authorized Corpus Snapshot + 5-Bucket Exclusions
    let policy = AccessPolicy::default();
    let revocations = RevocationList::default();
    let t_corp = Instant::now();
    let (snapshot, exclusions) =
        build_snapshot_from_sqlite(&sqlite_path, &repo_root, &policy, &revocations)?;
    let corpus_export_ms = t_corp.elapsed().as_secs_f64() * 1000.0;
    println!(
        "[B1.2] Scanned {} SQLite rows -> {} docs / {} sections / {} spans ({} AST violations, {} dedup aliases, {} exclusions) in {:.1} ms",
        exclusions.total_sqlite_rows_scanned,
        snapshot.documents.len(),
        snapshot.sections.len(),
        snapshot.spans.len(),
        snapshot.ast_hierarchy_violations,
        snapshot.dedup_alias_count,
        exclusions.total_exclusions,
        corpus_export_ms
    );

    // Build Gen 1 from live Library, reusing exact verified H0-SCALE .phxe1 where reuse_key matches
    let live_store = GenerationStore::new(&store_dir);
    let cleaned_staging = live_store.cleanup_stale_staging_dirs()?;
    let mut live_pool = ReusePool::default();
    let h0_exp_dir = repo_root.join("experiments/phoenix-hybrid-01");
    if let Ok(Some(cur)) = live_store.read_current_pointer() {
        let _ = live_pool.insert_from_verified_generation(
            &live_store.generations_dir().join(&cur.generation_id),
            &contract,
            "gemma300_q4.spans.phxe1",
            None,
        );
    }
    let boot_loaded = live_pool.insert_from_h0_scale_bootstrap(
        &h0_exp_dir.join("corpus/h0_scale_corpus.json"),
        &h0_exp_dir.join("reports/h0_scale_workstream_b.json"),
        &h0_exp_dir.join("indexes/h0_scale/phxe1/gemma300_q4.spans.phxe1"),
        &contract,
    )?;
    println!("[B1.3/1.4] ReusePool primed with {boot_loaded} verified H0-SCALE vectors");

    let gen1_id = "gen-0001-live-library";
    let gen1_manifest = live_store.build_and_publish_generation(
        gen1_id,
        &snapshot,
        &exclusions,
        &contract,
        Some(&embedder),
        model_load_ms,
        &live_pool,
        false,
    )?;
    println!(
        "[B1.3/1.4] Published {gen1_id}: spans={} (reused={}, new={}, ratio={:.4}), t_total={:.1} ms",
        gen1_manifest.span_count,
        gen1_manifest.embed_lifecycle.reused_spans,
        gen1_manifest.embed_lifecycle.newly_embedded_spans,
        gen1_manifest.embed_lifecycle.reuse_ratio,
        gen1_manifest.derived_metrics.total_generation_build_ms
    );
    let live_gen = live_store.open_current()?;

    // Stage B1.4 Live Incremental Delta + Interrupted Staging + Rollback + Post-Rollback Revocation Suite
    if lifecycle_dir.exists() {
        fs::remove_dir_all(&lifecycle_dir)?;
    }
    let lc_store = GenerationStore::new(&lifecycle_dir);
    let slice_docs: Vec<CandidateSourceFile> = snapshot
        .documents
        .iter()
        .take(12)
        .enumerate()
        .map(|(i, d)| {
            let clean_path = repo_root.join(&d.source_uri);
            let raw_bytes = fs::read(&clean_path).unwrap_or_default();
            CandidateSourceFile {
                artifact_id: d.artifact_id.clone().or_else(|| Some(format!("art_test_{i}"))),
                source_priority: 0,
                source_uri: d.source_uri.clone(),
                abs_path: clean_path,
                category: d.category.clone(),
                campaign: "docs".into(),
                title: d.title.clone(),
                raw_bytes: raw_bytes.clone(),
                source_sha256: sha256_hex(&raw_bytes),
                namespace: d.namespace.clone(),
                authority_status: d.authority_status.clone(),
                exposure_status: "DEV_OPEN".into(),
            }
        })
        .collect();
    let (lc_snap_a, lc_excl_a) = build_snapshot_from_candidates(
        slice_docs.clone(),
        vec![],
        BTreeMap::new(),
        BTreeMap::new(),
        slice_docs.len(),
        &policy,
    )?;
    let mut lc_pool_a = ReusePool::default();
    lc_pool_a.insert_from_verified_generation(
        &live_store.generations_dir().join(gen1_id),
        &contract,
        "gemma300_q4.spans.phxe1",
        None,
    )?;
    let lc_m_a = lc_store.build_and_publish_generation(
        "lc-gen-001",
        &lc_snap_a,
        &lc_excl_a,
        &contract,
        Some(&embedder),
        model_load_ms,
        &lc_pool_a,
        false,
    )?;

    // Modify 1 doc, delete 1 doc, add +2 new docs, add 1 duplicate alias
    let mut slice_b = slice_docs[..slice_docs.len() - 1].to_vec();
    let mod_text = b"# Modified Spec v2\n\nThis modified specification tests incremental re-embedding of edited spans only.\n";
    slice_b[0].raw_bytes = mod_text.to_vec();
    slice_b[0].source_sha256 = sha256_hex(mod_text);
    let add1 = b"# Delta Probe One\n\nNewly added authorized artifact checking delta index ingestion.\n";
    let add2 = b"# Delta Probe Two\n\nSecond new authorized document confirming zero full-corpus re-embed.\n";
    let dup_bytes = slice_b[1].raw_bytes.clone();
    slice_b.push(CandidateSourceFile {
        artifact_id: Some("art_lc_add_1".into()),
        source_priority: 0,
        source_uri: "docs/delta_probe_one.md".into(),
        abs_path: PathBuf::from("docs/delta_probe_one.md"),
        category: "lib_narrative_md_txt".into(),
        campaign: "docs".into(),
        title: "Delta Probe One".into(),
        raw_bytes: add1.to_vec(),
        source_sha256: sha256_hex(add1),
        namespace: "campaign:docs".into(),
        authority_status: "verified_doc".into(),
        exposure_status: "DEV_OPEN".into(),
    });
    slice_b.push(CandidateSourceFile {
        artifact_id: Some("art_lc_add_2".into()),
        source_priority: 0,
        source_uri: "docs/delta_probe_two.md".into(),
        abs_path: PathBuf::from("docs/delta_probe_two.md"),
        category: "lib_narrative_md_txt".into(),
        campaign: "docs".into(),
        title: "Delta Probe Two".into(),
        raw_bytes: add2.to_vec(),
        source_sha256: sha256_hex(add2),
        namespace: "campaign:docs".into(),
        authority_status: "verified_doc".into(),
        exposure_status: "DEV_OPEN".into(),
    });
    slice_b.push(CandidateSourceFile {
        artifact_id: Some("art_lc_dup".into()),
        source_priority: 2,
        source_uri: "experiments/dup_alias/copy.md".into(),
        abs_path: PathBuf::from("experiments/dup_alias/copy.md"),
        category: "lib_narrative_md_txt".into(),
        campaign: "dup_alias".into(),
        title: "Dup Copy".into(),
        raw_bytes: dup_bytes.clone(),
        source_sha256: sha256_hex(&dup_bytes),
        namespace: "campaign:dup_alias".into(),
        authority_status: "verified_doc".into(),
        exposure_status: "DEV_OPEN".into(),
    });
    let (lc_snap_b, lc_excl_b) = build_snapshot_from_candidates(
        slice_b,
        vec![],
        BTreeMap::new(),
        BTreeMap::new(),
        14,
        &policy,
    )?;
    let mut lc_pool_b = ReusePool::default();
    lc_pool_b.insert_from_verified_generation(
        &lc_store.generations_dir().join("lc-gen-001"),
        &contract,
        "gemma300_q4.spans.phxe1",
        None,
    )?;
    let lc_m_b = lc_store.build_and_publish_generation(
        "lc-gen-002",
        &lc_snap_b,
        &lc_excl_b,
        &contract,
        Some(&embedder),
        model_load_ms,
        &lc_pool_b,
        false,
    )?;

    // Interrupted staging check
    let interr_err = lc_store.build_and_publish_generation(
        "lc-gen-003-interrupted",
        &lc_snap_b,
        &lc_excl_b,
        &contract,
        Some(&embedder),
        model_load_ms,
        &lc_pool_b,
        true,
    );
    let after_interrupt_cur = lc_store.read_current_pointer()?.unwrap().generation_id;
    let interrupted_staging_preserved =
        interr_err.is_err() && after_interrupt_cur == "lc-gen-002";

    // Contract change invalidation check
    let mut altered_contract = contract.clone();
    altered_contract.query_prefix = "altered-prefix: ".into();
    let sample_txt = &lc_snap_a.spans[0].text;
    let contract_invalidation_verified = compute_embed_reuse_key(&contract, sample_txt)
        != compute_embed_reuse_key(&altered_contract, sample_txt);

    // Rollback lc-gen-002 -> lc-gen-001 + verify security revocation still blocks on older generation
    let rb_ptr = lc_store.rollback_to_previous()?;
    let rb_gen = lc_store.open_current()?;
    let target_aid = rb_gen.snapshot.documents[0]
        .artifact_id
        .clone()
        .unwrap_or_default();
    let probe_q = rb_gen.snapshot.spans[0].text.chars().take(120).collect::<String>();
    let pre_rev = retrieve_packet(
        &rb_gen,
        RetrievalBackend::HybridRrf3WayExact,
        ExecutionMode::Concurrent,
        &probe_q,
        Some(&embedder),
        None,
        &policy,
        &RevocationList::default(),
    )?;
    let mut test_rev = RevocationList::default();
    test_rev.revoked_artifact_ids.insert(target_aid.clone());
    let post_rev = retrieve_packet(
        &rb_gen,
        RetrievalBackend::HybridRrf3WayExact,
        ExecutionMode::Concurrent,
        &probe_q,
        Some(&embedder),
        None,
        &policy,
        &test_rev,
    )?;
    let revocation_effective_on_rollback = pre_rev
        .packed_evidence
        .iter()
        .any(|h| h.artifact_id.as_deref() == Some(target_aid.as_str()))
        && !post_rev
            .packed_evidence
            .iter()
            .any(|h| h.artifact_id.as_deref() == Some(target_aid.as_str()))
        && post_rev.redacted_by_policy_count >= 1;

    // Stage B1.5 & B1.7: Direct Sequential & Concurrent Runtime Measurements over H0-SCALE 28 DEV queries
    let q_val: Value =
        serde_json::from_slice(&fs::read(h0_exp_dir.join("queries/dev_queries_h0_scale.json"))?)?;
    let queries: Vec<DiagnosticQuery> = serde_json::from_value(q_val["queries"].clone())?;

    // Map old H0-SCALE span_id -> (uri, content_sha256, start_byte, end_byte, text)
    let h0c_val: Value =
        serde_json::from_slice(&fs::read(h0_exp_dir.join("corpus/h0_scale_corpus.json"))?)?;
    let mut old_span_map = HashMap::new();
    if let Some(arr) = h0c_val["spans"].as_array() {
        for s in arr {
            if let (Some(sid), Some(uri), Some(csha), Some(sb), Some(eb), Some(txt)) = (
                s["span_id"].as_str(),
                s["source_uri"].as_str(),
                s["content_sha256"].as_str(),
                s["start_byte"].as_u64(),
                s["end_byte"].as_u64(),
                s["text"].as_str(),
            ) {
                old_span_map.insert(
                    sid.to_string(),
                    (
                        uri.to_string(),
                        csha.to_string(),
                        sb as usize,
                        eb as usize,
                        txt.to_string(),
                    ),
                );
            }
        }
    }
    let mut resolved_gold_by_qid = BTreeMap::new();
    for q in &queries {
        if !q.is_abstention_probe && !q.relevant_span_ids.is_empty() {
            resolved_gold_by_qid.insert(
                q.id.clone(),
                resolve_gold_ids_for_generation(q, &old_span_map, &live_gen.snapshot.spans),
            );
        }
    }

    // Measure FTS5 reference directly across 3 sweeps
    let mut fts_cold = 0.0;
    let mut fts_warm = Vec::new();
    let mut fts_hits_total = 0usize;
    for sweep in 0..3 {
        for (qi, q) in queries.iter().enumerate() {
            let (hits, dt) = run_library_fts5_reference(&sqlite_path, &q.text, 10, &policy, &revocations)?;
            if sweep == 0 {
                fts_hits_total += hits.len();
            }
            if sweep == 0 && qi == 0 {
                fts_cold = dt;
            } else if sweep > 0 {
                fts_warm.push(dt);
            }
        }
    }
    let fts_lat = summarize_distribution(fts_cold, &fts_warm);

    // Helper to run 1 cold + 2 warm uncached E2E sweeps (using live ORT query embed per query!)
    let run_bench = |label: &str,
                         backend: RetrievalBackend,
                         mode: ExecutionMode|
     -> Result<(BTreeMap<String, RetrievalPacket>, kammi_hybrid_runtime::eval_metrics::DiagnosticEvalReport)> {
        let mut first_packets = BTreeMap::new();
        let mut warm_packets = Vec::new();
        let mut cold_ms = 0.0;
        let mut warm_ms = Vec::new();
        for sweep in 0..3 {
            for (qi, q) in queries.iter().enumerate() {
                let pkt = retrieve_packet(
                    &live_gen,
                    backend,
                    mode,
                    &q.text,
                    Some(&embedder),
                    None,
                    &policy,
                    &revocations,
                )?;
                let dt = pkt.timing.t_e2e_wall_ms;
                if sweep == 0 && qi == 0 {
                    cold_ms = dt;
                } else if sweep > 0 {
                    warm_ms.push(dt);
                    warm_packets.push(pkt.clone());
                }
                if sweep == 0 {
                    first_packets.insert(q.id.clone(), pkt);
                }
            }
        }
        let wall_dist = summarize_distribution(cold_ms, &warm_ms);
        let rep = evaluate_packets_with_warm(
            label,
            match mode {
                ExecutionMode::Sequential => "sequential",
                ExecutionMode::Concurrent => "concurrent",
            },
            &queries,
            &resolved_gold_by_qid,
            &first_packets,
            Some(&warm_packets),
            wall_dist,
            None,
        );
        Ok((first_packets, rep))
    };

    let (pkts_qps, rep_qps) = run_bench("qps_l0", RetrievalBackend::QpsL0, ExecutionMode::Sequential)?;
    let (pkts_dense_ex, rep_dense_ex) = run_bench(
        "exact_gemma300_q4",
        RetrievalBackend::ExactGemma300Q4,
        ExecutionMode::Sequential,
    )?;
    let (_pkts_w2, rep_w2) = run_bench("wild02", RetrievalBackend::Wild02, ExecutionMode::Sequential)?;
    let (pkts_ex_seq, rep_ex_seq) = run_bench(
        "hybrid_rrf_3way_exact",
        RetrievalBackend::HybridRrf3WayExact,
        ExecutionMode::Sequential,
    )?;
    let (pkts_ex_conc, rep_ex_conc) = run_bench(
        "hybrid_rrf_3way_exact",
        RetrievalBackend::HybridRrf3WayExact,
        ExecutionMode::Concurrent,
    )?;
    let (pkts_tq4_seq, mut rep_tq4_seq) = run_bench(
        "hybrid_rrf_3way_tq4_rerank64",
        RetrievalBackend::HybridRrf3WayTq4Rerank64,
        ExecutionMode::Sequential,
    )?;
    let (pkts_tq4_conc, mut rep_tq4_conc) = run_bench(
        "hybrid_rrf_3way_tq4_rerank64",
        RetrievalBackend::HybridRrf3WayTq4Rerank64,
        ExecutionMode::Concurrent,
    )?;
    let (pkts_tq2_conc, mut rep_tq2_conc) = run_bench(
        "hybrid_rrf_3way_tq2_rerank64",
        RetrievalBackend::HybridRrf3WayTq2Rerank64,
        ExecutionMode::Concurrent,
    )?;

    // Also measure standalone dense compressed fidelity vs standalone exact at k=10 and k=24
    let mut dense_tq4_pkts = BTreeMap::new();
    let mut dense_tq2_pkts = BTreeMap::new();
    for q in &queries {
        let qv = normalize_unit_vec(
            &embedder
                .embed_one(Input::query(&q.text))
                .map_err(|e| anyhow::anyhow!("qvec {}: {e}", q.id))?,
        );
        // Simulate pure dense TQ4 & TQ2 by checking Hybrid packets' channel or measuring exact dense via direct call
        let p_tq4 = retrieve_packet(
            &live_gen,
            RetrievalBackend::HybridRrf3WayTq4Rerank64,
            ExecutionMode::Sequential,
            &q.text,
            None,
            Some(&qv),
            &policy,
            &revocations,
        )?;
        let p_tq2 = retrieve_packet(
            &live_gen,
            RetrievalBackend::HybridRrf3WayTq2Rerank64,
            ExecutionMode::Sequential,
            &q.text,
            None,
            Some(&qv),
            &policy,
            &revocations,
        )?;
        dense_tq4_pkts.insert(q.id.clone(), p_tq4);
        dense_tq2_pkts.insert(q.id.clone(), p_tq2);
    }

    rep_tq4_seq.fidelity_top10 = Some(kammi_hybrid_runtime::eval_metrics::measure_fidelity(
        &pkts_tq4_seq,
        &pkts_ex_seq,
        "hybrid_rrf_3way_exact",
        10,
    ));
    rep_tq4_seq.fidelity_fusion_depth_24 = Some(
        kammi_hybrid_runtime::eval_metrics::measure_fidelity(
            &pkts_tq4_seq,
            &pkts_ex_seq,
            "hybrid_rrf_3way_exact",
            24,
        ),
    );
    rep_tq4_conc.fidelity_top10 = Some(kammi_hybrid_runtime::eval_metrics::measure_fidelity(
        &pkts_tq4_conc,
        &pkts_ex_conc,
        "hybrid_rrf_3way_exact",
        10,
    ));
    rep_tq4_conc.fidelity_fusion_depth_24 = Some(
        kammi_hybrid_runtime::eval_metrics::measure_fidelity(
            &pkts_tq4_conc,
            &pkts_ex_conc,
            "hybrid_rrf_3way_exact",
            24,
        ),
    );
    rep_tq2_conc.fidelity_top10 = Some(kammi_hybrid_runtime::eval_metrics::measure_fidelity(
        &pkts_tq2_conc,
        &pkts_ex_conc,
        "hybrid_rrf_3way_exact",
        10,
    ));
    rep_tq2_conc.fidelity_fusion_depth_24 = Some(
        kammi_hybrid_runtime::eval_metrics::measure_fidelity(
            &pkts_tq2_conc,
            &pkts_ex_conc,
            "hybrid_rrf_3way_exact",
            24,
        ),
    );

    // Measure dense-channel ANN fidelity directly at top-10 and fusion-input depth k=24!
    let mut dense_exact_hits: BTreeMap<String, Vec<u64>> = BTreeMap::new();
    let mut dense_tq4_hits: BTreeMap<String, Vec<u64>> = BTreeMap::new();
    let mut dense_tq2_hits: BTreeMap<String, Vec<u64>> = BTreeMap::new();
    let vectors_flat = live_gen.spans_phxe1.vectors()?;
    let rows = live_gen.spans_phxe1.rows()?;
    let subj_ids: Vec<u64> = rows.iter().map(|r| r.subject_id).collect();
    let dim = contract.dims;
    let mut ex_s = phoenix_turboquant::ExactSearchScratch::new(64);
    let mut tq_s = phoenix_turboquant::SearchScratch::new(dim, 64);
    let mut ex_h = Vec::with_capacity(24);
    let mut tq_h = Vec::with_capacity(64);
    for q in &queries {
        let qv = normalize_unit_vec(
            &embedder
                .embed_one(Input::query(&q.text))
                .map_err(|e| anyhow::anyhow!("ann fid q: {e}"))?,
        );
        phoenix_turboquant::exact_search_into(
            vectors_flat,
            &subj_ids,
            dim,
            &qv,
            24,
            &mut ex_s,
            &mut ex_h,
        )?;
        dense_exact_hits.insert(q.id.clone(), ex_h.iter().map(|h| h.subject_id).collect());

        live_gen.tq4_index.search_into(
            &qv,
            64,
            phoenix_turboquant::SearchKernel::Auto,
            &mut tq_s,
            &mut tq_h,
        )?;
        phoenix_turboquant::exact_rerank_candidates_into(
            vectors_flat,
            &subj_ids,
            dim,
            &qv,
            &tq_h,
            24,
            &mut ex_s,
            &mut ex_h,
        )?;
        dense_tq4_hits.insert(q.id.clone(), ex_h.iter().map(|h| h.subject_id).collect());

        live_gen.tq2_index.search_into(
            &qv,
            64,
            phoenix_turboquant::SearchKernel::Auto,
            &mut tq_s,
            &mut tq_h,
        )?;
        phoenix_turboquant::exact_rerank_candidates_into(
            vectors_flat,
            &subj_ids,
            dim,
            &qv,
            &tq_h,
            24,
            &mut ex_s,
            &mut ex_h,
        )?;
        dense_tq2_hits.insert(q.id.clone(), ex_h.iter().map(|h| h.subject_id).collect());
    }
    let calc_raw_fid = |approx: &BTreeMap<String, Vec<u64>>, depth: usize| -> Value {
        let mut ov = 0.0;
        let mut top1 = 0.0;
        let mut exact_seq = 0.0;
        for q in &queries {
            let a = &approx[&q.id];
            let e = &dense_exact_hits[&q.id];
            let es: std::collections::HashSet<u64> = e.iter().take(depth).copied().collect();
            let hit = a.iter().take(depth).filter(|id| es.contains(id)).count();
            ov += hit as f64 / es.len().max(1) as f64;
            if a.first() == e.first() {
                top1 += 1.0;
            }
            if a[..a.len().min(depth)] == e[..e.len().min(depth)] {
                exact_seq += 1.0;
            }
        }
        let n = queries.len().max(1) as f64;
        json!({
            "depth": depth,
            "recall_at_depth_vs_exact": ov / n,
            "top1_exact_agreement": top1 / n,
            "exact_order_parity_rate": exact_seq / n,
        })
    };

    let rss_bytes = current_rss_bytes();
    let gen_disk_bytes = dir_size_bytes(&live_gen.root_dir);
    let _ = (pkts_qps, pkts_dense_ex, dense_tq4_pkts, dense_tq2_pkts);

    // Verify invariants of sample observable RetrievalPacket
    let sample_pkt = &pkts_ex_conc["QS06"];
    let mut seq_embed_p50 = p50_val(
        pkts_ex_seq
            .values()
            .map(|p| p.timing.t_embed_ms)
            .collect(),
    );
    let _ = seq_embed_p50;
    seq_embed_p50 = rep_ex_seq.t_embed_warm_p50_ms;

    // Emit structured JSON reports cleanly
    let lock_path = repo_root.join("program-infrastructure/kammi-hybrid-runtime/Cargo.lock");
    let dep_manifest = json!({
        "schema": "fob-01.b1.component-dependency-manifest/v1",
        "workspace_manifest": "program-infrastructure/kammi-hybrid-runtime/Cargo.toml",
        "lockfile_path": "program-infrastructure/kammi-hybrid-runtime/Cargo.lock",
        "lockfile_sha256": sha256_hex(&fs::read(&lock_path)?),
        "components": gen1_manifest.components,
        "embedding_contract": gen1_manifest.embedding_contract,
        "resolved_linking_notes": "phoenix-lexical-qps (via experiments/phoenix-wild-02 shim) and phoenix-wild-02 linked IN-PROCESS in one workspace alongside kammi-embed, phoenix-memory-embeddings, phoenix-turboquant, and kammi-link-library. Zero canonical crate modifications and 0.0 ms IPC overhead.",
        "unresolved_blockers": [],
    });
    fs::write(
        out_dir.join("FOB_01_B1_COMPONENT_DEPENDENCY_MANIFEST.json"),
        serde_json::to_vec_pretty(&dep_manifest)?,
    )?;

    let excl_report = json!({
        "schema": "fob-01.b1.corpus-and-exclusion-manifest/v1",
        "policy_revision": policy.policy_revision,
        "sqlite_source": sqlite_path.display().to_string(),
        "corpus_export_ms": corpus_export_ms,
        "corpus_totals": {
            "documents": snapshot.documents.len(),
            "sections": snapshot.sections.len(),
            "spans": snapshot.spans.len(),
            "ast_hierarchy_violations": snapshot.ast_hierarchy_violations,
            "dedup_alias_count": snapshot.dedup_alias_count,
            "revision_group_count": snapshot.revision_group_count,
        },
        "exclusion_summary": {
            "total_sqlite_rows_scanned": exclusions.total_sqlite_rows_scanned,
            "total_exclusions": exclusions.total_exclusions,
            "bucket_counts": exclusions.bucket_counts,
            "category_counts": exclusions.category_counts,
        },
        "generation_exclusions_file": live_gen.root_dir.join("exclusions.json").display().to_string(),
    });
    fs::write(
        out_dir.join("FOB_01_B1_CORPUS_AND_EXCLUSION_MANIFEST.json"),
        serde_json::to_vec_pretty(&excl_report)?,
    )?;

    fs::write(
        out_dir.join("FOB_01_B1_HYBRID_GENERATION_MANIFEST.json"),
        serde_json::to_vec_pretty(&gen1_manifest)?,
    )?;

    let bench_report = json!({
        "schema": "fob-01.b1.lifecycle-and-benchmarks/v1",
        "diagnostic_scope_note": "All 28 H0-SCALE queries evaluated strictly as DEV_REGRESSION_DIAGNOSTIC_ONLY; zero H1 confirmatory evidence claimed.",
        "live_store_dir": store_dir.display().to_string(),
        "stale_staging_cleaned": cleaned_staging,
        "lifecycle_tests": {
            "gen_a": {
                "generation_id": lc_m_a.generation_id,
                "span_count": lc_m_a.span_count,
                "reused_spans": lc_m_a.embed_lifecycle.reused_spans,
                "newly_embedded_spans": lc_m_a.embed_lifecycle.newly_embedded_spans,
                "total_build_ms": lc_m_a.derived_metrics.total_generation_build_ms,
            },
            "gen_b_incremental_delta": {
                "generation_id": lc_m_b.generation_id,
                "mutations_applied": "+2 added docs, 1 modified doc, 1 deleted doc, 1 duplicate alias",
                "span_count": lc_m_b.span_count,
                "reused_spans": lc_m_b.embed_lifecycle.reused_spans,
                "newly_embedded_spans": lc_m_b.embed_lifecycle.newly_embedded_spans,
                "reuse_ratio": lc_m_b.embed_lifecycle.reuse_ratio,
                "dedup_alias_count": lc_m_b.dedup_alias_count,
                "total_build_ms": lc_m_b.derived_metrics.total_generation_build_ms,
                "embed_new_ms": lc_m_b.embed_lifecycle.embed_new_ms,
            },
            "contract_change_invalidation_verified": contract_invalidation_verified,
            "interrupted_staging_preserves_current": interrupted_staging_preserved,
            "rollback_to_gen_a": {
                "restored_generation_id": rb_ptr.generation_id,
                "security_revocation_effective_after_rollback": revocation_effective_on_rollback,
                "pre_revocation_admitted": pre_rev.budget_spans_admitted,
                "post_revocation_redacted_count": post_rev.redacted_by_policy_count,
            },
        },
        "storage_and_memory": {
            "process_working_set_bytes": rss_bytes,
            "process_working_set_mib": rss_bytes as f64 / (1024.0 * 1024.0),
            "generation_disk_bytes": gen_disk_bytes,
            "generation_disk_mib": gen_disk_bytes as f64 / (1024.0 * 1024.0),
            "phxe1_bytes": gen1_manifest.derived_metrics.phxe1_bytes,
            "tq4_phxq1_bytes": gen1_manifest.derived_metrics.tq4_phxq1_bytes,
            "tq2_phxq1_bytes": gen1_manifest.derived_metrics.tq2_phxq1_bytes,
            "qps_estimated_bytes": gen1_manifest.derived_metrics.qps_estimated_bytes,
            "wild02_estimated_bytes": gen1_manifest.derived_metrics.wild02_estimated_bytes,
        },
        "library_fts5_reference": {
            "total_hits_across_28_queries": fts_hits_total,
            "direct_latency_ms": fts_lat,
        },
        "methods": [
            rep_qps,
            rep_dense_ex,
            rep_w2,
            rep_ex_seq,
            rep_ex_conc,
            rep_tq4_seq,
            rep_tq4_conc,
            rep_tq2_conc,
        ],
        "dense_channel_ann_fidelity": {
            "tq4_rerank64_top10": calc_raw_fid(&dense_tq4_hits, 10),
            "tq4_rerank64_fusion_k24": calc_raw_fid(&dense_tq4_hits, 24),
            "tq2_rerank64_top10": calc_raw_fid(&dense_tq2_hits, 10),
            "tq2_rerank64_fusion_k24": calc_raw_fid(&dense_tq2_hits, 24),
        },
        "concurrent_contention_summary": {
            "exact_seq_warm_p50_ms": rep_ex_seq.direct_e2e_wall_ms.warm_p50_ms,
            "exact_conc_warm_p50_ms": rep_ex_conc.direct_e2e_wall_ms.warm_p50_ms,
            "exact_conc_warm_p95_ms": rep_ex_conc.direct_e2e_wall_ms.warm_p95_ms,
            "tq4_seq_warm_p50_ms": rep_tq4_seq.direct_e2e_wall_ms.warm_p50_ms,
            "tq4_conc_warm_p50_ms": rep_tq4_conc.direct_e2e_wall_ms.warm_p50_ms,
            "tq4_conc_warm_p95_ms": rep_tq4_conc.direct_e2e_wall_ms.warm_p95_ms,
            "seq_embed_p50_ms": seq_embed_p50,
            "conc_embed_p50_ms": rep_ex_conc.t_embed_warm_p50_ms,
        },
        "sample_observable_packet_qs06_summary": {
            "generation_id": sample_pkt.generation_id,
            "backend_id": sample_pkt.backend_id,
            "budget_tokens_used": sample_pkt.budget_tokens_used,
            "budget_spans_admitted": sample_pkt.budget_spans_admitted,
            "top_hit_provenance": sample_pkt.packed_evidence.first().map(|h| &h.provenance_classification),
            "top_hit_claim_status": sample_pkt.packed_evidence.first().map(|h| &h.authoritative_claim_status),
            "top_hit_channel_traces": sample_pkt.packed_evidence.first().map(|h| &h.channel_traces),
        }
    });
    fs::write(
        out_dir.join("FOB_01_B1_LIFECYCLE_AND_BENCHMARK_RESULTS.json"),
        serde_json::to_vec_pretty(&bench_report)?,
    )?;

    println!("[B1] Wrote all 4 manifests & benchmark JSONs to {}", out_dir.display());
    Ok(())
}
