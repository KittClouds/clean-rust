//! Versioned dependency contracts and content-addressed compute keys.
//!
//! A compute key names a *computation*, not a place: it is derived from the
//! exact input bytes plus every dependency that can change the output. It
//! never contains absolute offsets, region ordinals, revision ids, or the
//! document's content hash, so identical inputs anywhere (or in any revision)
//! share one result.

use crate::pins::{self, RuntimePins};
use crate::structure::SEGMENTATION_ID;
use crate::util::hex;
use serde::Serialize;
use serde_json::{json, Value};

pub const NER_CACHE_SCHEMA: &str = "forge.fic.ner-region-compute/v1";

#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub struct ComputeKey(pub [u8; 32]);

impl ComputeKey {
    pub fn hex(&self) -> String {
        hex(&self.0)
    }
}

#[derive(Clone, Debug, Serialize)]
pub struct NerConfig {
    pub labels: Vec<String>,
    pub chunk_words: usize,
    pub overlap_words: usize,
    pub threshold: f32,
    /// ORT intra-op threads per model session (numerical-execution input).
    pub intra_op_threads: usize,
}

impl NerConfig {
    pub fn reference(intra_op_threads: usize) -> Self {
        Self {
            labels: pins::LABELS.iter().map(|s| (*s).to_owned()).collect(),
            chunk_words: pins::CHUNK_WORDS,
            overlap_words: pins::OVERLAP_WORDS,
            threshold: pins::THRESHOLD,
            intra_op_threads,
        }
    }
}

#[derive(Clone, Debug)]
pub struct NerDependency {
    pub digest: [u8; 32],
    pub contract: Value,
}

/// Every input other than the region bytes that can change NER output.
pub fn ner_dependency(runtime: &RuntimePins, config: &NerConfig) -> NerDependency {
    let contract = json!({
        "cache_schema": NER_CACHE_SCHEMA,
        "model_revision": pins::MODEL_REVISION,
        "gliner25_rs_revision": pins::GLINER25_RS_REVISION,
        "model_manifest_sha256": runtime.model_manifest_sha256,
        "tokenizer": "model_manifest:tokenizer.json",
        "onnxruntime_version": runtime.onnxruntime_version,
        "onnxruntime_sha256": runtime.onnxruntime_sha256,
        "execution_provider": "CPUExecutionProvider",
        "precision": "FP32",
        "intra_op_threads": config.intra_op_threads,
        "window_batch": 1,
        "window_segmentation": "phoenix_gliner25::chunk::chapter_windows",
        "window_merge": "max score per (label, start, end); flat overlap decode",
        "extractor_source_sha256": runtime.extractor_source_sha256,
        "labels": config.labels,
        "chunk_words": config.chunk_words,
        "overlap_words": config.overlap_words,
        "threshold_bits": config.threshold.to_bits(),
        "region_segmentation": SEGMENTATION_ID,
        "payload_coordinates": "region-local byte and model-word offsets",
    });
    let canonical = serde_json::to_vec(&contract).expect("contract serialises");
    let mut hasher = blake3::Hasher::new_derive_key("phoenix-forge/fic/ner-dependency/v1");
    hasher.update(&canonical);
    NerDependency {
        digest: *hasher.finalize().as_bytes(),
        contract,
    }
}

pub fn ner_compute_key(content_sha256: &[u8; 32], dependency: &NerDependency) -> ComputeKey {
    let mut hasher = blake3::Hasher::new_derive_key("phoenix-forge/fic/ner-region-compute/v1");
    hasher.update(content_sha256);
    hasher.update(&dependency.digest);
    ComputeKey(*hasher.finalize().as_bytes())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn runtime() -> RuntimePins {
        RuntimePins {
            model_manifest_sha256: "m".into(),
            model_asset_count: 1,
            model_asset_bytes: 1,
            onnxruntime_sha256: "o".into(),
            onnxruntime_version: "1.30.0",
            b08_receipt_sha256: "b".into(),
            extractor_source_sha256: "e".into(),
        }
    }

    #[test]
    fn every_dependency_changes_the_key() {
        let content = [7u8; 32];
        let base = ner_compute_key(&content, &ner_dependency(&runtime(), &NerConfig::reference(4)));
        let mut variants = Vec::new();
        let mut c = NerConfig::reference(4);
        c.threshold = 0.51;
        variants.push(c);
        let mut c = NerConfig::reference(4);
        c.intra_op_threads = 8;
        variants.push(c);
        let mut c = NerConfig::reference(4);
        c.labels.pop();
        variants.push(c);
        let mut c = NerConfig::reference(4);
        c.chunk_words = 256;
        variants.push(c);
        for v in variants {
            assert_ne!(base, ner_compute_key(&content, &ner_dependency(&runtime(), &v)));
        }
        let mut r = runtime();
        r.model_manifest_sha256 = "m2".into();
        assert_ne!(base, ner_compute_key(&content, &ner_dependency(&r, &NerConfig::reference(4))));
        assert_ne!(base, ner_compute_key(&[8u8; 32], &ner_dependency(&runtime(), &NerConfig::reference(4))));
    }

    #[test]
    fn identical_inputs_share_a_key() {
        let d = ner_dependency(&runtime(), &NerConfig::reference(4));
        assert_eq!(ner_compute_key(&[1; 32], &d), ner_compute_key(&[1; 32], &d));
    }
}
