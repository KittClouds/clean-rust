use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::time::Instant;

use anyhow::{bail, Context, Result};
use kammi_core::{Embedder, Input};
use kammi_embed::{ensure_ort_dylib, Family, PhoenixEmbedder, Scheduler};
use phoenix_memory_embeddings::{
    write_embedding_pages_new, EmbeddingPageExpectation, EmbeddingPageWriteAuthority,
    EmbeddingRowV1, VerifiedEmbeddingPagesV1, ROW_FLAG_NORMALIZED,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::corpus::{AuthorizedCorpus, DevQuery};
use crate::eval::{summarize_latencies, LatencyStatsMs};
use crate::manifest::sha256_file_hex;

#[derive(Clone, Copy, Debug)]
pub struct ActiveModelSpec {
    pub id: &'static str,
    pub family: Family,
    pub expected_scheduler: &'static str,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ModelParityCheck {
    pub sample_count: usize,
    pub max_abs_diff_single_vs_batch: f32,
    pub min_cosine_single_vs_batch: f64,
    pub passed: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ModelEmbeddingReport {
    pub model_id: String,
    pub family_label: String,
    pub model_identity: String,
    pub status: String,
    pub model_root: String,
    pub model_onnx_sha256: Option<String>,
    pub dims: usize,
    pub scheduler_contract: String,
    pub query_prefix: String,
    pub document_prefix: String,
    pub load_ms: f64,
    pub span_count: usize,
    pub span_embed_total_ms: f64,
    pub spans_per_sec: f64,
    pub query_embed_latency_ms: LatencyStatsMs,
    pub parity_single_vs_batch: ModelParityCheck,
    pub spans_phxe1_path: String,
    pub spans_phxe1_bytes: u64,
    pub queries_phxe1_path: String,
    pub queries_phxe1_bytes: u64,
    pub generation_hash_hex: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ModelBlockerRecord {
    pub model_id: String,
    pub family_label: String,
    pub expected_root: String,
    pub status: String,
    pub reason: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct GenerationManifest {
    pub schema: String,
    pub ort_dylib: String,
    pub source_corpus_blake3_hex: String,
    pub models: BTreeMap<String, ModelEmbeddingReport>,
    pub blockers: Vec<ModelBlockerRecord>,
}

pub struct LoadedModelVectors {
    pub report: ModelEmbeddingReport,
    pub span_authority: EmbeddingPageWriteAuthority,
    pub spans_page: VerifiedEmbeddingPagesV1,
    pub span_subject_ids: Vec<u64>,
    pub span_vectors_flat: Vec<f32>,
    pub query_vectors: BTreeMap<String, Vec<f32>>,
}

pub fn normalize_unit_vec(v: &[f32]) -> Vec<f32> {
    let norm_sq: f64 = v.iter().map(|&x| (x as f64) * (x as f64)).sum();
    if !norm_sq.is_finite() || norm_sq <= 1e-12 {
        let mut out = vec![0.0_f32; v.len().max(1)];
        out[0] = 1.0;
        return out;
    }
    let inv = norm_sq.sqrt().recip();
    v.iter().map(|&x| ((x as f64) * inv) as f32).collect()
}

fn hex_to_32(hex_str: &str, domain: &[u8]) -> [u8; 32] {
    let mut h = blake3::Hasher::new();
    h.update(domain);
    h.update(hex_str.as_bytes());
    *h.finalize().as_bytes()
}

fn hash_bytes_32(domain: &[u8], data: &[u8]) -> [u8; 32] {
    let mut h = blake3::Hasher::new();
    h.update(domain);
    h.update(data);
    *h.finalize().as_bytes()
}

fn resolve_model_root(repo_root: &Path, family: Family) -> PathBuf {
    let def = family.default_model_root();
    if def.is_dir() {
        return def;
    }
    match family {
        Family::Bge => repo_root.join(
            "program-infrastructure/kammi-ledger/vendor/runtime-v1/embedding-cache/models--Qdrant--bge-small-en-v1.5-onnx-Q/snapshots/aa8f8b060edb00e03bfdd08813a2949946c8ba55",
        ),
        _ => def,
    }
}

fn find_onnx_path(root: &Path, family: Family) -> Option<PathBuf> {
    let rel = match family {
        Family::Gemma300 => "onnx/model_q4.onnx",
        Family::JinaV5 => "onnx/model_q4f16.onnx",
        Family::Bge => "model_optimized.onnx",
        Family::Mdbr => "onnx/model.onnx",
    };
    let candidate = root.join(rel);
    if candidate.is_file() {
        Some(candidate)
    } else {
        None
    }
}

fn scheduler_name(s: Scheduler) -> &'static str {
    match s {
        Scheduler::PadFree => "PadFree",
        Scheduler::Padded => "Padded",
        Scheduler::Single => "Single",
    }
}

pub fn atomic_write_phxe1(
    final_path: &Path,
    authority: EmbeddingPageWriteAuthority,
    rows: &[EmbeddingRowV1],
    flat_vectors: &[f32],
) -> Result<u64> {
    if let Some(parent) = final_path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let tmp_path = final_path.with_extension(format!("phxe1.tmp.{}", std::process::id()));
    if tmp_path.exists() {
        std::fs::remove_file(&tmp_path)?;
    }
    write_embedding_pages_new(&tmp_path, authority, rows, flat_vectors)
        .with_context(|| format!("write temp phxe1 {}", tmp_path.display()))?;
    if final_path.exists() {
        std::fs::remove_file(final_path)?;
    }
    std::fs::rename(&tmp_path, final_path)
        .with_context(|| format!("rename {} -> {}", tmp_path.display(), final_path.display()))?;
    Ok(std::fs::metadata(final_path)?.len())
}

pub fn try_load_existing_workstream_b(
    exp_dir: &Path,
    corpus: &AuthorizedCorpus,
    corpus_blake3: [u8; 32],
    queries: &[DevQuery],
) -> Result<Option<(GenerationManifest, BTreeMap<String, LoadedModelVectors>)>> {
    let report_path = exp_dir.join("reports").join("workstream_b_generation.json");
    let phxe1_dir = exp_dir.join("indexes").join("phxe1");
    try_load_existing_workstream_b_from(&phxe1_dir, &report_path, corpus, corpus_blake3, queries)
}

pub fn try_load_existing_workstream_b_from(
    phxe1_dir: &Path,
    report_path: &Path,
    corpus: &AuthorizedCorpus,
    corpus_blake3: [u8; 32],
    queries: &[DevQuery],
) -> Result<Option<(GenerationManifest, BTreeMap<String, LoadedModelVectors>)>> {
    let gen_manifest_path = phxe1_dir.join("generation_manifest.json");
    let manifest_file = if report_path.is_file() {
        report_path.to_path_buf()
    } else if gen_manifest_path.is_file() {
        gen_manifest_path
    } else {
        return Ok(None);
    };
    let manifest: GenerationManifest = serde_json::from_slice(&std::fs::read(&manifest_file)?)?;
    let mut expected_corpus_hex = String::with_capacity(64);
    for b in corpus_blake3 {
        expected_corpus_hex.push_str(&format!("{b:02x}"));
    }
    if manifest.source_corpus_blake3_hex != expected_corpus_hex {
        return Ok(None);
    }
    let _ = ensure_ort_dylib();

    let mut sorted_spans: Vec<_> = corpus.spans.iter().collect();
    sorted_spans.sort_by_key(|s| s.numeric_id);

    let mut loaded_map = BTreeMap::new();
    for (id, rep) in &manifest.models {
        let sp_path = Path::new(&rep.spans_phxe1_path);
        let q_path = Path::new(&rep.queries_phxe1_path);
        if !sp_path.is_file() || !q_path.is_file() {
            return Ok(None);
        }
        let model_id_hash = hash_bytes_32(b"phoenix-hybrid-01.model-id", rep.model_identity.as_bytes());
        let model_asset_hash = rep
            .model_onnx_sha256
            .as_deref()
            .map(|s| hex_to_32(s, b"phoenix-hybrid-01.asset"))
            .unwrap_or_else(|| hash_bytes_32(b"phoenix-hybrid-01.asset-dir", rep.model_root.as_bytes()));
        let cfg_str = format!(
            "{}|{}|{}|{}|{}",
            rep.model_id, rep.dims, rep.scheduler_contract, rep.query_prefix, rep.document_prefix
        );
        let config_hash = hash_bytes_32(b"phoenix-hybrid-01.cfg", cfg_str.as_bytes());
        let mut gen_h = blake3::Hasher::new();
        gen_h.update(b"phoenix-hybrid-01.gen.v1");
        gen_h.update(&corpus_blake3);
        gen_h.update(&model_id_hash);
        gen_h.update(&model_asset_hash);
        gen_h.update(&config_hash);
        let generation_hash = *gen_h.finalize().as_bytes();

        let spans_page = VerifiedEmbeddingPagesV1::open_expected(
            sp_path,
            EmbeddingPageExpectation {
                generation_hash: Some(generation_hash),
                source_set_hash: Some(corpus_blake3),
                model_identity_hash: Some(model_id_hash),
                config_hash: Some(config_hash),
            },
        )?;
        let q_set_hash = hash_bytes_32(b"phoenix-hybrid-01.queries", format!("count={}", queries.len()).as_bytes());
        let q_page = VerifiedEmbeddingPagesV1::open_expected(
            q_path,
            EmbeddingPageExpectation {
                generation_hash: Some(generation_hash),
                source_set_hash: Some(q_set_hash),
                model_identity_hash: Some(model_id_hash),
                config_hash: Some(config_hash),
            },
        )?;

        let span_rows = spans_page.rows()?;
        if span_rows.len() != sorted_spans.len() {
            return Ok(None);
        }
        let span_subject_ids: Vec<u64> = span_rows.iter().map(|r| r.subject_id).collect();
        let span_vectors_flat = spans_page.vectors()?.to_vec();
        let q_flat = q_page.vectors()?;
        if q_flat.len() != queries.len() * rep.dims {
            return Ok(None);
        }
        let mut query_vectors = BTreeMap::new();
        for (qi, q) in queries.iter().enumerate() {
            query_vectors.insert(q.id.clone(), q_flat[qi * rep.dims..(qi + 1) * rep.dims].to_vec());
        }

        loaded_map.insert(
            id.clone(),
            LoadedModelVectors {
                report: rep.clone(),
                span_authority: EmbeddingPageWriteAuthority {
                    generation_hash,
                    source_set_hash: corpus_blake3,
                    model_identity_hash: model_id_hash,
                    model_asset_hash,
                    config_hash,
                    dimension: rep.dims as u32,
                },
                spans_page,
                span_subject_ids,
                span_vectors_flat,
                query_vectors,
            },
        );
    }

    Ok(Some((manifest, loaded_map)))
}

pub fn run_workstream_b(
    repo_root: &Path,
    exp_dir: &Path,
    corpus: &AuthorizedCorpus,
    corpus_blake3: [u8; 32],
    queries: &[DevQuery],
) -> Result<(GenerationManifest, BTreeMap<String, LoadedModelVectors>)> {
    let phxe1_dir = exp_dir.join("indexes").join("phxe1");
    let report_path = exp_dir.join("reports").join("workstream_b_generation.json");
    run_workstream_b_with_dirs(
        repo_root,
        &phxe1_dir,
        &report_path,
        corpus,
        corpus_blake3,
        queries,
        false,
    )
}

pub fn run_workstream_b_with_dirs(
    repo_root: &Path,
    phxe1_dir: &Path,
    report_path: &Path,
    corpus: &AuthorizedCorpus,
    corpus_blake3: [u8; 32],
    queries: &[DevQuery],
    force_embed: bool,
) -> Result<(GenerationManifest, BTreeMap<String, LoadedModelVectors>)> {
    let ort_dylib = ensure_ort_dylib()
        .context("ORT 1.30.0 pinned DLL not found via kammi_embed::ensure_ort_dylib")?;
    std::fs::create_dir_all(phxe1_dir)?;

    let mut blockers = Vec::new();
    let mdbr_root = resolve_model_root(repo_root, Family::Mdbr);
    if !mdbr_root.is_dir() {
        blockers.push(ModelBlockerRecord {
            model_id: "mdbr-leaf-mt".into(),
            family_label: Family::Mdbr.label().into(),
            expected_root: mdbr_root.display().to_string(),
            status: "blocked_missing_model_asset".into(),
            reason: "Model directory absent on host; cannot run offline ORT inference without local ONNX asset.".into(),
        });
    }

    let active_specs = [
        ActiveModelSpec {
            id: "gemma300_q4",
            family: Family::Gemma300,
            expected_scheduler: "PadFree",
        },
        ActiveModelSpec {
            id: "jina_v5_nano_q4f16",
            family: Family::JinaV5,
            expected_scheduler: "Padded",
        },
        ActiveModelSpec {
            id: "bge_small_q",
            family: Family::Bge,
            expected_scheduler: "Single",
        },
    ];

    let mut loaded_map = BTreeMap::new();
    let mut reports_map = BTreeMap::new();
    if !force_embed {
        if let Ok(Some((existing_manifest, existing_loaded))) =
            try_load_existing_workstream_b_from(phxe1_dir, report_path, corpus, corpus_blake3, queries)
        {
            for (k, v) in existing_loaded {
                loaded_map.insert(k, v);
            }
            for (k, v) in existing_manifest.models {
                reports_map.insert(k, v);
            }
            if loaded_map.len() == active_specs.len() {
                return Ok((
                    GenerationManifest {
                        schema: "PHOENIX_HYBRID_01_GENERATION_MANIFEST_V1".into(),
                        ort_dylib: ort_dylib.display().to_string(),
                        source_corpus_blake3_hex: existing_manifest.source_corpus_blake3_hex,
                        models: reports_map,
                        blockers,
                    },
                    loaded_map,
                ));
            }
        }
    }

    let mut sorted_spans: Vec<_> = corpus.spans.iter().collect();
    sorted_spans.sort_by_key(|s| s.numeric_id);
    let corpus_hex = {
        let mut s = String::with_capacity(64);
        for b in corpus_blake3 {
            s.push_str(&format!("{b:02x}"));
        }
        s
    };

    for spec in active_specs {
        if !force_embed && loaded_map.contains_key(spec.id) {
            println!("[Workstream B] reusing verified checkpoint for {}", spec.id);
            continue;
        }
        let root = resolve_model_root(repo_root, spec.family);
        if !root.is_dir() {
            blockers.push(ModelBlockerRecord {
                model_id: spec.id.into(),
                family_label: spec.family.label().into(),
                expected_root: root.display().to_string(),
                status: "blocked_missing_model_asset".into(),
                reason: "Model directory missing".into(),
            });
            continue;
        }

        let sched_actual = scheduler_name(spec.family.scheduler());
        if sched_actual != spec.expected_scheduler {
            bail!(
                "Scheduler mismatch for {}: expected {}, got {}",
                spec.id,
                spec.expected_scheduler,
                sched_actual
            );
        }

        println!("[Workstream B] loading model {} ({sched_actual}) for {} spans...", spec.id, sorted_spans.len());
        let t_load = Instant::now();
        let embedder = PhoenixEmbedder::load(spec.family, &root)
            .map_err(|e| anyhow::anyhow!("load {}: {e}", spec.id))?;
        let load_ms = t_load.elapsed().as_secs_f64() * 1000.0;

        let dim = embedder.dimension();
        let identity_str = embedder.model_identity().id.clone();
        let (q_prefix, d_prefix) = spec.family.prefixes();
        let onnx_path = find_onnx_path(&root, spec.family);
        let onnx_sha = onnx_path.as_deref().and_then(sha256_file_hex);

        // Single-vs-batch scheduling parity check on 3 spans
        let parity_inputs: Vec<Input<'_>> = sorted_spans
            .iter()
            .take(3)
            .map(|sp| Input::document(&sp.text))
            .collect();
        let batch_3: Vec<Vec<f32>> = embedder
            .embed(&parity_inputs)
            .map_err(|e| anyhow::anyhow!("parity batch {}: {e}", spec.id))?
            .iter()
            .map(<[f32]>::to_vec)
            .collect();
        let mut max_abs_diff = 0.0_f32;
        let mut min_cos = 1.0_f64;
        for (i, sp) in sorted_spans.iter().take(3).enumerate() {
            let single = embedder
                .embed_one(Input::document(&sp.text))
                .map_err(|e| anyhow::anyhow!("parity single {}: {e}", spec.id))?;
            let b_u = normalize_unit_vec(&batch_3[i]);
            let s_u = normalize_unit_vec(&single);
            let mut dot = 0.0_f64;
            for (x, y) in b_u.iter().zip(&s_u) {
                max_abs_diff = max_abs_diff.max((x - y).abs());
                dot += (*x as f64) * (*y as f64);
            }
            min_cos = min_cos.min(dot);
        }
        let parity = ModelParityCheck {
            sample_count: 3,
            max_abs_diff_single_vs_batch: max_abs_diff,
            min_cosine_single_vs_batch: min_cos,
            passed: min_cos > 0.9999 && max_abs_diff < 1e-3,
        };

        // Embed all spans in batches of 32 with periodic progress + checkpoint save per model
        let t_spans = Instant::now();
        let mut span_flat = Vec::with_capacity(sorted_spans.len() * dim);
        let mut span_rows = Vec::with_capacity(sorted_spans.len());
        let mut span_subject_ids = Vec::with_capacity(sorted_spans.len());
        let total_chunks = sorted_spans.len().div_ceil(32);
        for (chunk_idx, chunk) in sorted_spans.chunks(32).enumerate() {
            let batch_inputs: Vec<Input<'_>> =
                chunk.iter().map(|sp| Input::document(&sp.text)).collect();
            let emb = embedder
                .embed(&batch_inputs)
                .map_err(|e| anyhow::anyhow!("embed span chunk {}: {e}", spec.id))?;
            for (sp, vec_slice) in chunk.iter().zip(emb.iter()) {
                let unit = normalize_unit_vec(vec_slice);
                let vec_start = span_flat.len() as u64;
                span_flat.extend_from_slice(&unit);
                span_subject_ids.push(sp.numeric_id);

                let src_num = u64::from_le_bytes(
                    blake3::hash(sp.doc_id.as_bytes()).as_bytes()[..8]
                        .try_into()
                        .unwrap(),
                )
                .max(1);
                let c_hash = hex_to_32(&sp.content_sha256, b"phoenix-hybrid-01.content");
                span_rows.push(EmbeddingRowV1 {
                    subject_id: sp.numeric_id,
                    source_id: src_num,
                    content_hash: c_hash,
                    vector_start: vec_start,
                    source_start: sp.start_byte as u32,
                    source_end: sp.end_byte as u32,
                    ordinal: sp.numeric_id as u32,
                    dimension: dim as u32,
                    source_kind: if sp.category == "kammi_v3_graph" { 2 } else { 1 },
                    content_kind: 1,
                    flags: ROW_FLAG_NORMALIZED,
                    reserved: [0; 2],
                });
            }
            if (chunk_idx + 1) % 32 == 0 || chunk_idx + 1 == total_chunks {
                let done = span_subject_ids.len();
                let secs = t_spans.elapsed().as_secs_f64();
                println!(
                    "[Workstream B][{}] {}/{} spans ({:.1}s, {:.2} spans/s)",
                    spec.id,
                    done,
                    sorted_spans.len(),
                    secs,
                    done as f64 / secs.max(1e-6)
                );
            }
        }
        let span_embed_total_ms = t_spans.elapsed().as_secs_f64() * 1000.0;
        let spans_per_sec = sorted_spans.len() as f64 / (span_embed_total_ms / 1000.0).max(1e-6);

        // Embed all 20 dev queries individually (capturing cold first + warm distribution)
        let mut query_vecs_map = BTreeMap::new();
        let mut query_flat = Vec::with_capacity(queries.len() * dim);
        let mut query_rows = Vec::with_capacity(queries.len());
        let mut cold_q_ms = 0.0;
        let mut warm_q_ms = Vec::new();

        for (qi, q) in queries.iter().enumerate() {
            let tq = Instant::now();
            let raw = embedder
                .embed_one(Input::query(&q.text))
                .map_err(|e| anyhow::anyhow!("embed query {} {}: {e}", spec.id, q.id))?;
            let elapsed_ms = tq.elapsed().as_secs_f64() * 1000.0;
            if qi == 0 {
                cold_q_ms = elapsed_ms;
            } else {
                warm_q_ms.push(elapsed_ms);
            }
            let unit = normalize_unit_vec(&raw);
            let vec_start = query_flat.len() as u64;
            query_flat.extend_from_slice(&unit);
            query_vecs_map.insert(q.id.clone(), unit);

            let q_num = (qi as u64) + 1;
            let q_hash = *blake3::hash(q.text.as_bytes()).as_bytes();
            query_rows.push(EmbeddingRowV1 {
                subject_id: q_num,
                source_id: q_num,
                content_hash: q_hash,
                vector_start: vec_start,
                source_start: 0,
                source_end: q.text.len() as u32,
                ordinal: q_num as u32,
                dimension: dim as u32,
                source_kind: 3,
                content_kind: 2,
                flags: ROW_FLAG_NORMALIZED,
                reserved: [0; 2],
            });
        }
        let query_latency = summarize_latencies(cold_q_ms, &warm_q_ms);

        // Authority hashes bound cleanly
        let model_id_hash = hash_bytes_32(b"phoenix-hybrid-01.model-id", identity_str.as_bytes());
        let model_asset_hash = onnx_sha
            .as_deref()
            .map(|s| hex_to_32(s, b"phoenix-hybrid-01.asset"))
            .unwrap_or_else(|| hash_bytes_32(b"phoenix-hybrid-01.asset-dir", root.to_string_lossy().as_bytes()));
        let cfg_str = format!("{}|{}|{}|{}|{}", spec.id, dim, sched_actual, q_prefix, d_prefix);
        let config_hash = hash_bytes_32(b"phoenix-hybrid-01.cfg", cfg_str.as_bytes());
        let mut gen_h = blake3::Hasher::new();
        gen_h.update(b"phoenix-hybrid-01.gen.v1");
        gen_h.update(&corpus_blake3);
        gen_h.update(&model_id_hash);
        gen_h.update(&model_asset_hash);
        gen_h.update(&config_hash);
        let generation_hash = *gen_h.finalize().as_bytes();

        let span_auth = EmbeddingPageWriteAuthority {
            generation_hash,
            source_set_hash: corpus_blake3,
            model_identity_hash: model_id_hash,
            model_asset_hash,
            config_hash,
            dimension: dim as u32,
        };
        let q_set_hash = hash_bytes_32(b"phoenix-hybrid-01.queries", format!("count={}", queries.len()).as_bytes());
        let q_auth = EmbeddingPageWriteAuthority {
            generation_hash,
            source_set_hash: q_set_hash,
            model_identity_hash: model_id_hash,
            model_asset_hash,
            config_hash,
            dimension: dim as u32,
        };

        let spans_phxe1_path = phxe1_dir.join(format!("{}.spans.phxe1", spec.id));
        let queries_phxe1_path = phxe1_dir.join(format!("{}.queries.phxe1", spec.id));

        let spans_bytes = atomic_write_phxe1(&spans_phxe1_path, span_auth, &span_rows, &span_flat)?;
        let queries_bytes = atomic_write_phxe1(&queries_phxe1_path, q_auth, &query_rows, &query_flat)?;

        let spans_page = VerifiedEmbeddingPagesV1::open_expected(
            &spans_phxe1_path,
            EmbeddingPageExpectation {
                generation_hash: Some(generation_hash),
                source_set_hash: Some(corpus_blake3),
                model_identity_hash: Some(model_id_hash),
                config_hash: Some(config_hash),
            },
        )
        .with_context(|| format!("verify reopened spans phxe1 for {}", spec.id))?;
        let _q_verify = VerifiedEmbeddingPagesV1::open_expected(
            &queries_phxe1_path,
            EmbeddingPageExpectation {
                generation_hash: Some(generation_hash),
                source_set_hash: Some(q_set_hash),
                model_identity_hash: Some(model_id_hash),
                config_hash: Some(config_hash),
            },
        )?;

        let report = ModelEmbeddingReport {
            model_id: spec.id.into(),
            family_label: spec.family.label().into(),
            model_identity: identity_str,
            status: "completed_verified".into(),
            model_root: root.display().to_string(),
            model_onnx_sha256: onnx_sha,
            dims: dim,
            scheduler_contract: sched_actual.into(),
            query_prefix: q_prefix.into(),
            document_prefix: d_prefix.into(),
            load_ms,
            span_count: sorted_spans.len(),
            span_embed_total_ms,
            spans_per_sec,
            query_embed_latency_ms: query_latency,
            parity_single_vs_batch: parity,
            spans_phxe1_path: spans_phxe1_path.display().to_string(),
            spans_phxe1_bytes: spans_bytes,
            queries_phxe1_path: queries_phxe1_path.display().to_string(),
            queries_phxe1_bytes: queries_bytes,
            generation_hash_hex: {
                let mut s = String::with_capacity(64);
                for b in generation_hash {
                    s.push_str(&format!("{b:02x}"));
                }
                s
            },
        };

        reports_map.insert(spec.id.to_string(), report.clone());
        loaded_map.insert(
            spec.id.to_string(),
            LoadedModelVectors {
                report,
                span_authority: span_auth,
                spans_page,
                span_subject_ids,
                span_vectors_flat: span_flat,
                query_vectors: query_vecs_map,
            },
        );

        // Save incremental checkpoint immediately after each model completes
        let partial_manifest = GenerationManifest {
            schema: "PHOENIX_HYBRID_01_GENERATION_MANIFEST_V1".into(),
            ort_dylib: ort_dylib.display().to_string(),
            source_corpus_blake3_hex: corpus_hex.clone(),
            models: reports_map.clone(),
            blockers: blockers.clone(),
        };
        let gen_manifest_path = phxe1_dir.join("generation_manifest.json");
        std::fs::write(&gen_manifest_path, serde_json::to_string_pretty(&partial_manifest)?)?;
        if let Some(p) = report_path.parent() {
            std::fs::create_dir_all(p)?;
        }
        std::fs::write(report_path, serde_json::to_string_pretty(&partial_manifest)?)?;
    }

    let manifest = GenerationManifest {
        schema: "PHOENIX_HYBRID_01_GENERATION_MANIFEST_V1".into(),
        ort_dylib: ort_dylib.display().to_string(),
        source_corpus_blake3_hex: corpus_hex,
        models: reports_map,
        blockers,
    };

    // Canonical JCS hash & write generation_manifest.json atomically
    let json_val = serde_json::to_value(&manifest)?;
    let _canonical_jcs = kammi_jcs::canonical(&json_val)
        .map_err(|e| anyhow::anyhow!("kammi_jcs canonicalization failed: {e}"))?;
    let mut sha = Sha256::new();
    sha.update(&_canonical_jcs);
    let _manifest_jcs_sha256 = format!("sha256:{:x}", sha.finalize());

    let gen_manifest_path = phxe1_dir.join("generation_manifest.json");
    if let Some(p) = gen_manifest_path.parent() {
        std::fs::create_dir_all(p)?;
    }
    std::fs::write(&gen_manifest_path, serde_json::to_string_pretty(&manifest)?)?;

    Ok((manifest, loaded_map))
}
