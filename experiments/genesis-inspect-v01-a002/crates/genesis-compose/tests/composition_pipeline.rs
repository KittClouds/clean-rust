use genesis_compose::{
    compose_supplied_observations, inspect_search_response, simulate_retraction, traverse_pinned,
    CompositionShape, RetractionPlan, SourceDocument,
};
use genesis_core::{CompiledQuery, DocumentInput, Index, QueryWorkspace, SearchBudget};
use genesis_graph::{
    CsrGraph, GraphAutomaton, GraphEdge, GraphWorkspace, ReadOnlyGraphProvider, SearchStatus,
    TraversalBudget,
};
use genesis_types::{
    AuthoritySnapshotBinding, AuthorityTier, AutomatonState, Blake3Digest, EdgeId, EntityId,
    EvidenceSpanId, GraphSnapshotBinding, NodeId, PinnedQueryEnvironment, RelationType, RevisionId,
    SourceBinding, SourceByteSpan,
};
use genesis_verify::{Modality, Polarity, QuerySlot, ScopeContext, TypedWitness};
use living_tms::{ArtifactState, ArtifactVersion, ClaimState, ClaimVersion};
use phoenix_analysis_contract::{
    AnalysisChunkRecord, AnalysisModelIdentity, AnalysisSentenceRecord, AnalysisSpanRecord,
    DocumentAnalysisBinding, PhoenixStructuralSubstrateV1, StructuralDialogueHint,
    StructuralSentenceQuality, StructuralSpanKind, STRUCTURAL_SUBSTRATE_CONTRACT,
};

const TEXT: &str = "Ada greets Bex. Ada greets Bex.";

#[test]
fn retrieval_structure_graph_witness_and_retraction_compose_without_cross_identity_inference() {
    let dir = tempfile::tempdir().unwrap();
    let index_path = dir.path().join("fixture.gidx");
    Index::write_artifact(
        &index_path,
        &[DocumentInput {
            doc_id: 41,
            revision_id: 7,
            title: "synthetic fixture".into(),
            text: TEXT.into(),
        }],
        true,
    )
    .unwrap();
    let index = Index::open_verified(&index_path).unwrap();
    let mut query_workspace = QueryWorkspace::new(&index);
    let response = index
        .query(
            &mut query_workspace,
            &CompiledQuery::from_text("Ada Bex"),
            SearchBudget { candidate_limit: 8 },
        )
        .unwrap();
    assert_eq!(response.hits.len(), 1);

    let structure = structural_fixture(TEXT);
    let source = SourceDocument {
        source: genesis_coordinates::RetrievedSource {
            doc_id: 41,
            revision_id: 7,
            text: TEXT,
        },
        structure: &structure,
    };
    assert!(matches!(
        inspect_search_response(&response, &[source], "Ada Bex", 2),
        Err(genesis_compose::CompositionError::AnchorBudgetExceeded(2))
    ));
    let retrieval = inspect_search_response(&response, &[source], "Ada Bex", 16).unwrap();
    assert_eq!(retrieval.hit_count, 1);
    assert_eq!(retrieval.unanchored_hit_count, 0);
    assert_eq!(retrieval.anchors.len(), 4);
    assert!(retrieval.anchors.iter().all(|anchor| {
        anchor.region.paragraph == SourceByteSpan::new(0, TEXT.len() as u32).unwrap()
    }));

    let graph = tiny_graph();
    let graph_environment = graph.query_environment().unwrap();
    let mut graph_workspace = GraphWorkspace::default();
    let graph_trace = traverse_pinned(
        &graph,
        &StructuralContainmentAutomaton,
        &[(NodeId(1), AutomatonState(0))],
        None,
        TraversalBudget::new(8, 8, 8, 8),
        &mut graph_workspace,
    )
    .unwrap();
    assert_eq!(graph_trace.query_environment, graph_environment);
    assert_eq!(graph_trace.status, SearchStatus::Exhausted);
    assert_eq!(graph_trace.visits.len(), 3);

    let positive_a = [retrieval.anchors[0].id];
    let positive_b = [retrieval.anchors[2].id];
    let witnesses = [
        typed_witness(101, retrieval.anchors[0].source, &positive_a),
        typed_witness(102, retrieval.anchors[2].source, &positive_b),
    ];
    let composition = compose_supplied_observations(
        retrieval,
        graph_trace,
        CompositionShape {
            predicate: RelationType::DependsOn,
            slots: [
                QuerySlot::Constant(EntityId(1)),
                QuerySlot::Constant(EntityId(2)),
            ],
            scope: ScopeContext {
                context_key: Some("fixture-context"),
                operand_granularity: [Some("entity"), Some("entity")],
                revision: Some(RevisionId(7)),
            },
        },
        &witnesses,
    )
    .unwrap();
    assert_eq!(composition.assessment.binding_verdicts.len(), 1);
    assert_eq!(
        composition.assessment.binding_verdicts[0].state,
        genesis_verify::BearingState::Support
    );

    let retracted = simulate_retraction(
        &composition,
        &witnesses,
        0,
        RetractionPlan {
            claim: ClaimVersion {
                claim_id: 700,
                version: 1,
            },
            artifact: ArtifactVersion {
                artifact_id: 800,
                version: 1,
            },
            evidence_to_retract: positive_a[0],
        },
    )
    .unwrap();
    assert_eq!(retracted.before, ClaimState::Supported);
    assert_eq!(retracted.after, ClaimState::Supported);
    assert_eq!(retracted.artifact_before, ArtifactState::Current);
    assert_eq!(retracted.artifact_after, ArtifactState::NeedsRefresh);
    assert!(retracted
        .update
        .dirty_artifacts
        .contains(&retracted.artifact));
}

#[test]
fn inspected_witness_cannot_claim_a_different_source_binding() {
    let dir = tempfile::tempdir().unwrap();
    let index_path = dir.path().join("fixture.gidx");
    Index::write_artifact(
        &index_path,
        &[DocumentInput {
            doc_id: 41,
            revision_id: 7,
            title: "synthetic fixture".into(),
            text: TEXT.into(),
        }],
        true,
    )
    .unwrap();
    let index = Index::open_verified(&index_path).unwrap();
    let mut ws = QueryWorkspace::new(&index);
    let response = index
        .query(
            &mut ws,
            &CompiledQuery::from_text("Ada Bex"),
            SearchBudget { candidate_limit: 8 },
        )
        .unwrap();
    let structure = structural_fixture(TEXT);
    let source = SourceDocument {
        source: genesis_coordinates::RetrievedSource {
            doc_id: 41,
            revision_id: 7,
            text: TEXT,
        },
        structure: &structure,
    };
    let retrieval = inspect_search_response(&response, &[source], "Ada Bex", 16).unwrap();
    let provenance = [retrieval.anchors[0].id];
    let mut bad = typed_witness(101, retrieval.anchors[0].source, &provenance);
    bad.binding = SourceBinding {
        span: SourceByteSpan::new(0, 1).unwrap(),
        ..bad.binding
    };
    let graph = tiny_graph();
    let mut graph_ws = GraphWorkspace::default();
    let graph_trace = traverse_pinned(
        &graph,
        &StructuralContainmentAutomaton,
        &[(NodeId(1), AutomatonState(0))],
        None,
        TraversalBudget::new(8, 8, 8, 8),
        &mut graph_ws,
    )
    .unwrap();
    let result = compose_supplied_observations(
        retrieval,
        graph_trace,
        CompositionShape {
            predicate: RelationType::DependsOn,
            slots: [
                QuerySlot::Constant(EntityId(1)),
                QuerySlot::Constant(EntityId(2)),
            ],
            scope: ScopeContext {
                context_key: Some("fixture-context"),
                operand_granularity: [Some("entity"), Some("entity")],
                revision: Some(RevisionId(7)),
            },
        },
        &[bad],
    );
    assert!(matches!(
        result,
        Err(genesis_compose::CompositionError::WitnessBindingNotGrounded(101))
    ));
}

fn typed_witness<'a>(
    witness_id: u64,
    binding: SourceBinding,
    provenance: &'a [EvidenceSpanId],
) -> TypedWitness<'a> {
    TypedWitness {
        witness_id,
        binding,
        additional_bindings: &[],
        predicate: RelationType::DependsOn,
        ordered_operands: [EntityId(1), EntityId(2)],
        operand_kinds: [Some("entity"), Some("entity")],
        order_known: true,
        scope: ScopeContext {
            context_key: Some("fixture-context"),
            operand_granularity: [Some("entity"), Some("entity")],
            revision: Some(RevisionId(7)),
        },
        polarity: Polarity::Positive,
        modality: Modality::Established,
        authority_tier: AuthorityTier::Proposed,
        domain_authority: None,
        authority_operands: None,
        provenance,
    }
}

struct StructuralContainmentAutomaton;

impl GraphAutomaton for StructuralContainmentAutomaton {
    fn transition(&self, state: AutomatonState, edge: GraphEdge) -> Option<AutomatonState> {
        match (state.0, edge.relation) {
            (0, RelationType::DocumentContainsChapter) => Some(AutomatonState(1)),
            (1, RelationType::ChapterContainsParagraph) => Some(AutomatonState(2)),
            _ => None,
        }
    }
}

fn tiny_graph() -> CsrGraph {
    let environment = PinnedQueryEnvironment {
        topology: GraphSnapshotBinding {
            revision: 12,
            generation_hash: Blake3Digest([0x12; 32]),
        },
        authority: AuthoritySnapshotBinding {
            revision: 13,
            generation_hash: Blake3Digest([0x13; 32]),
        },
    };
    CsrGraph::from_edges_bound(
        &[NodeId(1), NodeId(2), NodeId(3)],
        &[
            GraphEdge {
                from: NodeId(1),
                to: NodeId(2),
                edge_id: EdgeId(1),
                relation: RelationType::DocumentContainsChapter,
            },
            GraphEdge {
                from: NodeId(2),
                to: NodeId(3),
                edge_id: EdgeId(2),
                relation: RelationType::ChapterContainsParagraph,
            },
        ],
        Some(environment),
    )
    .unwrap()
}

fn structural_fixture(text: &str) -> PhoenixStructuralSubstrateV1 {
    let len = text.len() as u32;
    let digest = *blake3::hash(text.as_bytes()).as_bytes();
    let model = || AnalysisModelIdentity {
        model_id: "fixture".into(),
        artifact_hash: [1; 32],
        config_hash: [2; 32],
        runtime_id: "test".into(),
    };
    PhoenixStructuralSubstrateV1 {
        schema: STRUCTURAL_SUBSTRATE_CONTRACT.into(),
        binding: DocumentAnalysisBinding {
            source_document_id: "fixture-doc-41".into(),
            native_document_id: 41,
            document_revision: 7,
            content_hash: digest,
            analysis_generation: 1,
            source_registry_revision: 1,
            target_registry_revision: 2,
            producer_binary_hash: [3; 32],
            chunker: model(),
            dynamic_ner: model(),
            nli: model(),
        },
        source_len: len,
        chunks: vec![AnalysisChunkRecord {
            start: 0,
            end: len,
            sentence_start: 0,
            sentence_end: 1,
            paragraph_start: 0,
            paragraph_end: 1,
            chapter_index: 0,
            token_count: 6,
            content_hash: 0,
            dialogue_hint: StructuralDialogueHint::None,
        }],
        sentences: vec![AnalysisSentenceRecord {
            start: 0,
            end: len,
            paragraph_index: 0,
            chapter_index: 0,
            token_count: 6,
            content_hash: 0,
            quality: StructuralSentenceQuality::Complete,
            dialogue_hint: StructuralDialogueHint::None,
        }],
        spans: vec![
            AnalysisSpanRecord {
                kind: StructuralSpanKind::Chapter,
                start: 0,
                end: len,
                parent_index: u32::MAX,
                child_start: 0,
                child_end: 1,
                token_count: 6,
                content_hash: 0,
                label: "Fixture chapter".into(),
                dialogue_hint: StructuralDialogueHint::None,
            },
            AnalysisSpanRecord {
                kind: StructuralSpanKind::Paragraph,
                start: 0,
                end: len,
                parent_index: 0,
                child_start: 0,
                child_end: 1,
                token_count: 6,
                content_hash: 0,
                label: String::new(),
                dialogue_hint: StructuralDialogueHint::None,
            },
        ],
    }
}
