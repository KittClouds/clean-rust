mod generation;
mod schema;
mod store;
mod types;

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
pub use store::{
    Database, DatabaseCounts, DatabaseSettings, IntegrityReport, PersistentFootprint,
    RevisionMetadata, VerifiedBlobBatch,
};
pub use types::{
    ChangeSet, CommitReceipt, DatabaseError, PayloadRange, Relation, RelationInput, RelationKind,
    Resource, ResourceHeadExpectation, ResourceMutation, Revision, RevisionInput, RevisionRef,
};
