use std::collections::HashMap;
use std::fs;
use std::path::Path;
use std::time::Instant;

use anyhow::{bail, Context, Result};
use memmap2::Mmap;
use phoenix_wild_02::discourse::{DiscourseAnalysis, Precondition};
use phoenix_wild_02::proof_graph::{NodeProfile, TypedEdge, TypedEdgeKind, TypedGraphIndex};
use phoenix_wild_02::schema::{Passage, Validity};
use serde::{de::DeserializeOwned, Deserialize, Serialize};

pub const CORPUS_BIN_FILE: &str = "corpus_spans.phxsp";
pub const WILD02_BIN_FILE: &str = "wild02_graph.phxw2";
pub const QPS_FEED_BIN_FILE: &str = "qps_feed.phxqps";

pub const MAGIC_CORPUS: [u8; 8] = *b"PHXSP001";
pub const MAGIC_WILD02: [u8; 8] = *b"PHXW2B01";
pub const MAGIC_QPS_FEED: [u8; 8] = *b"PHXQPS01";
pub const BIN_FORMAT_VERSION: u32 = 1;

const HEADER_LEN: usize = 8 + 4 + 8 + 32; // magic + version + payload_len + blake3

const REJECT_REASONS: [&str; 5] = [
    "cross_namespace",
    "domain_mismatch",
    "unratified_or_draft",
    "partial_pending_anchor",
    "incompatible_precondition",
];

fn encode_reject_reason(r: &str) -> u8 {
    REJECT_REASONS
        .iter()
        .position(|&x| x == r)
        .unwrap_or(1) as u8
}

fn decode_reject_reason(code: u8) -> &'static str {
    REJECT_REASONS
        .get(code as usize)
        .copied()
        .unwrap_or("domain_mismatch")
}

pub fn write_versioned_bin<T: Serialize>(
    path: &Path,
    magic: [u8; 8],
    version: u32,
    value: &T,
) -> Result<()> {
    let payload = bincode::serialize(value).context("bincode serialize")?;
    let payload_len = payload.len() as u64;
    let hash = blake3::hash(&payload);
    let tmp = path.with_extension(format!("tmp.{}", std::process::id()));
    {
        use std::io::Write;
        let mut f = fs::File::create(&tmp)?;
        f.write_all(&magic)?;
        f.write_all(&version.to_le_bytes())?;
        f.write_all(&payload_len.to_le_bytes())?;
        f.write_all(hash.as_bytes())?;
        f.write_all(&payload)?;
        f.flush()?;
    }
    if path.exists() {
        fs::remove_file(path)?;
    }
    fs::rename(&tmp, path)?;
    Ok(())
}

pub fn read_versioned_bin<T: DeserializeOwned>(
    path: &Path,
    expected_magic: [u8; 8],
    expected_version: u32,
) -> Result<T> {
    let file = fs::File::open(path).with_context(|| format!("open {}", path.display()))?;
    let mmap = unsafe { Mmap::map(&file) }.with_context(|| format!("mmap {}", path.display()))?;
    if mmap.len() < HEADER_LEN {
        bail!("Truncated binary artifact {}", path.display());
    }
    if mmap[0..8] != expected_magic {
        bail!("Magic mismatch in {}", path.display());
    }
    let version = u32::from_le_bytes(mmap[8..12].try_into().unwrap());
    if version != expected_version {
        bail!(
            "Version mismatch in {}: got {}, expected {}",
            path.display(),
            version,
            expected_version
        );
    }
    let payload_len = u64::from_le_bytes(mmap[12..20].try_into().unwrap()) as usize;
    if mmap.len() != HEADER_LEN + payload_len {
        bail!(
            "Length mismatch in {}: file len {}, expected {}",
            path.display(),
            mmap.len(),
            HEADER_LEN + payload_len
        );
    }
    let expected_b3: [u8; 32] = mmap[20..52].try_into().unwrap();
    let payload = &mmap[HEADER_LEN..];
    let actual_b3 = blake3::hash(payload);
    if actual_b3.as_bytes() != &expected_b3 {
        bail!("BLAKE3 integrity check failed for {}", path.display());
    }
    let decoded: T = bincode::deserialize(payload)
        .with_context(|| format!("bincode deserialize {}", path.display()))?;
    drop(mmap);
    drop(file);
    Ok(decoded)
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PersistedQpsFeedV1 {
    pub expected_documents: usize,
    pub expected_terms: usize,
    pub expected_estimated_bytes: usize,
    pub docs: Vec<(u64, String, String)>, // (external_id, title, body)
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct BinPrecondition {
    key: String,
    value: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct BinDiscourseAnalysis {
    asserted_clauses: Vec<String>,
    refuted_or_quoted_clauses: Vec<String>,
    is_unratified_or_draft: bool,
    is_partial_pending: bool,
    is_revocation_bulletin: bool,
    is_retroactive_correction: bool,
    is_negative_ruling: bool,
    is_affirmative_ruling: bool,
    is_cutover_notice: bool,
    is_superseded_or_expired: bool,
    aliases: Vec<(String, String)>,
    preconditions: Vec<BinPrecondition>,
    concept_ngrams: Vec<String>,
}

impl From<&DiscourseAnalysis> for BinDiscourseAnalysis {
    fn from(d: &DiscourseAnalysis) -> Self {
        Self {
            asserted_clauses: d.asserted_clauses.clone(),
            refuted_or_quoted_clauses: d.refuted_or_quoted_clauses.clone(),
            is_unratified_or_draft: d.is_unratified_or_draft,
            is_partial_pending: d.is_partial_pending,
            is_revocation_bulletin: d.is_revocation_bulletin,
            is_retroactive_correction: d.is_retroactive_correction,
            is_negative_ruling: d.is_negative_ruling,
            is_affirmative_ruling: d.is_affirmative_ruling,
            is_cutover_notice: d.is_cutover_notice,
            is_superseded_or_expired: d.is_superseded_or_expired,
            aliases: d.aliases.clone(),
            preconditions: d
                .preconditions
                .iter()
                .map(|p| BinPrecondition {
                    key: p.key.clone(),
                    value: p.value.clone(),
                })
                .collect(),
            concept_ngrams: d.concept_ngrams.clone(),
        }
    }
}

impl From<BinDiscourseAnalysis> for DiscourseAnalysis {
    fn from(b: BinDiscourseAnalysis) -> Self {
        Self {
            asserted_clauses: b.asserted_clauses,
            refuted_or_quoted_clauses: b.refuted_or_quoted_clauses,
            is_unratified_or_draft: b.is_unratified_or_draft,
            is_partial_pending: b.is_partial_pending,
            is_revocation_bulletin: b.is_revocation_bulletin,
            is_retroactive_correction: b.is_retroactive_correction,
            is_negative_ruling: b.is_negative_ruling,
            is_affirmative_ruling: b.is_affirmative_ruling,
            is_cutover_notice: b.is_cutover_notice,
            is_superseded_or_expired: b.is_superseded_or_expired,
            aliases: b.aliases,
            preconditions: b
                .preconditions
                .into_iter()
                .map(|p| Precondition {
                    key: p.key,
                    value: p.value,
                })
                .collect(),
            concept_ngrams: b.concept_ngrams,
        }
    }
}

fn edge_kind_to_u8(k: TypedEdgeKind) -> u8 {
    match k {
        TypedEdgeKind::ScopedCodeRef => 0,
        TypedEdgeKind::AliasBridge => 1,
        TypedEdgeKind::ConceptBridge => 2,
        TypedEdgeKind::TemporalSuccession => 3,
        TypedEdgeKind::CounterevidenceLink => 4,
    }
}

fn u8_to_edge_kind(v: u8) -> TypedEdgeKind {
    match v {
        0 => TypedEdgeKind::ScopedCodeRef,
        1 => TypedEdgeKind::AliasBridge,
        2 => TypedEdgeKind::ConceptBridge,
        3 => TypedEdgeKind::TemporalSuccession,
        _ => TypedEdgeKind::CounterevidenceLink,
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct BinTypedEdge {
    from_id: u64,
    to_id: u64,
    kind: u8,
    accepted: bool,
    score: f64,
    reject_reason_codes: Vec<u8>,
}

impl From<&TypedEdge> for BinTypedEdge {
    fn from(e: &TypedEdge) -> Self {
        Self {
            from_id: e.from_id,
            to_id: e.to_id,
            kind: edge_kind_to_u8(e.kind),
            accepted: e.accepted,
            score: e.score,
            reject_reason_codes: e
                .reject_reasons
                .iter()
                .map(|r| encode_reject_reason(r))
                .collect(),
        }
    }
}

impl From<BinTypedEdge> for TypedEdge {
    fn from(b: BinTypedEdge) -> Self {
        Self {
            from_id: b.from_id,
            to_id: b.to_id,
            kind: u8_to_edge_kind(b.kind),
            accepted: b.accepted,
            score: b.score,
            reject_reasons: b
                .reject_reason_codes
                .into_iter()
                .map(decode_reject_reason)
                .collect(),
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct BinValidity {
    from_ms: i64,
    to_ms: Option<i64>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
struct BinNodeProfile {
    id: u64,
    org_namespace: String,
    source_bucket: String,
    domain_sig: Vec<String>,
    discourse: BinDiscourseAnalysis,
    validity: Option<BinValidity>,
    asserted_at_ms: i64,
    codes: Vec<String>,
    entities: Vec<String>,
    is_authoritative: bool,
}

impl From<&NodeProfile> for BinNodeProfile {
    fn from(n: &NodeProfile) -> Self {
        Self {
            id: n.id,
            org_namespace: n.org_namespace.clone(),
            source_bucket: n.source_bucket.clone(),
            domain_sig: n.domain_sig.iter().cloned().collect(),
            discourse: BinDiscourseAnalysis::from(&n.discourse),
            validity: n.validity.as_ref().map(|v| BinValidity {
                from_ms: v.from_ms,
                to_ms: v.to_ms,
            }),
            asserted_at_ms: n.asserted_at_ms,
            codes: n.codes.clone(),
            entities: n.entities.clone(),
            is_authoritative: n.is_authoritative,
        }
    }
}

impl From<BinNodeProfile> for NodeProfile {
    fn from(b: BinNodeProfile) -> Self {
        Self {
            id: b.id,
            org_namespace: b.org_namespace,
            source_bucket: b.source_bucket,
            domain_sig: b.domain_sig.into_iter().collect(),
            discourse: b.discourse.into(),
            validity: b.validity.map(|v| Validity {
                from_ms: v.from_ms,
                to_ms: v.to_ms,
            }),
            asserted_at_ms: b.asserted_at_ms,
            codes: b.codes,
            entities: b.entities,
            is_authoritative: b.is_authoritative,
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PersistedWild02V1 {
    passages: Vec<Passage>,
    lower_texts: Vec<(u64, String)>,
    discourse: Vec<(u64, BinDiscourseAnalysis)>,
    idf: Vec<(String, f64)>,
    nodes: Vec<(u64, BinNodeProfile)>,
    adj: Vec<(u64, Vec<BinTypedEdge>)>,
    all_edges: Vec<BinTypedEdge>,
    counterevidence_by_target: Vec<(u64, Vec<u64>)>,
    code_to_nodes: Vec<(String, Vec<u64>)>,
    alias_to_nodes: Vec<(String, Vec<u64>)>,
    concept_to_nodes: Vec<(String, Vec<u64>)>,
    entity_to_nodes: Vec<(String, Vec<u64>)>,
    build_nanos: u64,
    estimated_memory_bytes: usize,
}

pub struct Wild02RuntimeState {
    pub passages: Vec<Passage>,
    pub lower_texts: HashMap<u64, String>,
    pub discourse: HashMap<u64, DiscourseAnalysis>,
    pub idf: HashMap<String, f64>,
    pub graph: TypedGraphIndex,
}

impl PersistedWild02V1 {
    pub fn from_runtime(state: &Wild02RuntimeState) -> Self {
        let mut nodes: Vec<(u64, BinNodeProfile)> = state
            .graph
            .nodes
            .iter()
            .map(|(&k, v)| (k, BinNodeProfile::from(v)))
            .collect();
        nodes.sort_by_key(|(k, _)| *k);

        let mut adj: Vec<(u64, Vec<BinTypedEdge>)> = state
            .graph
            .adj
            .iter()
            .map(|(&k, v)| (k, v.iter().map(BinTypedEdge::from).collect()))
            .collect();
        adj.sort_by_key(|(k, _)| *k);

        let mut ce: Vec<(u64, Vec<u64>)> = state
            .graph
            .counterevidence_by_target
            .iter()
            .map(|(&k, v)| (k, v.clone()))
            .collect();
        ce.sort_by_key(|(k, _)| *k);

        let map_to_vec = |m: &hashbrown::HashMap<String, Vec<u64>>| -> Vec<(String, Vec<u64>)> {
            let mut v: Vec<(String, Vec<u64>)> = m.iter().map(|(k, vs)| (k.clone(), vs.clone())).collect();
            v.sort_by(|a, b| a.0.cmp(&b.0));
            v
        };

        let mut lower: Vec<(u64, String)> = state
            .lower_texts
            .iter()
            .map(|(&k, v)| (k, v.clone()))
            .collect();
        lower.sort_by_key(|(k, _)| *k);

        let mut disc: Vec<(u64, BinDiscourseAnalysis)> = state
            .discourse
            .iter()
            .map(|(&k, v)| (k, BinDiscourseAnalysis::from(v)))
            .collect();
        disc.sort_by_key(|(k, _)| *k);

        let mut idf: Vec<(String, f64)> = state.idf.iter().map(|(k, &v)| (k.clone(), v)).collect();
        idf.sort_by(|a, b| a.0.cmp(&b.0));

        Self {
            passages: state.passages.clone(),
            lower_texts: lower,
            discourse: disc,
            idf,
            nodes,
            adj,
            all_edges: state.graph.all_edges.iter().map(BinTypedEdge::from).collect(),
            counterevidence_by_target: ce,
            code_to_nodes: map_to_vec(&state.graph.code_to_nodes),
            alias_to_nodes: map_to_vec(&state.graph.alias_to_nodes),
            concept_to_nodes: map_to_vec(&state.graph.concept_to_nodes),
            entity_to_nodes: map_to_vec(&state.graph.entity_to_nodes),
            build_nanos: state.graph.build_nanos,
            estimated_memory_bytes: state.graph.estimated_memory_bytes,
        }
    }

    pub fn into_runtime(self) -> Wild02RuntimeState {
        let mut nodes = hashbrown::HashMap::with_capacity(self.nodes.len());
        for (k, v) in self.nodes {
            nodes.insert(k, v.into());
        }
        let mut adj = hashbrown::HashMap::with_capacity(self.adj.len());
        for (k, v) in self.adj {
            adj.insert(k, v.into_iter().map(Into::into).collect());
        }
        let mut counterevidence_by_target =
            hashbrown::HashMap::with_capacity(self.counterevidence_by_target.len());
        for (k, v) in self.counterevidence_by_target {
            counterevidence_by_target.insert(k, v);
        }
        let to_hb = |v: Vec<(String, Vec<u64>)>| -> hashbrown::HashMap<String, Vec<u64>> {
            let mut m = hashbrown::HashMap::with_capacity(v.len());
            for (k, vs) in v {
                m.insert(k, vs);
            }
            m
        };
        let graph = TypedGraphIndex {
            nodes,
            adj,
            all_edges: self.all_edges.into_iter().map(Into::into).collect(),
            counterevidence_by_target,
            code_to_nodes: to_hb(self.code_to_nodes),
            alias_to_nodes: to_hb(self.alias_to_nodes),
            concept_to_nodes: to_hb(self.concept_to_nodes),
            entity_to_nodes: to_hb(self.entity_to_nodes),
            build_nanos: self.build_nanos,
            estimated_memory_bytes: self.estimated_memory_bytes,
        };
        Wild02RuntimeState {
            passages: self.passages,
            lower_texts: self.lower_texts.into_iter().collect(),
            discourse: self.discourse.into_iter().map(|(k, v)| (k, v.into())).collect(),
            idf: self.idf.into_iter().collect(),
            graph,
        }
    }
}

pub fn load_wild02_binary(path: &Path) -> Result<(Wild02RuntimeState, f64)> {
    let t0 = Instant::now();
    let payload: PersistedWild02V1 = read_versioned_bin(path, MAGIC_WILD02, BIN_FORMAT_VERSION)?;
    let state = payload.into_runtime();
    Ok((state, t0.elapsed().as_secs_f64() * 1000.0))
}
