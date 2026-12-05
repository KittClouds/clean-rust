use std::time::{Duration, Instant};

use genesis_compose::{
    traverse_pinned, CorrespondenceResolution, ReadPermissionDecision, SourcePermissionResolver,
    StructuralRegionKind,
};
use genesis_coordinates::RetrievedSource;
use genesis_core::{CompiledQuery, QueryWorkspace, SearchBudget};
use genesis_graph::{GraphAutomaton, GraphEdge, GraphWorkspace, SearchStatus, TraversalBudget};
use genesis_types::{AutomatonState, RelationType};
use serde::Serialize;
use sha2::{Digest, Sha256};

use crate::fixture::{load_fixture, InputFileBytes};
use crate::projection::{
    correspondence_projection, graph_projection, range, stage, topology_projection,
};
use crate::request::{
    GraphProviderName, InspectorRequest, RegionKindName, RequestError, MAX_REQUEST_BYTES,
};

const COOPERATIVE_DEADLINE: Duration = Duration::from_secs(5);

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum PermissionMode {
    NotRequested,
    ExplicitLocalFixtureRead,
    Denied,
}

#[derive(Clone, Debug)]
pub struct InspectionError {
    pub stage: &'static str,
    pub code: &'static str,
}

impl InspectionError {
    pub(crate) const fn input(code: &'static str) -> Self {
        Self {
            stage: "input",
            code,
        }
    }

    pub(crate) const fn failed(stage: &'static str, code: &'static str) -> Self {
        Self { stage, code }
    }

    pub(crate) const fn incomplete(code: &'static str) -> Self {
        Self {
            stage: "execution",
            code,
        }
    }
}

#[derive(Clone, Debug, Serialize)]
pub struct InspectionResult {
    pub schema: &'static str,
    pub deterministic: DeterministicProjection,
    pub execution: ExecutionProjection,
}

#[derive(Clone, Debug, Serialize)]
pub struct DeterministicProjection {
    pub request_id: String,
    pub request_sha256: String,
    pub executable_version: &'static str,
    pub source_identity: SourceIdentityProjection,
    pub index_sha256: String,
    pub retrieval_query: String,
    pub retrieval_candidate_limit: usize,
    pub positional_profile: &'static str,
    pub winner_retention: &'static str,
    pub retrieval_hit_count: usize,
    pub retrieval_coverage: CoverageProjection,
    pub hits: Vec<HitProjection>,
    pub anchors: Vec<AnchorProjection>,
    pub correspondence: Option<CorrespondenceProjection>,
    pub graph: Option<GraphProjection>,
    pub reverse_resolution: Option<ReverseProjection>,
    pub independent_topology_oracle: Option<TopologyProjection>,
    pub semantic_state: SemanticStateProjection,
    pub stages: Vec<StageProjection>,
    pub disposition: &'static str,
}

#[derive(Clone, Debug, Serialize)]
pub struct ExecutionProjection {
    pub executable_sha256: String,
    pub input_file_bytes: u64,
    pub input_file_breakdown: InputFileBytes,
    pub input_file_measurement_scope: &'static str,
    pub admitted_source_bytes: usize,
    pub source_bytes_returned: usize,
    pub cooperative_deadline_ms: u64,
    pub hard_deadline_ms: u64,
    pub elapsed_ms: u64,
    pub memory_measurement: &'static str,
}

#[derive(Clone, Debug, Serialize)]
pub struct SourceIdentityProjection {
    pub namespace: u64,
    pub graph_namespace: u64,
    pub document_id: u64,
    pub revision: u64,
    pub content_blake3: String,
    pub fixture_manifest_sha256: String,
    pub fixture_id: String,
    pub byte_len: usize,
    pub structural_artifact_sha256: String,
    pub pgg2_sha256: String,
    pub graph_generation_blake3: String,
    pub node_mapping_sha256: String,
    pub topology_revision: u64,
    pub review_authority: &'static str,
}

#[derive(Clone, Debug, Serialize)]
pub struct CoverageProjection {
    pub candidates_before_cap: usize,
    pub candidates_returned: usize,
    pub truncated_by_candidate_limit: bool,
    pub missing_source_bindings: usize,
    pub unanchored_hits: usize,
}

#[derive(Clone, Debug, Serialize)]
pub struct HitProjection {
    pub rank: usize,
    pub document_id: u64,
    pub revision: u64,
    pub score_bits: u64,
    pub full_document_start_byte: u32,
    pub full_document_end_byte: u32,
}

#[derive(Clone, Debug, Serialize)]
pub struct AnchorProjection {
    pub document_id: u64,
    pub revision: u64,
    pub start_byte: u32,
    pub end_byte: u32,
    pub query_position: u32,
    pub token_position: u32,
    pub segment: u32,
    pub sentence: RangeProjection,
    pub paragraph: RangeProjection,
    pub chapter: Option<RangeProjection>,
    pub analysis_generation: u64,
}

#[derive(Clone, Copy, Debug, Serialize)]
pub(crate) struct RangeProjection {
    pub start_byte: u32,
    pub end_byte: u32,
}

#[derive(Clone, Debug, Serialize)]
pub(crate) struct CorrespondenceProjection {
    pub status: &'static str,
    pub reason: Option<String>,
    pub region_kind: &'static str,
    pub region_id: Option<u64>,
    pub region_start_byte: Option<u32>,
    pub region_end_byte: Option<u32>,
    pub graph_namespace: Option<u64>,
    pub graph_node_id: Option<u64>,
    pub pgg2_sha256: String,
    pub topology_revision: u64,
    pub authority_snapshot: &'static str,
}

#[derive(Clone, Debug, Serialize)]
pub(crate) struct GraphProjection {
    pub provider: &'static str,
    pub status: String,
    pub edges_examined: u64,
    pub states_discovered: usize,
    pub frontier_limit: usize,
    pub state_limit: usize,
    pub edge_limit: u64,
    pub depth_limit: u32,
    pub topology_revision: u64,
    pub authority_snapshot: &'static str,
    pub visits: Vec<VisitProjection>,
}

#[derive(Clone, Debug, Serialize)]
pub(crate) struct VisitProjection {
    pub namespace: u64,
    pub node_id: u64,
    pub automaton_state: u16,
    pub depth: u32,
    pub via_edge_id: Option<u64>,
    pub region_kind: Option<&'static str>,
    pub region_id: Option<u64>,
    pub start_byte: Option<u32>,
    pub end_byte: Option<u32>,
}

#[derive(Clone, Debug, Serialize)]
pub struct ReverseProjection {
    pub status: &'static str,
    pub permission: &'static str,
    pub region_id: u64,
    pub start_byte: u32,
    pub end_byte: u32,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub source_slice: Option<String>,
}

#[derive(Clone, Debug, Serialize)]
pub(crate) struct TopologyProjection {
    pub status: &'static str,
    pub expected_edges: usize,
    pub observed_edges: usize,
    pub expected_digest_sha256: String,
    pub observed_digest_sha256: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct SemanticStateProjection {
    pub dynamic_ner: &'static str,
    pub nli: &'static str,
    pub review_authority: &'static str,
    pub semantic_assessment: &'static str,
}

#[derive(Clone, Debug, Serialize)]
pub(crate) struct StageProjection {
    pub stage: &'static str,
    pub status: &'static str,
    pub reason: Option<String>,
}

struct FixtureReadPermission {
    decision: ReadPermissionDecision,
    expected: (u64, u64, u64, [u8; 32]),
}

impl SourcePermissionResolver for FixtureReadPermission {
    fn check_read(
        &self,
        namespace: genesis_compose::SourceNamespaceId,
        doc_id: u64,
        revision: u64,
        digest: [u8; 32],
    ) -> ReadPermissionDecision {
        if (namespace.0, doc_id, revision, digest) == self.expected {
            self.decision
        } else {
            ReadPermissionDecision::Denied
        }
    }
}

#[derive(Clone, Copy)]
struct ParagraphToSentence;

impl GraphAutomaton for ParagraphToSentence {
    fn transition(&self, state: AutomatonState, edge: GraphEdge) -> Option<AutomatonState> {
        (edge.relation == RelationType::ParagraphContainsSentence).then_some(state)
    }
}

pub fn run_inspection(
    request: &InspectorRequest,
    permission_mode: PermissionMode,
) -> Result<InspectionResult, InspectionError> {
    let request_file_bytes = serde_json::to_vec(request)
        .map_err(|_| InspectionError::input("request_canonicalization_failed"))?
        .len();
    run_inspection_with_request_bytes(request, permission_mode, request_file_bytes)
}

pub fn run_inspection_with_request_bytes(
    request: &InspectorRequest,
    permission_mode: PermissionMode,
    request_file_bytes: usize,
) -> Result<InspectionResult, InspectionError> {
    request.validate().map_err(map_request_error)?;
    if request_file_bytes > MAX_REQUEST_BYTES {
        return Err(InspectionError::input("request_size_limit"));
    }
    let started = Instant::now();
    let request_bytes = serde_json::to_vec(request)
        .map_err(|_| InspectionError::input("request_canonicalization_failed"))?;
    let request_sha256 = hex(&Sha256::digest(&request_bytes));
    let fixture = load_fixture(request)?;
    check_deadline(started)?;

    let (namespace, selected_id, selected_revision, selected_digest, selected_len) =
        request.source_pin();
    let (index_hash, query, candidate_limit, max_anchors) = request.retrieval_pin();
    let mut query_workspace = QueryWorkspace::new(&fixture.index);
    let response = fixture
        .index
        .query(
            &mut query_workspace,
            &CompiledQuery::from_text(query),
            SearchBudget { candidate_limit },
        )
        .map_err(|_| InspectionError::failed("native_retrieval", "retrieval_failed"))?;
    if response.generation_sha256
        != crate::request::parse_hex32(index_hash).map_err(map_request_error)?
    {
        return Err(InspectionError::failed(
            "native_retrieval",
            "index_generation_binding_mismatch",
        ));
    }
    let stages = vec![
        stage("pinned_inputs", "verified", None),
        stage("native_retrieval", "completed", None),
    ];
    check_deadline(started)?;

    let contexts = response
        .hits
        .iter()
        .map(|candidate| {
            let document = fixture
                .documents
                .iter()
                .find(|document| document.lease.entry_id.0 == candidate.source.doc_id)
                .ok_or_else(|| InspectionError::failed("source_replay", "hit_source_missing"))?;
            Ok(genesis_compose::SourceDocument {
                source: RetrievedSource {
                    doc_id: document.lease.entry_id.0,
                    revision_id: document.lease.revision.0,
                    text: &document.lease.content,
                },
                structure: &document.structural,
            })
        })
        .collect::<Result<Vec<_>, InspectionError>>()?;
    let inspected =
        genesis_compose::inspect_search_response(&response, &contexts, query, max_anchors)
            .map_err(|_| InspectionError::failed("source_replay", "coordinate_replay_failed"))?;
    let mut stages = stages;
    stages.push(stage("source_coordinate_replay", "completed", None));
    check_deadline(started)?;

    let selected = fixture
        .documents
        .iter()
        .find(|document| document.lease.entry_id.0 == selected_id)
        .ok_or_else(|| InspectionError::input("selected_source_missing"))?;
    let selected_anchor = if let Some(expected_span) = request.source_anchor() {
        if !selected
            .lease
            .content
            .is_char_boundary(expected_span.start_byte as usize)
            || !selected
                .lease
                .content
                .is_char_boundary(expected_span.end_byte as usize)
        {
            return Err(InspectionError::input("source_anchor_not_utf8_aligned"));
        }
        inspected.anchors.iter().find(|anchor| {
            anchor.source.doc_id == selected_id && anchor.source.span == expected_span
        })
    } else {
        inspected
            .anchors
            .iter()
            .find(|anchor| anchor.source.doc_id == selected_id)
    };
    if request.source_anchor().is_some() && selected_anchor.is_none() {
        return Err(InspectionError::input("source_anchor_not_native_replay"));
    }
    let selected_graph = selected
        .graph
        .as_ref()
        .ok_or_else(|| InspectionError::input("selected_graph_missing"))?;
    let correspondence_index = selected
        .correspondence
        .as_ref()
        .ok_or_else(|| InspectionError::input("correspondence_index_missing"))?;
    if correspondence_index.authority_binding().is_ok() {
        return Err(InspectionError::failed(
            "typed_correspondence",
            "unexpected_review_authority_binding",
        ));
    }
    let correspondence = if let Some(anchor) = selected_anchor {
        let kind = match request.region_kind {
            RegionKindName::Document => StructuralRegionKind::Document,
            RegionKindName::Chapter => StructuralRegionKind::Chapter,
            RegionKindName::Paragraph => StructuralRegionKind::Paragraph,
            RegionKindName::Sentence => StructuralRegionKind::Sentence,
            RegionKindName::Chunk => StructuralRegionKind::Chunk,
            RegionKindName::Span => StructuralRegionKind::Span,
        };
        Some(correspondence_index.resolve_anchor(
            fixture.namespace,
            anchor.source,
            kind,
            request.region_id().map(genesis_compose::StructuralRegionId),
        ))
    } else {
        None
    };
    stages.push(stage(
        "typed_correspondence",
        if correspondence.is_some() {
            "completed"
        } else if response.hits.is_empty() {
            "skipped_valid_empty"
        } else {
            "unresolved"
        },
        if !response.hits.is_empty() && selected_anchor.is_none() {
            Some("selected_source_not_in_native_results".into())
        } else {
            None
        },
    ));
    check_deadline(started)?;

    let topology = selected
        .topology_oracle
        .ok_or_else(|| InspectionError::failed("topology_oracle", "oracle_not_run"))?;
    let topology_projection = topology_projection(topology);
    stages.push(stage(
        "independent_topology_oracle",
        if topology.exact_match {
            "matched"
        } else {
            "mismatch"
        },
        None,
    ));

    let mut graph_result = None;
    let mut reverse_result = None;
    let mut source_bytes_returned = 0usize;
    let mut terminal = "completed";
    if let Some(CorrespondenceResolution::Resolved(mapping)) = correspondence.as_ref() {
        let limits = request.graph_limits();
        let budget = TraversalBudget::new(limits.0, limits.2, limits.1, limits.3);
        let start = [(mapping.graph_node.local_id, AutomatonState(0))];
        let mut workspace = GraphWorkspace::default();
        let trace = match request.provider() {
            GraphProviderName::TransientCsr => {
                let transient = selected_graph
                    .build_transient_csr()
                    .map_err(|_| InspectionError::failed("graph_provider", "csr_build_failed"))?;
                traverse_pinned(
                    &transient,
                    &ParagraphToSentence,
                    &start,
                    None,
                    budget,
                    &mut workspace,
                )
            }
            GraphProviderName::ParentBoundMmapSidecar => {
                let sidecar = selected
                    .sidecar
                    .as_ref()
                    .ok_or_else(|| InspectionError::failed("graph_provider", "sidecar_not_open"))?;
                traverse_pinned(
                    sidecar,
                    &ParagraphToSentence,
                    &start,
                    None,
                    budget,
                    &mut workspace,
                )
            }
        }
        .map_err(|_| InspectionError::failed("graph_traversal", "traversal_failed"))?;
        check_deadline(started)?;
        let graph_projection = graph_projection(
            request.provider(),
            &trace,
            limits,
            request.graph_namespace(),
            correspondence_index,
        );
        if matches!(trace.status, SearchStatus::Incomplete(_)) {
            terminal = "incomplete";
        }
        stages.push(stage(
            "bounded_structural_traversal",
            if matches!(trace.status, SearchStatus::Incomplete(_)) {
                "incomplete"
            } else {
                "completed"
            },
            None,
        ));
        graph_result = Some(graph_projection);

        if request.include_source_bytes {
            let decision = if permission_mode == PermissionMode::ExplicitLocalFixtureRead {
                ReadPermissionDecision::Allowed
            } else {
                ReadPermissionDecision::Denied
            };
            let permission = FixtureReadPermission {
                decision,
                expected: (namespace, selected_id, selected_revision, selected_digest),
            };
            let reverse = correspondence_index.reverse_resolve(
                fixture.namespace,
                mapping.graph_node,
                mapping.generation,
                &selected.lease,
                &permission,
            );
            match reverse {
                Ok(resolved) => {
                    source_bytes_returned = resolved.text.len();
                    if source_bytes_returned > request.limits().max_source_bytes
                        || source_bytes_returned > MAX_SOURCE_BYTES
                    {
                        return Err(InspectionError::incomplete("source_byte_limit"));
                    }
                    reverse_result = Some(ReverseProjection {
                        status: "resolved",
                        permission: "explicit_local_fixture_read",
                        region_id: resolved.correspondence.region.region_id.0,
                        start_byte: resolved.correspondence.region.byte_range.start_byte,
                        end_byte: resolved.correspondence.region.byte_range.end_byte,
                        source_slice: Some(resolved.text.to_owned()),
                    });
                    stages.push(stage("reverse_source_resolution", "resolved", None));
                }
                Err(CorrespondenceResolution::Rejected(reason))
                    if reason == genesis_compose::RejectedReason::PermissionDenied =>
                {
                    let reason = if permission_mode == PermissionMode::Denied {
                        "permission_revoked"
                    } else {
                        "source_bytes_not_opted_in"
                    };
                    reverse_result = Some(ReverseProjection {
                        status: "refused",
                        permission: "denied",
                        region_id: mapping.region.region_id.0,
                        start_byte: mapping.region.byte_range.start_byte,
                        end_byte: mapping.region.byte_range.end_byte,
                        source_slice: None,
                    });
                    stages.push(stage(
                        "reverse_source_resolution",
                        "refused",
                        Some(reason.into()),
                    ));
                    terminal = "refused_access";
                }
                Err(_) => {
                    return Err(InspectionError::failed(
                        "reverse_source_resolution",
                        "source_binding_or_generation_rejected",
                    ));
                }
            }
        } else {
            reverse_result = Some(ReverseProjection {
                status: "not_requested",
                permission: "not_checked",
                region_id: mapping.region.region_id.0,
                start_byte: mapping.region.byte_range.start_byte,
                end_byte: mapping.region.byte_range.end_byte,
                source_slice: None,
            });
            stages.push(stage("reverse_source_resolution", "not_requested", None));
        }
    } else if correspondence.is_none() && response.hits.is_empty() {
        terminal = "valid_empty";
        stages.push(stage(
            "bounded_structural_traversal",
            "skipped_valid_empty",
            None,
        ));
        stages.push(stage(
            "reverse_source_resolution",
            "skipped_valid_empty",
            None,
        ));
    } else if correspondence.is_none() {
        terminal = "incomplete";
        stages.push(stage(
            "bounded_structural_traversal",
            "blocked_by_source_selection",
            Some("selected_source_not_in_native_results".into()),
        ));
        stages.push(stage(
            "reverse_source_resolution",
            "blocked_by_source_selection",
            None,
        ));
    } else {
        terminal = "incomplete";
        stages.push(stage(
            "bounded_structural_traversal",
            "blocked_by_correspondence",
            Some("correspondence_not_unique".into()),
        ));
        stages.push(stage("reverse_source_resolution", "blocked", None));
    }
    check_deadline(started)?;

    let selected_mapping = correspondence.as_ref().and_then(|value| match value {
        CorrespondenceResolution::Resolved(mapping) => Some(mapping.as_ref()),
        _ => None,
    });
    let selected_graph_binding = selected_mapping.map(|mapping| mapping.generation);
    let source_identity = SourceIdentityProjection {
        namespace,
        graph_namespace: request.graph_namespace(),
        document_id: selected_id,
        revision: selected_revision,
        content_blake3: hex(&selected_digest),
        fixture_manifest_sha256: hex(&request.fixture_manifest_hash()),
        fixture_id: request.fixture_id().to_owned(),
        byte_len: selected_len,
        structural_artifact_sha256: hex(&request.structural_hash()),
        pgg2_sha256: hex(&request.graph_pin().0),
        graph_generation_blake3: hex(&request.graph_pin().1),
        node_mapping_sha256: hex(&request.graph_pin().2),
        topology_revision: request.graph_pin().3,
        review_authority: if selected_graph_binding
            .is_some_and(|binding| binding.authority.is_some())
        {
            "available"
        } else {
            "unavailable"
        },
    };
    let anchors = inspected
        .anchors
        .iter()
        .map(|anchor| AnchorProjection {
            document_id: anchor.source.doc_id,
            revision: anchor.source.revision_id,
            start_byte: anchor.source.span.start_byte,
            end_byte: anchor.source.span.end_byte,
            query_position: anchor.query_position,
            token_position: anchor.token_position,
            segment: anchor.segment,
            sentence: range(anchor.region.sentence),
            paragraph: range(anchor.region.paragraph),
            chapter: anchor.region.chapter.map(range),
            analysis_generation: anchor.region.analysis_generation,
        })
        .collect();
    let hits = response
        .hits
        .iter()
        .enumerate()
        .map(|(rank, hit)| HitProjection {
            rank,
            document_id: hit.source.doc_id,
            revision: hit.source.revision_id,
            score_bits: hit.score_bits,
            full_document_start_byte: hit.source.span.start_byte,
            full_document_end_byte: hit.source.span.end_byte,
        })
        .collect();
    let correspondence_projection = correspondence
        .as_ref()
        .map(|value| correspondence_projection(value, request))
        .or_else(|| {
            (!response.hits.is_empty()).then(|| CorrespondenceProjection {
                status: "unresolved",
                reason: Some("selected_source_not_in_native_results".into()),
                region_kind: match request.region_kind {
                    RegionKindName::Document => "document",
                    RegionKindName::Chapter => "chapter",
                    RegionKindName::Paragraph => "paragraph",
                    RegionKindName::Sentence => "sentence",
                    RegionKindName::Chunk => "chunk",
                    RegionKindName::Span => "span",
                },
                region_id: None,
                region_start_byte: None,
                region_end_byte: None,
                graph_namespace: None,
                graph_node_id: None,
                pgg2_sha256: hex(&request.graph_pin().0),
                topology_revision: request.graph_pin().3,
                authority_snapshot: "unavailable",
            })
        });
    let executable = std::env::current_exe()
        .map_err(|_| InspectionError::failed("receipt", "executable_identity_unavailable"))?;
    let executable_sha = hash_file(&executable)
        .map_err(|_| InspectionError::failed("receipt", "executable_hash_failed"))?;
    let mut input_file_breakdown = fixture.input_file_bytes;
    input_file_breakdown.request = u64::try_from(request_file_bytes)
        .map_err(|_| InspectionError::failed("receipt", "resource_counter_overflow"))?;
    input_file_breakdown.total = input_file_breakdown
        .total
        .checked_add(input_file_breakdown.request)
        .ok_or_else(|| InspectionError::failed("receipt", "resource_counter_overflow"))?;
    let result = InspectionResult {
        schema: "genesis.inspect.receipt/v1",
        deterministic: DeterministicProjection {
            request_id: request.request_id.clone(),
            request_sha256,
            executable_version: env!("CARGO_PKG_VERSION"),
            source_identity,
            index_sha256: index_hash.to_owned(),
            retrieval_query: query.to_owned(),
            retrieval_candidate_limit: candidate_limit,
            positional_profile: match response.positional_profile {
                genesis_core::PositionalProfile::IdxP0FlatCsr => "idx_p0_flat_csr",
                genesis_core::PositionalProfile::IdxP1SpanCodec => "idx_p1_span_codec",
                genesis_core::PositionalProfile::IdxP2DocStream => "idx_p2_doc_stream",
            },
            winner_retention: match response.winner_retention {
                genesis_core::WinnerRetention::HighWaterActiveWidth => "high_water_active_width",
                genesis_core::WinnerRetention::ReclaimOnWidthChange => "reclaim_on_width_change",
            },
            retrieval_hit_count: response.hits.len(),
            retrieval_coverage: CoverageProjection {
                candidates_before_cap: response.coverage.candidate_count_before_cap,
                candidates_returned: response.coverage.candidate_count_returned,
                truncated_by_candidate_limit: response.coverage.truncated_by_candidate_limit,
                missing_source_bindings: response.coverage.missing_source_binding_count,
                unanchored_hits: inspected.unanchored_hit_count,
            },
            hits,
            anchors,
            correspondence: correspondence_projection,
            graph: graph_result,
            reverse_resolution: reverse_result,
            independent_topology_oracle: Some(topology_projection),
            semantic_state: SemanticStateProjection {
                dynamic_ner: "NotRun",
                nli: "NotRun",
                review_authority: "Unavailable",
                semantic_assessment: "NotPerformed",
            },
            stages,
            disposition: terminal,
        },
        execution: ExecutionProjection {
            executable_sha256: hex(&executable_sha),
            input_file_bytes: input_file_breakdown.total,
            input_file_breakdown,
            input_file_measurement_scope: "unique_file_lengths_not_cumulative_io",
            admitted_source_bytes: fixture.source_bytes,
            source_bytes_returned,
            cooperative_deadline_ms: COOPERATIVE_DEADLINE.as_millis() as u64,
            hard_deadline_ms: 10_000,
            elapsed_ms: started.elapsed().as_millis() as u64,
            memory_measurement: "externally_supervised; see resource receipt",
        },
    };
    Ok(result)
}

const MAX_SOURCE_BYTES: usize = 1024 * 1024;

fn check_deadline(started: Instant) -> Result<(), InspectionError> {
    if started.elapsed() > COOPERATIVE_DEADLINE {
        Err(InspectionError::incomplete("cooperative_deadline_exceeded"))
    } else {
        Ok(())
    }
}

fn map_request_error(error: RequestError) -> InspectionError {
    let code = match error {
        RequestError::Schema => "request_schema_invalid",
        RequestError::RequestSize => "request_size_limit",
        RequestError::RequestId => "request_identity_invalid",
        RequestError::InvalidFixturePath => "fixture_path_invalid",
        RequestError::InvalidAnchorRange => "source_anchor_range_invalid",
        RequestError::UnsupportedOperation => "unsupported_operation",
        RequestError::MissingIdentity => "required_identity_missing",
        RequestError::InvalidDigest => "digest_invalid",
        RequestError::InvalidRetrievalLimit => "retrieval_limit_invalid",
        RequestError::InvalidQuery => "query_invalid",
        RequestError::UnsupportedRegion => "region_kind_unsupported",
        RequestError::InvalidPermissionContext => "permission_context_invalid",
        RequestError::InvalidGraphLimit => "graph_limit_invalid",
        RequestError::ProviderPinMismatch => "provider_pin_mismatch",
        RequestError::SourceLimit => "source_limit_invalid",
        RequestError::ReceiptLimit => "receipt_limit_invalid",
    };
    InspectionError::input(code)
}

fn hash_file(path: &std::path::Path) -> std::io::Result<[u8; 32]> {
    use std::io::Read;
    let mut file = std::fs::File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buffer = [0_u8; 64 * 1024];
    loop {
        let count = file.read(&mut buffer)?;
        if count == 0 {
            break;
        }
        hasher.update(&buffer[..count]);
    }
    Ok(hasher.finalize().into())
}

pub(crate) fn hex(bytes: &[u8]) -> String {
    const DIGITS: &[u8; 16] = b"0123456789abcdef";
    let mut output = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        output.push(DIGITS[(byte >> 4) as usize] as char);
        output.push(DIGITS[(byte & 0x0f) as usize] as char);
    }
    output
}
