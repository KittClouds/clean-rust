use std::path::PathBuf;

use genesis_compose::{
    verify_structural_topology_oracle, CorrespondenceResolution, GraphNodeId, SourceDocument,
    SourceNamespaceId, StructuralRegionKind, UnresolvedReason,
};
use genesis_coordinates::RetrievedSource;
use genesis_core::{CompiledQuery, QueryWorkspace, SearchBudget};
use genesis_graph::{traverse, GraphAutomaton, GraphWorkspace, SearchStatus};
use genesis_phoenix_adapter::Pgg2Sidecar;
use genesis_types::{AutomatonState, Blake3Digest, SourceBinding, SourceByteSpan};
use phoenix_analysis_contract::StructuralSpanKind;

#[path = "common/ge03c_fixture.rs"]
mod ge03c_fixture;
use ge03c_fixture::{
    fixture, resolve_index, traversal_budget, AllowRead, BuiltDocument, DenyRead,
    ParagraphToSentence, FIXTURE_NAMESPACE, UNIQUE_WORD,
};
#[test]
fn valid_paired_fixture_round_trips_retrieval_graph_and_exact_source() {
    let persistent = std::env::var_os("GE03C_FIXTURE_OUT").map(PathBuf::from);
    let fixture = fixture(persistent.as_deref());
    assert!(fixture.docs[0].lease.content.contains("Café"));
    assert!(fixture.docs[0].lease.content.contains("🦊"));
    assert!(fixture.docs[0].lease.content.contains("\r\n"));

    let index = resolve_index(&fixture.docs[0]);
    let oracle =
        verify_structural_topology_oracle(&fixture.docs[0].structural, &fixture.docs[0].graph)
            .unwrap();
    assert!(
        oracle.exact_match,
        "source-substrate oracle must match PGG2 topology"
    );
    assert_eq!(oracle.expected_edge_count, oracle.observed_edge_count);

    let sidecar = Pgg2Sidecar::open(
        &fixture.docs[0].sidecar_path,
        fixture.docs[0].graph.binding(),
        fixture.docs[0].sidecar_sha256,
    )
    .unwrap();
    let transient = fixture.docs[0].graph.build_transient_csr().unwrap();
    let mut query_workspace = QueryWorkspace::new(&fixture.index);
    let response = fixture
        .index
        .query(
            &mut query_workspace,
            &CompiledQuery::from_text(UNIQUE_WORD),
            SearchBudget {
                candidate_limit: 10,
            },
        )
        .unwrap();
    assert_eq!(response.hits.len(), 2);
    let sources = response
        .hits
        .iter()
        .map(|candidate| {
            let doc = fixture
                .docs
                .iter()
                .find(|doc| doc.lease.entry_id.0 == candidate.source.doc_id)
                .unwrap();
            SourceDocument {
                source: RetrievedSource {
                    doc_id: doc.lease.entry_id.0,
                    revision_id: doc.lease.revision.0,
                    text: &doc.lease.content,
                },
                structure: &doc.structural,
            }
        })
        .collect::<Vec<_>>();
    let inspected =
        genesis_compose::inspect_search_response(&response, &sources, UNIQUE_WORD, 256).unwrap();
    let anchor = inspected
        .anchors
        .iter()
        .find(|item| item.source.doc_id == fixture.docs[0].lease.entry_id.0)
        .unwrap();
    let paragraph = match index.resolve_anchor(
        FIXTURE_NAMESPACE,
        anchor.source,
        StructuralRegionKind::Paragraph,
        None,
    ) {
        CorrespondenceResolution::Resolved(value) => value,
        other => panic!("paragraph anchor must map uniquely: {other:?}"),
    };

    let starts = [(paragraph.graph_node.local_id, AutomatonState(0))];
    let mut global_workspace = GraphWorkspace::default();
    let global = traverse(
        &transient,
        &ParagraphToSentence,
        &genesis_graph::BreadthFirst,
        &starts,
        None,
        traversal_budget(10_000),
        &mut global_workspace,
    )
    .unwrap();
    let mut mapped_workspace = GraphWorkspace::default();
    let mapped = traverse(
        &sidecar,
        &ParagraphToSentence,
        &genesis_graph::BreadthFirst,
        &starts,
        None,
        traversal_budget(10_000),
        &mut mapped_workspace,
    )
    .unwrap();
    assert_eq!(global.status, SearchStatus::Exhausted);
    assert_eq!(global.status, mapped.status);
    assert_eq!(global.edges_examined, mapped.edges_examined);
    assert_eq!(global.visits, mapped.visits);
    assert!(global.visits.len() >= 2);

    for visit in global.visits {
        let reverse = index
            .reverse_resolve(
                FIXTURE_NAMESPACE,
                GraphNodeId {
                    namespace: FIXTURE_NAMESPACE,
                    local_id: visit.node,
                },
                index.generation(),
                &fixture.docs[0].lease,
                &AllowRead,
            )
            .unwrap();
        let start = reverse.correspondence.region.byte_range.start_byte as usize;
        let end = reverse.correspondence.region.byte_range.end_byte as usize;
        assert_eq!(reverse.text, &fixture.docs[0].lease.content[start..end]);
    }
}

#[test]
fn same_span_paragraph_and_sentence_keep_distinct_typed_identity() {
    let fixture = fixture(None);
    let doc = &fixture.docs[0];
    let index = resolve_index(doc);
    let paragraph = doc
        .structural
        .spans
        .iter()
        .find(|span| {
            span.kind == StructuralSpanKind::Paragraph
                && &doc.lease.content[span.start as usize..span.end as usize]
                    == "One sentence paragraph is exactly aligned."
        })
        .unwrap();
    let sentence = doc
        .structural
        .sentences
        .iter()
        .find(|sentence| (sentence.start, sentence.end) == (paragraph.start, paragraph.end))
        .unwrap();
    let paragraph_map = index
        .regions()
        .iter()
        .find(|item| {
            item.region.kind == StructuralRegionKind::Paragraph
                && item.region.byte_range
                    == SourceByteSpan {
                        start_byte: paragraph.start,
                        end_byte: paragraph.end,
                    }
        })
        .unwrap();
    let sentence_map = index
        .regions()
        .iter()
        .find(|item| {
            item.region.kind == StructuralRegionKind::Sentence
                && item.region.byte_range
                    == SourceByteSpan {
                        start_byte: sentence.start,
                        end_byte: sentence.end,
                    }
        })
        .unwrap();
    assert_ne!(paragraph_map.region.kind, sentence_map.region.kind);
    assert_ne!(paragraph_map.graph_node, sentence_map.graph_node);
}

#[test]
fn identical_text_in_distinct_documents_never_cross_links() {
    let fixture = fixture(None);
    assert_eq!(fixture.docs[0].lease.content, fixture.docs[1].lease.content);
    assert_ne!(
        fixture.docs[0].lease.entry_id,
        fixture.docs[1].lease.entry_id
    );
    let left = resolve_index(&fixture.docs[0]);
    let right = resolve_index(&fixture.docs[1]);
    let span = SourceByteSpan {
        start_byte: 0,
        end_byte: UNIQUE_WORD.len() as u32,
    };
    let binding = SourceBinding {
        doc_id: fixture.docs[0].lease.entry_id.0,
        revision_id: fixture.docs[0].lease.revision.0,
        content_blake3: Blake3Digest(fixture.docs[0].lease.content_hash.0),
        span,
    };
    assert!(matches!(
        right.resolve_anchor(
            FIXTURE_NAMESPACE,
            binding,
            StructuralRegionKind::Document,
            None
        ),
        CorrespondenceResolution::Rejected(_)
    ));
    assert_ne!(left.source_lease().doc_id, right.source_lease().doc_id);
}

#[test]
fn wrong_namespace_is_rejected() {
    let fixture = fixture(None);
    let doc = &fixture.docs[0];
    let index = resolve_index(doc);
    let binding = full_binding(doc);
    assert_eq!(
        index.resolve_anchor(
            SourceNamespaceId(55),
            binding,
            StructuralRegionKind::Document,
            None
        ),
        CorrespondenceResolution::Rejected(genesis_compose::RejectedReason::WrongNamespace)
    );
}

#[test]
fn wrong_revision_and_digest_are_rejected() {
    let fixture = fixture(None);
    let doc = &fixture.docs[0];
    let index = resolve_index(doc);
    let mut binding = full_binding(doc);
    binding.revision_id += 1;
    assert_eq!(
        index.resolve_anchor(
            FIXTURE_NAMESPACE,
            binding,
            StructuralRegionKind::Document,
            None
        ),
        CorrespondenceResolution::Rejected(genesis_compose::RejectedReason::StaleRevision)
    );
    binding = full_binding(doc);
    binding.content_blake3 = Blake3Digest([0xEE; 32]);
    assert_eq!(
        index.resolve_anchor(
            FIXTURE_NAMESPACE,
            binding,
            StructuralRegionKind::Document,
            None
        ),
        CorrespondenceResolution::Rejected(genesis_compose::RejectedReason::SourceDigestMismatch)
    );
}

#[test]
fn wrong_graph_generation_is_rejected_on_reverse_resolution() {
    let fixture = fixture(None);
    let doc = &fixture.docs[0];
    let index = resolve_index(doc);
    let mapping = index
        .regions()
        .iter()
        .find(|item| item.region.kind == StructuralRegionKind::Document)
        .unwrap();
    let mut generation = index.generation();
    generation.pgg2_sha256[0] ^= 1;
    let result = index.reverse_resolve(
        FIXTURE_NAMESPACE,
        mapping.graph_node,
        generation,
        &doc.lease,
        &AllowRead,
    );
    assert_eq!(
        result.unwrap_err(),
        CorrespondenceResolution::Rejected(genesis_compose::RejectedReason::WrongGraphGeneration)
    );
}

#[test]
fn overlapping_chunks_without_region_id_remain_ambiguous() {
    let fixture = fixture(None);
    let doc = &fixture.docs[0];
    let index = resolve_index(doc);
    assert!(
        doc.structural.chunks.len() > 1,
        "fixture must contain multiple chunks"
    );
    let pair = doc
        .structural
        .chunks
        .windows(2)
        .find(|pair| pair[0].start < pair[1].end && pair[1].start < pair[0].end)
        .expect("sliding chunks must overlap");
    let start = pair[1].start.max(pair[0].start);
    let anchor = SourceBinding {
        doc_id: doc.lease.entry_id.0,
        revision_id: doc.lease.revision.0,
        content_blake3: Blake3Digest(doc.lease.content_hash.0),
        span: SourceByteSpan {
            start_byte: start,
            end_byte: start + 1,
        },
    };
    assert!(matches!(
        index.resolve_anchor(FIXTURE_NAMESPACE, anchor, StructuralRegionKind::Chunk, None),
        CorrespondenceResolution::Ambiguous(_)
    ));
}

#[test]
fn missing_mapping_stays_unresolved() {
    let fixture = fixture(None);
    let doc = &fixture.docs[0];
    let index = resolve_index(doc);
    let anchor = full_binding(doc);
    assert_eq!(
        index.resolve_anchor(
            FIXTURE_NAMESPACE,
            anchor,
            StructuralRegionKind::Sentence,
            Some(genesis_compose::StructuralRegionId(u64::MAX))
        ),
        CorrespondenceResolution::Unresolved(UnresolvedReason::MissingMapping)
    );
}

#[test]
fn authority_without_review_pages_is_explicitly_unavailable() {
    let fixture = fixture(None);
    let index = resolve_index(&fixture.docs[0]);
    assert_eq!(
        index.authority_binding(),
        Err(UnresolvedReason::AuthorityUnavailable)
    );
}

#[test]
fn revoked_source_permission_blocks_reverse_resolution() {
    let fixture = fixture(None);
    let doc = &fixture.docs[0];
    let index = resolve_index(doc);
    let mapping = index
        .regions()
        .iter()
        .find(|item| item.region.kind == StructuralRegionKind::Document)
        .unwrap();
    let result = index.reverse_resolve(
        FIXTURE_NAMESPACE,
        mapping.graph_node,
        index.generation(),
        &doc.lease,
        &DenyRead,
    );
    assert_eq!(
        result.unwrap_err(),
        CorrespondenceResolution::Rejected(genesis_compose::RejectedReason::PermissionDenied)
    );
}

#[test]
fn budget_exhaustion_is_incomplete_and_resolved_visits_remain_valid() {
    let fixture = fixture(None);
    let doc = &fixture.docs[0];
    let index = resolve_index(doc);
    let root = index
        .regions()
        .iter()
        .find(|item| item.region.kind == StructuralRegionKind::Document)
        .unwrap();
    let graph = doc.graph.build_transient_csr().unwrap();
    let mut workspace = GraphWorkspace::default();
    let result = traverse(
        &graph,
        &AcceptAny,
        &genesis_graph::BreadthFirst,
        &[(root.graph_node.local_id, AutomatonState(0))],
        None,
        traversal_budget(2),
        &mut workspace,
    )
    .unwrap();
    assert!(matches!(result.status, SearchStatus::Incomplete(_)));
    assert!(result.edges_examined > 0);
    for visit in result.visits {
        index
            .reverse_resolve(
                FIXTURE_NAMESPACE,
                GraphNodeId {
                    namespace: FIXTURE_NAMESPACE,
                    local_id: visit.node,
                },
                index.generation(),
                &doc.lease,
                &AllowRead,
            )
            .unwrap();
    }
}

#[derive(Clone, Copy)]
struct AcceptAny;
impl GraphAutomaton for AcceptAny {
    fn transition(
        &self,
        state: AutomatonState,
        _: genesis_graph::GraphEdge,
    ) -> Option<AutomatonState> {
        Some(state)
    }
}

fn full_binding(doc: &BuiltDocument) -> SourceBinding {
    SourceBinding {
        doc_id: doc.lease.entry_id.0,
        revision_id: doc.lease.revision.0,
        content_blake3: Blake3Digest(doc.lease.content_hash.0),
        span: SourceByteSpan {
            start_byte: 0,
            end_byte: doc.lease.content.len() as u32,
        },
    }
}
