use hashbrown::HashSet;
use memchr::memchr_iter;
use memmap2::{Mmap, MmapOptions};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::fs::File;
use std::mem::size_of;
use std::path::{Component, Path, PathBuf};
use zerocopy::{FromBytes, Immutable, IntoBytes, KnownLayout, Unaligned};

pub const MAX_MAPPED_FIXTURE_BYTES: usize = 64 * 1024 * 1024;
pub const MAX_MODELED_WORKING_SET_BYTES: usize = 512 * 1024 * 1024;
pub const DIMENSION: usize = 32;
const MAGIC: [u8; 8] = *b"GF06POP1";

#[repr(C)]
#[derive(Clone, Copy, Debug, FromBytes, IntoBytes, Immutable, KnownLayout)]
struct Header {
    magic: [u8; 8],
    version: u32,
    role: u32,
    generation: u32,
    object_count: u32,
    edge_count: u32,
    consumer_count: u32,
    dimension: u32,
}

#[repr(C, packed)]
#[derive(Clone, Copy, FromBytes, IntoBytes, Immutable, KnownLayout, Unaligned)]
pub struct NodeRecord {
    pub object_id: u64,
    pub values: [i16; DIMENSION],
    pub visibility_mask: u8,
    pub flags: u8,
    reserved: [u8; 6],
}

#[repr(C)]
#[derive(Clone, Copy, FromBytes, IntoBytes, Immutable, KnownLayout)]
pub struct EdgeRecord {
    pub from: u32,
    pub to: u32,
    pub relation: u16,
    pub flags: u16,
    pub source_id: u32,
}

#[repr(C)]
#[derive(Clone, Copy, FromBytes, IntoBytes, Immutable, KnownLayout)]
pub struct ConsumerRecord {
    pub consumer_id: u32,
    pub root: u32,
    pub query: [i16; DIMENSION],
    pub visibility_bit: u8,
    pub relation_mask: u8,
    pub k: u8,
    pub score_contract: u8,
}

#[derive(Clone, Debug, Deserialize, PartialEq, Eq)]
pub struct IndexEntry {
    pub role: String,
    pub generation: serde_json::Value,
    pub source_snapshot_id: String,
    pub file: String,
    pub sha256: String,
    pub bytes: usize,
    pub objects: usize,
    pub typed_relations: usize,
    pub consumers: usize,
    pub dimension: usize,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum LoadError {
    Io(String),
    InvalidIndex(&'static str),
    InvalidPath,
    OversizedFixture,
    HashMismatch,
    InvalidHeader(&'static str),
    InvalidCounts,
    InvalidRecords(&'static str),
    Allocation,
}

impl std::fmt::Display for LoadError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for LoadError {}

pub fn read_population_index(path: &Path) -> Result<Vec<IndexEntry>, LoadError> {
    let file = File::open(path).map_err(|e| LoadError::Io(e.to_string()))?;
    let len = usize::try_from(
        file.metadata()
            .map_err(|e| LoadError::Io(e.to_string()))?
            .len(),
    )
    .map_err(|_| LoadError::InvalidIndex("index length overflow"))?;
    if len == 0 || len > 2 * 1024 * 1024 {
        return Err(LoadError::InvalidIndex("index size outside admitted range"));
    }
    let map = unsafe { MmapOptions::new().map(&file) }.map_err(|e| LoadError::Io(e.to_string()))?;
    if map.len() != len || map.last() != Some(&b'\n') {
        return Err(LoadError::InvalidIndex(
            "index is incomplete or lacks final newline",
        ));
    }

    let mut entries = Vec::new();
    entries
        .try_reserve_exact(memchr_iter(b'\n', &map).count())
        .map_err(|_| LoadError::Allocation)?;
    let mut start = 0usize;
    for end in memchr_iter(b'\n', &map) {
        if end == start {
            return Err(LoadError::InvalidIndex("empty JSONL row"));
        }
        let entry: IndexEntry = serde_json::from_slice(&map[start..end])
            .map_err(|_| LoadError::InvalidIndex("invalid JSONL record"))?;
        validate_index_entry(&entry)?;
        entries.push(entry);
        start = end + 1;
    }
    if start != map.len() || entries.is_empty() {
        return Err(LoadError::InvalidIndex("incomplete JSONL index"));
    }
    Ok(entries)
}

fn validate_index_entry(entry: &IndexEntry) -> Result<(), LoadError> {
    if entry.sha256.len() != 64
        || !entry.sha256.bytes().all(|b| b.is_ascii_hexdigit())
        || entry.source_snapshot_id.is_empty()
        || entry.file.is_empty()
    {
        return Err(LoadError::InvalidIndex("missing identity or digest"));
    }
    Ok(())
}

pub struct MappedPopulation {
    map: Mmap,
    pub role: String,
    pub generation: u32,
    pub source_snapshot_id: String,
    pub sha256: String,
    header: Header,
    node_offset: usize,
    edge_offset: usize,
    consumer_offset: usize,
}

impl MappedPopulation {
    pub fn open(root: &Path, entry: &IndexEntry) -> Result<Self, LoadError> {
        let relative = Path::new(&entry.file);
        if relative
            .components()
            .any(|c| !matches!(c, Component::Normal(_)))
        {
            return Err(LoadError::InvalidPath);
        }
        let path: PathBuf = root.join(relative);
        let meta = std::fs::metadata(&path).map_err(|e| LoadError::Io(e.to_string()))?;
        let len = usize::try_from(meta.len()).map_err(|_| LoadError::InvalidCounts)?;
        if len != entry.bytes || len > MAX_MAPPED_FIXTURE_BYTES {
            return Err(LoadError::OversizedFixture);
        }
        let file = File::open(&path).map_err(|e| LoadError::Io(e.to_string()))?;
        let map =
            unsafe { MmapOptions::new().map(&file) }.map_err(|e| LoadError::Io(e.to_string()))?;
        if map.len() != len {
            return Err(LoadError::InvalidCounts);
        }
        let digest = format!("{:x}", Sha256::digest(&map[..]));
        if !digest.eq_ignore_ascii_case(&entry.sha256) {
            return Err(LoadError::HashMismatch);
        }
        if len < size_of::<Header>() {
            return Err(LoadError::InvalidHeader("short header"));
        }
        let header = Header::read_from_bytes(&map[..size_of::<Header>()])
            .map_err(|_| LoadError::InvalidHeader("header layout"))?;
        if header.magic != MAGIC || header.version != 1 || header.dimension as usize != DIMENSION {
            return Err(LoadError::InvalidHeader("magic, version, or dimension"));
        }
        let role = role_name(header.role).ok_or(LoadError::InvalidHeader("role code"))?;
        let generation = header.generation;
        if entry.role != role || entry.generation.as_u64() != Some(u64::from(generation)) {
            return Err(LoadError::InvalidHeader("index/header identity mismatch"));
        }
        if entry.objects != header.object_count as usize
            || entry.typed_relations != header.edge_count as usize
            || entry.consumers != header.consumer_count as usize
            || entry.dimension != DIMENSION
        {
            return Err(LoadError::InvalidCounts);
        }
        let node_offset = size_of::<Header>();
        let edge_offset = node_offset
            .checked_add(
                (header.object_count as usize)
                    .checked_mul(size_of::<NodeRecord>())
                    .ok_or(LoadError::InvalidCounts)?,
            )
            .ok_or(LoadError::InvalidCounts)?;
        let consumer_offset = edge_offset
            .checked_add(
                (header.edge_count as usize)
                    .checked_mul(size_of::<EdgeRecord>())
                    .ok_or(LoadError::InvalidCounts)?,
            )
            .ok_or(LoadError::InvalidCounts)?;
        let expected_len = consumer_offset
            .checked_add(
                (header.consumer_count as usize)
                    .checked_mul(size_of::<ConsumerRecord>())
                    .ok_or(LoadError::InvalidCounts)?,
            )
            .ok_or(LoadError::InvalidCounts)?;
        if expected_len != len {
            return Err(LoadError::InvalidCounts);
        }
        let result = Self {
            map,
            role: role.to_string(),
            generation,
            source_snapshot_id: entry.source_snapshot_id.clone(),
            sha256: digest,
            header,
            node_offset,
            edge_offset,
            consumer_offset,
        };
        result.validate_records()?;
        Ok(result)
    }

    pub fn object_count(&self) -> usize {
        self.header.object_count as usize
    }

    pub fn edge_count(&self) -> usize {
        self.header.edge_count as usize
    }

    pub fn consumer_count(&self) -> usize {
        self.header.consumer_count as usize
    }

    pub fn mapped_bytes(&self) -> usize {
        self.map.len()
    }

    pub fn nodes(&self) -> &[NodeRecord] {
        let n = self.object_count();
        let bytes = &self.map[self.node_offset..self.edge_offset];
        <[NodeRecord]>::ref_from_bytes(bytes)
            .expect("validated node block has the recorded layout")
            .get(..n)
            .expect("validated node count")
    }

    pub fn edges(&self) -> &[EdgeRecord] {
        let bytes = &self.map[self.edge_offset..self.consumer_offset];
        <[EdgeRecord]>::ref_from_bytes(bytes)
            .expect("validated edge block has the recorded layout")
            .get(..self.edge_count())
            .expect("validated edge count")
    }

    pub fn consumers(&self) -> &[ConsumerRecord] {
        let bytes = &self.map[self.consumer_offset..];
        <[ConsumerRecord]>::ref_from_bytes(bytes)
            .expect("validated consumer block has the recorded layout")
            .get(..self.consumer_count())
            .expect("validated consumer count")
    }

    fn validate_records(&self) -> Result<(), LoadError> {
        if self.object_count() == 0 || self.consumer_count() == 0 || self.consumer_count() > 4 {
            return Err(LoadError::InvalidRecords("population counts"));
        }
        let mut object_ids = HashSet::new();
        object_ids
            .try_reserve(self.object_count())
            .map_err(|_| LoadError::Allocation)?;
        for node in self.nodes() {
            let id = node.object_id;
            let values = node.values;
            let visibility = node.visibility_mask;
            let flags = node.flags;
            if id == 0 || !object_ids.insert(id) || flags != 0 {
                return Err(LoadError::InvalidRecords(
                    "duplicate identity or node flags",
                ));
            }
            if visibility == 0
                || visibility & !0x0F != 0
                || values.iter().any(|&x| !(-16..=16).contains(&x))
            {
                return Err(LoadError::InvalidRecords("visibility or vector bounds"));
            }
        }
        let mut source_ids = HashSet::new();
        let mut edge_keys = HashSet::new();
        source_ids
            .try_reserve(self.edge_count())
            .map_err(|_| LoadError::Allocation)?;
        edge_keys
            .try_reserve(self.edge_count())
            .map_err(|_| LoadError::Allocation)?;
        for edge in self.edges() {
            if edge.from as usize >= self.object_count()
                || edge.to as usize >= self.object_count()
                || edge.from == edge.to
                || !(1..=4).contains(&edge.relation)
                || edge.flags != 0
                || !source_ids.insert(edge.source_id)
                || !edge_keys.insert((edge.from, edge.to, edge.relation))
            {
                return Err(LoadError::InvalidRecords(
                    "edge identity, endpoint, type, or duplication",
                ));
            }
        }
        let mut consumer_ids = HashSet::new();
        consumer_ids
            .try_reserve(self.consumer_count())
            .map_err(|_| LoadError::Allocation)?;
        for consumer in self.consumers() {
            let id = consumer.consumer_id;
            let root = consumer.root as usize;
            let bit = consumer.visibility_bit;
            let query = consumer.query;
            if id >= 4
                || root >= self.object_count()
                || !consumer_ids.insert(id)
                || !matches!(bit, 1 | 2 | 4 | 8)
                || consumer.relation_mask == 0
                || consumer.relation_mask & !0x0F != 0
                || consumer.k == 0
                || consumer.score_contract != 1
                || self.nodes()[root].visibility_mask & bit == 0
                || query.iter().any(|&x| !(-16..=16).contains(&x))
            {
                return Err(LoadError::InvalidRecords("consumer contract"));
            }
        }
        if consumer_ids.len() != 4 {
            return Err(LoadError::InvalidRecords("expected four consumers"));
        }
        if self.nodes().iter().any(|node| node.reserved != [0; 6]) {
            return Err(LoadError::InvalidRecords("nonzero reserved bytes"));
        }
        if !is_dag(self.object_count(), self.edges()) {
            return Err(LoadError::InvalidRecords("cycle in declared DAG"));
        }
        Ok(())
    }
}

fn role_name(code: u32) -> Option<&'static str> {
    match code {
        1 => Some("DEV"),
        2 => Some("SELECT"),
        3 => Some("STRESS"),
        _ => None,
    }
}

pub fn is_dag(node_count: usize, edges: &[EdgeRecord]) -> bool {
    let mut indegree = vec![0usize; node_count];
    let mut out = vec![Vec::new(); node_count];
    for edge in edges {
        indegree[edge.to as usize] += 1;
        out[edge.from as usize].push(edge.to as usize);
    }
    let mut queue = Vec::with_capacity(node_count);
    for (i, &d) in indegree.iter().enumerate() {
        if d == 0 {
            queue.push(i);
        }
    }
    let mut cursor = 0;
    let mut visited = 0;
    while cursor < queue.len() {
        let node = queue[cursor];
        cursor += 1;
        visited += 1;
        for &to in &out[node] {
            indegree[to] -= 1;
            if indegree[to] == 0 {
                queue.push(to);
            }
        }
    }
    visited == node_count
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;
    use std::sync::atomic::{AtomicUsize, Ordering};

    static NEXT: AtomicUsize = AtomicUsize::new(0);

    fn root() -> PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../..")
    }

    fn dev_entry() -> IndexEntry {
        let workspace = root();
        let entries =
            read_population_index(&workspace.join("data/fixtures/POPULATION-INDEX-GF06-V01.jsonl"))
                .unwrap();
        entries
            .into_iter()
            .find(|entry| entry.role == "DEV" && entry.generation.as_u64() == Some(0))
            .unwrap()
    }

    fn temp_file() -> (PathBuf, String) {
        let relative = format!(
            "data/fixtures/gf06-loader-test-{}-{}.bin",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        );
        (root().join(&relative), relative)
    }

    #[test]
    fn loader_rejects_path_escape_hash_mismatch_and_truncation() {
        let mut entry = dev_entry();
        entry.file = "../Cargo.toml".into();
        assert!(matches!(
            MappedPopulation::open(&root(), &entry),
            Err(LoadError::InvalidPath)
        ));

        let original = dev_entry();
        let source = root().join(&original.file);
        let bytes = std::fs::read(&source).unwrap();
        let (path, relative) = temp_file();
        entry = original.clone();
        entry.file = relative.clone();
        let mut changed = bytes.clone();
        changed[0] ^= 1;
        std::fs::File::create(&path)
            .unwrap()
            .write_all(&changed)
            .unwrap();
        assert!(matches!(
            MappedPopulation::open(&root(), &entry),
            Err(LoadError::HashMismatch)
        ));

        let short = &bytes[..size_of::<Header>()];
        std::fs::File::create(&path)
            .unwrap()
            .write_all(short)
            .unwrap();
        entry.bytes = short.len();
        entry.sha256 = format!("{:x}", Sha256::digest(short));
        assert!(matches!(
            MappedPopulation::open(&root(), &entry),
            Err(LoadError::InvalidCounts)
        ));
        std::fs::remove_file(path).unwrap();
    }

    #[test]
    fn loader_validates_a_frozen_population_by_hash_and_generation() {
        let entry = dev_entry();
        let population = MappedPopulation::open(&root(), &entry).unwrap();
        assert_eq!(population.role, "DEV");
        assert_eq!(population.generation, 0);
        assert_eq!(population.object_count(), 128);
        assert_eq!(population.edge_count(), 860);
        assert_eq!(population.sha256, entry.sha256);
    }

    #[test]
    fn interrupted_jsonl_index_is_rejected_before_entry_use() {
        let path = std::env::temp_dir().join(format!(
            "gf06-index-interrupted-{}-{}.jsonl",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        std::fs::File::create(&path)
            .unwrap()
            .write_all(br#"{"role":"DEV""#)
            .unwrap();
        assert!(matches!(
            read_population_index(&path),
            Err(LoadError::InvalidIndex(_))
        ));
        std::fs::remove_file(path).unwrap();
    }
}
