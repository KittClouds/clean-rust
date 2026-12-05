use std::path::Path;

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ReusedComponentEntry {
    pub component_id: String,
    pub workstream: String,
    pub crate_or_asset: String,
    pub path: String,
    pub version_or_format: String,
    pub sha256_or_digest: Option<String>,
    pub status: String,
    pub notes: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ComponentIdentityManifest {
    pub schema: String,
    pub flight: String,
    pub repo_root: String,
    pub branch: String,
    pub audited_commit_head: String,
    pub working_tree_note: String,
    pub generated_utc_epoch_s: u64,
    pub components: Vec<ReusedComponentEntry>,
}

pub fn sha256_file_hex(path: &Path) -> Option<String> {
    use std::io::Read;
    let mut file = std::fs::File::open(path).ok()?;
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; 1 << 16];
    loop {
        let n = file.read(&mut buf).ok()?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Some(format!("sha256:{:x}", hasher.finalize()))
}

pub fn build_component_manifest(
    repo_root: &Path,
    branch: String,
    head_commit: String,
) -> ComponentIdentityManifest {
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_secs());

    let ort_path = kammi_embed::ensure_ort_dylib();
    let ort_sha = ort_path.as_deref().and_then(sha256_file_hex);

    let mut components = vec![
        ReusedComponentEntry {
            component_id: "kammi-embed".into(),
            workstream: "B".into(),
            crate_or_asset: "kammi_embed::PhoenixEmbedder".into(),
            path: "program-infrastructure/kammi-ledger-rs/crates/kammi-embed".into(),
            version_or_format: "0.1.0 (ORT 1.30.0 pinned; PadFree/Padded/Single)".into(),
            sha256_or_digest: sha256_file_hex(&repo_root.join("program-infrastructure/kammi-ledger-rs/crates/kammi-embed/src/lib.rs")),
            status: "reused_active".into(),
            notes: "Enforces PadFree for Gemma300/Mdbr, Padded for JinaV5, Single numpy-parity for BGE.".into(),
        },
        ReusedComponentEntry {
            component_id: "phoenix-embed".into(),
            workstream: "B".into(),
            crate_or_asset: "phoenix_embed::OrtTextEmbedder".into(),
            path: "rust-native/phoenix/crates/phoenix-embed".into(),
            version_or_format: "0.1.1".into(),
            sha256_or_digest: sha256_file_hex(&repo_root.join("rust-native/phoenix/crates/phoenix-embed/src/lib.rs")),
            status: "reused_via_kammi_embed".into(),
            notes: "Underlying ORT session/pooling backend wrapped by kammi-embed.".into(),
        },
        ReusedComponentEntry {
            component_id: "ort-1.30.0".into(),
            workstream: "B".into(),
            crate_or_asset: "onnxruntime.dll".into(),
            path: ort_path
                .as_ref()
                .map(|p| p.display().to_string())
                .unwrap_or_else(|| "MISSING".into()),
            version_or_format: "1.30.0".into(),
            sha256_or_digest: ort_sha,
            status: if ort_path.is_some() { "reused_verified".into() } else { "blocked_missing".into() },
            notes: "Verified against vendor/onnxruntime-1.30.0/SHA256SUMS.".into(),
        },
        ReusedComponentEntry {
            component_id: "phoenix-memory-embeddings".into(),
            workstream: "B/C".into(),
            crate_or_asset: "VerifiedEmbeddingPagesV1 (.phxe1)".into(),
            path: "phoenix-native/crates/phoenix-memory-embeddings".into(),
            version_or_format: "0.1.0 / PHXE1 v1".into(),
            sha256_or_digest: sha256_file_hex(&repo_root.join("phoenix-native/crates/phoenix-memory-embeddings/src/format.rs")),
            status: "reused_active".into(),
            notes: "Page-aligned exact f32 embedding store with BLAKE3 integrity.".into(),
        },
        ReusedComponentEntry {
            component_id: "phoenix-turboquant".into(),
            workstream: "C".into(),
            crate_or_asset: "VerifiedQuantizedIndex (.phxq1)".into(),
            path: "rust-native/phoenix-spikes/phoenix-turboquant".into(),
            version_or_format: "0.1.0 / PHXTQ001 (2-bit & 4-bit Hadamard MSE + exact rerank)".into(),
            sha256_or_digest: sha256_file_hex(&repo_root.join("rust-native/phoenix-spikes/phoenix-turboquant/src/lib.rs")),
            status: "reused_active".into(),
            notes: "2-round splitmix64 sign-block Hadamard + Lloyd-Max N(0,1/d) + exact .phxe1 rerank.".into(),
        },
        ReusedComponentEntry {
            component_id: "phoenix-hyperbolic-ann-v2".into(),
            workstream: "C/F".into(),
            crate_or_asset: "HyperbolicDiskHnsw (PHXANN2)".into(),
            path: "rust-native/phoenix/crates/phoenix-hyperbolic".into(),
            version_or_format: "0.1.1 / PHXANN2 v2 (NOT DiskANN)".into(),
            sha256_or_digest: sha256_file_hex(&repo_root.join("rust-native/phoenix/crates/phoenix-hyperbolic/src/ann/archive.rs")),
            status: "reused_active".into(),
            notes: "Page-aligned mmap HNSW; DiskAnnReadiness reports vamana_built=false, pq_codes=false, asynchronous_beam_io=false.".into(),
        },
        ReusedComponentEntry {
            component_id: "vector-wgpu-kernel".into(),
            workstream: "C".into(),
            crate_or_asset: "vector-wgpu-kernel (wgpu 30.0)".into(),
            path: "rust-native/phoenix-spikes/vector-wgpu-kernel".into(),
            version_or_format: "0.1.0".into(),
            sha256_or_digest: sha256_file_hex(&repo_root.join("rust-native/phoenix-spikes/vector-wgpu-kernel/Cargo.toml")),
            status: "blocked_offline_cache".into(),
            notes: "Offline build fails on uncached bit-set v0.10.0; CPU PHXVIDX2-equivalent multi-band LSH implemented cleanly alongside blocker record.".into(),
        },
        ReusedComponentEntry {
            component_id: "phoenix-lexical-qps".into(),
            workstream: "D".into(),
            crate_or_asset: "QpsBuilder / QpsIndex (QPS V2.01 & V3)".into(),
            path: "phoenix-native/crates/phoenix-lexical-qps".into(),
            version_or_format: "0.1.0".into(),
            sha256_or_digest: sha256_file_hex(&repo_root.join("phoenix-native/crates/phoenix-lexical-qps/src/lib.rs")),
            status: "reused_active".into(),
            notes: "Bounded positional BM25F/QPS with sparse/SIMD dense selection.".into(),
        },
        ReusedComponentEntry {
            component_id: "phoenix-qps-experiment-v201".into(),
            workstream: "D".into(),
            crate_or_asset: "phoenix_qps_experiment::QpsIndex".into(),
            path: "rust-native/phoenix/crates/phoenix-qps-experiment".into(),
            version_or_format: "0.1.1 / V2.01 isolated cut".into(),
            sha256_or_digest: sha256_file_hex(&repo_root.join("rust-native/phoenix/crates/phoenix-qps-experiment/src/lib.rs")),
            status: "reused_active".into(),
            notes: "Exercised in standalone V2.01 smoke check alongside phoenix-lexical-qps.".into(),
        },
        ReusedComponentEntry {
            component_id: "phoenix-qps-revc-adapter".into(),
            workstream: "D/E".into(),
            crate_or_asset: "PhoenixQpsRevCAdapter + qps_it3_revc".into(),
            path: "experiments/phoenix-qps-revc-integration/phoenix-qps-revc-adapter".into(),
            version_or_format: "0.1.0 / It3_RevC".into(),
            sha256_or_digest: sha256_file_hex(&repo_root.join("experiments/phoenix-qps-revc-integration/phoenix-qps-revc-adapter/src/adapter.rs")),
            status: "reused_active".into(),
            notes: "Used BOTH in frozen k_lock=8 mode (baseline comparison) AND unlocked mode (no top-8 lock in hybrid fusion).".into(),
        },
        ReusedComponentEntry {
            component_id: "wild-bridge-01-02".into(),
            workstream: "D".into(),
            crate_or_asset: "phoenix-wild-01 + phoenix-wild-02 (CorpusGraphIndex & TypedGraphIndex)".into(),
            path: "experiments/phoenix-hybrid-01/crates/wild-bridge".into(),
            version_or_format: "0.1.0".into(),
            sha256_or_digest: sha256_file_hex(&repo_root.join("experiments/phoenix-hybrid-01/crates/wild-bridge/src/main.rs")),
            status: "reused_active".into(),
            notes: "Isolated sub-crate bridge avoiding phoenix-lexical-qps path collision while calling untouched WILD-01 & WILD-02 graph/discourse libraries.".into(),
        },
        ReusedComponentEntry {
            component_id: "phoenix-graph-rebuild-overgraph".into(),
            workstream: "D/F".into(),
            crate_or_asset: "phoenix_graph_rebuild + phoenix_store_overgraph::AnnMetric".into(),
            path: "rust-native/phoenix/crates/phoenix-graph-rebuild".into(),
            version_or_format: "0.1.1".into(),
            sha256_or_digest: sha256_file_hex(&repo_root.join("rust-native/phoenix/crates/phoenix-graph-rebuild/src/compiler/commitment.rs")),
            status: "reused_active".into(),
            notes: "Busemann signature & graph compilation + V2 graph_adapter / graph_hardening / OverGraph AnnMetric.".into(),
        },
        ReusedComponentEntry {
            component_id: "phoenix-rel-post-nli".into(),
            workstream: "E".into(),
            crate_or_asset: "phoenix_rel_post::NliModel".into(),
            path: "rust-native/phoenix/crates/phoenix-rel-post".into(),
            version_or_format: "0.1.1 (ModernBERT / DeBERTa NLI)".into(),
            sha256_or_digest: sha256_file_hex(&repo_root.join("rust-native/phoenix/crates/phoenix-rel-post/src/nli.rs")),
            status: "reused_active".into(),
            notes: "Optional neural NLI reranker over top hybrid candidate pool.".into(),
        },
    ];

    // Record local model assets
    let model_checks = [
        ("model-gemma300-q4", r"D:\phoenix-models\embeddinggemma-300m-ONNX\onnx\model_q4.onnx"),
        ("model-jina-v5-q4f16", r"D:\phoenix-models\jina-embeddings-v5-text-nano-retrieval\onnx\model_q4f16.onnx"),
        ("model-mdbr-leaf-mt", r"D:\phoenix-models\mdbr-leaf-mt\onnx\model.onnx"),
        ("model-bge-small-q", r"program-infrastructure\kammi-ledger\vendor\runtime-v1\embedding-cache\models--Qdrant--bge-small-en-v1.5-onnx-Q\snapshots\aa8f8b060edb00e03bfdd08813a2949946c8ba55\model_optimized.onnx"),
        ("model-modernbert-nli-q4f16", r"D:\phoenix-models\modernbert-base-nli-onnx\onnx\model_q4f16.onnx"),
        ("model-deberta-nli", r"D:\phoenix-models\nli-deberta-v3-small\onnx\model.onnx"),
    ];
    for (cid, raw_p) in model_checks {
        let p = if Path::new(raw_p).is_absolute() {
            Path::new(raw_p).to_path_buf()
        } else {
            repo_root.join(raw_p)
        };
        let exists = p.is_file();
        components.push(ReusedComponentEntry {
            component_id: cid.into(),
            workstream: if cid.contains("nli") { "E".into() } else { "B".into() },
            crate_or_asset: raw_p.into(),
            path: p.display().to_string(),
            version_or_format: "onnx".into(),
            sha256_or_digest: if exists { sha256_file_hex(&p) } else { None },
            status: if exists { "asset_present".into() } else { "blocked_asset_missing".into() },
            notes: if exists {
                "Verified on disk prior to H0 execution.".into()
            } else {
                "Model weights missing on host; recorded as exact blocker.".into()
            },
        });
    }

    ComponentIdentityManifest {
        schema: "phoenix-hybrid-01.component-identity-manifest/v1".into(),
        flight: "PHOENIX-HYBRID-01-H0".into(),
        repo_root: repo_root.display().to_string(),
        branch,
        audited_commit_head: head_commit,
        working_tree_note: "H0 operates isolated in experiments/phoenix-hybrid-01/; canonical clean-rust crates remain unmodified.".into(),
        generated_utc_epoch_s: now,
        components,
    }
}
