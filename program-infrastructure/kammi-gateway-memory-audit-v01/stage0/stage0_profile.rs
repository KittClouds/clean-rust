use anyhow::{bail, Context, Result};
use chrono::Utc;
use kammi_hybrid_runtime::embed_lifecycle::inspect_gemma_contract;
use kammi_hybrid_runtime::generation::GenerationStore;
use kammi_hybrid_runtime::live_refresh::{
    refresh_live_generation, LiveRefreshConfig, LIVE_STATE_FILE,
};
use kammi_hybrid_runtime::service::{HybridSearchRequest, LazyHybridRuntime};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::thread;
use std::time::Duration;

fn args() -> BTreeMap<String, String> {
    let mut out = BTreeMap::new();
    let mut it = std::env::args().skip(1);
    while let Some(key) = it.next() {
        if !key.starts_with("--") {
            continue;
        }
        if let Some(value) = it.next() {
            out.insert(key.trim_start_matches("--").to_string(), value);
        }
    }
    out
}

fn path_arg(args: &BTreeMap<String, String>, name: &str) -> Result<PathBuf> {
    args.get(name)
        .map(PathBuf::from)
        .with_context(|| format!("missing --{name}"))
}

fn sha256(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    format!("{:x}", h.finalize())
}

fn write_json(path: &Path, value: &Value) -> Result<()> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    fs::write(path, serde_json::to_vec_pretty(value)?)?;
    Ok(())
}

fn phase(path: &Path, name: &str) -> Result<()> {
    fs::write(path, format!("{}\t{}\n", Utc::now().to_rfc3339(), name))?;
    thread::sleep(Duration::from_millis(500));
    Ok(())
}

fn query_set(path: &Path) -> Result<Vec<(String, String)>> {
    let value: Value = serde_json::from_slice(&fs::read(path)?)?;
    value["queries"]
        .as_array()
        .context("query set has no queries array")?
        .iter()
        .map(|q| {
            Ok((
                q["id"].as_str().context("query id missing")?.to_string(),
                q["query"]
                    .as_str()
                    .context("query text missing")?
                    .to_string(),
            ))
        })
        .collect()
}

fn hit_projection(hit: &kammi_hybrid_runtime::service::SafeHybridHit) -> Value {
    let traces: Vec<Value> = hit
        .channel_traces
        .iter()
        .map(|trace| {
            json!({
                "channel_id": trace.channel_id,
                "provenance_kind": trace.provenance_kind,
                "rank": trace.rank,
                "raw_score": trace.raw_score,
                "rrf_contribution": trace.rrf_contribution
            })
        })
        .collect();
    json!({
        "rank": hit.rank,
        "artifact_id": hit.artifact_id,
        "rel_path": hit.rel_path,
        "span_id": hit.span_id,
        "heading_path": hit.heading_path,
        "start_byte": hit.start_byte,
        "end_byte": hit.end_byte,
        "content_sha256": hit.content_sha256,
        "final_score": hit.final_score,
        "estimated_tokens": hit.estimated_tokens,
        "provenance_classification": hit.provenance_classification,
        "authoritative_claim_status": hit.authoritative_claim_status,
        "channel_traces": traces,
        "text_sha256": sha256(hit.text.as_bytes())
    })
}

fn fallback_projection(hit: &kammi_hybrid_runtime::service::SafeFts5FallbackHit) -> Value {
    json!({
        "rank": hit.rank,
        "artifact_id": hit.artifact_id,
        "rel_path": hit.rel_path,
        "sha256": hit.sha256,
        "bm25_score": hit.bm25_score
    })
}

fn run_queries(
    runtime: &LazyHybridRuntime,
    queries: &[(String, String)],
    marker: &Path,
    label: &str,
) -> Result<Vec<Value>> {
    let mut rows = Vec::with_capacity(queries.len());
    for (idx, (query_id, query)) in queries.iter().enumerate() {
        phase(marker, &format!("{label}_{}", idx + 1))?;
        let request = HybridSearchRequest {
            query: query.clone(),
            limit: 10,
            backend: "hybrid_rrf_3way_tq4_rerank64".into(),
            packing_mode: "revised".into(),
            fallback_fts5: false,
            shadow_verify: false,
        };
        let out = runtime.search(&request);
        let hits: Vec<Value> = out.hits.iter().map(hit_projection).collect();
        let fallback: Vec<Value> = out
            .fallback_fts5_hits
            .iter()
            .map(fallback_projection)
            .collect();
        let projection = json!({
            "status": out.status,
            "hybrid_enabled_flag": out.hybrid_enabled_flag,
            "hybrid_active": out.hybrid_active,
            "lazy_loaded_on_this_call": out.lazy_loaded_on_this_call,
            "generation_id": out.generation_id,
            "actual_backend_used": out.actual_backend_used,
            "packing_mode_used": out.packing_mode_used,
            "c2_configuration_id": out.c2_configuration_id,
            "fallback_used": out.fallback_used,
            "fallback_reason": out.fallback_reason,
            "budget_tokens_used": out.budget_tokens_used,
            "admitted_spans": out.admitted_spans,
            "redacted_by_policy_count": out.redacted_by_policy_count,
            "containment_ok": out.containment_ok,
            "shadow_top10_overlap_vs_exact": out.shadow_top10_overlap_vs_exact,
            "hits": hits,
            "fallback_fts5_hits": fallback,
            "coverage_observability": out.coverage_observability,
            "scope_boundary": out.scope_boundary,
            "text_is_untrusted_source_material": out.text_is_untrusted_source_material
        });
        let response_digest = sha256(&serde_json::to_vec(&projection)?);
        rows.push(json!({
            "query_id": query_id,
            "request_sha256": sha256(query.as_bytes()),
            "response_projection_sha256_rust_json": response_digest,
            "status": out.status,
            "generation_id": out.generation_id,
            "actual_backend_used": out.actual_backend_used,
            "hit_count": hits.len(),
            "hit_projection": hits,
            "fallback_fts5_hits": fallback,
            "safe_response_projection": projection
        }));
    }
    Ok(rows)
}

fn generation_inventory(store_dir: &Path) -> Result<Value> {
    let store = GenerationStore::new(store_dir);
    let generation = store.open_current()?;
    let root = &generation.root_dir;
    let file_len = |name: &str| fs::metadata(root.join(name)).map(|m| m.len()).unwrap_or(0);
    let qps = generation.qps_index.stats();
    let snapshot = &generation.snapshot;
    Ok(json!({
        "generation_id": generation.manifest.generation_id,
        "manifest_sha256": store.read_current_pointer()?.map(|p| p.manifest_sha256),
        "document_count": snapshot.documents.len(),
        "section_count": snapshot.sections.len(),
        "span_count": snapshot.spans.len(),
        "by_numeric_id_len": generation.by_numeric_id.len(),
        "by_numeric_id_capacity": generation.by_numeric_id.capacity(),
        "by_span_id_len": generation.by_span_id.len(),
        "by_span_id_capacity": generation.by_span_id.capacity(),
        "phxe1_rows": generation.spans_phxe1.header().row_count,
        "phxe1_bytes_mapped_file_length": file_len("gemma300_q4.spans.phxe1"),
        "tq4_rows": generation.tq4_index.len(),
        "tq4_bytes_mapped_file_length": file_len("gemma300_q4.b4.phxq1"),
        "tq2_rows": generation.tq2_index.len(),
        "tq2_bytes_mapped_file_length": file_len("gemma300_q4.b2.phxq1"),
        "qps_documents": qps.documents,
        "qps_terms": qps.terms,
        "qps_estimated_bytes": qps.estimated_bytes,
        "wild02_passages": generation.wild02_passages.len(),
        "wild02_lower_texts": generation.wild02_lower_texts.len(),
        "wild02_discourse": generation.wild02_discourse.len(),
        "wild02_idf": generation.wild02_idf.len(),
        "wild02_graph_nodes": generation.wild02_graph.nodes.len(),
        "wild02_graph_edges": generation.wild02_graph.all_edges.len(),
        "wild02_graph_estimated_bytes": generation.wild02_graph.estimated_memory_bytes,
        "open_timings": generation.open_timings
    }))
}

fn live_refresh_config(
    args: &BTreeMap<String, String>,
    store_dir: PathBuf,
    bootstrap: Vec<PathBuf>,
) -> Result<LiveRefreshConfig> {
    Ok(LiveRefreshConfig {
        sqlite_path: path_arg(args, "sqlite")?,
        repo_root: path_arg(args, "repo-root")?,
        store_dir,
        bootstrap_generation_dirs: bootstrap,
        keep_live_generations: 3,
        simulate_interrupt_before_publish: false,
    })
}

fn seed(args: &BTreeMap<String, String>, marker: &Path, output: &Path) -> Result<()> {
    let live_store = path_arg(args, "live-store")?;
    let scratch_store = path_arg(args, "store")?;
    let model_root = path_arg(args, "model-root")?;
    fs::create_dir_all(&scratch_store)?;
    phase(marker, "setup_seed_embedder_load")?;
    let (contract, embedder, model_load_ms) = inspect_gemma_contract(&model_root)?;
    let live = GenerationStore::new(&live_store).open_current()?;
    let live_generation = live.manifest.generation_id.clone();
    let live_snapshot_sha256 = live.manifest.corpus_snapshot_sha256.clone();
    drop(live);
    phase(marker, "setup_seed_generation_build")?;
    let cfg = live_refresh_config(
        args,
        scratch_store.clone(),
        vec![live_store.join("generations").join(&live_generation)],
    )?;
    let report = refresh_live_generation(&cfg, &contract, &embedder, model_load_ms)?;
    let built = GenerationStore::new(&scratch_store).open_current()?;
    let value = json!({
        "schema": "kammi-gateway-memory-stage0-seed/v1",
        "status": report.status,
        "live_source_generation_id": live_generation,
        "source_fingerprint": report.source_fingerprint,
        "source_snapshot_matches_live_current": built.manifest.corpus_snapshot_sha256 == live_snapshot_sha256,
        "live_snapshot_sha256": live_snapshot_sha256,
        "seed_snapshot_sha256": built.manifest.corpus_snapshot_sha256,
        "seed_generation_id": built.manifest.generation_id,
        "seed_manifest_sha256": GenerationStore::new(&scratch_store).read_current_pointer()?.map(|p| p.manifest_sha256),
        "document_count": report.document_count,
        "span_count": report.span_count,
        "reused_spans": report.reused_spans,
        "newly_embedded_spans": report.newly_embedded_spans,
        "generation_disk_bytes": report.generation_disk_bytes,
        "model_load_ms": model_load_ms,
        "total_ms": report.total_ms
    });
    write_json(output, &value)
}

fn open_only(args: &BTreeMap<String, String>, marker: &Path, output: &Path) -> Result<()> {
    let store_dir = path_arg(args, "store")?;
    phase(marker, "generation_open_only")?;
    let inventory = generation_inventory(&store_dir)?;
    phase(marker, "generation_open_settled")?;
    thread::sleep(Duration::from_secs(5));
    write_json(
        output,
        &json!({"schema":"kammi-gateway-memory-stage0-generation-open/v1","inventory":inventory}),
    )
}

fn measure(args: &BTreeMap<String, String>, marker: &Path, output: &Path) -> Result<()> {
    let store_dir = path_arg(args, "store")?;
    let sqlite = path_arg(args, "sqlite")?;
    let model_root = path_arg(args, "model-root")?;
    let telemetry = output.with_extension("telemetry.jsonl");
    phase(marker, "runtime_cold_lazy")?;
    let runtime = LazyHybridRuntime::new(true, store_dir, sqlite, telemetry.clone(), model_root);
    let queries = query_set(&path_arg(args, "query-set")?)?;
    let rows = run_queries(&runtime, &queries, marker, "cold_query")?;
    let inventory = runtime.stage0_memory_inventory();
    phase(marker, "query_set_complete_idle")?;
    let idle = args
        .get("idle-seconds")
        .and_then(|s| s.parse::<u64>().ok())
        .unwrap_or(60);
    thread::sleep(Duration::from_secs(idle));
    write_json(
        output,
        &json!({
            "schema":"kammi-gateway-memory-stage0-runtime-profile/v1",
            "mode":"measure",
            "current_loaded_generation_id":runtime.current_loaded_generation_id(),
            "runtime_inventory":inventory,
            "queries":rows,
            "reload_status":runtime.reload_status(),
            "telemetry_path":telemetry
        }),
    )
}

fn refresh_profile(args: &BTreeMap<String, String>, marker: &Path, output: &Path) -> Result<()> {
    let store_dir = path_arg(args, "store")?;
    let sqlite = path_arg(args, "sqlite")?;
    let model_root = path_arg(args, "model-root")?;
    let telemetry = output.with_extension("telemetry.jsonl");
    let queries = query_set(&path_arg(args, "query-set")?)?;
    phase(marker, "refresh_profile_runtime_start")?;
    let runtime = LazyHybridRuntime::new(
        true,
        store_dir.clone(),
        sqlite.clone(),
        telemetry.clone(),
        model_root.clone(),
    );
    let before_queries = run_queries(&runtime, &queries, marker, "before_refresh_query")?;
    let before_inventory = runtime.stage0_memory_inventory();
    let before_id = runtime.current_loaded_generation_id();

    let store = GenerationStore::new(&store_dir);
    let ptr = store
        .read_current_pointer()?
        .context("scratch CURRENT missing")?;
    let state = json!({
        "schema":"kammi-live-library.live-state/v1",
        "generation_id":ptr.generation_id,
        "source_fingerprint":"0000000000000000000000000000000000000000000000000000000000000000",
        "updated_utc":Utc::now().to_rfc3339()
    });
    fs::write(
        store_dir.join(LIVE_STATE_FILE),
        serde_json::to_vec_pretty(&state)?,
    )?;

    phase(marker, "refresh_snapshot_pool_build")?;
    let shared = runtime.shared_embedder()?;
    let cfg = live_refresh_config(args, store_dir.clone(), Vec::new())?;
    let refresh =
        refresh_live_generation(&cfg, &shared.contract, &shared.embedder, shared.load_ms)?;
    drop(shared);
    phase(marker, "hot_swap_generation_open")?;
    let swapped_id = runtime
        .prewarm_current()
        .context("hot swap did not return a generation")?;
    let after_inventory = runtime.stage0_memory_inventory();
    let reload_status = runtime.reload_status();
    phase(marker, "after_swap_query_set")?;
    let after_queries = run_queries(&runtime, &queries, marker, "after_refresh_query")?;
    phase(marker, "post_swap_idle_60s")?;
    let idle = args
        .get("idle-seconds")
        .and_then(|s| s.parse::<u64>().ok())
        .unwrap_or(60);
    thread::sleep(Duration::from_secs(idle));

    let after_ptr = GenerationStore::new(&store_dir)
        .read_current_pointer()?
        .context("post-refresh CURRENT missing")?;
    let value = json!({
        "schema":"kammi-gateway-memory-stage0-refresh-profile/v1",
        "before_generation_id":before_id,
        "published_generation_id":refresh.generation_id,
        "swapped_generation_id":swapped_id,
        "current_pointer_generation_id":after_ptr.generation_id,
        "refresh_status":refresh.status,
        "refresh_source_fingerprint":refresh.source_fingerprint,
        "refresh_snapshot_ms":refresh.snapshot_ms,
        "refresh_build_ms":refresh.build_ms,
        "refresh_total_ms":refresh.total_ms,
        "refresh_documents":refresh.document_count,
        "refresh_spans":refresh.span_count,
        "refresh_reused_spans":refresh.reused_spans,
        "refresh_newly_embedded_spans":refresh.newly_embedded_spans,
        "refresh_reuse_vectors_loaded":refresh.reuse_vectors_loaded,
        "refresh_generation_disk_bytes":refresh.generation_disk_bytes,
        "before_inventory":before_inventory,
        "after_inventory":after_inventory,
        "reload_status":reload_status,
        "before_queries":before_queries,
        "after_queries":after_queries,
        "all_query_row_counts_stable":before_queries.iter().zip(after_queries.iter()).all(|(a,b)| a["hit_count"] == b["hit_count"])
    });
    write_json(output, &value)
}

fn main() -> Result<()> {
    let args = args();
    let mode = args.get("mode").context("missing --mode")?;
    let marker = path_arg(&args, "marker")?;
    let output = path_arg(&args, "output")?;
    match mode.as_str() {
        "seed" => seed(&args, &marker, &output),
        "open-only" => open_only(&args, &marker, &output),
        "measure" => measure(&args, &marker, &output),
        "refresh" => refresh_profile(&args, &marker, &output),
        other => bail!("unknown --mode {other}"),
    }
}
