use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use genesis_compose::{
    build_correspondence_index, sha256_file, ReadPermissionDecision, SourceNamespaceId,
    SourcePermissionResolver,
};
use genesis_core::{DocumentInput, Index};
use genesis_graph::{GraphAutomaton, TraversalBudget};
use genesis_phoenix_adapter::{build_csr_sidecar_new, Pgg2Fixture, Pgg2OpenOptions};
use genesis_types::{AutomatonState, RelationType};
use phoenix_analysis_contract::{
    open_structural_artifact, write_structural_artifact_new, AnalysisModelIdentity,
    DocumentAnalysisBinding, PhoenixStructuralSubstrateV1, StructuralDialogueHint,
    StructuralSentenceQuality, StructuralSpanKind, NO_STRUCTURAL_PARENT,
    STRUCTURAL_SUBSTRATE_CONTRACT,
};
use phoenix_document_producer::{
    publish_or_reuse_structural_generation, StructuralProducerInput, VerifiedStructuralGeneration,
};
use phoenix_graph_generation_v2::CapabilityState;
use phoenix_workspace::{commit_document, open_document, EntryId, EntryKind, WorkspaceDocument};

pub(crate) const FIXTURE_NAMESPACE: SourceNamespaceId = SourceNamespaceId(0x4745_3033_4301);
pub(crate) const UNIQUE_WORD: &str = "Zorathium";

pub(crate) struct BuiltDocument {
    pub(crate) lease: phoenix_workspace::DocumentLease,
    pub(crate) structural: PhoenixStructuralSubstrateV1,
    pub(crate) producer: VerifiedStructuralGeneration,
    pub(crate) graph: Pgg2Fixture,
    pub(crate) sidecar_path: PathBuf,
    pub(crate) sidecar_sha256: [u8; 32],
}

pub(crate) struct Fixture {
    _temp: Option<tempfile::TempDir>,
    root: PathBuf,
    pub(crate) docs: Vec<BuiltDocument>,
    pub(crate) index: Index,
}

pub(crate) fn fixture(persist_to: Option<&Path>) -> Fixture {
    let (root, temp) = match persist_to {
        Some(path) => {
            assert!(!path.exists(), "fixture destination must be new: {path:?}");
            fs::create_dir_all(path).unwrap();
            (path.to_path_buf(), None)
        }
        None => {
            let temp = tempfile::tempdir().unwrap();
            (temp.path().to_path_buf(), Some(temp))
        }
    };
    let workspace_path = root.join("workspace.json");
    let mut workspace = WorkspaceDocument::seeded();
    let first = workspace
        .create(EntryId(4), EntryKind::Note, "GE03C synthetic one")
        .unwrap();
    let second = workspace
        .create(EntryId(4), EntryKind::Note, "GE03C identical text two")
        .unwrap();
    workspace.save_atomic(&workspace_path).unwrap();

    let text = synthetic_text();
    let first_lease = commit_text(&workspace_path, &workspace, first, &text);
    let second_lease = commit_text(&workspace_path, &workspace, second, &text);
    assert_eq!(first_lease.content.as_ref(), second_lease.content.as_ref());
    assert_ne!(first_lease.entry_id, second_lease.entry_id);

    let first_doc = build_document(&root, &workspace, first_lease);
    let second_doc = build_document(&root, &workspace, second_lease);
    let input_path = root.join("genesis-core.idx");
    let documents = [first, second].map(|id| DocumentInput {
        doc_id: id.0,
        revision_id: 1,
        title: format!("synthetic {id:?}"),
        text: text.clone(),
    });
    Index::write_artifact(&input_path, &documents, true).unwrap();
    let index = Index::open(&input_path).unwrap();
    let built = Fixture {
        _temp: temp,
        root,
        docs: vec![first_doc, second_doc],
        index,
    };
    if persist_to.is_some() {
        write_fixture_manifest(&built);
    }
    built
}

fn synthetic_text() -> String {
    let mut text = String::from(
        "## Chapter 1: Arrival\r\n\r\nCafé lights shimmered beside the old quay. 🦊 The map still smelled of rain.\r\n\r\nOne sentence paragraph is exactly aligned.\r\n\r\n",
    );
    for _ in 0..100 {
        text.push_str("Zorathium marks the northern signal tower. The brass compass points toward the hidden archive. ");
    }
    text.push_str(
        "\r\n\r\n## Chapter 2: Return\r\n\r\nThe travelers returned at dawn. Their notes remained unchanged.\r\n",
    );
    text
}

fn commit_text(
    workspace_path: &Path,
    workspace: &WorkspaceDocument,
    id: EntryId,
    text: &str,
) -> phoenix_workspace::DocumentLease {
    let empty = open_document(workspace_path, workspace, id).unwrap();
    commit_document(workspace_path, workspace, empty.token(), text).unwrap()
}

fn build_document(
    root: &Path,
    _workspace: &WorkspaceDocument,
    lease: phoenix_workspace::DocumentLease,
) -> BuiltDocument {
    let source_id = format!("ge03c:synthetic-workspace:{}", lease.entry_id.0);
    let chunked = phoenix_chunker_native::build_structural_substrate(
        &lease.content,
        &phoenix_chunker_native::ChunkerConfig::default(),
    );
    let identity = |name: &str, byte: u8| AnalysisModelIdentity {
        model_id: name.to_owned(),
        artifact_hash: [byte; 32],
        config_hash: [byte.wrapping_add(1); 32],
        runtime_id: "ge03c-structural-only".to_owned(),
    };
    let binding = DocumentAnalysisBinding {
        source_document_id: source_id,
        native_document_id: lease.entry_id.0,
        document_revision: lease.revision.0,
        content_hash: lease.content_hash.0,
        analysis_generation: 1,
        source_registry_revision: 0,
        target_registry_revision: 1,
        producer_binary_hash: *blake3::hash(b"phoenix-document-producer/v1 fixture integration")
            .as_bytes(),
        chunker: identity("phoenix-chunker/native-structural", 11),
        dynamic_ner: identity("not-run", 31),
        nli: identity("not-run", 51),
    };
    let structural = convert_chunker(&lease.content, binding, &chunked);
    structural.validate().unwrap();
    let structural_path = root.join(format!("structural-{}.pnss", lease.entry_id.0));
    let expected_structural_hash =
        write_structural_artifact_new(&structural_path, &structural).unwrap();
    let verified_structural = open_structural_artifact(&structural_path).unwrap();
    assert_eq!(
        verified_structural.artifact_hash(),
        expected_structural_hash
    );
    let structural = Arc::clone(verified_structural.structural());

    let graph_dir = root.join(format!("graph-{}", lease.entry_id.0));
    let producer = publish_or_reuse_structural_generation(
        &graph_dir,
        StructuralProducerInput {
            text: &lease.content,
            structural: &structural,
        },
    )
    .unwrap();
    assert_eq!(
        producer.receipt().capability_state,
        CapabilityState::Produced
    );
    let pgg2_path = producer.receipt().path.clone();
    let pgg2_sha256 = sha256_file(&pgg2_path).unwrap();
    let graph = Pgg2Fixture::open(
        &pgg2_path,
        Pgg2OpenOptions {
            expected_file_sha256: pgg2_sha256,
        },
    )
    .unwrap();
    let sidecar_path = pgg2_path.with_extension("gcsr");
    let sidecar_receipt = build_csr_sidecar_new(&graph, &sidecar_path).unwrap();
    let sidecar_sha256 = sidecar_receipt.file_sha256;
    let structural = Arc::try_unwrap(structural).unwrap_or_else(|shared| (*shared).clone());
    BuiltDocument {
        lease,
        structural,
        producer,
        graph,
        sidecar_path,
        sidecar_sha256,
    }
}

fn convert_chunker(
    text: &str,
    binding: DocumentAnalysisBinding,
    source: &phoenix_chunker_native::StructuralSubstrate,
) -> PhoenixStructuralSubstrateV1 {
    use phoenix_analysis_contract::{
        AnalysisChunkRecord, AnalysisSentenceRecord, AnalysisSpanRecord,
    };
    let chunks = source
        .base_chunks
        .iter()
        .map(|record| AnalysisChunkRecord {
            start: record.start as u32,
            end: record.end as u32,
            sentence_start: record.sentence_start as u32,
            sentence_end: record.sentence_end as u32,
            paragraph_start: record.paragraph_start as u32,
            paragraph_end: record.paragraph_end as u32,
            chapter_index: record
                .chapter_index
                .map(|value| value as u32)
                .unwrap_or(NO_STRUCTURAL_PARENT),
            token_count: record.token_count as u32,
            content_hash: record.content_hash,
            dialogue_hint: dialogue(record.dialogue_hint),
        })
        .collect();
    let sentences = source
        .sentences
        .iter()
        .map(|record| AnalysisSentenceRecord {
            start: record.start as u32,
            end: record.end as u32,
            paragraph_index: record.paragraph_index as u32,
            chapter_index: record.chapter_index as u32,
            token_count: record.token_count as u32,
            content_hash: record.content_hash,
            quality: quality(record.quality),
            dialogue_hint: dialogue(record.dialogue_hint),
        })
        .collect();
    let mut spans = Vec::with_capacity(source.paragraphs.len() + source.chapters.len());
    for record in &source.paragraphs {
        spans.push(AnalysisSpanRecord {
            kind: StructuralSpanKind::Paragraph,
            start: record.start as u32,
            end: record.end as u32,
            parent_index: record.chapter_index as u32,
            child_start: record.sentence_start as u32,
            child_end: record.sentence_end as u32,
            token_count: record.token_count as u32,
            content_hash: record.content_hash,
            label: String::new(),
            dialogue_hint: dialogue(record.dialogue_hint),
        });
    }
    for record in &source.chapters {
        spans.push(AnalysisSpanRecord {
            kind: StructuralSpanKind::Chapter,
            start: record.start as u32,
            end: record.end as u32,
            parent_index: NO_STRUCTURAL_PARENT,
            child_start: record.paragraph_start as u32,
            child_end: record.paragraph_end as u32,
            token_count: record.token_count as u32,
            content_hash: record.content_hash,
            label: record.title.clone(),
            dialogue_hint: StructuralDialogueHint::None,
        });
    }
    PhoenixStructuralSubstrateV1 {
        schema: STRUCTURAL_SUBSTRATE_CONTRACT.to_owned(),
        binding,
        source_len: text.len() as u32,
        chunks,
        sentences,
        spans,
    }
}

fn dialogue(value: phoenix_chunker_native::DialogueBoundaryHint) -> StructuralDialogueHint {
    match value {
        phoenix_chunker_native::DialogueBoundaryHint::None => StructuralDialogueHint::None,
        phoenix_chunker_native::DialogueBoundaryHint::OpensQuote => {
            StructuralDialogueHint::OpensQuote
        }
        phoenix_chunker_native::DialogueBoundaryHint::ClosesQuote => {
            StructuralDialogueHint::ClosesQuote
        }
        phoenix_chunker_native::DialogueBoundaryHint::QuotedSentence => {
            StructuralDialogueHint::QuotedSentence
        }
        phoenix_chunker_native::DialogueBoundaryHint::DialogueLine => {
            StructuralDialogueHint::DialogueLine
        }
    }
}

fn quality(value: phoenix_chunker_native::SentenceQuality) -> StructuralSentenceQuality {
    match value {
        phoenix_chunker_native::SentenceQuality::Empty => StructuralSentenceQuality::Empty,
        phoenix_chunker_native::SentenceQuality::Fragment => StructuralSentenceQuality::Fragment,
        phoenix_chunker_native::SentenceQuality::Complete => StructuralSentenceQuality::Complete,
        phoenix_chunker_native::SentenceQuality::RunOn => StructuralSentenceQuality::RunOn,
        phoenix_chunker_native::SentenceQuality::NoTerminalPunctuation => {
            StructuralSentenceQuality::NoTerminalPunctuation
        }
    }
}

fn write_fixture_manifest(fixture: &Fixture) {
    let rows = fixture.docs.iter().map(|doc| {
        let graph_stats = doc.graph.stats();
        serde_json::json!({
            "doc_id": doc.lease.entry_id.0,
            "revision": doc.lease.revision.0,
            "content_blake3": hex(&doc.lease.content_hash.0),
            "byte_len": doc.lease.content.len(),
            "pgg2_path": doc.graph.path(),
            "pgg2_sha256": hex(&doc.graph.binding().file_sha256),
            "generation_blake3": hex(&doc.graph.binding().generation_hash),
            "source_coordinate_hash": hex(&doc.producer.receipt().source_coordinate_hash),
            "structural_page_blake3": hex(&graph_stats.structural_page_blake3),
            "pgg2_bytes": graph_stats.pgg2_bytes,
            "graph_node_count": graph_stats.node_count,
            "structural_edge_count": graph_stats.structural_edge_count,
            "chapter_count": doc.structural.spans.iter().filter(|span| span.kind == StructuralSpanKind::Chapter).count(),
            "paragraph_count": doc.structural.spans.iter().filter(|span| span.kind == StructuralSpanKind::Paragraph).count(),
            "sentence_count": doc.structural.sentences.len(),
            "chunk_count": doc.structural.chunks.len(),
            "structural_regions": doc.structural.spans.len() + doc.structural.sentences.len() + doc.structural.chunks.len(),
            "sidecar_path": doc.sidecar_path,
            "sidecar_sha256": hex(&doc.sidecar_sha256),
            "dynamic_ner": "NotRun",
            "nli": "NotRun"
        })
    }).collect::<Vec<_>>();
    let value = serde_json::json!({
        "schema": "genesis.ge03c.synthetic-fixture/v1",
        "classification": "synthetic-development-only",
        "namespace": FIXTURE_NAMESPACE.0,
        "documents": rows,
        "source_text_persisted_in_local_workspace": true,
        "library_registration": "metadata-only",
        "production_authority": "none"
    });
    fs::write(
        fixture.root.join("GE03C-FIXTURE-MANIFEST.json"),
        serde_json::to_vec_pretty(&value).unwrap(),
    )
    .unwrap();
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|byte| format!("{byte:02x}")).collect()
}

pub(crate) struct AllowRead;
impl SourcePermissionResolver for AllowRead {
    fn check_read(
        &self,
        _: SourceNamespaceId,
        _: u64,
        _: u64,
        _: [u8; 32],
    ) -> ReadPermissionDecision {
        ReadPermissionDecision::Allowed
    }
}

pub(crate) struct DenyRead;
impl SourcePermissionResolver for DenyRead {
    fn check_read(
        &self,
        _: SourceNamespaceId,
        _: u64,
        _: u64,
        _: [u8; 32],
    ) -> ReadPermissionDecision {
        ReadPermissionDecision::Denied
    }
}

#[derive(Clone, Copy)]
pub(crate) struct ParagraphToSentence;
impl GraphAutomaton for ParagraphToSentence {
    fn transition(
        &self,
        state: AutomatonState,
        edge: genesis_graph::GraphEdge,
    ) -> Option<AutomatonState> {
        (edge.relation == RelationType::ParagraphContainsSentence).then_some(state)
    }
}

pub(crate) fn traversal_budget(edges: u64) -> TraversalBudget {
    TraversalBudget::new(edges, 65_536, 65_536, 64)
}

pub(crate) fn resolve_index(doc: &BuiltDocument) -> genesis_compose::CorrespondenceIndex {
    build_correspondence_index(
        FIXTURE_NAMESPACE,
        &doc.lease,
        &doc.structural,
        &doc.producer,
        &doc.graph,
    )
    .unwrap()
}
