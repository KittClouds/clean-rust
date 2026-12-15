use anyhow::{Context, Result};
use phoenix_memory_embeddings::VerifiedEmbeddingPagesV1;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap};
use std::fs;
use std::path::{Path, PathBuf};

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
struct DocRec {
    doc_id: String,
    kammi_graph_id: Option<u64>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct CorpusFile {
    documents: Vec<DocRec>,
    spans: Vec<SpanRec>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct V3Edge {
    source: u64,
    target: u64,
    #[serde(default)]
    kind: Option<u32>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct V3GraphFile {
    edges: Vec<V3Edge>,
}

#[derive(Debug, Clone, Serialize)]
pub struct TypedEdge {
    pub u: usize,
    pub v: usize,
    pub kind: String,
}

#[derive(Debug, Clone, Serialize)]
pub struct ExportedSpanMeta {
    pub idx: usize,
    pub span_id: String,
    pub doc_id: String,
    pub category: String,
    pub heading_level: u32,
    pub char_len: usize,
}

#[derive(Debug, Clone, Serialize)]
pub struct ExportedDatasetMeta {
    pub dataset: String,
    pub model_id: String,
    pub n_spans: usize,
    pub n_queries: usize,
    pub dim: usize,
    pub spans: Vec<ExportedSpanMeta>,
    pub typed_edges: Vec<TypedEdge>,
    pub edge_kind_counts: BTreeMap<String, usize>,
}

pub fn export_phxe1_vectors(hybrid_dir: &Path, dataset: &str, model_id: &str, out_dir: &Path) -> Result<PathBuf> {
    let (corpus_path, graph_path, phxe_dir) = if dataset == "h0" {
        (
            hybrid_dir.join("corpus/authorized_corpus.json"),
            hybrid_dir.join("corpus/kammi_v3_authorized_graph.json"),
            hybrid_dir.join("indexes/phxe1"),
        )
    } else {
        (
            hybrid_dir.join("corpus/h0_scale_corpus.json"),
            hybrid_dir.join("corpus/h0_scale_v3_graph.json"),
            hybrid_dir.join("indexes/h0_scale/phxe1"),
        )
    };

    let corpus: CorpusFile = serde_json::from_slice(&fs::read(&corpus_path).with_context(|| format!("read {}", corpus_path.display()))?)?;
    let graph: V3GraphFile = serde_json::from_slice(&fs::read(&graph_path).with_context(|| format!("read {}", graph_path.display()))?)?;

    let spans_page = VerifiedEmbeddingPagesV1::open(phxe_dir.join(format!("{model_id}.spans.phxe1")))?;
    let q_page = VerifiedEmbeddingPagesV1::open(phxe_dir.join(format!("{model_id}.queries.phxe1")))?;

    let dim = spans_page.header().dimension as usize;
    let span_rows = spans_page.rows()?;
    let span_vecs_raw = spans_page.vectors()?;
    let q_vecs_raw = q_page.vectors()?;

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

    fs::create_dir_all(out_dir)?;
    let sp_path = out_dir.join(format!("{}_{}.spans.f32.bin", dataset, model_id));
    let q_path = out_dir.join(format!("{}_{}.queries.f32.bin", dataset, model_id));
    fs::write(&sp_path, bytemuck::cast_slice::<f32, u8>(&span_vecs_flat))?;
    fs::write(&q_path, bytemuck::cast_slice::<f32, u8>(q_vecs_raw))?;

    let mut typed_edges = Vec::new();
    let mut edge_kind_counts = BTreeMap::new();
    for (idx, sp) in spans.iter().enumerate() {
        if let Some(pid) = sp.parent_numeric_id
            && let Some(&p_idx) = span_by_num.get(&pid)
        {
            typed_edges.push(TypedEdge { u: p_idx, v: idx, kind: "ast_parent_to_child".into() });
            *edge_kind_counts.entry("ast_parent_to_child".into()).or_insert(0) += 1;
            typed_edges.push(TypedEdge { u: idx, v: p_idx, kind: "ast_child_to_parent".into() });
            *edge_kind_counts.entry("ast_child_to_parent".into()).or_insert(0) += 1;
        }
        if let Some(sid) = sp.prev_sibling_numeric_id
            && let Some(&s_idx) = span_by_num.get(&sid)
        {
            typed_edges.push(TypedEdge { u: s_idx, v: idx, kind: "ast_sibling".into() });
            *edge_kind_counts.entry("ast_sibling".into()).or_insert(0) += 1;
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
            *edge_kind_counts.entry(ch.clone()).or_insert(0) += 1;
            typed_edges.push(TypedEdge { u: iu, v: iv, kind: ch });
        }
    }

    let spans_meta: Vec<ExportedSpanMeta> = spans
        .iter()
        .enumerate()
        .map(|(idx, s)| ExportedSpanMeta {
            idx,
            span_id: s.span_id.clone(),
            doc_id: s.doc_id.clone(),
            category: s.category.clone(),
            heading_level: s.heading_level,
            char_len: s.text.len(),
        })
        .collect();

    let n_q = q_vecs_raw.len().checked_div(dim).unwrap_or(0);
    let out_meta = ExportedDatasetMeta {
        dataset: dataset.to_string(),
        model_id: model_id.to_string(),
        n_spans: spans.len(),
        n_queries: n_q,
        dim,
        spans: spans_meta,
        typed_edges,
        edge_kind_counts,
    };
    let meta_path = out_dir.join(format!("{}_{}.meta.json", dataset, model_id));
    fs::write(&meta_path, serde_json::to_vec(&out_meta)?)?;
    Ok(meta_path)
}
