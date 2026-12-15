#![allow(dead_code)]
use std::collections::HashMap;
use std::path::Path;

use anyhow::{Context, Result};
use phoenix_memory_embeddings::VerifiedEmbeddingPagesV1;
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SpanRec {
    pub span_id: String,
    pub numeric_id: u64,
    pub doc_id: String,
    pub parent_numeric_id: Option<u64>,
    pub prev_sibling_numeric_id: Option<u64>,
    pub category: String,
    pub namespace: String,
    pub heading_level: u32,
    pub heading_path: String,
    pub start_byte: usize,
    pub text: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct DocRec {
    pub doc_id: String,
    pub kammi_graph_id: Option<u64>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CorpusFile {
    pub documents: Vec<DocRec>,
    pub spans: Vec<SpanRec>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct QueryRec {
    pub id: String,
    pub text: String,
    #[serde(default)]
    pub relevant_span_ids: Vec<String>,
    #[serde(default)]
    pub regime: String,
    #[serde(default)]
    pub is_abstention_probe: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct QueriesFile {
    pub queries: Vec<QueryRec>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct V3Edge {
    pub source: u64,
    pub target: u64,
    #[serde(default)]
    pub kind: Option<u32>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct V3GraphFile {
    pub edges: Vec<V3Edge>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TypedEdgeRec {
    pub u: usize,
    pub v: usize,
    pub channel: String,
}

pub struct LoadedDataset {
    pub name: String,
    pub model_id: String,
    pub dim: usize,
    pub spans: Vec<SpanRec>,
    pub span_vecs_flat: Vec<f32>,
    pub queries: Vec<QueryRec>,
    pub query_vecs_flat: Vec<f32>,
    pub typed_edges: Vec<TypedEdgeRec>,
}

pub fn load_phxe1_dataset(
    hybrid_dir: &Path,
    dataset_name: &str,
    model_id: &str,
) -> Result<LoadedDataset> {
    let (corpus_path, queries_path, graph_path, phxe_dir) = if dataset_name == "h0" {
        (
            hybrid_dir.join("corpus/authorized_corpus.json"),
            hybrid_dir.join("queries/dev_queries_h0.json"),
            hybrid_dir.join("corpus/kammi_v3_authorized_graph.json"),
            hybrid_dir.join("indexes/phxe1"),
        )
    } else {
        (
            hybrid_dir.join("corpus/h0_scale_corpus.json"),
            hybrid_dir.join("queries/dev_queries_h0_scale.json"),
            hybrid_dir.join("corpus/h0_scale_v3_graph.json"),
            hybrid_dir.join("indexes/h0_scale/phxe1"),
        )
    };

    let corpus: CorpusFile = serde_json::from_slice(&std::fs::read(&corpus_path)?)?;
    let qfile: QueriesFile = serde_json::from_slice(&std::fs::read(&queries_path)?)?;
    let graph: V3GraphFile = serde_json::from_slice(&std::fs::read(&graph_path)?)?;

    let spans_page = VerifiedEmbeddingPagesV1::open(phxe_dir.join(format!("{model_id}.spans.phxe1")))
        .with_context(|| format!("open spans phxe1 for {dataset_name}/{model_id}"))?;
    let q_page = VerifiedEmbeddingPagesV1::open(phxe_dir.join(format!("{model_id}.queries.phxe1")))
        .with_context(|| format!("open queries phxe1 for {dataset_name}/{model_id}"))?;

    let dim = spans_page.header().dimension as usize;
    let span_rows = spans_page.rows()?;
    let span_vecs_raw = spans_page.vectors()?;

    let mut raw_span_by_num = HashMap::new();
    for sp in corpus.spans {
        raw_span_by_num.insert(sp.numeric_id, sp);
    }

    let mut spans = Vec::with_capacity(span_rows.len());
    let mut span_vecs_flat = Vec::with_capacity(span_rows.len() * dim);
    let mut span_by_num = HashMap::new();
    let mut doc_first: HashMap<String, usize> = HashMap::new();

    for (row_idx, row) in span_rows.iter().enumerate() {
        let sp = raw_span_by_num
            .get(&row.subject_id)
            .cloned()
            .with_context(|| format!("missing span numeric_id {}", row.subject_id))?;
        let start = row.vector_start as usize;
        span_vecs_flat.extend_from_slice(&span_vecs_raw[start..start + dim]);
        span_by_num.insert(sp.numeric_id, row_idx);
        doc_first.entry(sp.doc_id.clone()).or_insert(row_idx);
        spans.push(sp);
    }

    let mut typed_edges = Vec::new();
    for (idx, sp) in spans.iter().enumerate() {
        if let Some(pid) = sp.parent_numeric_id
            && let Some(&p_idx) = span_by_num.get(&pid)
        {
            typed_edges.push(TypedEdgeRec { u: p_idx, v: idx, channel: "ast_parent".into() });
        }
        if let Some(sid) = sp.prev_sibling_numeric_id
            && let Some(&s_idx) = span_by_num.get(&sid)
        {
            typed_edges.push(TypedEdgeRec { u: s_idx, v: idx, channel: "ast_sibling".into() });
        }
    }
    let mut doc_gid = HashMap::new();
    for d in corpus.documents {
        if let Some(gid) = d.kammi_graph_id {
            doc_gid.insert(gid, d.doc_id);
        }
    }
    for e in graph.edges {
        if let (Some(du), Some(dv)) = (doc_gid.get(&e.source), doc_gid.get(&e.target))
            && let (Some(&iu), Some(&iv)) = (doc_first.get(du), doc_first.get(dv))
        {
            let ch = format!("v3_kind_{}", e.kind.unwrap_or(0));
            typed_edges.push(TypedEdgeRec { u: iu, v: iv, channel: ch });
        }
    }

    let q_flat = q_page.vectors()?.to_vec();

    Ok(LoadedDataset {
        name: dataset_name.into(),
        model_id: model_id.into(),
        dim,
        spans,
        span_vecs_flat,
        queries: qfile.queries,
        query_vecs_flat: q_flat,
        typed_edges,
    })
}

pub fn export_all_phxe1_and_graph(hybrid_dir: &Path, out_dir: &Path) -> Result<()> {
    std::fs::create_dir_all(out_dir)?;
    for ds_name in ["h0", "h0_scale"] {
        for model_id in ["gemma300_q4", "jina_v5_nano_q4f16"] {
            let ds = load_phxe1_dataset(hybrid_dir, ds_name, model_id)?;
            let sp_path = out_dir.join(format!("{}_{}.spans.f32.bin", ds.name, ds.model_id));
            let q_path = out_dir.join(format!("{}_{}.queries.f32.bin", ds.name, ds.model_id));
            std::fs::write(&sp_path, bytemuck::cast_slice::<f32, u8>(&ds.span_vecs_flat))?;
            std::fs::write(&q_path, bytemuck::cast_slice::<f32, u8>(&ds.query_vecs_flat))?;

            let meta = serde_json::json!({
                "dataset": ds.name,
                "model_id": ds.model_id,
                "dim": ds.dim,
                "spans": ds.spans,
                "queries": ds.queries,
                "typed_edges": ds.typed_edges,
            });
            let meta_path = out_dir.join(format!("{}_{}.meta.json", ds.name, ds.model_id));
            std::fs::write(&meta_path, serde_json::to_vec(&meta)?)?;
        }
    }
    Ok(())
}
