use std::{collections::BTreeMap, fs::File, io, path::Path};

use bytemuck::try_cast_slice;
use hashbrown::HashMap;
use memchr::memchr_iter;
use memmap2::{Mmap, MmapOptions};
use serde::{de::DeserializeOwned, Deserialize, Serialize};
use sha2::{Digest, Sha256};

pub const MAX_ROWS: usize = 100_000;
pub const MAX_DIMENSION: usize = 16_384;
pub const MAX_VECTOR_BYTES: usize = 256 * 1024 * 1024;
pub const MAX_OUTPUT_BYTES: usize = 64 * 1024 * 1024;

#[derive(Debug)]
pub enum Error {
    Io(io::Error),
    Json(serde_json::Error),
    Utf8,
    Layout(&'static str),
    Missing(String),
    Mismatch(String),
    Turbo(String),
}

impl From<io::Error> for Error {
    fn from(e: io::Error) -> Self {
        Self::Io(e)
    }
}
impl From<serde_json::Error> for Error {
    fn from(e: serde_json::Error) -> Self {
        Self::Json(e)
    }
}
impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Io(e) => write!(f, "I/O: {e}"),
            Self::Json(e) => write!(f, "JSON: {e}"),
            Self::Utf8 => write!(f, "invalid UTF-8"),
            Self::Layout(s) => write!(f, "invalid layout: {s}"),
            Self::Missing(s) => write!(f, "missing: {s}"),
            Self::Mismatch(s) => write!(f, "mismatch: {s}"),
            Self::Turbo(s) => write!(f, "TQ4: {s}"),
        }
    }
}
impl std::error::Error for Error {}

/// A read-only mapping whose file handle remains owned for the map lifetime.
/// The source copy is frozen; concurrent mutation is not part of this contract.
pub struct ReadMap {
    _file: File,
    map: Mmap,
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    let mut out = String::with_capacity(64);
    for b in digest {
        use std::fmt::Write;
        let _ = write!(out, "{b:02x}");
    }
    out
}
impl ReadMap {
    pub fn open(path: &Path, max_bytes: usize) -> Result<Self, Error> {
        let file = File::open(path)?;
        let len = usize::try_from(file.metadata()?.len())
            .map_err(|_| Error::Layout("file length overflow"))?;
        if len > max_bytes {
            return Err(Error::Layout("file exceeds admitted byte ceiling"));
        }
        // SAFETY: immutable campaign snapshot, map is read-only and the owning File is retained.
        let map = unsafe { MmapOptions::new().map(&file)? };
        Ok(Self { _file: file, map })
    }
    pub fn bytes(&self) -> &[u8] {
        &self.map
    }
}

pub fn read_jsonl<T: DeserializeOwned>(path: &Path, cap: usize) -> Result<Vec<T>, Error> {
    let map = ReadMap::open(path, cap)?;
    let bytes = map.bytes();
    let mut rows = Vec::new();
    let mut start = 0;
    for end in memchr_iter(b'\n', bytes) {
        parse_line(&bytes[start..end], &mut rows)?;
        start = end + 1;
    }
    if start < bytes.len() {
        parse_line(&bytes[start..], &mut rows)?;
    }
    Ok(rows)
}

fn parse_line<T: DeserializeOwned>(line: &[u8], out: &mut Vec<T>) -> Result<(), Error> {
    if line.iter().all(u8::is_ascii_whitespace) {
        return Ok(());
    }
    simdutf8::basic::from_utf8(line).map_err(|_| Error::Utf8)?;
    out.push(serde_json::from_slice(line)?);
    Ok(())
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct Object {
    pub resource_id: String,
    pub domain_id: String,
    pub local_id: String,
    pub revision_id: String,
    pub payload_sha256: String,
    pub split: String,
    pub access_tier: String,
}
#[derive(Clone, Debug, Deserialize)]
pub struct Endpoint {
    pub resource_id: String,
    pub revision_id: String,
}
#[derive(Clone, Debug, Deserialize)]
pub struct Relation {
    pub relation_id: String,
    pub relation_kind: String,
    pub from: Endpoint,
    pub to: Endpoint,
}
#[derive(Clone, Debug, Deserialize)]
pub struct VectorRow {
    pub domain_id: String,
    pub local_id: String,
    pub revision_id: String,
    pub row_index: usize,
}
#[derive(Clone, Debug, Deserialize)]
pub struct Candidate {
    pub resource_id: String,
    pub revision_id: String,
    pub path: Vec<PathEdge>,
}
#[derive(Clone, Debug, Deserialize)]
pub struct PathEdge {
    pub relation_id: String,
    pub relation_kind: String,
    pub from_resource_id: String,
    pub from_revision_id: String,
    pub to_resource_id: String,
    pub to_revision_id: String,
}
#[derive(Clone, Debug, Deserialize)]
pub struct Task {
    pub task_id: String,
    pub split: String,
    pub root_resource_id: String,
    pub path_kinds: Vec<String>,
    pub query_task_id: String,
    pub query_index: usize,
    pub top_k: usize,
    pub candidate_count: usize,
    pub candidates: Vec<Candidate>,
}
#[derive(Clone, Debug, Deserialize)]
pub struct TaskManifest {
    pub input_sha256: BTreeMap<String, String>,
    pub task_count: usize,
    pub tasks: Vec<Task>,
}
#[derive(Clone, Debug, Deserialize)]
pub struct Query {
    pub task_id: String,
    pub query_index: usize,
    pub query: String,
    pub top_k: usize,
}

pub struct Corpus {
    pub objects: Vec<Object>,
    pub object_index: HashMap<String, usize>,
    pub vector_rows: Vec<VectorRow>,
    vector_map: ReadMap,
    pub vector_count: usize,
    pub dimension: usize,
}

impl Corpus {
    pub fn load(root: &Path) -> Result<Self, Error> {
        let data = root.join("data/admission-bundle-v01");
        let objects: Vec<Object> = read_jsonl(&data.join("objects.jsonl"), 16 * 1024 * 1024)?;
        if objects.len() > MAX_ROWS {
            return Err(Error::Layout("row count exceeds ceiling"));
        }
        let object_index: HashMap<String, usize> = objects
            .iter()
            .enumerate()
            .map(|(i, o)| (o.resource_id.clone(), i))
            .collect();
        if object_index.len() != objects.len() {
            return Err(Error::Mismatch("duplicate canonical identity".into()));
        }
        let vector_rows: Vec<VectorRow> = read_jsonl(
            &data.join("vectors/vectors_manifest.jsonl"),
            16 * 1024 * 1024,
        )?;
        if vector_rows.len() != objects.len() {
            return Err(Error::Mismatch("vector/object row count".into()));
        }
        let vector_map = ReadMap::open(&data.join("vectors/vectors_f32.bin"), MAX_VECTOR_BYTES)?;
        if vector_map.bytes().len() % 4 != 0 {
            return Err(Error::Layout("unaligned f32 vector slab"));
        }
        if !cfg!(target_endian = "little") {
            return Err(Error::Layout("admitted raw f32 encoding is little-endian"));
        }
        let dimension = 768;
        if dimension > MAX_DIMENSION {
            return Err(Error::Layout("dimension exceeds ceiling"));
        }
        let vector_count = {
            let vectors: &[f32] =
                try_cast_slice(vector_map.bytes()).map_err(|_| Error::Layout("f32 slab cast"))?;
            if vectors.len()
                != objects
                    .len()
                    .checked_mul(dimension)
                    .ok_or(Error::Layout("dimension overflow"))?
            {
                return Err(Error::Mismatch("vector slab length".into()));
            }
            vectors.len()
        };
        for (i, row) in vector_rows.iter().enumerate() {
            if row.row_index != i {
                return Err(Error::Mismatch("noncanonical vector row order".into()));
            }
            let obj = objects.get(i).ok_or(Error::Layout("row index"))?;
            if row.domain_id != obj.domain_id
                || row.local_id != obj.local_id
                || row.revision_id != obj.revision_id
            {
                return Err(Error::Mismatch(format!("vector source binding at row {i}")));
            }
        }
        Ok(Self {
            objects,
            object_index,
            vector_rows,
            vector_map,
            vector_count,
            dimension,
        })
    }
    pub fn vector(&self, row: usize) -> &[f32] {
        let start = row * self.dimension;
        let all: &[f32] =
            try_cast_slice(self.vector_map.bytes()).expect("validated f32 mmap layout");
        &all[start..start + self.dimension]
    }
    pub fn vectors(&self) -> Result<&[f32], Error> {
        try_cast_slice(self.vector_map.bytes())
            .map_err(|_| Error::Layout("validated f32 mmap cast"))
    }
    pub fn row_for_id(&self, id: &str) -> Result<usize, Error> {
        self.object_index
            .get(id)
            .copied()
            .ok_or_else(|| Error::Missing(id.to_owned()))
    }
}

#[derive(Clone, Debug, Serialize)]
pub struct Hit {
    pub resource_id: String,
    pub row: usize,
    pub score_f64: f64,
}

pub fn dot_f64(a: &[f32], b: &[f32]) -> Result<f64, Error> {
    if a.len() != b.len() {
        return Err(Error::Layout("dot dimension mismatch"));
    }
    let mut sum = 0.0f64;
    for (&x, &y) in a.iter().zip(b) {
        sum += (x as f64) * (y as f64);
    }
    Ok(sum)
}

fn hit_order(a: &Hit, b: &Hit) -> std::cmp::Ordering {
    b.score_f64
        .total_cmp(&a.score_f64)
        .then_with(|| a.resource_id.cmp(&b.resource_id))
}

pub fn rank_rows(c: &Corpus, query: &[f32], rows: &[usize], k: usize) -> Result<Vec<Hit>, Error> {
    let mut out = Vec::with_capacity(k.min(rows.len()));
    let all: &[f32] = try_cast_slice(c.vector_map.bytes())
        .map_err(|_| Error::Layout("validated f32 mmap cast"))?;
    for &row in rows {
        let start = row
            .checked_mul(c.dimension)
            .ok_or(Error::Layout("vector offset overflow"))?;
        let end = start
            .checked_add(c.dimension)
            .ok_or(Error::Layout("vector end overflow"))?;
        let vector = all
            .get(start..end)
            .ok_or(Error::Layout("vector row out of range"))?;
        let score = dot_f64(vector, query)?;
        out.push(Hit {
            resource_id: c.objects[row].resource_id.clone(),
            row,
            score_f64: score,
        });
    }
    let limit = k.min(out.len());
    if limit < out.len() {
        out.select_nth_unstable_by(limit, hit_order);
        out.truncate(limit);
    }
    out.sort_by(hit_order);
    Ok(out)
}

/// Strong direct-scan control: touch and score every row, but retain only exact
/// matches to a frozen eligibility mask. This measures full numerical demand
/// without doing an unnecessary full-population sort.
pub fn scan_all_filtered_top1(
    c: &Corpus,
    query: &[f32],
    eligible_rows: &[usize],
) -> Result<Hit, Error> {
    let all: &[f32] = try_cast_slice(c.vector_map.bytes())
        .map_err(|_| Error::Layout("validated f32 mmap cast"))?;
    let mut mask = vec![0u8; c.objects.len()];
    for &row in eligible_rows {
        *mask
            .get_mut(row)
            .ok_or(Error::Layout("eligibility row out of range"))? = 1;
    }
    let mut best: Option<Hit> = None;
    for (row, obj) in c.objects.iter().enumerate() {
        let start = row
            .checked_mul(c.dimension)
            .ok_or(Error::Layout("vector offset overflow"))?;
        let end = start
            .checked_add(c.dimension)
            .ok_or(Error::Layout("vector end overflow"))?;
        let score = dot_f64(
            all.get(start..end)
                .ok_or(Error::Layout("vector row out of range"))?,
            query,
        )?;
        if mask[row] == 0 {
            continue;
        }
        let candidate = Hit {
            resource_id: obj.resource_id.clone(),
            row,
            score_f64: score,
        };
        if best
            .as_ref()
            .is_none_or(|old| hit_order(&candidate, old).is_lt())
        {
            best = Some(candidate);
        }
    }
    best.ok_or(Error::Layout("direct scan found no eligible row"))
}

#[derive(Clone)]
struct CompactEdge {
    from: usize,
    to: usize,
    id: String,
    kind: String,
}
pub struct CsrGraph {
    offsets: Vec<usize>,
    edges: Vec<CompactEdge>,
    source_relation_count: usize,
}
impl CsrGraph {
    pub fn load(root: &Path, c: &Corpus) -> Result<Self, Error> {
        let rels: Vec<Relation> = read_jsonl(
            &root.join("data/admission-bundle-v01/relationships.jsonl"),
            16 * 1024 * 1024,
        )?;
        let source_relation_count = rels.len();
        let mut edges = Vec::with_capacity(rels.len());
        for r in rels {
            let (Some(&from), Some(&to)) = (
                c.object_index.get(&r.from.resource_id),
                c.object_index.get(&r.to.resource_id),
            ) else {
                continue;
            };
            let a = &c.objects[from];
            let b = &c.objects[to];
            if a.access_tier != "domain_shared"
                || b.access_tier != "domain_shared"
                || a.split != b.split
                || a.revision_id != r.from.revision_id
                || b.revision_id != r.to.revision_id
            {
                continue;
            }
            edges.push(CompactEdge {
                from,
                to,
                id: r.relation_id,
                kind: r.relation_kind,
            });
        }
        edges.sort_by(|a, b| a.from.cmp(&b.from).then_with(|| a.id.cmp(&b.id)));
        let mut offsets = vec![0usize; c.objects.len() + 1];
        for e in &edges {
            offsets[e.from + 1] += 1;
        }
        for i in 1..offsets.len() {
            offsets[i] += offsets[i - 1];
        }
        Ok(Self {
            offsets,
            edges,
            source_relation_count,
        })
    }
    fn outgoing(&self, node: usize) -> &[CompactEdge] {
        &self.edges[self.offsets[node]..self.offsets[node + 1]]
    }
    pub fn edge_count(&self) -> usize {
        self.edges.len()
    }
    pub fn source_relation_count(&self) -> usize {
        self.source_relation_count
    }
    pub fn validate_task(&self, c: &Corpus, t: &Task) -> Result<(Vec<usize>, usize), Error> {
        if t.path_kinds.len() != 2 || t.top_k != 1 {
            return Err(Error::Layout("task path/top-k contract"));
        }
        let root = c.row_for_id(&t.root_resource_id)?;
        let mut actual = HashMap::<usize, Vec<[&CompactEdge; 2]>>::new();
        let first_edges = self.outgoing(root);
        let mut edge_visits = first_edges.len();
        for e1 in first_edges.iter().filter(|e| e.kind == t.path_kinds[0]) {
            let second_edges = self.outgoing(e1.to);
            edge_visits = edge_visits
                .checked_add(second_edges.len())
                .ok_or(Error::Layout("edge visit overflow"))?;
            for e2 in second_edges.iter().filter(|e| e.kind == t.path_kinds[1]) {
                if e2.to != root {
                    actual.entry(e2.to).or_default().push([e1, e2]);
                }
            }
        }
        let mut candidate_rows = Vec::with_capacity(t.candidates.len());
        for cand in &t.candidates {
            let row = c.row_for_id(&cand.resource_id)?;
            let obj = &c.objects[row];
            if obj.revision_id != cand.revision_id || obj.split != t.split {
                return Err(Error::Mismatch(format!(
                    "task candidate identity/revision {}",
                    cand.resource_id
                )));
            }
            let paths = actual.get(&row).ok_or_else(|| {
                Error::Mismatch(format!("candidate outside typed path {}", cand.resource_id))
            })?;
            if cand.path.len() != 2 {
                return Err(Error::Layout("candidate witness path length"));
            }
            let recorded = &cand.path[0];
            if !paths.iter().any(|pair| {
                pair[0].id == recorded.relation_id && pair[1].id == cand.path[1].relation_id
            }) {
                return Err(Error::Mismatch(format!(
                    "path witness {}",
                    cand.resource_id
                )));
            }
            candidate_rows.push(row);
        }
        let mut actual_rows: Vec<usize> = actual.keys().copied().collect();
        actual_rows.sort_by(|a, b| c.objects[*a].resource_id.cmp(&c.objects[*b].resource_id));
        let mut recorded = candidate_rows.clone();
        recorded.sort_by(|a, b| c.objects[*a].resource_id.cmp(&c.objects[*b].resource_id));
        if actual_rows != recorded || t.candidate_count != recorded.len() {
            return Err(Error::Mismatch(format!(
                "frozen task closure {}",
                t.task_id
            )));
        }
        Ok((candidate_rows, edge_visits))
    }
}

#[derive(Clone, Debug, Serialize)]
pub struct NumericalTaskResult {
    pub task_id: String,
    pub exact_top10: Vec<Hit>,
    pub first_breath_exact_top10: Vec<phoenix_turboquant::SearchHit>,
    pub tq4_top64_recall_at10: usize,
    pub first_breath_tq4_top64_recall_at10: usize,
    pub tq4_top64_rows: Vec<usize>,
    pub tq4_top64_hits: Vec<phoenix_turboquant::SearchHit>,
    pub tq4_reranked_top10: Vec<Hit>,
    pub first_breath_tq4_reranked_top10: Vec<phoenix_turboquant::SearchHit>,
}
#[derive(Clone, Debug, Serialize)]
pub struct CooperativeTaskResult {
    pub task_id: String,
    pub split: String,
    pub candidate_count: usize,
    pub structural_edge_visits: usize,
    pub graph_resolution_ns: u128,
    pub candidate_exact_ns: u128,
    pub direct_exact_filter_ns: u128,
    pub candidate_witnesses: Vec<CandidateWitness>,
    pub exact_dot_ops: usize,
    pub direct_filter_dot_ops: usize,
    pub joint_top1: Hit,
    pub direct_after_filter_top1: Hit,
    pub parity: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct CandidateWitness {
    pub resource_id: String,
    pub revision_id: String,
    pub relation_ids: [String; 2],
    pub relation_kinds: [String; 2],
}

pub fn query_slice(bytes: &[u8], dim: usize, index: usize) -> Result<&[f32], Error> {
    let all: &[f32] = try_cast_slice(bytes).map_err(|_| Error::Layout("query f32 cast"))?;
    let n = all.len() / dim;
    if index >= n || all.len() != n * dim {
        return Err(Error::Layout("query index/shape"));
    }
    Ok(&all[index * dim..(index + 1) * dim])
}

pub fn run_task(
    c: &Corpus,
    g: &CsrGraph,
    t: &Task,
    q: &[f32],
) -> Result<CooperativeTaskResult, Error> {
    let structural_start = std::time::Instant::now();
    let (rows, edge_visits) = g.validate_task(c, t)?;
    let graph_resolution_ns = structural_start.elapsed().as_nanos();
    let candidate_start = std::time::Instant::now();
    let joint = rank_rows(c, q, &rows, 1)?
        .into_iter()
        .next()
        .ok_or(Error::Layout("empty task candidate"))?;
    let candidate_exact_ns = candidate_start.elapsed().as_nanos();
    let direct_start = std::time::Instant::now();
    let direct = scan_all_filtered_top1(c, q, &rows)?;
    let direct_exact_filter_ns = direct_start.elapsed().as_nanos();
    Ok(CooperativeTaskResult {
        task_id: t.task_id.clone(),
        split: t.split.clone(),
        candidate_count: rows.len(),
        structural_edge_visits: edge_visits,
        graph_resolution_ns,
        candidate_exact_ns,
        direct_exact_filter_ns,
        candidate_witnesses: t
            .candidates
            .iter()
            .map(|cand| CandidateWitness {
                resource_id: cand.resource_id.clone(),
                revision_id: cand.revision_id.clone(),
                relation_ids: [
                    cand.path[0].relation_id.clone(),
                    cand.path[1].relation_id.clone(),
                ],
                relation_kinds: [
                    cand.path[0].relation_kind.clone(),
                    cand.path[1].relation_kind.clone(),
                ],
            })
            .collect(),
        exact_dot_ops: rows.len(),
        direct_filter_dot_ops: c.objects.len(),
        parity: joint.resource_id == direct.resource_id,
        joint_top1: joint,
        direct_after_filter_top1: direct,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn f64_dot_uses_full_input_and_checks_shape() {
        assert_eq!(dot_f64(&[1.0, 2.0], &[3.0, 4.0]).unwrap(), 11.0);
        assert!(dot_f64(&[1.0], &[]).is_err());
    }
    #[test]
    fn deterministic_tie_uses_canonical_identity() {
        use std::{
            fs,
            time::{SystemTime, UNIX_EPOCH},
        };
        let tick = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let path = std::env::temp_dir().join(format!("wbii-test-{tick}.bin"));
        let mut bytes = Vec::new();
        bytes.extend_from_slice(&1.0f32.to_le_bytes());
        bytes.extend_from_slice(&1.0f32.to_le_bytes());
        fs::write(&path, &bytes).unwrap();
        let map = ReadMap::open(&path, 1024).unwrap();
        let c = Corpus {
            objects: vec![obj("z"), obj("a")],
            object_index: HashMap::new(),
            vector_rows: vec![],
            vector_map: map,
            vector_count: 2,
            dimension: 1,
        };
        let h = rank_rows(&c, &[1.0], &[0, 1], 2).unwrap();
        assert_eq!(h[0].resource_id, "a");
        drop(c);
        fs::remove_file(path).unwrap();
    }
    fn obj(id: &str) -> Object {
        Object {
            resource_id: id.into(),
            domain_id: "notebook".into(),
            local_id: id.into(),
            revision_id: "r".into(),
            payload_sha256: "0".into(),
            split: "DEV".into(),
            access_tier: "domain_shared".into(),
        }
    }
}
