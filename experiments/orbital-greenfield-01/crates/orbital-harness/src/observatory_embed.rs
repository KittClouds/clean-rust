use std::collections::BTreeMap;
use std::path::Path;
use std::time::Instant;

use anyhow::{Context, Result};
use kammi_core::{Embedder, Input};
use kammi_embed::{ensure_ort_dylib, Family, PhoenixEmbedder};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ObservatoryItem {
    pub item_id: String,
    pub split: String,
    pub campaign: String,
    pub template_id: String,
    pub entity_id: String,
    pub relation: String,
    pub role: String,
    pub group_id: String,
    pub text: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ObservatoryCorpus {
    pub schema: String,
    pub items: Vec<ObservatoryItem>,
    pub queries: Vec<ObservatoryItem>,
}

#[derive(Clone, Debug, Serialize)]
pub struct EmbeddedModelMetadata {
    pub model_id: String,
    pub family: String,
    pub model_identity: String,
    pub dims: usize,
    pub query_prefix: String,
    pub document_prefix: String,
    pub embed_total_ms: f64,
    pub items_bin_path: String,
    pub queries_bin_path: String,
    pub sha256_items_bin: String,
    pub sha256_queries_bin: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct ObservatoryEmbedReceipt {
    pub contract: String,
    pub item_count: usize,
    pub query_count: usize,
    pub models: BTreeMap<String, EmbeddedModelMetadata>,
}

fn normalize_unit(v: &[f32]) -> Vec<f32> {
    let n: f64 = v.iter().map(|&x| (x as f64) * (x as f64)).sum::<f64>().sqrt();
    if !n.is_finite() || n <= 1e-12 {
        let mut out = vec![0.0_f32; v.len().max(1)];
        out[0] = 1.0;
        return out;
    }
    let inv = n.recip();
    v.iter().map(|&x| ((x as f64) * inv) as f32).collect()
}

fn write_f32_bin(path: &Path, data: &[f32]) -> Result<String> {
    if let Some(p) = path.parent() {
        std::fs::create_dir_all(p)?;
    }
    let bytes: &[u8] = bytemuck::cast_slice(data);
    std::fs::write(path, bytes)?;
    let mut h = Sha256::new();
    h.update(bytes);
    Ok(format!("{:x}", h.finalize()))
}

pub fn run_embed_observatory(corpus_json: &Path, out_dir: &Path) -> Result<ObservatoryEmbedReceipt> {
    let corpus: ObservatoryCorpus = serde_json::from_slice(&std::fs::read(corpus_json)?)
        .with_context(|| format!("read observatory corpus {}", corpus_json.display()))?;
    let _ = ensure_ort_dylib();

    let specs = [
        ("gemma300_q4", Family::Gemma300),
        ("jina_v5_nano_q4f16", Family::JinaV5),
    ];

    let mut models = BTreeMap::new();
    for (id, family) in specs {
        let root = family.default_model_root();
        eprintln!("[embed-observatory] Loading {id} from {}...", root.display());
        let embedder = PhoenixEmbedder::load(family, &root)
            .map_err(|e| anyhow::anyhow!("load {id}: {e}"))?;
        let dim = embedder.dimension();
        let (qp, dp) = family.prefixes();
        let identity = embedder.model_identity().id.clone();

        let t0 = Instant::now();
        let mut items_flat = Vec::with_capacity(corpus.items.len() * dim);
        for chunk in corpus.items.chunks(16) {
            let inputs: Vec<Input<'_>> = chunk.iter().map(|it| Input::document(&it.text)).collect();
            let batch = embedder
                .embed(&inputs)
                .map_err(|e| anyhow::anyhow!("embed items {id}: {e}"))?;
            for row in batch.iter() {
                items_flat.extend_from_slice(&normalize_unit(row));
            }
        }

        let mut queries_flat = Vec::with_capacity(corpus.queries.len() * dim);
        for chunk in corpus.queries.chunks(16) {
            let inputs: Vec<Input<'_>> = chunk.iter().map(|it| Input::query(&it.text)).collect();
            let batch = embedder
                .embed(&inputs)
                .map_err(|e| anyhow::anyhow!("embed queries {id}: {e}"))?;
            for row in batch.iter() {
                queries_flat.extend_from_slice(&normalize_unit(row));
            }
        }
        let elapsed_ms = t0.elapsed().as_secs_f64() * 1000.0;

        let ibin = out_dir.join(format!("observatory_{id}.items.f32.bin"));
        let qbin = out_dir.join(format!("observatory_{id}.queries.f32.bin"));
        let isha = write_f32_bin(&ibin, &items_flat)?;
        let qsha = write_f32_bin(&qbin, &queries_flat)?;

        models.insert(
            id.into(),
            EmbeddedModelMetadata {
                model_id: id.into(),
                family: family.label().into(),
                model_identity: identity,
                dims: dim,
                query_prefix: qp.into(),
                document_prefix: dp.into(),
                embed_total_ms: elapsed_ms,
                items_bin_path: ibin.display().to_string(),
                queries_bin_path: qbin.display().to_string(),
                sha256_items_bin: isha,
                sha256_queries_bin: qsha,
            },
        );
    }

    Ok(ObservatoryEmbedReceipt {
        contract: "orbital.observatory-embeddings.v1".into(),
        item_count: corpus.items.len(),
        query_count: corpus.queries.len(),
        models,
    })
}
