//! Native numerical acquisition organ for Memory Ascent (II-02D First Breath).
//!
//! The organ inherits three established layers and adds no authority of its own:
//!
//! * SQLite authority: the BC1-02 five-table store (`payload`, `resource`, `revision`,
//!   `relation`, `commit_log`) governs existence, publication, revision correspondence and
//!   eligibility. Numerical state is never a second database.
//! * Numerical machinery: the owned-activation TurboQuant engine (`phoenix-turboquant-owned`)
//!   scores PHXTQ001 packed representations; exact PHXEM001 pages back shortlist refinement.
//! * Source correspondence: every occurrence resolves to a source revision and a half-open
//!   UTF-8 byte interval pinned by a payload digest.
//!
//! Build, publish, activate, acquire, resolve, describe and release are the operations. They are
//! deliberately not one-to-one with public functions or gateway tools.

pub mod acquire;
pub mod admission;
pub mod build;
pub mod error;
pub mod exact;
pub mod identity;
pub mod inspect;
pub mod organ;
pub mod passport;
pub mod publish;
pub mod wire;

#[cfg(test)]
mod tests;

pub use acquire::{
    AcquisitionHit, AcquisitionMode, AcquisitionRequest, AcquisitionResponse, Completeness,
    CurrentnessSnapshot,
};
pub use build::{
    build_generation, BuildStats, BuiltGeneration, GenerationInput, OccurrenceInput, Retention,
};
pub use error::{OrganError, Result};
pub use identity::{
    ActivationId, GenerationId, Metric, Normalization, NumericalSpace, NumericalSpaceId,
    RepresentationId, Role,
};
pub use inspect::{inspect, Inspection, ValidityState};
pub use organ::AcquisitionPhases;
pub use organ::{
    ActivationReport, NativeVectorOrgan, OrganDescription, Profile, ReadPolicy, ReleaseReport,
    ResolvedOccurrence,
};
pub use passport::VectorPassport;
pub use publish::{publish_generation, retire_active, PublicationReceipt};
