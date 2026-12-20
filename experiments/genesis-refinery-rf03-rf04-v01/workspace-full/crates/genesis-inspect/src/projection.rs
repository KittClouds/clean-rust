use genesis_compose::{
    CorrespondenceResolution, StructuralRegionKind, StructuralTopologyOracleReceipt,
};
use genesis_graph::SearchStatus;
use genesis_types::SourceByteSpan;

use crate::request::{GraphProviderName, InspectorRequest, RegionKindName};
use crate::run::{
    CorrespondenceProjection, GraphProjection, RangeProjection, StageProjection,
    TopologyProjection, VisitProjection,
};

pub(crate) fn graph_projection(
    provider: GraphProviderName,
    trace: &genesis_compose::GraphTrace,
    limits: (u64, usize, usize, u32),
    namespace: u64,
    index: &genesis_compose::CorrespondenceIndex,
) -> GraphProjection {
    let visits = trace
        .visits
        .iter()
        .map(|visit| {
            let mapped = index.regions().iter().find(|mapping| {
                mapping.graph_node.local_id == visit.node
                    && mapping.graph_node.namespace.0 == namespace
            });
            VisitProjection {
                namespace,
                node_id: visit.node.0,
                automaton_state: visit.state.0,
                depth: visit.depth,
                via_edge_id: visit.via_edge.map(|edge| edge.0),
                region_kind: mapped.map(|item| region_name(item.region.kind)),
                region_id: mapped.map(|item| item.region.region_id.0),
                start_byte: mapped.map(|item| item.region.byte_range.start_byte),
                end_byte: mapped.map(|item| item.region.byte_range.end_byte),
            }
        })
        .collect();
    GraphProjection {
        provider: match provider {
            GraphProviderName::TransientCsr => "transient_csr",
            GraphProviderName::ParentBoundMmapSidecar => "parent_bound_mmap_sidecar",
        },
        status: search_status(trace.status),
        edges_examined: trace.edges_examined,
        states_discovered: trace.states_discovered,
        frontier_limit: limits.2,
        state_limit: limits.1,
        edge_limit: limits.0,
        depth_limit: limits.3,
        topology_revision: trace.query_environment.topology.revision,
        authority_snapshot: "technical_binding_only; review_authority_unavailable",
        visits,
    }
}

pub(crate) fn correspondence_projection(
    value: &CorrespondenceResolution,
    request: &InspectorRequest,
) -> CorrespondenceProjection {
    let (status, reason, mapping) = match value {
        CorrespondenceResolution::Resolved(mapping) => ("resolved", None, Some(mapping.as_ref())),
        CorrespondenceResolution::Ambiguous(_) => ("ambiguous", None, None),
        CorrespondenceResolution::Unresolved(reason) => {
            ("unresolved", Some(format!("{reason:?}")), None)
        }
        CorrespondenceResolution::Rejected(reason) => {
            ("rejected", Some(format!("{reason:?}")), None)
        }
    };
    let binding = request.graph_pin();
    CorrespondenceProjection {
        status,
        reason,
        region_kind: match request.region_kind {
            RegionKindName::Document => "document",
            RegionKindName::Chapter => "chapter",
            RegionKindName::Paragraph => "paragraph",
            RegionKindName::Sentence => "sentence",
            RegionKindName::Chunk => "chunk",
            RegionKindName::Span => "span",
        },
        region_id: mapping.map(|item| item.region.region_id.0),
        region_start_byte: mapping.map(|item| item.region.byte_range.start_byte),
        region_end_byte: mapping.map(|item| item.region.byte_range.end_byte),
        graph_namespace: mapping.map(|item| item.graph_node.namespace.0),
        graph_node_id: mapping.map(|item| item.graph_node.local_id.0),
        pgg2_sha256: crate::run::hex(&binding.0),
        topology_revision: binding.3,
        authority_snapshot: if mapping.is_some_and(|item| item.generation.authority.is_some()) {
            "available"
        } else {
            "unavailable"
        },
    }
}

pub(crate) fn topology_projection(receipt: StructuralTopologyOracleReceipt) -> TopologyProjection {
    TopologyProjection {
        status: if receipt.exact_match {
            "exact_match"
        } else {
            "mismatch"
        },
        expected_edges: receipt.expected_edge_count,
        observed_edges: receipt.observed_edge_count,
        expected_digest_sha256: crate::run::hex(&receipt.expected_digest_sha256),
        observed_digest_sha256: crate::run::hex(&receipt.observed_digest_sha256),
    }
}

fn search_status(status: SearchStatus) -> String {
    match status {
        SearchStatus::TargetFound => "target_found".into(),
        SearchStatus::Exhausted => "exhausted".into(),
        SearchStatus::Incomplete(reason) => format!("incomplete:{reason:?}"),
    }
}

fn region_name(kind: StructuralRegionKind) -> &'static str {
    match kind {
        StructuralRegionKind::Document => "document",
        StructuralRegionKind::Chapter => "chapter",
        StructuralRegionKind::Paragraph => "paragraph",
        StructuralRegionKind::Sentence => "sentence",
        StructuralRegionKind::Chunk => "chunk",
        StructuralRegionKind::Span => "span",
    }
}

pub(crate) fn range(span: SourceByteSpan) -> RangeProjection {
    RangeProjection {
        start_byte: span.start_byte,
        end_byte: span.end_byte,
    }
}

pub(crate) fn stage(
    stage: &'static str,
    status: &'static str,
    reason: Option<String>,
) -> StageProjection {
    StageProjection {
        stage,
        status,
        reason,
    }
}
