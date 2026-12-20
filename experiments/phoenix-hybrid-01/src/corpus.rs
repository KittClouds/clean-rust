use std::collections::HashMap;
use std::path::Path;

use anyhow::{Context, Result};
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AuthorizedCorpus {
    pub schema: String,
    pub documents: Vec<AuthorizedDocument>,
    pub sections: Vec<AuthorizedSection>,
    pub spans: Vec<AuthorizedSpan>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AuthorizedDocument {
    pub doc_id: String,
    pub source_uri: String,
    pub category: String,
    pub title: String,
    pub source_sha256: String,
    pub byte_len: usize,
    pub extraction_method: String,
    pub namespace: String,
    pub authority_status: String,
    #[serde(default)]
    pub kammi_graph_id: Option<u64>,
    #[serde(default)]
    pub evidence_sha256: Option<String>,
    #[serde(default)]
    pub revision_group_id: Option<String>,
    #[serde(default)]
    pub alias_count: Option<usize>,
    #[serde(default)]
    pub alias_uris: Vec<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AuthorizedSection {
    pub section_id: String,
    pub doc_id: String,
    pub source_uri: String,
    pub heading: String,
    pub heading_path: String,
    pub heading_level: usize,
    pub start_byte: usize,
    pub end_byte: usize,
    pub section_sha256: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AuthorizedSpan {
    pub numeric_id: u64,
    pub span_id: String,
    pub doc_id: String,
    pub section_id: String,
    pub source_uri: String,
    pub doc_title: String,
    pub heading_path: String,
    pub heading_level: usize,
    pub category: String,
    pub namespace: String,
    pub authority_status: String,
    pub start_byte: usize,
    pub end_byte: usize,
    pub source_sha256: String,
    pub content_sha256: String,
    pub extraction_method: String,
    #[serde(default)]
    pub parent_span_id: Option<String>,
    #[serde(default)]
    pub parent_numeric_id: Option<u64>,
    #[serde(default)]
    pub prev_sibling_span_id: Option<String>,
    #[serde(default)]
    pub prev_sibling_numeric_id: Option<u64>,
    #[serde(default)]
    pub revision_group_id: Option<String>,
    #[serde(default)]
    pub alias_count: Option<usize>,
    pub text: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct KammiV3AuthorizedGraph {
    pub schema: String,
    pub meta: serde_json::Value,
    pub nodes: Vec<KammiV3NodeRecord>,
    pub edges: Vec<KammiV3EdgeRecord>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct KammiV3NodeRecord {
    pub graph_id: Option<u64>,
    pub key: String,
    pub namespace: String,
    pub kind: String,
    pub authority_status: String,
    pub title: String,
    pub summary: String,
    #[serde(default)]
    pub tags: Vec<String>,
    pub source_uri: String,
    pub evidence_sha256: Option<String>,
    pub content_sha256: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct KammiV3EdgeRecord {
    pub id: u64,
    pub source: u64,
    pub target: u64,
    pub kind: u16,
    #[serde(default)]
    pub width: f32,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DevQuerySuite {
    pub schema: String,
    pub quarantine_note: String,
    pub queries: Vec<DevQuery>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DevQuery {
    pub id: String,
    pub regime: String,
    pub text: String,
    pub relevant_span_ids: Vec<String>,
    pub relevant_doc_ids: Vec<String>,
    #[serde(default)]
    pub superseded_span_ids: Vec<String>,
    #[serde(default)]
    pub is_abstention_probe: bool,
    #[serde(default)]
    pub notes: String,
}

pub fn load_corpus(exp_dir: &Path) -> Result<(AuthorizedCorpus, KammiV3AuthorizedGraph, [u8; 32])> {
    load_corpus_for_mode(exp_dir, false)
}

pub fn load_corpus_for_mode(
    exp_dir: &Path,
    is_scale: bool,
) -> Result<(AuthorizedCorpus, KammiV3AuthorizedGraph, [u8; 32])> {
    let (corpus_name, v3_name) = if is_scale {
        ("h0_scale_corpus.json", "h0_scale_v3_graph.json")
    } else {
        ("authorized_corpus.json", "kammi_v3_authorized_graph.json")
    };
    let corpus_path = exp_dir.join("corpus").join(corpus_name);
    let raw = std::fs::read(&corpus_path)
        .with_context(|| format!("read {}", corpus_path.display()))?;
    let corpus_blake3 = *blake3::hash(&raw).as_bytes();
    let corpus: AuthorizedCorpus =
        serde_json::from_slice(&raw).with_context(|| format!("parse {corpus_name}"))?;

    let v3_path = exp_dir.join("corpus").join(v3_name);
    let v3_raw = std::fs::read(&v3_path).with_context(|| format!("read {}", v3_path.display()))?;
    let v3_graph: KammiV3AuthorizedGraph =
        serde_json::from_slice(&v3_raw).with_context(|| format!("parse {v3_name}"))?;

    Ok((corpus, v3_graph, corpus_blake3))
}

pub fn load_queries(exp_dir: &Path) -> Result<DevQuerySuite> {
    load_queries_for_mode(exp_dir, false)
}

pub fn load_queries_for_mode(exp_dir: &Path, is_scale: bool) -> Result<DevQuerySuite> {
    let q_name = if is_scale {
        "dev_queries_h0_scale.json"
    } else {
        "dev_queries_h0.json"
    };
    let q_path = exp_dir.join("queries").join(q_name);
    let raw = std::fs::read(&q_path).with_context(|| format!("read {}", q_path.display()))?;
    serde_json::from_slice(&raw).with_context(|| format!("parse {q_name}"))
}

pub fn span_index_maps(corpus: &AuthorizedCorpus) -> (HashMap<u64, &AuthorizedSpan>, HashMap<&str, &AuthorizedSpan>) {
    let mut by_num = HashMap::with_capacity(corpus.spans.len());
    let mut by_str = HashMap::with_capacity(corpus.spans.len());
    for sp in &corpus.spans {
        by_num.insert(sp.numeric_id, sp);
        by_str.insert(sp.span_id.as_str(), sp);
    }
    (by_num, by_str)
}
