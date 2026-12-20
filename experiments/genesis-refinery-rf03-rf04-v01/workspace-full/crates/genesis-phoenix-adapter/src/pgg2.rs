use std::fs;
use std::ops::ControlFlow;
use std::path::Path;

use genesis_graph::{
    CsrBuildError, CsrGraph, GraphEdge, GraphProviderError, ReadOnlyGraphProvider,
};
use genesis_types::{
    AuthoritySnapshotBinding, Blake3Digest, EdgeId, GraphSnapshotBinding, NodeId,
    PinnedQueryEnvironment, RelationType,
};
use phoenix_graph_generation_v2::{
    ChapterRecord, ChunkRecord, DocumentRecord, EntityRecord, EpisodeMembershipRecord,
    EpisodeRecord, EventRecord, EvidenceRecord, GenerationHeader, PageKind, ParagraphRecord,
    SentenceRecord, SpanRecord, StructuralEdgeRecord, StructuralRelationKind,
    VerifiedGraphGenerationV2, VerifiedTopologyV2,
};
use sha2::{Digest, Sha256};

const R05_ENTITY_PATH: &str = r"C:\phoenix-data\phoenix-library-shell-integrated-20261203-r05\graph-authority-v2\generations\0000000000000007-r1-rr2-g2-3b481353738b15c8-a1-n2-entity-v2.pgg2";
const R05_ENTITY_SHA256: [u8; 32] = [
    0x7a, 0x20, 0xf6, 0x6d, 0x38, 0xde, 0x18, 0x6d, 0xd3, 0x7a, 0x9a, 0x2e, 0x21, 0x04, 0x28, 0x18,
    0x9d, 0x71, 0xe2, 0xcb, 0xf2, 0x07, 0x06, 0x9d, 0x94, 0x95, 0xec, 0x8b, 0x9a, 0x3d, 0x6b, 0x6b,
];

// This decoder deliberately reads the fixed v2 wire offsets directly instead of using
// GenerationHeader, PageDescriptor, bytemuck, or VerifiedGraphGenerationV2. It is a narrow
// differential oracle for the StructuralEdges page, not a replacement full-format reader.
const RAW_HEADER_BYTES: usize = 256;
const RAW_DIRECTORY_OFFSET: usize = 256;
const RAW_PAGE_DESCRIPTOR_BYTES: usize = 128;
const RAW_PAGE_COUNT: usize = 28;
const RAW_STRUCTURAL_PAGE_KIND: u16 = 11;
const RAW_STRUCTURAL_PAGE_INDEX: usize = RAW_STRUCTURAL_PAGE_KIND as usize - 1;
const RAW_STRUCTURAL_RECORD_BYTES: usize = 40;
const RAW_PAGE_ALIGNMENT: u64 = 64;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum Pgg2Error {
    Io,
    FileHashMismatch,
    InvalidGeneration,
    InvalidTopology,
    InvalidPage,
    IndependentPageInvalid,
    DecoderDisagreement,
    UnsupportedRelation,
    AllocationFailed,
    CsrBuild(CsrBuildError),
    SidecarExists,
    InvalidSidecar,
    SidecarBindingMismatch,
}

impl std::fmt::Display for Pgg2Error {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(formatter, "{self:?}")
    }
}

impl std::error::Error for Pgg2Error {}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct ReviewAuthorityBinding {
    pub registry_revision: u64,
    pub snapshot_blake3: [u8; 32],
}

/// Exact identity of a parent `.pgg2` plus the node order and review-related pages represented
/// by its immutable CSR sidecar.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Pgg2OpenOptions {
    pub expected_file_sha256: [u8; 32],
}

impl Pgg2OpenOptions {
    pub const fn selected_r05_entity_candidate() -> Self {
        Self {
            expected_file_sha256: R05_ENTITY_SHA256,
        }
    }

    pub fn selected_path() -> &'static Path {
        Path::new(R05_ENTITY_PATH)
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Pgg2FixtureStats {
    pub node_count: usize,
    pub structural_edge_count: usize,
    pub pgg2_bytes: u64,
    pub structural_page_blake3: [u8; 32],
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Pgg2Binding {
    pub file_sha256: [u8; 32],
    pub generation_hash: [u8; 32],
    pub node_mapping_sha256: [u8; 32],
    pub review_authority: ReviewAuthorityBinding,
    pub published_generation: u64,
    pub environment: PinnedQueryEnvironment,
}

/// A validated and pinned Phoenix generation with a compact structural-edge list. Typed pages
/// remain mapped by the Phoenix reader; the adapters operate on a small, explicit GENESIS view.
#[path = "sidecar.rs"]
mod sidecar;
pub use sidecar::{build_csr_sidecar_new, Pgg2Sidecar, SidecarReceipt, CSR_SIDECAR_EXTENSION};

pub struct Pgg2Fixture {
    _generation: VerifiedGraphGenerationV2,
    path: std::path::PathBuf,
    nodes: Box<[NodeId]>,
    edges: Box<[GraphEdge]>,
    binding: Pgg2Binding,
    stats: Pgg2FixtureStats,
    root_node: NodeId,
}

impl Pgg2Fixture {
    pub fn open(path: impl AsRef<Path>, options: Pgg2OpenOptions) -> Result<Self, Pgg2Error> {
        let path = path.as_ref();
        let file_sha256 = sidecar::sha256_file(path).map_err(|_| Pgg2Error::Io)?;
        if file_sha256 != options.expected_file_sha256 {
            return Err(Pgg2Error::FileHashMismatch);
        }
        let pgg2_bytes = fs::metadata(path).map_err(|_| Pgg2Error::Io)?.len();
        let generation =
            VerifiedGraphGenerationV2::open(path).map_err(|_| Pgg2Error::InvalidGeneration)?;
        if sidecar::sha256_file(path).map_err(|_| Pgg2Error::Io)? != file_sha256 {
            return Err(Pgg2Error::FileHashMismatch);
        }
        let topology =
            VerifiedTopologyV2::open(&generation).map_err(|_| Pgg2Error::InvalidTopology)?;
        let header = generation.header();

        let nodes = collect_node_ids(&generation, &topology)?;
        let root_node = generation
            .typed_page::<DocumentRecord>(PageKind::Documents)
            .map_err(|_| Pgg2Error::InvalidPage)?
            .first()
            .map(|document| NodeId(document.id))
            .ok_or(Pgg2Error::InvalidPage)?;
        let node_mapping_sha256 = hash_node_mapping(&nodes);
        let mut edges = collect_structural_edges(&generation)?;
        edges.sort_unstable_by_key(|edge| (edge.from, edge.canonical_key()));
        let independent_page = decode_structural_page_independently(path, file_sha256)?;
        if edges != independent_page.edges
            || independent_page.payload_blake3
                != generation.descriptor(PageKind::StructuralEdges).hash
        {
            return Err(Pgg2Error::DecoderDisagreement);
        }
        let review_authority = review_authority_binding(header, &generation);
        let environment = PinnedQueryEnvironment {
            topology: GraphSnapshotBinding {
                revision: header.published_generation,
                generation_hash: Blake3Digest(header.generation_hash),
            },
            authority: AuthoritySnapshotBinding {
                revision: header.registry_revision,
                generation_hash: Blake3Digest(review_authority.snapshot_blake3),
            },
        };
        let stats = Pgg2FixtureStats {
            node_count: nodes.len(),
            structural_edge_count: edges.len(),
            pgg2_bytes,
            structural_page_blake3: independent_page.payload_blake3,
        };
        let binding = Pgg2Binding {
            file_sha256,
            generation_hash: header.generation_hash,
            node_mapping_sha256,
            review_authority,
            published_generation: header.published_generation,
            environment,
        };

        Ok(Self {
            _generation: generation,
            path: path.to_path_buf(),
            nodes: nodes.into_boxed_slice(),
            edges: edges.into_boxed_slice(),
            binding,
            stats,
            root_node,
        })
    }

    pub fn open_selected_r05_entity_candidate() -> Result<Self, Pgg2Error> {
        Self::open(
            Pgg2OpenOptions::selected_path(),
            Pgg2OpenOptions::selected_r05_entity_candidate(),
        )
    }

    pub fn binding(&self) -> Pgg2Binding {
        self.binding
    }

    /// Path of the immutable generation whose file digest was verified during open.
    pub fn path(&self) -> &Path {
        &self.path
    }

    /// Read-only access to the verified typed generation retained by this fixture.
    pub fn generation(&self) -> &VerifiedGraphGenerationV2 {
        &self._generation
    }

    pub fn stats(&self) -> Pgg2FixtureStats {
        self.stats
    }

    pub fn root_node(&self) -> NodeId {
        self.root_node
    }

    pub fn node_ids(&self) -> &[NodeId] {
        &self.nodes
    }

    pub fn structural_source_nodes(&self) -> impl Iterator<Item = NodeId> + '_ {
        self.edges.iter().enumerate().filter_map(|(index, edge)| {
            (index == 0 || self.edges[index - 1].from != edge.from).then_some(edge.from)
        })
    }

    pub fn global_edge_scan(&self) -> GlobalEdgeScan<'_> {
        GlobalEdgeScan {
            edges: &self.edges,
            environment: self.binding.environment,
        }
    }

    pub fn build_transient_csr(&self) -> Result<CsrGraph, Pgg2Error> {
        CsrGraph::from_edges_bound(&self.nodes, &self.edges, Some(self.binding.environment))
            .map_err(Pgg2Error::CsrBuild)
    }
}

/// Differential baseline: each adjacency request scans the canonical global edge list.
pub struct GlobalEdgeScan<'a> {
    edges: &'a [GraphEdge],
    environment: PinnedQueryEnvironment,
}

impl ReadOnlyGraphProvider for GlobalEdgeScan<'_> {
    fn for_each_outgoing<F>(&self, node: NodeId, mut visitor: F) -> Result<(), GraphProviderError>
    where
        F: FnMut(GraphEdge) -> ControlFlow<()>,
    {
        for edge in self.edges {
            if edge.from < node {
                continue;
            }
            if edge.from > node {
                break;
            }
            if visitor(*edge).is_break() {
                break;
            }
        }
        Ok(())
    }

    fn query_environment(&self) -> Option<PinnedQueryEnvironment> {
        Some(self.environment)
    }
}

fn collect_node_ids(
    generation: &VerifiedGraphGenerationV2,
    topology: &VerifiedTopologyV2,
) -> Result<Vec<NodeId>, Pgg2Error> {
    let mut nodes = Vec::new();
    let node_page_kinds = [
        PageKind::Documents,
        PageKind::Chapters,
        PageKind::Paragraphs,
        PageKind::Sentences,
        PageKind::Chunks,
        PageKind::Spans,
        PageKind::Entities,
        PageKind::Evidence,
        PageKind::Events,
        PageKind::Episodes,
    ];
    let capacity = node_page_kinds
        .iter()
        .try_fold(0usize, |total, kind| {
            let count = usize::try_from(generation.descriptor(*kind).count).ok()?;
            total.checked_add(count)
        })
        .ok_or(Pgg2Error::InvalidPage)?;
    nodes
        .try_reserve_exact(capacity)
        .map_err(|_| Pgg2Error::AllocationFailed)?;
    nodes.extend(
        generation
            .typed_page::<DocumentRecord>(PageKind::Documents)
            .map_err(|_| Pgg2Error::InvalidPage)?
            .iter()
            .map(|row| NodeId(row.id)),
    );
    nodes.extend(
        generation
            .typed_page::<ChapterRecord>(PageKind::Chapters)
            .map_err(|_| Pgg2Error::InvalidPage)?
            .iter()
            .map(|row| NodeId(row.id)),
    );
    nodes.extend(
        generation
            .typed_page::<ParagraphRecord>(PageKind::Paragraphs)
            .map_err(|_| Pgg2Error::InvalidPage)?
            .iter()
            .map(|row| NodeId(row.id)),
    );
    nodes.extend(
        generation
            .typed_page::<SentenceRecord>(PageKind::Sentences)
            .map_err(|_| Pgg2Error::InvalidPage)?
            .iter()
            .map(|row| NodeId(row.id)),
    );
    nodes.extend(
        generation
            .typed_page::<ChunkRecord>(PageKind::Chunks)
            .map_err(|_| Pgg2Error::InvalidPage)?
            .iter()
            .map(|row| NodeId(row.id)),
    );
    nodes.extend(
        generation
            .typed_page::<SpanRecord>(PageKind::Spans)
            .map_err(|_| Pgg2Error::InvalidPage)?
            .iter()
            .map(|row| NodeId(row.id)),
    );
    nodes.extend(
        generation
            .typed_page::<EntityRecord>(PageKind::Entities)
            .map_err(|_| Pgg2Error::InvalidPage)?
            .iter()
            .map(|row| NodeId(row.id)),
    );
    nodes.extend(
        generation
            .typed_page::<EvidenceRecord>(PageKind::Evidence)
            .map_err(|_| Pgg2Error::InvalidPage)?
            .iter()
            .map(|row| NodeId(row.id)),
    );
    nodes.extend(
        generation
            .typed_page::<EventRecord>(PageKind::Events)
            .map_err(|_| Pgg2Error::InvalidPage)?
            .iter()
            .map(|row| NodeId(row.id)),
    );
    nodes.extend(
        generation
            .typed_page::<EpisodeRecord>(PageKind::Episodes)
            .map_err(|_| Pgg2Error::InvalidPage)?
            .iter()
            .map(|row| NodeId(row.id)),
    );
    // Topology validation includes the non-primary episode membership page but its rows are
    // edges, not nodes. Touch its typed page here so a format mismatch fails closed as well.
    let _ = generation
        .typed_page::<EpisodeMembershipRecord>(PageKind::EpisodeMemberships)
        .map_err(|_| Pgg2Error::InvalidPage)?;
    nodes.sort_unstable();
    nodes.dedup();
    if nodes.iter().any(|node| topology.kind_of(node.0).is_none()) {
        return Err(Pgg2Error::InvalidTopology);
    }
    Ok(nodes)
}

fn collect_structural_edges(
    generation: &VerifiedGraphGenerationV2,
) -> Result<Vec<GraphEdge>, Pgg2Error> {
    let records = generation
        .typed_page::<StructuralEdgeRecord>(PageKind::StructuralEdges)
        .map_err(|_| Pgg2Error::InvalidPage)?;
    let mut edges = Vec::with_capacity(records.len());
    for edge in records {
        let relation = match StructuralRelationKind::from_raw(edge.relation) {
            Some(StructuralRelationKind::DocumentContainsChapter) => {
                RelationType::DocumentContainsChapter
            }
            Some(StructuralRelationKind::ChapterContainsParagraph) => {
                RelationType::ChapterContainsParagraph
            }
            Some(StructuralRelationKind::ParagraphContainsSentence) => {
                RelationType::ParagraphContainsSentence
            }
            Some(StructuralRelationKind::DocumentContainsDynamicChunk) => {
                RelationType::DocumentContainsDynamicChunk
            }
            None => return Err(Pgg2Error::UnsupportedRelation),
        };
        edges.push(GraphEdge {
            from: NodeId(edge.source_id),
            to: NodeId(edge.target_id),
            edge_id: EdgeId(edge.id),
            relation,
        });
    }
    Ok(edges)
}

#[derive(Debug)]
struct IndependentStructuralPage {
    edges: Vec<GraphEdge>,
    payload_blake3: [u8; 32],
}

fn decode_structural_page_independently(
    path: &Path,
    expected_file_sha256: [u8; 32],
) -> Result<IndependentStructuralPage, Pgg2Error> {
    let metadata = fs::metadata(path).map_err(|_| Pgg2Error::Io)?;
    if metadata.len() > (1 << 30) {
        return Err(Pgg2Error::IndependentPageInvalid);
    }
    let bytes = fs::read(path).map_err(|_| Pgg2Error::Io)?;
    decode_structural_page_bytes(&bytes, expected_file_sha256)
}

fn decode_structural_page_bytes(
    bytes: &[u8],
    expected_file_sha256: [u8; 32],
) -> Result<IndependentStructuralPage, Pgg2Error> {
    let actual_file_sha256: [u8; 32] = Sha256::digest(bytes).into();
    if actual_file_sha256 != expected_file_sha256 {
        return Err(Pgg2Error::FileHashMismatch);
    }
    if bytes.len() < RAW_HEADER_BYTES
        || bytes.get(..8) != Some(b"PHXGG002")
        || read_u32(bytes, 8) != Some(2)
        || read_u32(bytes, 12) != Some(RAW_HEADER_BYTES as u32)
        || read_u32(bytes, 16) != Some(RAW_PAGE_COUNT as u32)
        || read_u32(bytes, 20).is_none_or(|flags| flags & 1 == 0)
        || read_u64(bytes, 24) != Some(bytes.len() as u64)
        || read_u64(bytes, 32) != Some(RAW_DIRECTORY_OFFSET as u64)
        || read_u64(bytes, 40) != Some((RAW_PAGE_DESCRIPTOR_BYTES * RAW_PAGE_COUNT) as u64)
    {
        return Err(Pgg2Error::IndependentPageInvalid);
    }

    let directory_end = RAW_DIRECTORY_OFFSET
        .checked_add(RAW_PAGE_DESCRIPTOR_BYTES * RAW_PAGE_COUNT)
        .ok_or(Pgg2Error::IndependentPageInvalid)?;
    if directory_end > bytes.len() {
        return Err(Pgg2Error::IndependentPageInvalid);
    }
    let descriptor_start = RAW_DIRECTORY_OFFSET
        .checked_add(RAW_PAGE_DESCRIPTOR_BYTES * RAW_STRUCTURAL_PAGE_INDEX)
        .ok_or(Pgg2Error::IndependentPageInvalid)?;
    let descriptor = bytes
        .get(descriptor_start..descriptor_start + RAW_PAGE_DESCRIPTOR_BYTES)
        .ok_or(Pgg2Error::IndependentPageInvalid)?;
    if read_u16(descriptor, 0) != Some(RAW_STRUCTURAL_PAGE_KIND)
        || read_u16(descriptor, 2) != Some(1) // SourceAuthoritative in the frozen wire contract.
        || read_u32(descriptor, 4) != Some(RAW_STRUCTURAL_RECORD_BYTES as u32)
        || read_u32(descriptor, 8) != Some(8)
        || read_u32(descriptor, 12).is_none_or(|flags| flags & 1 == 0)
    {
        return Err(Pgg2Error::IndependentPageInvalid);
    }

    let offset = read_u64(descriptor, 16).ok_or(Pgg2Error::IndependentPageInvalid)?;
    let length = read_u64(descriptor, 24).ok_or(Pgg2Error::IndependentPageInvalid)?;
    let count = read_u64(descriptor, 32).ok_or(Pgg2Error::IndependentPageInvalid)?;
    let expected_hash = descriptor
        .get(40..72)
        .ok_or(Pgg2Error::IndependentPageInvalid)?;
    let expected_length = count
        .checked_mul(RAW_STRUCTURAL_RECORD_BYTES as u64)
        .ok_or(Pgg2Error::IndependentPageInvalid)?;
    let end = offset
        .checked_add(length)
        .ok_or(Pgg2Error::IndependentPageInvalid)?;
    if count > 16_000_000
        || length != expected_length
        || offset % RAW_PAGE_ALIGNMENT != 0
        || offset < directory_end as u64
        || end > bytes.len() as u64
    {
        return Err(Pgg2Error::IndependentPageInvalid);
    }
    let payload = bytes
        .get(offset as usize..end as usize)
        .ok_or(Pgg2Error::IndependentPageInvalid)?;
    let actual_page_hash = blake3::hash(payload);
    if actual_page_hash.as_bytes() != expected_hash {
        return Err(Pgg2Error::IndependentPageInvalid);
    }

    let capacity = usize::try_from(count).map_err(|_| Pgg2Error::IndependentPageInvalid)?;
    let mut edges = Vec::new();
    edges
        .try_reserve_exact(capacity)
        .map_err(|_| Pgg2Error::AllocationFailed)?;
    for record in payload.chunks_exact(RAW_STRUCTURAL_RECORD_BYTES) {
        let id = read_u64(record, 0).ok_or(Pgg2Error::IndependentPageInvalid)?;
        let source = read_u64(record, 8).ok_or(Pgg2Error::IndependentPageInvalid)?;
        let target = read_u64(record, 16).ok_or(Pgg2Error::IndependentPageInvalid)?;
        let relation = match read_u16(record, 36).ok_or(Pgg2Error::IndependentPageInvalid)? {
            1 => RelationType::DocumentContainsChapter,
            2 => RelationType::ChapterContainsParagraph,
            3 => RelationType::ParagraphContainsSentence,
            4 => RelationType::DocumentContainsDynamicChunk,
            _ => return Err(Pgg2Error::UnsupportedRelation),
        };
        edges.push(GraphEdge {
            from: NodeId(source),
            to: NodeId(target),
            edge_id: EdgeId(id),
            relation,
        });
    }
    edges.sort_unstable_by_key(|edge| (edge.from, edge.canonical_key()));
    Ok(IndependentStructuralPage {
        edges,
        payload_blake3: *actual_page_hash.as_bytes(),
    })
}

fn read_u16(bytes: &[u8], offset: usize) -> Option<u16> {
    Some(u16::from_le_bytes(
        bytes.get(offset..offset.checked_add(2)?)?.try_into().ok()?,
    ))
}

fn read_u32(bytes: &[u8], offset: usize) -> Option<u32> {
    Some(u32::from_le_bytes(
        bytes.get(offset..offset.checked_add(4)?)?.try_into().ok()?,
    ))
}

fn read_u64(bytes: &[u8], offset: usize) -> Option<u64> {
    Some(u64::from_le_bytes(
        bytes.get(offset..offset.checked_add(8)?)?.try_into().ok()?,
    ))
}

fn review_authority_binding(
    header: &GenerationHeader,
    generation: &VerifiedGraphGenerationV2,
) -> ReviewAuthorityBinding {
    let mut hasher = blake3::Hasher::new();
    hasher.update(b"genesis-phoenix-review-authority/v1\0");
    hasher.update(&header.registry_revision.to_le_bytes());
    for kind in [
        PageKind::Decisions,
        PageKind::PublicationReceipts,
        PageKind::CanonicalEntityBindings,
    ] {
        let descriptor = generation.descriptor(kind);
        hasher.update(&(kind as u16).to_le_bytes());
        hasher.update(&descriptor.count.to_le_bytes());
        hasher.update(&descriptor.hash);
    }
    ReviewAuthorityBinding {
        registry_revision: header.registry_revision,
        snapshot_blake3: *hasher.finalize().as_bytes(),
    }
}

fn hash_node_mapping(nodes: &[NodeId]) -> [u8; 32] {
    let mut hasher = Sha256::new();
    for node in nodes {
        hasher.update(node.0.to_le_bytes());
    }
    hasher.finalize().into()
}

#[cfg(test)]
mod independent_decoder_tests {
    use super::*;

    fn fixture_bytes() -> Vec<u8> {
        const DIRECTORY_BYTES: usize = RAW_PAGE_DESCRIPTOR_BYTES * RAW_PAGE_COUNT;
        const PAYLOAD_OFFSET: usize = RAW_DIRECTORY_OFFSET + DIRECTORY_BYTES;
        const TOTAL_BYTES: usize = PAYLOAD_OFFSET + RAW_STRUCTURAL_RECORD_BYTES;
        const DESCRIPTOR_OFFSET: usize =
            RAW_DIRECTORY_OFFSET + RAW_PAGE_DESCRIPTOR_BYTES * RAW_STRUCTURAL_PAGE_INDEX;

        let mut bytes = vec![0; TOTAL_BYTES];
        bytes[..8].copy_from_slice(b"PHXGG002");
        put_u32(&mut bytes, 8, 2);
        put_u32(&mut bytes, 12, RAW_HEADER_BYTES as u32);
        put_u32(&mut bytes, 16, RAW_PAGE_COUNT as u32);
        put_u32(&mut bytes, 20, 1);
        put_u64(&mut bytes, 24, TOTAL_BYTES as u64);
        put_u64(&mut bytes, 32, RAW_DIRECTORY_OFFSET as u64);
        put_u64(&mut bytes, 40, DIRECTORY_BYTES as u64);

        put_u16(&mut bytes, DESCRIPTOR_OFFSET, RAW_STRUCTURAL_PAGE_KIND);
        put_u16(&mut bytes, DESCRIPTOR_OFFSET + 2, 1);
        put_u32(
            &mut bytes,
            DESCRIPTOR_OFFSET + 4,
            RAW_STRUCTURAL_RECORD_BYTES as u32,
        );
        put_u32(&mut bytes, DESCRIPTOR_OFFSET + 8, 8);
        put_u32(&mut bytes, DESCRIPTOR_OFFSET + 12, 1);
        put_u64(&mut bytes, DESCRIPTOR_OFFSET + 16, PAYLOAD_OFFSET as u64);
        put_u64(
            &mut bytes,
            DESCRIPTOR_OFFSET + 24,
            RAW_STRUCTURAL_RECORD_BYTES as u64,
        );
        put_u64(&mut bytes, DESCRIPTOR_OFFSET + 32, 1);

        put_u64(&mut bytes, PAYLOAD_OFFSET, 9); // edge id
        put_u64(&mut bytes, PAYLOAD_OFFSET + 8, 1); // source id
        put_u64(&mut bytes, PAYLOAD_OFFSET + 16, 2); // target id
        put_u64(&mut bytes, PAYLOAD_OFFSET + 24, 3); // evidence id
        put_u32(&mut bytes, PAYLOAD_OFFSET + 32, 0); // weight bits
        put_u16(&mut bytes, PAYLOAD_OFFSET + 36, 1); // document -> chapter
        put_u16(&mut bytes, PAYLOAD_OFFSET + 38, 0); // flags
        let page_hash = blake3::hash(&bytes[PAYLOAD_OFFSET..]);
        bytes[DESCRIPTOR_OFFSET + 40..DESCRIPTOR_OFFSET + 72].copy_from_slice(page_hash.as_bytes());
        bytes
    }

    fn put_u16(bytes: &mut [u8], offset: usize, value: u16) {
        bytes[offset..offset + 2].copy_from_slice(&value.to_le_bytes());
    }

    fn put_u32(bytes: &mut [u8], offset: usize, value: u32) {
        bytes[offset..offset + 4].copy_from_slice(&value.to_le_bytes());
    }

    fn put_u64(bytes: &mut [u8], offset: usize, value: u64) {
        bytes[offset..offset + 8].copy_from_slice(&value.to_le_bytes());
    }

    #[test]
    fn raw_structural_page_decoder_matches_wire_fields_without_phoenix_reader() {
        let bytes = fixture_bytes();
        let expected_sha: [u8; 32] = Sha256::digest(&bytes).into();
        let decoded = decode_structural_page_bytes(&bytes, expected_sha).unwrap();
        assert_eq!(
            decoded.edges,
            [GraphEdge {
                from: NodeId(1),
                to: NodeId(2),
                edge_id: EdgeId(9),
                relation: RelationType::DocumentContainsChapter,
            }]
        );
        assert_eq!(
            decoded.payload_blake3,
            *blake3::hash(&bytes[3840..]).as_bytes()
        );
    }

    #[test]
    fn raw_structural_page_decoder_rejects_page_digest_mismatch() {
        let mut bytes = fixture_bytes();
        let last = bytes.len() - 1;
        bytes[last] ^= 1;
        let expected_sha: [u8; 32] = Sha256::digest(&bytes).into();
        assert_eq!(
            decode_structural_page_bytes(&bytes, expected_sha).unwrap_err(),
            Pgg2Error::IndependentPageInvalid
        );
    }
}
