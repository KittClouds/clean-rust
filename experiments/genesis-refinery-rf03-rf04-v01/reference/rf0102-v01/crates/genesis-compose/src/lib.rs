#![forbid(unsafe_code)]

//! Bounded composition spine for the standalone GENESIS engineering experiment.
//!
//! Retrieval anchors, Phoenix structural regions, graph traversal and typed observations remain
//! separate evidence products. The crate joins them by explicit source bindings and evidence IDs;
//! it does not infer cross-substrate identity, truth, entailment, completeness or authority.

mod composition;
mod correspondence;
mod graph_trace;
mod inspection;
mod retraction;

pub use composition::{
    compose_supplied_observations, CompatibilityComposition, CompositionError, CompositionShape,
};
pub use correspondence::{
    build_correspondence_index, open_parent_generation, sha256_file,
    verify_structural_topology_oracle, CorrespondenceBuildError, CorrespondenceIndex,
    CorrespondenceResolution, GraphGenerationBinding, GraphNodeId, MappingProvenance,
    PhoenixDocumentLeaseBinding, ProducerPage, ReadPermissionDecision, RejectedReason,
    ResolvedSourceRegion, SourceNamespaceId, SourcePermissionResolver, StructuralCorrespondence,
    StructuralRegionId, StructuralRegionKind, StructuralTopologyOracleReceipt,
    TypedStructuralRegion, UnresolvedReason,
};
pub use graph_trace::{traverse_pinned, GraphTrace};
pub use inspection::{
    inspect_search_response, InspectedAnchor, InspectedRetrieval, SourceDocument,
};
pub use retraction::{simulate_retraction, RetractionPlan, RetractionResult};

/// Hard limits for standalone interactive inspection and supplied-witness composition.
pub const MAX_INSPECTED_HITS: usize = 4_096;
pub const MAX_INSPECTED_ANCHORS: usize = 65_536;
pub const MAX_TYPED_OBSERVATIONS: usize = 4_096;
pub const MAX_PROVENANCE_REFS_PER_OBSERVATION: usize = 64;
pub const MAX_BINDINGS_PER_OBSERVATION: usize = 64;
