use std::fs;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::Instant;

use genesis_core::{
    CompiledQuery, NativeIndex, PhysicalFormat, PhysicalProfileId, SearchBudget,
    SUPPORTED_CONFIGURATION_ID,
};
use genesis_types::SourceByteSpan;
use memory_ascent_adapter::{
    activate_generation, default_limits, ingest_source_population, prepare_generation,
    publish_generation, HostPermissionPolicy, HostSourceDocument, PrepareGenerationRequest,
    ReadMode,
};
use memory_ascent_bc1::{Database, RevisionRef};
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

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if args.len() < 4 {
        return Err("usage: confluence_trial <longprose|scale4k|scale10k|scale100k> <work_dir> <out_json> <longprose_dir>".into());
    }
    let workload = args[0].as_str();
    let work_dir = PathBuf::from(&args[1]);
    let out_json = PathBuf::from(&args[2]);
    let lp_dir = PathBuf::from(&args[3]);
    fs::create_dir_all(&work_dir)?;

    let db_path = work_dir.join(format!("confluence-{workload}.sqlite"));
    if db_path.exists() {
        fs::remove_file(&db_path)?;
    }
    for ext in ["sqlite-wal", "sqlite-shm"] {
        let side = work_dir.join(format!("confluence-{workload}.{ext}"));
        if side.exists() {
            fs::remove_file(&side)?;
        }
    }

    let (docs, queries): (Vec<HostSourceDocument>, Vec<(String, String)>) = match workload {
        "longprose" => {
            let secs: LongproseFile = serde_json::from_slice(&fs::read(
                lp_dir.join("LONGPROSE_DEV_V01_SECTIONS.json"),
            )?)?;
            let qf: QueryFile = serde_json::from_slice(&fs::read(
                lp_dir.join("LONGPROSE_DEV_V01_SMOKE_QUERIES.json"),
            )?)?;
            let docs = secs
                .sections
                .into_iter()
                .enumerate()
                .map(|(i, s)| HostSourceDocument {
                    namespace: "host-trial".into(),
                    resource_id: format!("lp:sec:{i}"),
                    revision_id: format!("lp-sec-{i}-r1"),
                    doc_id: i as u64,
                    numeric_revision_id: 1,
                    title: s.section_id,
                    text: s.text,
                    attachment_bytes: 0,
                    validity_from_ms: None,
                    validity_to_ms: None,
                    revision_group: None,
                    is_stale_revision: false,
                })
                .collect();
            let qs = qf
                .queries
                .into_iter()
                .map(|q| (q.query_id, q.query_text))
                .collect();
            (docs, qs)
        }
        "scale4k" => {
            let corpus = scale_corpus(4_096, 64, 102);
            let qs = scale_queries(&corpus, 5, 64, 102);
            let docs = corpus
                .into_iter()
                .map(|(id, title, text)| HostSourceDocument {
                    namespace: "host-trial".into(),
                    resource_id: format!("s4k:doc:{id}"),
                    revision_id: format!("s4k-doc-{id}-r1"),
                    doc_id: id,
                    numeric_revision_id: 1,
                    title,
                    text,
                    attachment_bytes: 0,
                    validity_from_ms: None,
                    validity_to_ms: None,
                    revision_group: None,
                    is_stale_revision: false,
                })
                .collect();
            (docs, qs)
        }
        "scale10k" => {
            let corpus = scale_corpus(10_000, 64, 102);
            let qs = scale_queries(&corpus, 5, 64, 102);
            let docs = corpus
                .into_iter()
                .map(|(id, title, text)| HostSourceDocument {
                    namespace: "host-trial".into(),
                    resource_id: format!("s10k:doc:{id}"),
                    revision_id: format!("s10k-doc-{id}-r1"),
                    doc_id: id,
                    numeric_revision_id: 1,
                    title,
                    text,
                    attachment_bytes: 0,
                    validity_from_ms: None,
                    validity_to_ms: None,
                    revision_group: None,
                    is_stale_revision: false,
                })
                .collect();
            (docs, qs)
        }
        "scale100k" => {
            let corpus = scale_corpus(100_000, 64, 102);
            let qs = scale_queries(&corpus, 5, 64, 102);
            let docs = corpus
                .into_iter()
                .map(|(id, title, text)| HostSourceDocument {
                    namespace: "host-trial".into(),
                    resource_id: format!("s100k:doc:{id}"),
                    revision_id: format!("s100k-doc-{id}-r1"),
                    doc_id: id,
                    numeric_revision_id: 1,
                    title,
                    text,
                    attachment_bytes: 0,
                    validity_from_ms: None,
                    validity_to_ms: None,
                    revision_group: None,
                    is_stale_revision: false,
                })
                .collect();
            (docs, qs)
        }
        other => return Err(format!("unknown workload {other}").into()),
    };

    let mem_start = memory_snapshot();
    let mut db = Database::open(&db_path)?;
    let pop1 = RevisionRef::new(format!("pop:{workload}"), format!("pop-{workload}-r1"));
    let t_ingest = Instant::now();
    let (_, desc1) = ingest_source_population(
        &mut db,
        pop1.clone(),
        None,
        &docs,
        &format!("c-ingest-{workload}-1"),
        &format!("k-ingest-{workload}-1"),
    )?;
    let ingest_ms = t_ingest.elapsed().as_secs_f64() * 1000.0;

    let gen1 = RevisionRef::new(format!("gen:{workload}"), format!("gen-{workload}-r1"));
    let repr1 = RevisionRef::new(format!("repr:{workload}"), format!("repr-{workload}-r1"));
    let active_res = format!("active:{workload}");

    let t_prepare = Instant::now();
    let prep1 = prepare_generation(
        &db,
        PrepareGenerationRequest {
            generation: gen1.clone(),
            expected_generation: None,
            representation: repr1.clone(),
            expected_representation: None,
            active_resource_id: active_res.clone(),
            expected_active: None,
            population: pop1.clone(),
            logical_generation_id: format!("trial-{workload}-g1"),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: true,
            profile: PhysicalProfileId::P0Velocity,
            format: PhysicalFormat::GnrfV2,
            compact_exact_capacities: true,
            max_artifact_bytes: 512 * 1024 * 1024,
            doc_metadata: desc1.clone(),
            supersedes_generation: None,
            commit_id: format!("c-pub-{workload}-1"),
            idempotency_key: format!("k-pub-{workload}-1"),
        },
    )?;
    let prepare_build_v2_ms = t_prepare.elapsed().as_secs_f64() * 1000.0;

    let t_pub = Instant::now();
    publish_generation(&mut db, &prep1)?;
    let publish_ms = t_pub.elapsed().as_secs_f64() * 1000.0;
    let gnrf_v2_bytes = prep1.artifact_bytes_len;

    // Close DB cleanly before cold activation.
    drop(db);
    let footprint_after_g1 = {
        let db_tmp = Database::open(&db_path)?;
        db_tmp.persistent_footprint()
    };

    // Cold activation from reopened SQLite DB
    let limits = default_limits(512 * 1024 * 1024);
    let builds_pre = NativeIndex::source_index_build_count();
    let t_cold = Instant::now();
    let db = Database::open(&db_path)?;
    let act1 = activate_generation(
        &db,
        &gen1,
        &active_res,
        ReadMode::RequireCurrent,
        limits,
        None,
    )?;
    let cold_activate_ms = t_cold.elapsed().as_secs_f64() * 1000.0;
    assert_eq!(NativeIndex::source_index_build_count(), builds_pre);
    let mem_after_cold_activate = memory_snapshot();

    // Warm activation from open SQLite DB
    let t_warm = Instant::now();
    let act1_warm = activate_generation(
        &db,
        &gen1,
        &active_res,
        ReadMode::RequireCurrent,
        limits,
        None,
    )?;
    let warm_activate_ms = t_warm.elapsed().as_secs_f64() * 1000.0;
    drop(act1_warm);

    let desc = act1.describe();
    let compiled: Vec<(String, CompiledQuery)> = queries
        .iter()
        .map(|(id, q)| (id.clone(), CompiledQuery::from_text(q.clone())))
        .collect();

    // Acquire under P0_VELOCITY
    let mut ws_p0 = act1.workspace();
    for (_, q) in compiled.iter().take(16) {
        let _ = act1.acquire(&mut ws_p0, q, SearchBudget { candidate_limit: 150 })?;
    }
    let mut p0_ns = Vec::with_capacity(compiled.len() * 3);
    let mut p0_digest = Sha256::new();
    let mut sample_bindings = Vec::new();
    for pass in 0..3 {
        for (_, q) in &compiled {
            let t0 = Instant::now();
            let res = act1.acquire(&mut ws_p0, q, SearchBudget { candidate_limit: 150 })?;
            p0_ns.push(t0.elapsed().as_nanos());
            if pass == 0 {
                for h in res.hits() {
                    p0_digest.update(h.binding.doc_id.to_le_bytes());
                    p0_digest.update(h.score_bits.to_le_bytes());
                    if sample_bindings.len() < 100 && h.binding.span.end_byte > 0 {
                        sample_bindings.push(h.binding);
                    }
                }
            }
        }
    }
    let p0_digest_hex = hex(&p0_digest.finalize());
    let (p0_p50, p0_p95, p0_p99) = percentiles_ms(&mut p0_ns);

    // Acquire under P1_SLIPSTREAM_W2048 on SAME activated index
    let mut ws_p1 = act1.workspace_for(Some(PhysicalProfileId::P1SlipstreamW2048))?;
    for (_, q) in compiled.iter().take(16) {
        let _ = act1.acquire(&mut ws_p1, q, SearchBudget { candidate_limit: 150 })?;
    }
    let mut p1_ns = Vec::with_capacity(compiled.len() * 3);
    let mut p1_digest = Sha256::new();
    for pass in 0..3 {
        for (_, q) in &compiled {
            let t0 = Instant::now();
            let res = act1.acquire(&mut ws_p1, q, SearchBudget { candidate_limit: 150 })?;
            p1_ns.push(t0.elapsed().as_nanos());
            if pass == 0 {
                for h in res.hits() {
                    p1_digest.update(h.binding.doc_id.to_le_bytes());
                    p1_digest.update(h.score_bits.to_le_bytes());
                }
            }
        }
    }
    let p1_digest_hex = hex(&p1_digest.finalize());
    assert_eq!(p0_digest_hex, p1_digest_hex, "P0 vs P1 parity mismatch on {workload}");
    let (p1_p50, p1_p95, p1_p99) = percentiles_ms(&mut p1_ns);

    // Resolve authorized SQLite source slices (UTF-8 + BLAKE3 + two-phase gate)
    let allow = HostPermissionPolicy::allow_all();
    let mut resolve_us = Vec::with_capacity(sample_bindings.len());
    for b in &sample_bindings {
        let len = (b.span.end_byte).min(64);
        let span = SourceByteSpan::new(0, len).unwrap();
        let t0 = Instant::now();
        let bytes = act1.resolve_slice(&db, *b, span, &allow)?;
        resolve_us.push(t0.elapsed().as_nanos() as f64 / 1000.0);
        if len > 0 {
            assert!(!bytes.is_empty());
        }
    }
    let (res_p50, res_p95, res_p99) = percentiles_f64(&mut resolve_us);

    // Measure replacement + old+new simultaneous reader coexistence (non-100K keeps runtime super crisp,
    // and we can measure 100K too!)
    drop(db);
    let mut db = Database::open(&db_path)?;
    let mut docs2 = docs;
    let update_n = (docs2.len() / 20).max(1);
    for d in docs2.iter_mut().take(update_n) {
        d.revision_id = format!("{}-r2", d.revision_id);
        d.numeric_revision_id += 1;
        d.text = format!("{} confluence successor", d.text);
    }
    let pop2 = RevisionRef::new(format!("pop:{workload}"), format!("pop-{workload}-r2"));
    let (_, desc2) = ingest_source_population(
        &mut db,
        pop2.clone(),
        Some(pop1),
        &docs2,
        &format!("c-ingest-{workload}-2"),
        &format!("k-ingest-{workload}-2"),
    )?;
    let gen2 = RevisionRef::new(format!("gen:{workload}"), format!("gen-{workload}-r2"));
    let repr2 = RevisionRef::new(format!("repr:{workload}"), format!("repr-{workload}-r2"));
    let t_replace = Instant::now();
    let prep2 = prepare_generation(
        &db,
        PrepareGenerationRequest {
            generation: gen2.clone(),
            expected_generation: Some(gen1.clone()),
            representation: repr2,
            expected_representation: Some(repr1),
            active_resource_id: active_res.clone(),
            expected_active: Some(RevisionRef::new(&active_res, format!("ptr-gen-{workload}-r1"))),
            population: pop2,
            logical_generation_id: format!("trial-{workload}-g2"),
            configuration_id: SUPPORTED_CONFIGURATION_ID.into(),
            multi_field: true,
            profile: PhysicalProfileId::P0Velocity,
            format: PhysicalFormat::GnrfV2,
            compact_exact_capacities: true,
            max_artifact_bytes: 512 * 1024 * 1024,
            doc_metadata: desc2,
            supersedes_generation: Some(gen1.clone()),
            commit_id: format!("c-pub-{workload}-2"),
            idempotency_key: format!("k-pub-{workload}-2"),
        },
    )?;
    publish_generation(&mut db, &prep2)?;
    let replace_prepare_and_publish_ms = t_replace.elapsed().as_secs_f64() * 1000.0;

    let act2 = activate_generation(
        &db,
        &gen2,
        &active_res,
        ReadMode::RequireCurrent,
        limits,
        None,
    )?;
    let held_g1 = Arc::clone(&act1.index);
    let mut held_ws1 = held_g1.workspace();
    let mut cur_ws2 = act2.workspace();
    let _ = held_g1.search(&mut held_ws1, &compiled[0].1, SearchBudget { candidate_limit: 32 })?;
    let _ = act2.acquire(&mut cur_ws2, &compiled[0].1, SearchBudget { candidate_limit: 32 })?;
    let mem_coexisting = memory_snapshot();

    // Workspace scaling geometry sample: W=4 P0 vs P1_SLIPSTREAM_W2048
    let p0_workspaces: Vec<_> = (0..4)
        .map(|_| act1.workspace_for(Some(PhysicalProfileId::P0Velocity)))
        .collect::<Result<Vec<_>, _>>()?;
    let p1_workspaces: Vec<_> = (0..4)
        .map(|_| act1.workspace_for(Some(PhysicalProfileId::P1SlipstreamW2048)))
        .collect::<Result<Vec<_>, _>>()?;
    let _ = (p0_workspaces.len(), p1_workspaces.len());

    let out = json!({
        "engine": "Confluence Physical Edition V01 (Memory Ascent Adapter)",
        "workload": workload,
        "document_count": desc.document_count,
        "total_postings": desc.total_postings,
        "query_samples": p0_ns.len(),
        "ingest_sources_ms": ingest_ms,
        "prepare_build_gnrf_v2_ms": prepare_build_v2_ms,
        "publish_cas_ms": publish_ms,
        "gnrf_v2_bytes": gnrf_v2_bytes,
        "sqlite_footprint_after_g1": {
            "database_bytes": footprint_after_g1.database_bytes,
            "wal_bytes": footprint_after_g1.wal_bytes,
            "total_bytes": footprint_after_g1.database_and_wal_bytes
        },
        "cold_first_activate_ms": cold_activate_ms,
        "warm_activate_ms": warm_activate_ms,
        "source_builds_during_activate": NativeIndex::source_index_build_count() - builds_pre,
        "p0_velocity": {
            "acquire_p50_ms": p0_p50,
            "acquire_p95_ms": p0_p95,
            "acquire_p99_ms": p0_p99,
            "query_parity_sha256": p0_digest_hex
        },
        "p1_slipstream_w2048": {
            "acquire_p50_ms": p1_p50,
            "acquire_p95_ms": p1_p95,
            "acquire_p99_ms": p1_p99,
            "query_parity_sha256": p1_digest_hex
        },
        "resolve_slice_us": {
            "samples": resolve_us.len(),
            "p50": res_p50,
            "p95": res_p95,
            "p99": res_p99
        },
        "replacement_prepare_publish_ms": replace_prepare_and_publish_ms,
        "organ_heap_anatomy": {
            "heap_len_bytes": desc.heap_len_bytes,
            "heap_capacity_bytes": desc.heap_capacity_bytes,
            "slack_bytes": desc.heap_capacity_bytes.saturating_sub(desc.heap_len_bytes)
        },
        "memory_start": mem_start,
        "memory_after_cold_activate": mem_after_cold_activate,
        "memory_coexisting_g1_g2": mem_coexisting
    });

    if let Some(p) = out_json.parent() {
        fs::create_dir_all(p)?;
    }
    fs::write(&out_json, serde_json::to_vec_pretty(&out)?)?;
    // Clean up SQLite DB files after collecting exact receipt
    drop(act2);
    drop(held_g1);
    drop(act1);
    drop(db);
    let _ = fs::remove_file(&db_path);
    for ext in ["sqlite-wal", "sqlite-shm"] {
        let _ = fs::remove_file(work_dir.join(format!("confluence-{workload}.{ext}")));
    }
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

fn percentiles_f64(samples: &mut [f64]) -> (f64, f64, f64) {
    if samples.is_empty() {
        return (0.0, 0.0, 0.0);
    }
    samples.sort_by(|a, b| a.total_cmp(b));
    let n = samples.len();
    let pick = |num: usize, den: usize| -> f64 { samples[((n - 1) * num) / den] };
    (pick(50, 100), pick(95, 100), pick(99, 100))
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
