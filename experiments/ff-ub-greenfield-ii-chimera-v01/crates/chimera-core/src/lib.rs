//! Typed native state for Greenfield II · Chimera.
//!
//! The crate deliberately distinguishes observed occurrences, identity
//! hypotheses, relation claims, admitted graph edges, and model projections.
//! It is an engineering substrate; these types do not imply semantic accuracy.

pub mod graph;
pub mod ids;
pub mod jsonl;
pub mod state;

pub use graph::{
    EntityDescriptor, GraphBuildError, GraphEdge, GraphNode, GraphProjection, GraphRelation,
    ProjectionDiagnostics,
};
pub use ids::{EntityId, NodeIndex, OccurrenceId, PredicateId, RelationIndex};
pub use state::{
    Admission, EvidenceRef, IdentityCandidate, IdentityDisposition, IdentityHypothesis,
    IdentityHypothesisSet, IdentityStatus, Modality, ModelRef, Occurrence, Polarity, RelationClaim,
    SourceRef, SpanBytes, TypeScore,
};
