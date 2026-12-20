mod generation;
mod mcp;
mod operations;
mod schema;
mod store;
mod types;

#[cfg(feature = "allocation-metrics")]
pub mod allocation;

#[cfg(feature = "test-fault-injection")]
pub use generation::publish_candidate_crash_before_commit;
pub use generation::{
    ByteInterval, CandidateSpec, Coordinate, GenerationCandidate, GenerationOrdinal,
    GenerationValidity, OccurrenceIdentity, OccurrenceMapping, OwnedPayloadSnapshot,
    PayloadIdentity, PopulationSnapshot, ReadMode, RepresentationPassport, RepresentationValue,
    SyntheticOccurrence, ValidityState, build_candidate, inspect_generation, publish_candidate,
    resolve_coordinate, resolve_coordinates, serialize_population, serialize_representation_values,
    validate_population,
};
pub use mcp::{Frame, McpServer, parse_strict_json, read_bounded_frame, run_stdio};
pub use operations::{
    AuthorizationPolicy, NativeError, NativeOperation, NativeResponse, OperationLimits,
    PayloadReadMode, RequestedRange, ResolutionMode, WriteScope, dispatch_native, response_to_json,
};
pub use store::{Database, DatabaseCounts, DatabaseSettings, IntegrityReport, PersistentFootprint};
pub use store::{RelationDirection, SqliteMemoryCounters};
pub use types::{
    ChangeSet, CommitReceipt, DatabaseError, PayloadRange, Relation, RelationInput, RelationKind,
    Resource, ResourceHeadExpectation, ResourceMutation, Revision, RevisionInput, RevisionMetadata,
    RevisionRef,
};
