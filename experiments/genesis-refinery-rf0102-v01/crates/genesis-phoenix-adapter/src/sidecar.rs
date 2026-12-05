use std::fs::{self, File, OpenOptions};
use std::io::{BufReader, BufWriter, Read, Write};
use std::ops::ControlFlow;
use std::path::{Path, PathBuf};

use genesis_graph::{
    FlatCsrView, GraphEdge, GraphProviderError, ReadOnlyGraphProvider, EDGE_RECORD_BYTES,
};
use genesis_types::{
    AuthoritySnapshotBinding, Blake3Digest, EdgeId, GraphSnapshotBinding, NodeId,
    PinnedQueryEnvironment, RelationType,
};
use memmap2::{Mmap, MmapOptions};
use sha2::{Digest, Sha256};

use super::{Pgg2Binding, Pgg2Error, Pgg2Fixture, ReviewAuthorityBinding};

const CSR_MAGIC: [u8; 8] = *b"GENCSR01";
const CSR_VERSION: u32 = 1;
const CSR_HEADER_BYTES: usize = 208;
pub const CSR_SIDECAR_EXTENSION: &str = "gcsr";
#[derive(Clone, Debug, Eq, PartialEq)]
pub struct SidecarReceipt {
    pub path: PathBuf,
    pub file_sha256: [u8; 32],
    pub payload_blake3: [u8; 32],
    pub bytes: u64,
}

/// Write a new immutable CSR sidecar. Existing files are never replaced.
pub fn build_csr_sidecar_new(
    fixture: &Pgg2Fixture,
    path: impl AsRef<Path>,
) -> Result<SidecarReceipt, Pgg2Error> {
    write_csr_sidecar_new(fixture.binding, &fixture.nodes, &fixture.edges, path)
}

fn write_csr_sidecar_new(
    binding: Pgg2Binding,
    nodes: &[NodeId],
    edges: &[GraphEdge],
    path: impl AsRef<Path>,
) -> Result<SidecarReceipt, Pgg2Error> {
    let path = path.as_ref();
    if path.exists() {
        return Err(Pgg2Error::SidecarExists);
    }
    let payload = encode_csr_payload(nodes, edges)?;
    let mut payload_hasher = blake3::Hasher::new();
    payload_hasher.update(&payload.nodes);
    payload_hasher.update(&payload.offsets);
    payload_hasher.update(&payload.edges);
    let payload_blake3 = *payload_hasher.finalize().as_bytes();
    let header = encode_sidecar_header(
        binding,
        nodes.len() as u64,
        edges.len() as u64,
        payload_blake3,
    );

    let file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(path)
        .map_err(|error| {
            if error.kind() == std::io::ErrorKind::AlreadyExists {
                Pgg2Error::SidecarExists
            } else {
                Pgg2Error::Io
            }
        })?;
    let write_result = (|| {
        let mut writer = BufWriter::new(file);
        writer.write_all(&header)?;
        writer.write_all(&payload.nodes)?;
        writer.write_all(&payload.offsets)?;
        writer.write_all(&payload.edges)?;
        writer.flush()?;
        writer.get_ref().sync_all()?;
        Ok::<(), std::io::Error>(())
    })();
    if write_result.is_err() {
        let _ = fs::remove_file(path);
        return Err(Pgg2Error::Io);
    }
    let file_sha256 = sha256_file(path).map_err(|_| Pgg2Error::Io)?;
    let bytes = fs::metadata(path).map_err(|_| Pgg2Error::Io)?.len();
    Ok(SidecarReceipt {
        path: path.to_path_buf(),
        file_sha256,
        payload_blake3,
        bytes,
    })
}

/// Read-only mapped sidecar. The checksum and flat-CSR shape are validated once at open.
pub struct Pgg2Sidecar {
    mmap: Mmap,
    node_count: usize,
    edge_count: usize,
    node_start: usize,
    offset_start: usize,
    edge_start: usize,
    binding: Pgg2Binding,
    file_sha256: [u8; 32],
}

impl Pgg2Sidecar {
    pub fn open(
        path: impl AsRef<Path>,
        expected: Pgg2Binding,
        expected_file_sha256: [u8; 32],
    ) -> Result<Self, Pgg2Error> {
        let path = path.as_ref();
        let file = File::open(path).map_err(|_| Pgg2Error::Io)?;
        // SAFETY: the sidecar is mapped read-only and the map remains owned by this value. Its
        // complete byte structure, checksums, offsets, endpoints, and edge order are validated
        // below before any typed graph data is exposed. The format contract requires immutable
        // files after publication, matching Phoenix's verified-generation contract.
        let mmap = unsafe { MmapOptions::new().map(&file).map_err(|_| Pgg2Error::Io)? };
        if mmap.len() < CSR_HEADER_BYTES || mmap[..8] != CSR_MAGIC {
            return Err(Pgg2Error::InvalidSidecar);
        }
        let version = read_u32(&mmap, 8).ok_or(Pgg2Error::InvalidSidecar)?;
        let header_bytes = read_u32(&mmap, 12).ok_or(Pgg2Error::InvalidSidecar)? as usize;
        if version != CSR_VERSION || header_bytes != CSR_HEADER_BYTES {
            return Err(Pgg2Error::InvalidSidecar);
        }
        let node_count = usize::try_from(read_u64(&mmap, 16).ok_or(Pgg2Error::InvalidSidecar)?)
            .map_err(|_| Pgg2Error::InvalidSidecar)?;
        let edge_count = usize::try_from(read_u64(&mmap, 24).ok_or(Pgg2Error::InvalidSidecar)?)
            .map_err(|_| Pgg2Error::InvalidSidecar)?;
        let binding = decode_binding(&mmap)?;
        let payload_hash = array32(&mmap, 160).ok_or(Pgg2Error::InvalidSidecar)?;
        if binding != expected {
            return Err(Pgg2Error::SidecarBindingMismatch);
        }
        let node_start = CSR_HEADER_BYTES;
        let node_len = node_count.checked_mul(8).ok_or(Pgg2Error::InvalidSidecar)?;
        let offset_start = node_start
            .checked_add(node_len)
            .ok_or(Pgg2Error::InvalidSidecar)?;
        let offset_len = node_count
            .checked_add(1)
            .and_then(|count| count.checked_mul(8))
            .ok_or(Pgg2Error::InvalidSidecar)?;
        let edge_start = offset_start
            .checked_add(offset_len)
            .ok_or(Pgg2Error::InvalidSidecar)?;
        let edge_len = edge_count
            .checked_mul(EDGE_RECORD_BYTES)
            .ok_or(Pgg2Error::InvalidSidecar)?;
        if edge_start.checked_add(edge_len) != Some(mmap.len()) {
            return Err(Pgg2Error::InvalidSidecar);
        }
        let payload = &mmap[CSR_HEADER_BYTES..];
        if *blake3::hash(payload).as_bytes() != payload_hash {
            return Err(Pgg2Error::InvalidSidecar);
        }
        let nodes = &mmap[node_start..offset_start];
        if Sha256::digest(nodes).as_slice() != binding.node_mapping_sha256 {
            return Err(Pgg2Error::InvalidSidecar);
        }
        let environment = binding.environment;
        FlatCsrView::new_bound(
            nodes,
            &mmap[offset_start..edge_start],
            &mmap[edge_start..],
            Some(environment),
        )
        .map_err(|_| Pgg2Error::InvalidSidecar)?;
        let file_sha256: [u8; 32] = Sha256::digest(&mmap[..]).into();
        if file_sha256 != expected_file_sha256 {
            return Err(Pgg2Error::InvalidSidecar);
        }
        Ok(Self {
            mmap,
            node_count,
            edge_count,
            node_start,
            offset_start,
            edge_start,
            binding,
            file_sha256,
        })
    }

    pub fn binding(&self) -> Pgg2Binding {
        self.binding
    }

    pub fn node_count(&self) -> usize {
        self.node_count
    }

    pub fn edge_count(&self) -> usize {
        self.edge_count
    }

    pub fn file_sha256(&self) -> [u8; 32] {
        self.file_sha256
    }

    fn node(&self, index: usize) -> u64 {
        read_u64(&self.mmap, self.node_start + index * 8).expect("validated mapped node")
    }

    fn offset(&self, index: usize) -> u64 {
        read_u64(&self.mmap, self.offset_start + index * 8).expect("validated mapped offset")
    }

    fn node_index(&self, id: u64) -> Option<usize> {
        let mut low = 0usize;
        let mut high = self.node_count;
        while low < high {
            let middle = low + (high - low) / 2;
            match self.node(middle).cmp(&id) {
                std::cmp::Ordering::Less => low = middle + 1,
                std::cmp::Ordering::Greater => high = middle,
                std::cmp::Ordering::Equal => return Some(middle),
            }
        }
        None
    }

    fn edge(&self, from: NodeId, index: usize) -> Result<GraphEdge, GraphProviderError> {
        let start = self.edge_start + index * EDGE_RECORD_BYTES;
        let bytes = self
            .mmap
            .get(start..start + EDGE_RECORD_BYTES)
            .ok_or(GraphProviderError::CorruptSnapshot)?;
        let to = u64::from_le_bytes(bytes[0..8].try_into().expect("validated edge width"));
        let edge_id = u64::from_le_bytes(bytes[8..16].try_into().expect("validated edge width"));
        let tag = u16::from_le_bytes(bytes[16..18].try_into().expect("validated edge width"));
        let payload = u16::from_le_bytes(bytes[18..20].try_into().expect("validated edge width"));
        let relation =
            relation_from_tag(tag, payload).ok_or(GraphProviderError::CorruptSnapshot)?;
        Ok(GraphEdge {
            from,
            to: NodeId(to),
            edge_id: EdgeId(edge_id),
            relation,
        })
    }
}

impl ReadOnlyGraphProvider for Pgg2Sidecar {
    fn for_each_outgoing<F>(&self, node: NodeId, mut visitor: F) -> Result<(), GraphProviderError>
    where
        F: FnMut(GraphEdge) -> ControlFlow<()>,
    {
        let Some(index) = self.node_index(node.0) else {
            return Ok(());
        };
        for edge_index in self.offset(index) as usize..self.offset(index + 1) as usize {
            if visitor(self.edge(node, edge_index)?).is_break() {
                break;
            }
        }
        Ok(())
    }

    fn query_environment(&self) -> Option<PinnedQueryEnvironment> {
        Some(self.binding.environment)
    }

    fn out_degree_hint(&self, node: NodeId) -> Option<u32> {
        let index = self.node_index(node.0)?;
        Some((self.offset(index + 1) - self.offset(index)) as u32)
    }
}

struct EncodedCsrPayload {
    nodes: Vec<u8>,
    offsets: Vec<u8>,
    edges: Vec<u8>,
}

fn encode_csr_payload(
    nodes: &[NodeId],
    edges: &[GraphEdge],
) -> Result<EncodedCsrPayload, Pgg2Error> {
    let mut node_bytes = Vec::with_capacity(nodes.len() * 8);
    for node in nodes {
        node_bytes.extend_from_slice(&node.0.to_le_bytes());
    }
    let mut offsets = Vec::with_capacity(nodes.len() + 1);
    let mut edge_index = 0usize;
    offsets.push(0u64);
    for node in nodes {
        while edge_index < edges.len() && edges[edge_index].from == *node {
            edge_index += 1;
        }
        offsets.push(edge_index as u64);
    }
    if edge_index != edges.len() {
        return Err(Pgg2Error::InvalidSidecar);
    }
    let mut offset_bytes = Vec::with_capacity(offsets.len() * 8);
    for offset in offsets {
        offset_bytes.extend_from_slice(&offset.to_le_bytes());
    }
    let mut edge_bytes = Vec::with_capacity(edges.len() * EDGE_RECORD_BYTES);
    for edge in edges {
        let (tag, payload) =
            relation_to_tag(edge.relation).ok_or(Pgg2Error::UnsupportedRelation)?;
        edge_bytes.extend_from_slice(&edge.to.0.to_le_bytes());
        edge_bytes.extend_from_slice(&edge.edge_id.0.to_le_bytes());
        edge_bytes.extend_from_slice(&tag.to_le_bytes());
        edge_bytes.extend_from_slice(&payload.to_le_bytes());
    }
    Ok(EncodedCsrPayload {
        nodes: node_bytes,
        offsets: offset_bytes,
        edges: edge_bytes,
    })
}

fn encode_sidecar_header(
    binding: Pgg2Binding,
    node_count: u64,
    edge_count: u64,
    payload_hash: [u8; 32],
) -> [u8; CSR_HEADER_BYTES] {
    let mut header = [0u8; CSR_HEADER_BYTES];
    header[0..8].copy_from_slice(&CSR_MAGIC);
    header[8..12].copy_from_slice(&CSR_VERSION.to_le_bytes());
    header[12..16].copy_from_slice(&(CSR_HEADER_BYTES as u32).to_le_bytes());
    header[16..24].copy_from_slice(&node_count.to_le_bytes());
    header[24..32].copy_from_slice(&edge_count.to_le_bytes());
    header[32..64].copy_from_slice(&binding.file_sha256);
    header[64..96].copy_from_slice(&binding.generation_hash);
    header[96..128].copy_from_slice(&binding.node_mapping_sha256);
    header[128..160].copy_from_slice(&binding.review_authority.snapshot_blake3);
    header[160..192].copy_from_slice(&payload_hash);
    header[192..200].copy_from_slice(&binding.published_generation.to_le_bytes());
    header[200..208].copy_from_slice(&binding.review_authority.registry_revision.to_le_bytes());
    header
}

fn decode_binding(bytes: &[u8]) -> Result<Pgg2Binding, Pgg2Error> {
    let file_sha256 = array32(bytes, 32).ok_or(Pgg2Error::InvalidSidecar)?;
    let generation_hash = array32(bytes, 64).ok_or(Pgg2Error::InvalidSidecar)?;
    let node_mapping_sha256 = array32(bytes, 96).ok_or(Pgg2Error::InvalidSidecar)?;
    let authority_hash = array32(bytes, 128).ok_or(Pgg2Error::InvalidSidecar)?;
    let published_generation = read_u64(bytes, 192).ok_or(Pgg2Error::InvalidSidecar)?;
    let registry_revision = read_u64(bytes, 200).ok_or(Pgg2Error::InvalidSidecar)?;
    let expected = Pgg2Binding {
        file_sha256,
        generation_hash,
        node_mapping_sha256,
        review_authority: ReviewAuthorityBinding {
            registry_revision,
            snapshot_blake3: authority_hash,
        },
        published_generation,
        environment: PinnedQueryEnvironment {
            topology: GraphSnapshotBinding {
                revision: published_generation,
                generation_hash: Blake3Digest(generation_hash),
            },
            authority: AuthoritySnapshotBinding {
                revision: registry_revision,
                generation_hash: Blake3Digest(authority_hash),
            },
        },
    };
    Ok(expected)
}

fn relation_to_tag(relation: RelationType) -> Option<(u16, u16)> {
    Some((
        match relation {
            RelationType::DocumentContainsChapter => 9,
            RelationType::ChapterContainsParagraph => 10,
            RelationType::ParagraphContainsSentence => 11,
            RelationType::DocumentContainsDynamicChunk => 12,
            _ => return None,
        },
        0,
    ))
}

fn relation_from_tag(tag: u16, payload: u16) -> Option<RelationType> {
    match (tag, payload) {
        (9, 0) => Some(RelationType::DocumentContainsChapter),
        (10, 0) => Some(RelationType::ChapterContainsParagraph),
        (11, 0) => Some(RelationType::ParagraphContainsSentence),
        (12, 0) => Some(RelationType::DocumentContainsDynamicChunk),
        _ => None,
    }
}

fn read_u32(bytes: &[u8], offset: usize) -> Option<u32> {
    Some(u32::from_le_bytes(
        bytes.get(offset..offset + 4)?.try_into().ok()?,
    ))
}

fn read_u64(bytes: &[u8], offset: usize) -> Option<u64> {
    Some(u64::from_le_bytes(
        bytes.get(offset..offset + 8)?.try_into().ok()?,
    ))
}

fn array32(bytes: &[u8], offset: usize) -> Option<[u8; 32]> {
    bytes.get(offset..offset + 32)?.try_into().ok()
}

pub(super) fn sha256_file(path: &Path) -> std::io::Result<[u8; 32]> {
    let file = File::open(path)?;
    let mut reader = BufReader::with_capacity(64 * 1024, file);
    let mut hasher = Sha256::new();
    let mut buffer = [0u8; 64 * 1024];
    loop {
        let count = reader.read(&mut buffer)?;
        if count == 0 {
            break;
        }
        hasher.update(&buffer[..count]);
    }
    Ok(hasher.finalize().into())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temporary_path() -> PathBuf {
        let ticks = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .expect("clock")
            .as_nanos();
        std::env::temp_dir().join(format!(
            "genesis-csr-test-{}-{ticks}.gcsr",
            std::process::id()
        ))
    }

    fn binding(nodes: &[NodeId]) -> Pgg2Binding {
        let generation_hash = [3; 32];
        let authority_hash = [4; 32];
        let mut hasher = Sha256::new();
        for node in nodes {
            hasher.update(node.0.to_le_bytes());
        }
        let node_mapping_sha256 = hasher.finalize().into();
        Pgg2Binding {
            file_sha256: [5; 32],
            generation_hash,
            node_mapping_sha256,
            review_authority: ReviewAuthorityBinding {
                registry_revision: 12,
                snapshot_blake3: authority_hash,
            },
            published_generation: 7,
            environment: PinnedQueryEnvironment {
                topology: GraphSnapshotBinding {
                    revision: 7,
                    generation_hash: Blake3Digest(generation_hash),
                },
                authority: AuthoritySnapshotBinding {
                    revision: 12,
                    generation_hash: Blake3Digest(authority_hash),
                },
            },
        }
    }

    #[test]
    fn sidecar_round_trip_is_mapped_bound_and_checksum_gated() {
        let nodes = [NodeId(10), NodeId(20), NodeId(30)];
        let edges = [GraphEdge {
            from: NodeId(10),
            to: NodeId(20),
            edge_id: EdgeId(100),
            relation: RelationType::DocumentContainsChapter,
        }];
        let expected_binding = binding(&nodes);
        let path = temporary_path();
        let receipt = write_csr_sidecar_new(expected_binding, &nodes, &edges, &path).unwrap();
        let sidecar = Pgg2Sidecar::open(&path, expected_binding, receipt.file_sha256).unwrap();
        assert_eq!(sidecar.node_count(), 3);
        assert_eq!(sidecar.edge_count(), 1);
        assert_eq!(
            sidecar.query_environment(),
            Some(expected_binding.environment)
        );
        let mut observed = None;
        sidecar
            .for_each_outgoing(NodeId(10), |edge| {
                observed = Some(edge);
                ControlFlow::Continue(())
            })
            .unwrap();
        assert_eq!(observed, Some(edges[0]));
        drop(sidecar);
        assert_eq!(
            Pgg2Sidecar::open(&path, expected_binding, [0; 32]).err(),
            Some(Pgg2Error::InvalidSidecar)
        );
        fs::remove_file(path).unwrap();
    }
}
