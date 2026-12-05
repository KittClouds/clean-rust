use std::ops::ControlFlow;

use genesis_graph::{GraphEdge, ReadOnlyGraphProvider};
use genesis_phoenix_adapter::Pgg2Fixture;
use genesis_types::RelationType;
use phoenix_analysis_contract::{PhoenixStructuralSubstrateV1, StructuralSpanKind};
use phoenix_graph_generation_v2::{
    ChapterRecord, ChunkRecord, DocumentRecord, PageKind, ParagraphRecord, SentenceRecord,
    StructuralEdgeRecord,
};
use sha2::{Digest, Sha256};

use super::{CorrespondenceBuildError, StructuralTopologyOracleReceipt};
/// Differential oracle for the actual Phoenix topology. Expected edges are rebuilt from the
/// source substrate's parent/child indices; observed edges are streamed from the verified PGG2
/// provider. It therefore checks producer topology against Phoenix source records rather than
/// comparing two graph representations that share one decoded edge array.
pub fn verify_structural_topology_oracle(
    structural: &PhoenixStructuralSubstrateV1,
    graph: &Pgg2Fixture,
) -> Result<StructuralTopologyOracleReceipt, CorrespondenceBuildError> {
    structural
        .validate()
        .map_err(|_| CorrespondenceBuildError::InvalidSubstrate)?;
    let generation = graph.generation();
    let documents = generation
        .typed_page::<DocumentRecord>(PageKind::Documents)
        .map_err(|_| CorrespondenceBuildError::InvalidProducerPage)?;
    let chapters = generation
        .typed_page::<ChapterRecord>(PageKind::Chapters)
        .map_err(|_| CorrespondenceBuildError::InvalidProducerPage)?;
    let paragraphs = generation
        .typed_page::<ParagraphRecord>(PageKind::Paragraphs)
        .map_err(|_| CorrespondenceBuildError::InvalidProducerPage)?;
    let sentences = generation
        .typed_page::<SentenceRecord>(PageKind::Sentences)
        .map_err(|_| CorrespondenceBuildError::InvalidProducerPage)?;
    let chunks = generation
        .typed_page::<ChunkRecord>(PageKind::Chunks)
        .map_err(|_| CorrespondenceBuildError::InvalidProducerPage)?;
    let actual_records = generation
        .typed_page::<StructuralEdgeRecord>(PageKind::StructuralEdges)
        .map_err(|_| CorrespondenceBuildError::InvalidProducerPage)?;
    if documents.len() != 1
        || chapters.len()
            != structural
                .spans
                .iter()
                .filter(|item| item.kind == StructuralSpanKind::Chapter)
                .count()
        || paragraphs.len()
            != structural
                .spans
                .iter()
                .filter(|item| item.kind == StructuralSpanKind::Paragraph)
                .count()
        || sentences.len() != structural.sentences.len()
        || chunks.len() != structural.chunks.len()
    {
        return Err(CorrespondenceBuildError::InvalidProducerPage);
    }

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
    let mut expected = Vec::<(u64, u64, RelationType)>::new();
    expected
        .try_reserve_exact(actual_records.len())
        .map_err(|_| CorrespondenceBuildError::AllocationFailed)?;
    for (source, record) in source_chapters.iter().zip(chapters) {
        if (source.start, source.end) != (record.start, record.end) {
            return Err(CorrespondenceBuildError::InvalidProducerPage);
        }
        expected.push((
            documents[0].id,
            record.id,
            RelationType::DocumentContainsChapter,
        ));
    }
    for (source, record) in source_paragraphs.iter().zip(paragraphs) {
        if (source.start, source.end) != (record.start, record.end) {
            return Err(CorrespondenceBuildError::InvalidProducerPage);
        }
        let parent = chapters
            .get(source.parent_index as usize)
            .ok_or(CorrespondenceBuildError::InvalidProducerPage)?;
        expected.push((parent.id, record.id, RelationType::ChapterContainsParagraph));
    }
    for (source, record) in structural.sentences.iter().zip(sentences) {
        if (source.start, source.end) != (record.start, record.end) {
            return Err(CorrespondenceBuildError::InvalidProducerPage);
        }
        let parent = paragraphs
            .get(source.paragraph_index as usize)
            .ok_or(CorrespondenceBuildError::InvalidProducerPage)?;
        expected.push((
            parent.id,
            record.id,
            RelationType::ParagraphContainsSentence,
        ));
    }
    for (source, record) in structural.chunks.iter().zip(chunks) {
        if (source.start, source.end) != (record.start, record.end) {
            return Err(CorrespondenceBuildError::InvalidProducerPage);
        }
        expected.push((
            documents[0].id,
            record.id,
            RelationType::DocumentContainsDynamicChunk,
        ));
    }
    expected.sort_unstable();

    let provider = graph.global_edge_scan();
    let mut observed = Vec::<(u64, u64, RelationType)>::with_capacity(actual_records.len());
    for node in graph.node_ids() {
        provider
            .for_each_outgoing(*node, |edge: GraphEdge| {
                observed.push((edge.from.0, edge.to.0, edge.relation));
                ControlFlow::Continue(())
            })
            .map_err(|_| CorrespondenceBuildError::InvalidProducerPage)?;
    }
    observed.sort_unstable();
    let expected_digest_sha256 = hash_topology(&expected);
    let observed_digest_sha256 = hash_topology(&observed);
    Ok(StructuralTopologyOracleReceipt {
        expected_edge_count: expected.len(),
        observed_edge_count: observed.len(),
        exact_match: expected == observed,
        expected_digest_sha256,
        observed_digest_sha256,
    })
}

fn hash_topology(edges: &[(u64, u64, RelationType)]) -> [u8; 32] {
    let mut hasher = Sha256::new();
    for (from, to, relation) in edges {
        hasher.update(from.to_le_bytes());
        hasher.update(to.to_le_bytes());
        let relation_tag: u16 = match relation {
            RelationType::DocumentContainsChapter => 1,
            RelationType::ChapterContainsParagraph => 2,
            RelationType::ParagraphContainsSentence => 3,
            RelationType::DocumentContainsDynamicChunk => 4,
            _ => u16::MAX,
        };
        hasher.update(relation_tag.to_le_bytes());
    }
    hasher.finalize().into()
}
