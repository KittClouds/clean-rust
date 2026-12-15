use std::collections::HashMap;
use std::fs;
use std::path::Path;
use std::time::Instant;

use anyhow::{bail, Context, Result};
use kammi_core::{Embedder, Input};
pub use kammi_embed::PhoenixEmbedder;
use kammi_embed::{ensure_ort_dylib, Family, Scheduler};
use phoenix_memory_embeddings::{
    write_embedding_pages_new, EmbeddingPageExpectation, EmbeddingPageWriteAuthority,
    EmbeddingRowV1, VerifiedEmbeddingPagesV1, ROW_FLAG_NORMALIZED,
};
use serde::{Deserialize, Serialize};
use serde_json::Value;

use crate::corpus::{sha256_hex, AuthorizedCorpusSnapshot, SnapshotSpan, AST_CHUNKER_VERSION};

pub const POOLING_CONTRACT: &str = "mean_l2_unit_f64";
pub const NORMALIZATION_CONTRACT: &str = "l2_unit_f64";
pub const EMBED_REUSE_DOMAIN: &[u8] = b"kammi-hybrid-runtime.embed-reuse.v1";

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct EmbeddingContract {
    pub model_id: String,
    pub family_label: String,
    pub model_identity: String,
    pub model_onnx_sha256: String,
    pub tokenizer_sha256: String,
    pub scheduler_contract: String,
    pub query_prefix: String,
    pub doc_prefix: String,
    pub pooling_contract: String,
    pub normalization_contract: String,
    pub chunker_contract: String,
    pub ort_version: String,
    pub dims: usize,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct EmbedLifecycleStats {
    pub total_spans: usize,
    pub reused_spans: usize,
    pub newly_embedded_spans: usize,
    pub reuse_ratio: f64,
    pub model_load_ms: f64,
    pub embed_new_ms: f64,
    pub total_stage_ms: f64,
    pub live_spot_parity_samples: usize,
    pub live_spot_parity_min_cosine: f64,
    pub live_batch_single_min_cosine: f64,
    pub parity_passed: bool,
    pub bootstrap_sources_used: Vec<String>,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
pub struct ReusePool {
    pub vectors_by_reuse_key: HashMap<String, Vec<f32>>,
    pub sources_used: Vec<String>,
}

impl ReusePool {
    pub fn insert_from_verified_generation(
        &mut self,
        gen_dir: &Path,
        expected_contract: &EmbeddingContract,
        spans_phxe1_rel: &str,
        expected_authority: Option<EmbeddingPageWriteAuthority>,
    ) -> Result<usize> {
        let manifest_path = gen_dir.join("manifest.json");
        let reuse_path = gen_dir.join("embed_reuse_index.json");
        if !manifest_path.is_file() || !reuse_path.is_file() {
            return Ok(0);
        }
        let manifest_val: Value = serde_json::from_slice(&fs::read(&manifest_path)?)?;
        let gen_contract: EmbeddingContract =
            serde_json::from_value(manifest_val["embedding_contract"].clone())?;
        if &gen_contract != expected_contract {
            return Ok(0);
        }
        let reuse_keys: Vec<String> = serde_json::from_slice(&fs::read(&reuse_path)?)?;
        let phxe1_path = gen_dir.join(spans_phxe1_rel);
        let expect = match expected_authority {
            Some(a) => EmbeddingPageExpectation {
                generation_hash: Some(a.generation_hash),
                source_set_hash: Some(a.source_set_hash),
                model_identity_hash: Some(a.model_identity_hash),
                config_hash: Some(a.config_hash),
            },
            None => EmbeddingPageExpectation::default(),
        };
        let pages = VerifiedEmbeddingPagesV1::open_expected(&phxe1_path, expect)?;
        let vecs = pages.vectors()?;
        let rows = pages.rows()?;
        if rows.len() != reuse_keys.len() {
            return Ok(0);
        }
        let dim = expected_contract.dims;
        let mut loaded = 0usize;
        for (i, rk) in reuse_keys.into_iter().enumerate() {
            let v = &vecs[i * dim..(i + 1) * dim];
            if v.len() == dim {
                self.vectors_by_reuse_key.entry(rk).or_insert_with(|| v.to_vec());
                loaded += 1;
            }
        }
        if loaded > 0 {
            self.sources_used.push(gen_dir.display().to_string());
        }
        Ok(loaded)
    }

    /// Bootstrap reusable vectors from a verified H0-SCALE `.phxe1` slab ONLY when the exact
    /// model identity, model_onnx_sha256, scheduler, prefixes, dims, AND span input bytes match.
    pub fn insert_from_h0_scale_bootstrap(
        &mut self,
        h0_scale_corpus_json: &Path,
        h0_scale_workstream_b_json: &Path,
        h0_scale_gemma_phxe1: &Path,
        expected_contract: &EmbeddingContract,
    ) -> Result<usize> {
        if !h0_scale_corpus_json.is_file()
            || !h0_scale_workstream_b_json.is_file()
            || !h0_scale_gemma_phxe1.is_file()
        {
            return Ok(0);
        }
        let wb: Value = serde_json::from_slice(&fs::read(h0_scale_workstream_b_json)?)?;
        let gm = &wb["models"]["gemma300_q4"];
        let ok_identity = gm["model_identity"].as_str() == Some(expected_contract.model_identity.as_str())
            && gm["model_onnx_sha256"].as_str() == Some(expected_contract.model_onnx_sha256.as_str())
            && gm["scheduler_contract"].as_str() == Some(expected_contract.scheduler_contract.as_str())
            && gm["query_prefix"].as_str() == Some(expected_contract.query_prefix.as_str())
            && gm["document_prefix"].as_str() == Some(expected_contract.doc_prefix.as_str())
            && gm["dims"].as_u64() == Some(expected_contract.dims as u64);
        if !ok_identity {
            return Ok(0);
        }

        let corpus_val: Value = serde_json::from_slice(&fs::read(h0_scale_corpus_json)?)?;
        let spans = corpus_val["spans"]
            .as_array()
            .context("h0_scale_corpus missing spans array")?;
        let pages = VerifiedEmbeddingPagesV1::open_expected(
            h0_scale_gemma_phxe1,
            EmbeddingPageExpectation::default(),
        )?;
        let rows = pages.rows()?;
        let vecs = pages.vectors()?;
        let dim = expected_contract.dims;

        let mut text_by_num: HashMap<u64, &str> = HashMap::with_capacity(spans.len());
        for sp in spans {
            if let (Some(nid), Some(txt)) = (sp["numeric_id"].as_u64(), sp["text"].as_str()) {
                text_by_num.insert(nid, txt);
            }
        }
        let mut loaded = 0usize;
        for (idx, row) in rows.iter().enumerate() {
            if let Some(&txt) = text_by_num.get(&row.subject_id) {
                let rk = compute_embed_reuse_key(expected_contract, txt);
                let v = &vecs[idx * dim..(idx + 1) * dim];
                self.vectors_by_reuse_key.entry(rk).or_insert_with(|| v.to_vec());
                loaded += 1;
            }
        }
        if loaded > 0 {
            self.sources_used
                .push(h0_scale_gemma_phxe1.display().to_string());
        }
        Ok(loaded)
    }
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

pub fn cosine_f64(a: &[f32], b: &[f32]) -> f64 {
    a.iter().zip(b).map(|(&x, &y)| (x as f64) * (y as f64)).sum()
}

fn sha256_file_prefixed(path: &Path) -> Result<String> {
    let bytes = fs::read(path).with_context(|| format!("hash file {}", path.display()))?;
    Ok(format!("sha256:{}", sha256_hex(&bytes)))
}

pub fn inspect_gemma_contract(model_root: &Path) -> Result<(EmbeddingContract, PhoenixEmbedder, f64)> {
    let ort_dylib = ensure_ort_dylib()
        .context("ORT runtime DLL not resolved by kammi_embed::ensure_ort_dylib")?;
    let ort_version = ort_dylib
        .parent()
        .and_then(|p| p.file_name())
        .and_then(|s| s.to_str())
        .unwrap_or("onnxruntime-1.30.0")
        .to_string();

    let t0 = Instant::now();
    let embedder = PhoenixEmbedder::load(Family::Gemma300, model_root)
        .map_err(|e| anyhow::anyhow!("load EmbeddingGemma 300M at {}: {e}", model_root.display()))?;
    let load_ms = t0.elapsed().as_secs_f64() * 1000.0;

    let sched = match Family::Gemma300.scheduler() {
        Scheduler::PadFree => "PadFree",
        Scheduler::Padded => "Padded",
        Scheduler::Single => "Single",
    };
    let (q_pref, d_pref) = Family::Gemma300.prefixes();
    let onnx_sha = sha256_file_prefixed(&model_root.join("onnx/model_q4.onnx"))?;
    let tok_sha = sha256_file_prefixed(&model_root.join("tokenizer.json"))?;

    let contract = EmbeddingContract {
        model_id: "gemma300_q4".into(),
        family_label: Family::Gemma300.label().into(),
        model_identity: embedder.model_identity().id.clone(),
        model_onnx_sha256: onnx_sha,
        tokenizer_sha256: tok_sha,
        scheduler_contract: sched.into(),
        query_prefix: q_pref.into(),
        doc_prefix: d_pref.into(),
        pooling_contract: POOLING_CONTRACT.into(),
        normalization_contract: NORMALIZATION_CONTRACT.into(),
        chunker_contract: AST_CHUNKER_VERSION.into(),
        ort_version,
        dims: embedder.dimension(),
    };
    Ok((contract, embedder, load_ms))
}

pub fn compute_embed_reuse_key(contract: &EmbeddingContract, span_text: &str) -> String {
    let mut h = blake3::Hasher::new();
    h.update(EMBED_REUSE_DOMAIN);
    for field in [
        contract.model_id.as_str(),
        contract.model_identity.as_str(),
        contract.model_onnx_sha256.as_str(),
        contract.tokenizer_sha256.as_str(),
        contract.scheduler_contract.as_str(),
        contract.query_prefix.as_str(),
        contract.doc_prefix.as_str(),
        contract.pooling_contract.as_str(),
        contract.normalization_contract.as_str(),
        contract.chunker_contract.as_str(),
        contract.ort_version.as_str(),
    ] {
        h.update(&(field.len() as u64).to_le_bytes());
        h.update(field.as_bytes());
    }
    h.update(&(contract.dims as u64).to_le_bytes());
    h.update(&(span_text.len() as u64).to_le_bytes());
    h.update(span_text.as_bytes());
    let mut out = String::with_capacity(64);
    for b in h.finalize().as_bytes() {
        use std::fmt::Write;
        let _ = write!(&mut out, "{b:02x}");
    }
    out
}

pub fn compute_generation_authority(
    snapshot_blake3: [u8; 32],
    contract: &EmbeddingContract,
) -> EmbeddingPageWriteAuthority {
    let mut m_h = blake3::Hasher::new();
    m_h.update(b"kammi-hybrid-runtime.model-id.v1");
    m_h.update(contract.model_identity.as_bytes());
    let model_identity_hash = *m_h.finalize().as_bytes();

    let mut a_h = blake3::Hasher::new();
    a_h.update(b"kammi-hybrid-runtime.asset.v1");
    a_h.update(contract.model_onnx_sha256.as_bytes());
    a_h.update(contract.tokenizer_sha256.as_bytes());
    let model_asset_hash = *a_h.finalize().as_bytes();

    let cfg_str = format!(
        "{}|{}|{}|{}|{}|{}|{}|{}|{}",
        contract.model_id,
        contract.dims,
        contract.scheduler_contract,
        contract.query_prefix,
        contract.doc_prefix,
        contract.pooling_contract,
        contract.normalization_contract,
        contract.chunker_contract,
        contract.ort_version
    );
    let mut c_h = blake3::Hasher::new();
    c_h.update(b"kammi-hybrid-runtime.cfg.v1");
    c_h.update(cfg_str.as_bytes());
    let config_hash = *c_h.finalize().as_bytes();

    let mut g_h = blake3::Hasher::new();
    g_h.update(b"kammi-hybrid-runtime.gen.v1");
    g_h.update(&snapshot_blake3);
    g_h.update(&model_identity_hash);
    g_h.update(&model_asset_hash);
    g_h.update(&config_hash);
    let generation_hash = *g_h.finalize().as_bytes();

    EmbeddingPageWriteAuthority {
        generation_hash,
        source_set_hash: snapshot_blake3,
        model_identity_hash,
        model_asset_hash,
        config_hash,
        dimension: contract.dims as u32,
    }
}

pub fn materialize_phxe1_incremental(
    snapshot: &AuthorizedCorpusSnapshot,
    snapshot_blake3: [u8; 32],
    contract: &EmbeddingContract,
    embedder: Option<&PhoenixEmbedder>,
    model_load_ms: f64,
    reuse_pool: &ReusePool,
    phxe1_out_path: &Path,
) -> Result<(
    VerifiedEmbeddingPagesV1,
    EmbeddingPageWriteAuthority,
    EmbedLifecycleStats,
    Vec<String>,
)> {
    let t_stage = Instant::now();
    let mut sorted_spans: Vec<&SnapshotSpan> = snapshot.spans.iter().collect();
    sorted_spans.sort_by_key(|s| s.numeric_id);

    let dim = contract.dims;
    let mut reuse_keys = Vec::with_capacity(sorted_spans.len());
    let mut miss_indices = Vec::new();
    let mut span_vectors: Vec<Vec<f32>> = vec![Vec::new(); sorted_spans.len()];

    for (idx, sp) in sorted_spans.iter().enumerate() {
        let rk = compute_embed_reuse_key(contract, &sp.text);
        if let Some(cached) = reuse_pool.vectors_by_reuse_key.get(&rk) {
            if cached.len() == dim {
                span_vectors[idx] = normalize_unit_vec(cached);
            } else {
                miss_indices.push(idx);
            }
        } else {
            miss_indices.push(idx);
        }
        reuse_keys.push(rk);
    }

    let reused_spans = sorted_spans.len() - miss_indices.len();
    let newly_embedded_spans = miss_indices.len();

    let t_embed = Instant::now();
    if !miss_indices.is_empty() {
        let emb = embedder.context("Embedding miss encountered cleanly, but no live PhoenixEmbedder provided")?;
        let total_miss = miss_indices.len();
        for (c_idx, chunk_idxs) in miss_indices.chunks(32).enumerate() {
            let inputs: Vec<Input<'_>> = chunk_idxs
                .iter()
                .map(|&i| Input::document(&sorted_spans[i].text))
                .collect();
            let out_batch = emb
                .embed(&inputs)
                .map_err(|e| anyhow::anyhow!("incremental embed chunk {c_idx}: {e}"))?;
            for (&orig_idx, raw_vec) in chunk_idxs.iter().zip(out_batch.iter()) {
                span_vectors[orig_idx] = normalize_unit_vec(raw_vec);
            }
            if ((c_idx + 1) * 32) % 256 == 0 || (c_idx + 1) * 32 >= total_miss {
                let done = ((c_idx + 1) * 32).min(total_miss);
                println!(
                    "[B1 Embed] embedded {done}/{total_miss} changed/new spans (reused={reused_spans})"
                );
            }
        }
    }
    let embed_new_ms = t_embed.elapsed().as_secs_f64() * 1000.0;

    // Live spot-parity check against reused vectors + single-vs-batch check if embedder present
    let mut spot_min_cos = 1.0_f64;
    let mut spot_samples = 0usize;
    let mut batch_single_min_cos = 1.0_f64;
    if let Some(emb) = embedder {
        let check_idxs: Vec<usize> = (0..sorted_spans.len())
            .filter(|i| !miss_indices.contains(i))
            .take(3)
            .collect();
        for i in check_idxs {
            let live = normalize_unit_vec(
                &emb.embed_one(Input::document(&sorted_spans[i].text))
                    .map_err(|e| anyhow::anyhow!("spot parity embed_one: {e}"))?,
            );
            let cos = cosine_f64(&live, &span_vectors[i]);
            spot_min_cos = spot_min_cos.min(cos);
            spot_samples += 1;
        }
        if sorted_spans.len() >= 3 {
            let b_in: Vec<Input<'_>> = sorted_spans[..3]
                .iter()
                .map(|s| Input::document(&s.text))
                .collect();
            let b_out = emb
                .embed(&b_in)
                .map_err(|e| anyhow::anyhow!("batch parity: {e}"))?;
            let b_vecs: Vec<Vec<f32>> = b_out.iter().map(<[f32]>::to_vec).collect();
            for (i, sp) in sorted_spans[..3].iter().enumerate() {
                let s_out = normalize_unit_vec(
                    &emb.embed_one(Input::document(&sp.text))
                        .map_err(|e| anyhow::anyhow!("single parity: {e}"))?,
                );
                let b_u = normalize_unit_vec(&b_vecs[i]);
                batch_single_min_cos = batch_single_min_cos.min(cosine_f64(&s_out, &b_u));
            }
        }
        if spot_min_cos < 0.99999 || batch_single_min_cos < 0.9999 {
            bail!(
                "Live parity check failed: spot_min_cos={spot_min_cos:.8}, batch_single_min_cos={batch_single_min_cos:.8}"
            );
        }
    }

    let mut flat = Vec::with_capacity(sorted_spans.len() * dim);
    let mut rows = Vec::with_capacity(sorted_spans.len());
    for (i, sp) in sorted_spans.iter().enumerate() {
        let vec_start = flat.len() as u64;
        flat.extend_from_slice(&span_vectors[i]);
        let src_num = u64::from_le_bytes(
            blake3::hash(sp.doc_id.as_bytes()).as_bytes()[..8]
                .try_into()
                .unwrap(),
        )
        .max(1);
        let mut ch = blake3::Hasher::new();
        ch.update(b"kammi-hybrid-runtime.content");
        ch.update(sp.content_sha256.as_bytes());
        let c_hash = *ch.finalize().as_bytes();
        rows.push(EmbeddingRowV1 {
            subject_id: sp.numeric_id,
            source_id: src_num,
            content_hash: c_hash,
            vector_start: vec_start,
            source_start: sp.start_byte as u32,
            source_end: sp.end_byte as u32,
            ordinal: sp.numeric_id as u32,
            dimension: dim as u32,
            source_kind: 1,
            content_kind: 1,
            flags: ROW_FLAG_NORMALIZED,
            reserved: [0; 2],
        });
    }

    let authority = compute_generation_authority(snapshot_blake3, contract);
    if let Some(parent) = phxe1_out_path.parent() {
        fs::create_dir_all(parent)?;
    }
    let tmp = phxe1_out_path.with_extension(format!("phxe1.tmp.{}", std::process::id()));
    if tmp.exists() {
        fs::remove_file(&tmp)?;
    }
    write_embedding_pages_new(&tmp, authority, &rows, &flat)?;
    if phxe1_out_path.exists() {
        fs::remove_file(phxe1_out_path)?;
    }
    fs::rename(&tmp, phxe1_out_path)?;

    let verified = VerifiedEmbeddingPagesV1::open_expected(
        phxe1_out_path,
        EmbeddingPageExpectation {
            generation_hash: Some(authority.generation_hash),
            source_set_hash: Some(authority.source_set_hash),
            model_identity_hash: Some(authority.model_identity_hash),
            config_hash: Some(authority.config_hash),
        },
    )
    .context("reopen and verify new spans.phxe1")?;

    let stats = EmbedLifecycleStats {
        total_spans: sorted_spans.len(),
        reused_spans,
        newly_embedded_spans,
        reuse_ratio: if sorted_spans.is_empty() {
            1.0
        } else {
            reused_spans as f64 / sorted_spans.len() as f64
        },
        model_load_ms,
        embed_new_ms,
        total_stage_ms: t_stage.elapsed().as_secs_f64() * 1000.0,
        live_spot_parity_samples: spot_samples,
        live_spot_parity_min_cosine: spot_min_cos,
        live_batch_single_min_cosine: batch_single_min_cos,
        parity_passed: spot_min_cos >= 0.99999 && batch_single_min_cos >= 0.9999,
        bootstrap_sources_used: reuse_pool.sources_used.clone(),
    };
    Ok((verified, authority, stats, reuse_keys))
}

pub fn build_reuse_pool_for_synthetic_test(
    contract: &EmbeddingContract,
    pairs: &[(&str, Vec<f32>)],
) -> ReusePool {
    let mut pool = ReusePool::default();
    for (txt, vec) in pairs {
        pool.vectors_by_reuse_key
            .insert(compute_embed_reuse_key(contract, txt), normalize_unit_vec(vec));
    }
    pool.sources_used.push("synthetic_test_pool".into());
    pool
}

pub fn blake3_file_hex(path: &Path) -> Result<(u64, String)> {
    let bytes = fs::read(path).with_context(|| format!("read {} for blake3", path.display()))?;
    let mut out = String::with_capacity(64);
    for b in blake3::hash(&bytes).as_bytes() {
        use std::fmt::Write;
        let _ = write!(&mut out, "{b:02x}");
    }
    Ok((bytes.len() as u64, out))
}
