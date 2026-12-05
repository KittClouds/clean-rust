//! Pinned CPU reference identity (inherited unchanged from the qualified
//! Forge CPU path, frozen B08).

use crate::util::{hash_file, hex};
use anyhow::{ensure, Context, Result};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::{fs, path::Path};

pub const SOURCE_BASENAME: &str = "THE COMPLETE Enoch.txt";
pub const SOURCE_BYTES: usize = 329_220;
pub const SOURCE_SHA256: &str = "1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df";
pub const B08_RECEIPT_SHA256: &str =
    "7d0b5aa33290cb84db7753ed176af6172dbd64685eea65e6984f4d33126ee645";
pub const B08_NER_FINGERPRINT: &str =
    "e243fc22d87dcc5bd3be9b13e6556b5d938db4dd29bd9329379a267b1be91e1e";
pub const MODEL_MANIFEST_SHA256: &str =
    "dc7cc1e05603f8a5066f000c14245ec0759abf640c3887e54ed4473098b3cb4c";
pub const MODEL_ASSET_COUNT: usize = 75;
pub const MODEL_ASSET_BYTES: u64 = 1_124_912_579;
pub const ORT_SHA256: &str = "5e58353170677b13f05d867f93648c8783b11ac9146f330651d281701180c186";
pub const ORT_VERSION: &str = "1.30.0";
pub const MODEL_REVISION: &str = "fastino/gliner2.5-base-v1@72ac19b486cd4557424c8d61114e7530c243e9b0";
pub const GLINER25_RS_REVISION: &str = "a639bad1ee744a7884deea2bd01512fddd886b8d";

pub const LABELS: [&str; 7] = [
    "person",
    "place",
    "people group",
    "deity",
    "angel",
    "religious text",
    "event",
];
pub const CHUNK_WORDS: usize = 384;
pub const OVERLAP_WORDS: usize = 64;
pub const THRESHOLD: f32 = 0.5;

#[derive(Clone, Debug, Serialize)]
pub struct RuntimePins {
    pub model_manifest_sha256: String,
    pub model_asset_count: usize,
    pub model_asset_bytes: u64,
    pub onnxruntime_sha256: String,
    pub onnxruntime_version: &'static str,
    pub b08_receipt_sha256: String,
    /// Hash of the extractor source files that define segmentation,
    /// tokenisation-aligned word ranges, window merge and decoding.
    pub extractor_source_sha256: String,
}

pub fn verify_runtime(model_root: &Path, ort_path: &Path, b08_path: &Path) -> Result<RuntimePins> {
    ensure!(model_root.is_dir(), "pinned GLiNER model directory missing");
    ensure!(ort_path.is_file(), "pinned CPU ONNX Runtime missing");
    ensure!(
        std::env::var_os("ORT_DYLIB_PATH").map(std::path::PathBuf::from).as_deref()
            == Some(ort_path),
        "ORT_DYLIB_PATH must equal the pinned CPU runtime DLL"
    );
    let ort = hash_file(ort_path)?;
    ensure!(ort == ORT_SHA256, "pinned CPU runtime identity changed");
    let assets = hash_model_assets(model_root)?;
    let (bytes, manifest) = model_manifest(&assets);
    ensure!(
        assets.len() == MODEL_ASSET_COUNT && bytes == MODEL_ASSET_BYTES && manifest == MODEL_MANIFEST_SHA256,
        "pinned GLiNER asset manifest changed"
    );
    let b08 = hash_file(b08_path)?;
    ensure!(b08 == B08_RECEIPT_SHA256, "frozen B08 receipt identity changed");
    let b08_value: serde_json::Value = serde_json::from_slice(&fs::read(b08_path)?)?;
    ensure!(
        b08_value["protocol"]["warmup"]["ner_fingerprint_blake3"] == B08_NER_FINGERPRINT,
        "B08 NER reference changed"
    );
    Ok(RuntimePins {
        model_manifest_sha256: manifest,
        model_asset_count: assets.len(),
        model_asset_bytes: bytes,
        onnxruntime_sha256: ort,
        onnxruntime_version: ORT_VERSION,
        b08_receipt_sha256: b08,
        extractor_source_sha256: extractor_source_sha256()?,
    })
}

/// Runtime identity without the frozen-baseline check (producer use).
pub fn verify_model_runtime(model_root: &Path, ort_path: &Path) -> Result<RuntimePins> {
    ensure!(model_root.is_dir(), "pinned GLiNER model directory missing");
    ensure!(ort_path.is_file(), "pinned CPU ONNX Runtime missing");
    let ort = hash_file(ort_path)?;
    ensure!(ort == ORT_SHA256, "pinned CPU runtime identity changed");
    let assets = hash_model_assets(model_root)?;
    let (bytes, manifest) = model_manifest(&assets);
    ensure!(
        assets.len() == MODEL_ASSET_COUNT && bytes == MODEL_ASSET_BYTES && manifest == MODEL_MANIFEST_SHA256,
        "pinned GLiNER asset manifest changed"
    );
    Ok(RuntimePins {
        model_manifest_sha256: manifest,
        model_asset_count: assets.len(),
        model_asset_bytes: bytes,
        onnxruntime_sha256: ort,
        onnxruntime_version: ORT_VERSION,
        b08_receipt_sha256: String::new(),
        extractor_source_sha256: extractor_source_sha256()?,
    })
}

/// Reads the source once and checks its frozen identity.
pub fn read_pinned_source(path: &Path) -> Result<String> {
    let bytes = fs::read(path).context("read only THE COMPLETE Enoch.txt")?;
    ensure!(bytes.len() == SOURCE_BYTES, "Complete Enoch byte count changed");
    ensure!(
        crate::util::sha256_hex(&bytes) == SOURCE_SHA256,
        "Complete Enoch source identity changed"
    );
    String::from_utf8(bytes).context("source is not UTF-8")
}

fn extractor_source_sha256() -> Result<String> {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../../rust-native/phoenix-gliner25");
    let mut hasher = Sha256::new();
    for relative in [
        "Cargo.toml",
        "src/chunk.rs",
        "src/features/long.rs",
        "src/features/engine.rs",
    ] {
        let digest = hash_file(&root.join(relative))?;
        hasher.update(relative.as_bytes());
        hasher.update([0]);
        hasher.update(digest.as_bytes());
        hasher.update([b'\n']);
    }
    Ok(hex(&hasher.finalize()))
}

fn hash_model_assets(root: &Path) -> Result<Vec<(String, u64, String)>> {
    let mut files = fs::read_dir(root)?
        .filter_map(|entry| entry.ok().map(|entry| entry.path()))
        .filter(|path| {
            path.is_file() && {
                let name = path.file_name().and_then(|n| n.to_str()).unwrap_or_default();
                name.ends_with(".json") || name.ends_with("_fp32.onnx") || name.ends_with("_fp32.onnx.data")
            }
        })
        .collect::<Vec<_>>();
    files.sort();
    files
        .into_iter()
        .map(|path| {
            let name = path
                .file_name()
                .and_then(|n| n.to_str())
                .context("model filename is not UTF-8")?
                .to_owned();
            let size = fs::metadata(&path)?.len();
            Ok((name, size, hash_file(&path)?))
        })
        .collect()
}

fn model_manifest(assets: &[(String, u64, String)]) -> (u64, String) {
    let mut bytes = 0u64;
    let mut hasher = Sha256::new();
    for (name, size, digest) in assets {
        bytes = bytes.saturating_add(*size);
        hasher.update(name.as_bytes());
        hasher.update([0]);
        hasher.update(size.to_le_bytes());
        hasher.update(digest.as_bytes());
        hasher.update([b'\n']);
    }
    (bytes, hex(&hasher.finalize()))
}
