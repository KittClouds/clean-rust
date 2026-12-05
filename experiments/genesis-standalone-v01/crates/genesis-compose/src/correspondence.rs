use std::path::Path;

use genesis_phoenix_adapter::{Pgg2Error, Pgg2Fixture};
use genesis_types::{Blake3Digest, SourceBinding, SourceByteSpan};
use phoenix_analysis_contract::{PhoenixStructuralSubstrateV1, StructuralSpanKind};
use phoenix_document_producer::VerifiedStructuralGeneration;
use phoenix_graph_generation_v2::{
    ChapterRecord, ChunkRecord, DocumentRecord, PageKind, ParagraphRecord,
    PublicationReceiptRecord, SentenceRecord, SpanRecord,
};
use phoenix_workspace::DocumentLease;
use sha2::{Digest, Sha256};

const MAX_CORRESPONDENCE_REGIONS: usize = 65_536;

/// Explicit identity namespace for a Phoenix workspace or another source substrate.
#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
#[repr(transparent)]
pub struct SourceNamespaceId(pub u64);

/// The producer-issued local structural identity. Its meaning is always paired with kind,
/// source binding, namespace, and immutable graph-generation binding.
#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
#[repr(transparent)]
pub struct StructuralRegionId(pub u64);

#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd)]
pub enum StructuralRegionKind {
    Document,
    Chapter,
    Paragraph,
    Sentence,
    Chunk,
    Span,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct TypedStructuralRegion {
    pub kind: StructuralRegionKind,
    pub region_id: StructuralRegionId,
    pub byte_range: SourceByteSpan,
}

/// Namespaces the PGG2-local node number. Equal integers from different source workspaces do not
/// identify the same graph node.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct GraphNodeId {
    pub namespace: SourceNamespaceId,
    pub local_id: genesis_types::NodeId,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct AuthoritySnapshotBinding {
    pub revision: u64,
    pub blake3: [u8; 32],
}

/// Parent graph identity; authority is optional because structural-only generations can have no
/// review registry. The topology binding is never inferred from node IDs.
#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct GraphGenerationBinding {
    pub pgg2_sha256: [u8; 32],
    pub generation_blake3: [u8; 32],
    pub node_mapping_sha256: [u8; 32],
    pub topology_revision: u64,
    pub authority: Option<AuthoritySnapshotBinding>,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub enum ProducerPage {
    Documents,
    Chapters,
    Paragraphs,
    Sentences,
    Chunks,
    Spans,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct MappingProvenance {
    pub producer_page: ProducerPage,
    pub page_ordinal: u32,
    pub source_coordinate_hash: [u8; 32],
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct StructuralTopologyOracleReceipt {
    pub expected_edge_count: usize,
    pub observed_edge_count: usize,
    pub exact_match: bool,
    pub expected_digest_sha256: [u8; 32],
    pub observed_digest_sha256: [u8; 32],
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct PhoenixDocumentLeaseBinding {
    pub namespace: SourceNamespaceId,
    pub doc_id: u64,
    pub revision: u64,
    pub content_blake3: [u8; 32],
    pub byte_len: u32,
}

#[derive(Clone, Copy, Debug, Eq, Hash, PartialEq)]
pub struct StructuralCorrespondence {
    pub source_lease: PhoenixDocumentLeaseBinding,
    pub source: SourceBinding,
    pub region: TypedStructuralRegion,
    pub graph_node: GraphNodeId,
    pub generation: GraphGenerationBinding,
    pub mapping_provenance: MappingProvenance,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum UnresolvedReason {
    MissingMapping,
    AmbiguousMapping,
    AuthorityUnavailable,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum RejectedReason {
    WrongNamespace,
    WrongDocument,
    StaleRevision,
    SourceDigestMismatch,
    WrongGraphGeneration,
    PermissionDenied,
    InvalidUtf8Boundary,
    InvalidAnchorRange,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum CorrespondenceResolution {
    Resolved(Box<StructuralCorrespondence>),
    Ambiguous(Box<[StructuralCorrespondence]>),
    Unresolved(UnresolvedReason),
    Rejected(RejectedReason),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ReadPermissionDecision {
    Allowed,
    Denied,
    Unavailable,
}

pub trait SourcePermissionResolver {
    fn check_read(
        &self,
        namespace: SourceNamespaceId,
        doc_id: u64,
        revision: u64,
        content_blake3: [u8; 32],
    ) -> ReadPermissionDecision;
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum CorrespondenceBuildError {
    InvalidSubstrate,
    SourceLeaseMismatch,
    SourceDigestMismatch,
    SourceLengthMismatch,
    ProducerBindingMismatch,
    GraphGenerationMismatch,
    Pgg2(Pgg2Error),
    TooManyRegions,
    InvalidProducerPage,
    DuplicateGraphNode,
    AllocationFailed,
}

impl std::fmt::Display for CorrespondenceBuildError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(formatter, "{self:?}")
    }
}

impl std::error::Error for CorrespondenceBuildError {}

impl From<Pgg2Error> for CorrespondenceBuildError {
    fn from(value: Pgg2Error) -> Self {
        Self::Pgg2(value)
    }
}

pub struct CorrespondenceIndex {
    source_lease: PhoenixDocumentLeaseBinding,
    generation: GraphGenerationBinding,
    regions: Box<[StructuralCorrespondence]>,
}

impl CorrespondenceIndex {
    pub fn source_lease(&self) -> PhoenixDocumentLeaseBinding {
        self.source_lease
    }

    pub fn generation(&self) -> GraphGenerationBinding {
        self.generation
    }

    pub fn regions(&self) -> &[StructuralCorrespondence] {
        &self.regions
    }

    /// Resolve a byte anchor to a unique containing region of the requested kind. Without an
    /// explicit region ID, overlapping chunks or duplicate structural identities stay ambiguous.
    pub fn resolve_anchor(
        &self,
        namespace: SourceNamespaceId,
        anchor: SourceBinding,
        kind: StructuralRegionKind,
        region_id: Option<StructuralRegionId>,
    ) -> CorrespondenceResolution {
        if namespace != self.source_lease.namespace {
            return CorrespondenceResolution::Rejected(RejectedReason::WrongNamespace);
        }
        if anchor.doc_id != self.source_lease.doc_id {
            return CorrespondenceResolution::Rejected(RejectedReason::WrongDocument);
        }
        if anchor.revision_id != self.source_lease.revision {
            return CorrespondenceResolution::Rejected(RejectedReason::StaleRevision);
        }
        if anchor.content_blake3 != Blake3Digest(self.source_lease.content_blake3) {
            return CorrespondenceResolution::Rejected(RejectedReason::SourceDigestMismatch);
        }
        if anchor.span.start_byte >= anchor.span.end_byte
            || anchor.span.end_byte > self.source_lease.byte_len
        {
            return CorrespondenceResolution::Rejected(RejectedReason::InvalidAnchorRange);
        }
        let mut matches = self.regions.iter().copied().filter(|item| {
            item.region.kind == kind
                && region_id.is_none_or(|id| item.region.region_id == id)
                && item.region.byte_range.start_byte <= anchor.span.start_byte
                && item.region.byte_range.end_byte >= anchor.span.end_byte
        });
        let Some(first) = matches.next() else {
            return CorrespondenceResolution::Unresolved(UnresolvedReason::MissingMapping);
        };
        let mut found = vec![first];
        found.extend(matches);
        if found.len() == 1 {
            CorrespondenceResolution::Resolved(Box::new(found[0]))
        } else {
            CorrespondenceResolution::Ambiguous(found.into_boxed_slice())
        }
    }

    /// An authority-bearing consumer must distinguish structural reachability from an available
    /// review snapshot. Structural-only test fixtures deliberately return unresolved here.
    pub fn authority_binding(&self) -> Result<AuthoritySnapshotBinding, UnresolvedReason> {
        self.generation
            .authority
            .ok_or(UnresolvedReason::AuthorityUnavailable)
    }

    /// Resolve a graph node back to the exact lease bytes. Permission is checked at delivery time;
    /// a missing permission service and a denial both fail closed.
    pub fn reverse_resolve<'a, P: SourcePermissionResolver>(
        &'a self,
        namespace: SourceNamespaceId,
        node: GraphNodeId,
        generation: GraphGenerationBinding,
        lease: &'a DocumentLease,
        permission: &P,
    ) -> Result<ResolvedSourceRegion<'a>, CorrespondenceResolution> {
        if namespace != self.source_lease.namespace || node.namespace != namespace {
            return Err(CorrespondenceResolution::Rejected(
                RejectedReason::WrongNamespace,
            ));
        }
        if generation != self.generation {
            return Err(CorrespondenceResolution::Rejected(
                RejectedReason::WrongGraphGeneration,
            ));
        }
        if lease.entry_id.0 != self.source_lease.doc_id
            || lease.revision.0 != self.source_lease.revision
        {
            return Err(CorrespondenceResolution::Rejected(
                RejectedReason::StaleRevision,
            ));
        }
        if lease.content_hash.0 != self.source_lease.content_blake3 {
            return Err(CorrespondenceResolution::Rejected(
                RejectedReason::SourceDigestMismatch,
            ));
        }
        match permission.check_read(
            namespace,
            self.source_lease.doc_id,
            self.source_lease.revision,
            self.source_lease.content_blake3,
        ) {
            ReadPermissionDecision::Allowed => {}
            ReadPermissionDecision::Denied | ReadPermissionDecision::Unavailable => {
                return Err(CorrespondenceResolution::Rejected(
                    RejectedReason::PermissionDenied,
                ));
            }
        }
        let index = self
            .regions
            .binary_search_by_key(&node.local_id, |item| item.graph_node.local_id)
            .map_err(|_| CorrespondenceResolution::Unresolved(UnresolvedReason::MissingMapping))?;
        let mapping = self.regions[index];
        let start = mapping.region.byte_range.start_byte as usize;
        let end = mapping.region.byte_range.end_byte as usize;
        if start > end
            || end > lease.content.len()
            || !lease.content.is_char_boundary(start)
            || !lease.content.is_char_boundary(end)
        {
            return Err(CorrespondenceResolution::Rejected(
                RejectedReason::InvalidUtf8Boundary,
            ));
        }
        Ok(ResolvedSourceRegion {
            correspondence: mapping,
            text: &lease.content[start..end],
        })
    }
}

#[derive(Clone, Copy, Debug)]
pub struct ResolvedSourceRegion<'a> {
    pub correspondence: StructuralCorrespondence,
    pub text: &'a str,
}

/// Build an index only from a mutually verified Phoenix lease, structural substrate, producer
/// output, and parent-bound PGG2 adapter. Record ordinals are paired with the producer's source
/// arrays and then range/kind checked; raw IDs, text equality, or content hashes alone never map.
pub fn build_correspondence_index(
    namespace: SourceNamespaceId,
    lease: &DocumentLease,
    structural: &PhoenixStructuralSubstrateV1,
    producer: &VerifiedStructuralGeneration,
    graph: &Pgg2Fixture,
) -> Result<CorrespondenceIndex, CorrespondenceBuildError> {
    structural
        .validate()
        .map_err(|_| CorrespondenceBuildError::InvalidSubstrate)?;
    let source_id = lease.entry_id.0;
    let revision = lease.revision.0;
    let digest = lease.content_hash.0;
    if structural.binding.native_document_id != source_id
        || structural.binding.document_revision != revision
    {
        return Err(CorrespondenceBuildError::SourceLeaseMismatch);
    }
    if structural.binding.content_hash != digest
        || blake3::hash(lease.content.as_bytes()).as_bytes() != &digest
    {
        return Err(CorrespondenceBuildError::SourceDigestMismatch);
    }
    if structural.source_len as usize != lease.content.len() {
        return Err(CorrespondenceBuildError::SourceLengthMismatch);
    }
    let receipt = producer.receipt();
    if receipt.native_document_id != source_id
        || receipt.document_revision != revision
        || receipt.content_hash != digest
        || receipt.source_coordinate_hash == [0; 32]
    {
        return Err(CorrespondenceBuildError::ProducerBindingMismatch);
    }
    let header = graph.generation().header();
    if header.native_document_id != source_id
        || header.document_revision != revision
        || header.content_hash != digest
        || header.source_document_id_hash
            != *blake3::hash(structural.binding.source_document_id.as_bytes()).as_bytes()
        || header.generation_hash != receipt.generation_hash
        || graph.binding().generation_hash != receipt.generation_hash
    {
        return Err(CorrespondenceBuildError::GraphGenerationMismatch);
    }

    let source_lease = PhoenixDocumentLeaseBinding {
        namespace,
        doc_id: source_id,
        revision,
        content_blake3: digest,
        byte_len: structural.source_len,
    };
    let pgg2_binding = graph.binding();
    // PublicationReceipts identify producer output; they do not constitute review authority.
    let authority_page_count = [PageKind::Decisions, PageKind::CanonicalEntityBindings]
        .iter()
        .map(|kind| graph.generation().descriptor(*kind).count)
        .sum::<u64>();
    let authority = (pgg2_binding.review_authority.registry_revision > 0
        && authority_page_count > 0)
        .then_some(AuthoritySnapshotBinding {
            revision: pgg2_binding.review_authority.registry_revision,
            blake3: pgg2_binding.review_authority.snapshot_blake3,
        });
    let generation = GraphGenerationBinding {
        pgg2_sha256: pgg2_binding.file_sha256,
        generation_blake3: pgg2_binding.generation_hash,
        node_mapping_sha256: pgg2_binding.node_mapping_sha256,
        topology_revision: pgg2_binding.published_generation,
        authority,
    };

    let mut regions = Vec::new();
    let total = 1usize
        .saturating_add(structural.spans.len())
        .saturating_add(structural.sentences.len())
        .saturating_add(structural.chunks.len());
    if total > MAX_CORRESPONDENCE_REGIONS {
        return Err(CorrespondenceBuildError::TooManyRegions);
    }
    regions
        .try_reserve_exact(total)
        .map_err(|_| CorrespondenceBuildError::AllocationFailed)?;

    let documents = graph
        .generation()
        .typed_page::<DocumentRecord>(PageKind::Documents)
        .map_err(|_| CorrespondenceBuildError::InvalidProducerPage)?;
    if documents.len() != 1
        || documents[0].id == 0
        || documents[0].source_len != structural.source_len
        || documents[0].chapter_count as usize
            != structural
                .spans
                .iter()
                .filter(|item| item.kind == StructuralSpanKind::Chapter)
                .count()
        || documents[0].paragraph_count as usize
            != structural
                .spans
                .iter()
                .filter(|item| item.kind == StructuralSpanKind::Paragraph)
                .count()
        || documents[0].sentence_count as usize != structural.sentences.len()
        || documents[0].chunk_count as usize != structural.chunks.len()
        || graph
            .generation()
            .resolve_string(documents[0].source_id)
            .ok()
            != Some(structural.binding.source_document_id.as_str())
    {
        return Err(CorrespondenceBuildError::InvalidProducerPage);
    }
    let publication_receipts = graph
        .generation()
        .typed_page::<PublicationReceiptRecord>(PageKind::PublicationReceipts)
        .map_err(|_| CorrespondenceBuildError::InvalidProducerPage)?;
    if publication_receipts.len() != 1
        || publication_receipts[0].authority_hash != receipt.source_coordinate_hash
    {
        return Err(CorrespondenceBuildError::ProducerBindingMismatch);
    }
    let document_node = genesis_types::NodeId(documents[0].id);
    let full_span = SourceByteSpan::new(0, structural.source_len)
        .ok_or(CorrespondenceBuildError::InvalidProducerPage)?;
    regions.push(make_mapping(
        source_lease,
        generation,
        ProducerPage::Documents,
        0,
        receipt.source_coordinate_hash,
        StructuralRegionKind::Document,
        StructuralRegionId(documents[0].id),
        full_span,
        document_node,
    ));

    let chapters = graph
        .generation()
        .typed_page::<ChapterRecord>(PageKind::Chapters)
        .map_err(|_| CorrespondenceBuildError::InvalidProducerPage)?;
    let paragraphs = graph
        .generation()
        .typed_page::<ParagraphRecord>(PageKind::Paragraphs)
        .map_err(|_| CorrespondenceBuildError::InvalidProducerPage)?;
    let sentences = graph
        .generation()
        .typed_page::<SentenceRecord>(PageKind::Sentences)
        .map_err(|_| CorrespondenceBuildError::InvalidProducerPage)?;
    let chunks = graph
        .generation()
        .typed_page::<ChunkRecord>(PageKind::Chunks)
        .map_err(|_| CorrespondenceBuildError::InvalidProducerPage)?;
    let spans = graph
        .generation()
        .typed_page::<SpanRecord>(PageKind::Spans)
        .map_err(|_| CorrespondenceBuildError::InvalidProducerPage)?;
    let source_chapters = structural
        .spans
        .iter()
        .filter(|item| item.kind == StructuralSpanKind::Chapter)
        .collect::<Vec<_>>();
    let source_paragraphs = structural
        .spans
        .iter()
        .filter(|item| item.kind == StructuralSpanKind::Paragraph)
        .collect::<Vec<_>>();
    if chapters.len() != source_chapters.len()
        || paragraphs.len() != source_paragraphs.len()
        || sentences.len() != structural.sentences.len()
        || chunks.len() != structural.chunks.len()
        || spans.len() != structural.spans.len()
    {
        return Err(CorrespondenceBuildError::InvalidProducerPage);
    }
    for (ordinal, (source, record)) in source_chapters.iter().zip(chapters).enumerate() {
        if (record.start, record.end, record.ordinal) != (source.start, source.end, ordinal as u32)
            || record.document_id != documents[0].id
            || (record.paragraph_start, record.paragraph_end)
                != (source.child_start, source.child_end)
            || graph.generation().resolve_string(record.title).ok() != Some(source.label.as_str())
        {
            return Err(CorrespondenceBuildError::InvalidProducerPage);
        }
        regions.push(make_mapping(
            source_lease,
            generation,
            ProducerPage::Chapters,
            ordinal,
            receipt.source_coordinate_hash,
            StructuralRegionKind::Chapter,
            StructuralRegionId(record.id),
            range(record.start, record.end)?,
            genesis_types::NodeId(record.id),
        ));
    }
    for (ordinal, (source, record)) in source_paragraphs.iter().zip(paragraphs).enumerate() {
        let expected_chapter = chapters
            .get(source.parent_index as usize)
            .map(|chapter| chapter.id);
        if (record.start, record.end, record.ordinal) != (source.start, source.end, ordinal as u32)
            || record.document_id != documents[0].id
            || expected_chapter != Some(record.chapter_id)
            || (record.sentence_start, record.sentence_end)
                != (source.child_start, source.child_end)
        {
            return Err(CorrespondenceBuildError::InvalidProducerPage);
        }
        regions.push(make_mapping(
            source_lease,
            generation,
            ProducerPage::Paragraphs,
            ordinal,
            receipt.source_coordinate_hash,
            StructuralRegionKind::Paragraph,
            StructuralRegionId(record.id),
            range(record.start, record.end)?,
            genesis_types::NodeId(record.id),
        ));
    }
    for (ordinal, (source, record)) in structural.sentences.iter().zip(sentences).enumerate() {
        let expected_paragraph = paragraphs
            .get(source.paragraph_index as usize)
            .map(|paragraph| paragraph.id);
        if (record.start, record.end, record.ordinal) != (source.start, source.end, ordinal as u32)
            || record.document_id != documents[0].id
            || expected_paragraph != Some(record.paragraph_id)
            || record.content_hash != source.content_hash
        {
            return Err(CorrespondenceBuildError::InvalidProducerPage);
        }
        regions.push(make_mapping(
            source_lease,
            generation,
            ProducerPage::Sentences,
            ordinal,
            receipt.source_coordinate_hash,
            StructuralRegionKind::Sentence,
            StructuralRegionId(record.id),
            range(record.start, record.end)?,
            genesis_types::NodeId(record.id),
        ));
    }
    for (ordinal, (source, record)) in structural.chunks.iter().zip(chunks).enumerate() {
        if (
            record.start,
            record.end,
            record.sentence_start,
            record.sentence_end,
        ) != (
            source.start,
            source.end,
            source.sentence_start,
            source.sentence_end,
        ) || record.document_id != documents[0].id
            || (
                record.paragraph_start,
                record.paragraph_end,
                record.chapter_index,
            ) != (
                source.paragraph_start,
                source.paragraph_end,
                source.chapter_index,
            )
            || record.content_hash != source.content_hash
        {
            return Err(CorrespondenceBuildError::InvalidProducerPage);
        }
        regions.push(make_mapping(
            source_lease,
            generation,
            ProducerPage::Chunks,
            ordinal,
            receipt.source_coordinate_hash,
            StructuralRegionKind::Chunk,
            StructuralRegionId(record.id),
            range(record.start, record.end)?,
            genesis_types::NodeId(record.id),
        ));
    }
    for (ordinal, (source, record)) in structural.spans.iter().zip(spans).enumerate() {
        let expected_parent = match source.kind {
            StructuralSpanKind::Paragraph => {
                chapters.get(source.parent_index as usize).map(|row| row.id)
            }
            StructuralSpanKind::Chapter => Some(documents[0].id),
        };
        if (
            record.start,
            record.end,
            record.kind,
            record.child_start,
            record.child_end,
            record.content_hash,
        ) != (
            source.start,
            source.end,
            source.kind as u16,
            source.child_start,
            source.child_end,
            source.content_hash,
        ) || expected_parent != Some(record.parent_id)
        {
            return Err(CorrespondenceBuildError::InvalidProducerPage);
        }
        regions.push(make_mapping(
            source_lease,
            generation,
            ProducerPage::Spans,
            ordinal,
            receipt.source_coordinate_hash,
            StructuralRegionKind::Span,
            StructuralRegionId(record.id),
            range(record.start, record.end)?,
            genesis_types::NodeId(record.id),
        ));
    }

    regions.sort_unstable_by_key(|item| item.graph_node.local_id);
    if regions
        .windows(2)
        .any(|pair| pair[0].graph_node.local_id == pair[1].graph_node.local_id)
    {
        return Err(CorrespondenceBuildError::DuplicateGraphNode);
    }
    Ok(CorrespondenceIndex {
        source_lease,
        generation,
        regions: regions.into_boxed_slice(),
    })
}

mod oracle;
pub use oracle::verify_structural_topology_oracle;

fn range(start: u32, end: u32) -> Result<SourceByteSpan, CorrespondenceBuildError> {
    if start >= end {
        return Err(CorrespondenceBuildError::InvalidProducerPage);
    }
    Ok(SourceByteSpan {
        start_byte: start,
        end_byte: end,
    })
}

#[allow(clippy::too_many_arguments)]
fn make_mapping(
    source_lease: PhoenixDocumentLeaseBinding,
    generation: GraphGenerationBinding,
    producer_page: ProducerPage,
    page_ordinal: usize,
    source_coordinate_hash: [u8; 32],
    kind: StructuralRegionKind,
    region_id: StructuralRegionId,
    byte_range: SourceByteSpan,
    local_id: genesis_types::NodeId,
) -> StructuralCorrespondence {
    StructuralCorrespondence {
        source_lease,
        source: SourceBinding {
            doc_id: source_lease.doc_id,
            revision_id: source_lease.revision,
            content_blake3: Blake3Digest(source_lease.content_blake3),
            span: byte_range,
        },
        region: TypedStructuralRegion {
            kind,
            region_id,
            byte_range,
        },
        graph_node: GraphNodeId {
            namespace: source_lease.namespace,
            local_id,
        },
        generation,
        mapping_provenance: MappingProvenance {
            producer_page,
            page_ordinal: u32::try_from(page_ordinal).unwrap_or(u32::MAX),
            source_coordinate_hash,
        },
    }
}

/// Reopen a PGG2 file from an expected SHA-256. Used by fixtures and callers that have a saved
/// path rather than a retained `Pgg2Fixture` value.
pub fn open_parent_generation(
    path: &Path,
    expected_sha256: [u8; 32],
) -> Result<Pgg2Fixture, Pgg2Error> {
    Pgg2Fixture::open(
        path,
        genesis_phoenix_adapter::Pgg2OpenOptions {
            expected_file_sha256: expected_sha256,
        },
    )
}

pub fn sha256_file(path: &Path) -> std::io::Result<[u8; 32]> {
    let bytes = std::fs::read(path)?;
    Ok(Sha256::digest(bytes).into())
}
