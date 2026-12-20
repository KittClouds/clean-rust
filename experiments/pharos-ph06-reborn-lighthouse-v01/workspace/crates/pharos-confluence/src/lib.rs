#![forbid(unsafe_code)]
//! PH-05 Confluence: Native cross-organ computational cooperation across GENESIS, Pharos,
//! Memory Ascent Graph, First Breath, and Memory Ascent BC1-03.

pub mod circuits;
pub mod env;
pub mod numerical_bridge;
pub mod scheduler;
pub mod types;

pub use circuits::{
    ComputationalLedger, ConfluenceContext, EvidenceLedger, IntegrityLedger, ResourceLedger,
};
pub use env::{resolve_verified_interval_authorized, ConfluenceEnvironment};
pub use numerical_bridge::{
    NumericalAcquireOutput, NumericalBuildSummary, NumericalCompleteness, NumericalHitRecord,
    NumericalOccurrenceSpec, NumericalResolveOutput, NumericalSpaceSpec, NumericalWorkerSession,
    WorkerError, MAX_WIRE_FRAME_BYTES,
};
pub use scheduler::{
    execute_confluence, ComparisonArm, ConfluenceReport, ConfluenceRequest, RequestDedupKey,
    SchedulerBudget, SchedulerStopReason,
};
pub use types::{
    relate_coordinates, AcquisitionObligation, CandidateSuperset, ComposedEvidenceItem,
    ConfluenceWitness, CoordinateRelation, DerivationStep, DiscoveryVirusLane, MechanismOutcome,
    ObligationKind, ObligationStatus, OrganId, RankedHint, RestrictionSoundness,
};
