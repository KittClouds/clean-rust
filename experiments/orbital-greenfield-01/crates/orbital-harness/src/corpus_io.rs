use std::collections::HashMap;
use std::path::Path;

use anyhow::{Context, Result};
use phoenix_memory_embeddings::VerifiedEmbeddingPagesV1;
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SpanRec {
    pub numeric_id: u64,
    pub span_id: String,
    pub doc_id: String,
    pub heading_level: usize,
    #[serde(default)]
    pub heading_path: String,
    pub category: String,
    pub namespace: String,
    pub start_byte: usize,
    #[serde(default)]
    pub parent_numeric_id: Option<u64>,
    #[serde(default)]
    pub prev_sibling_numeric_id: Option<u64>,
    #[serde(default)]
    pub text: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CorpusDocRec {
    pub doc_id: String,
    #[serde(default)]
    pub kammi_graph_id: Option<u64>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct CorpusFile {
    #[serde(default)]
    pub documents: Vec<CorpusDocRec>,
    pub spans: Vec<SpanRec>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct QueryRec {
    pub id: String,
    pub regime: String,
    pub text: String,
    pub relevant_span_ids: Vec<String>,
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
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct V3GraphFile {
    pub edges: Vec<V3Edge>,
}

pub struct LoadedDataset {
    pub name: String,
    pub model_id: String,
    pub dim: usize,
    pub spans: Vec<SpanRec>,
    pub span_vecs_flat: Vec<f32>,
    #[allow(dead_code)]
    pub span_by_num: HashMap<u64, usize>,
    pub span_by_id: HashMap<String, usize>,
    pub queries: Vec<QueryRec>,
    pub query_vecs: HashMap<String, Vec<f32>>,
    pub adj: HashMap<usize, Vec<usize>>,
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
    let mut span_by_id = HashMap::new();
    let mut doc_first: HashMap<String, usize> = HashMap::new();

    for (row_idx, row) in span_rows.iter().enumerate() {
        let sp = raw_span_by_num
            .get(&row.subject_id)
            .cloned()
            .with_context(|| format!("missing span numeric_id {}", row.subject_id))?;
        let start = row.vector_start as usize;
        span_vecs_flat.extend_from_slice(&span_vecs_raw[start..start + dim]);
        span_by_num.insert(sp.numeric_id, row_idx);
        span_by_id.insert(sp.span_id.clone(), row_idx);
        doc_first.entry(sp.doc_id.clone()).or_insert(row_idx);
        spans.push(sp);
    }

    // Build bidirectional local corpus + Kammi V3 graph adjacency
    let mut adj: HashMap<usize, Vec<usize>> = HashMap::new();
    for (idx, sp) in spans.iter().enumerate() {
        if let Some(pid) = sp.parent_numeric_id
            && let Some(&p_idx) = span_by_num.get(&pid)
        {
            adj.entry(p_idx).or_default().push(idx);
            adj.entry(idx).or_default().push(p_idx);
        }
        if let Some(sid) = sp.prev_sibling_numeric_id
            && let Some(&s_idx) = span_by_num.get(&sid)
        {
            adj.entry(s_idx).or_default().push(idx);
            adj.entry(idx).or_default().push(s_idx);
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
            adj.entry(iu).or_default().push(iv);
            adj.entry(iv).or_default().push(iu);
        }
    }
    for nbrs in adj.values_mut() {
        nbrs.sort_unstable();
        nbrs.dedup();
    }

    let q_flat = q_page.vectors()?;
    let mut query_vecs = HashMap::new();
    for (qi, q) in qfile.queries.iter().enumerate() {
        query_vecs.insert(q.id.clone(), q_flat[qi * dim..(qi + 1) * dim].to_vec());
    }

    Ok(LoadedDataset {
        name: dataset_name.into(),
        model_id: model_id.into(),
        dim,
        spans,
        span_vecs_flat,
        span_by_num,
        span_by_id,
        queries: qfile.queries,
        query_vecs,
        adj,
    })
}
