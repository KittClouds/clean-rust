#![forbid(unsafe_op_in_unsafe_fn)]

//! Standalone GENESIS query kernel.
//!
//! The kernel modules are a byte-preserved extraction of the frozen W1/IDX implementation.
//! `Index::open_verified` and `Index::query` are the first public integration boundary.

extern crate self as genesis_core;

#[path = "kernel/acq_v01.rs"]
pub mod acq_v01;
#[path = "kernel/competitive.rs"]
pub mod competitive;
#[allow(unused_imports, dead_code)]
#[path = "kernel/direct_runtime.rs"]
pub mod direct_runtime;
#[allow(dead_code)]
#[path = "kernel/engine.rs"]
pub mod engine;
#[path = "kernel/entropy_math.rs"]
pub mod entropy_math;
#[path = "kernel/osel.rs"]
pub mod osel;
#[path = "kernel/pack_eval.rs"]
pub mod pack_eval;
#[path = "kernel/pipeline.rs"]
pub mod pipeline;
#[allow(unused_variables)]
#[path = "kernel/pos_store.rs"]
pub mod pos_store;
#[path = "kernel/profile.rs"]
pub mod profile;
#[path = "kernel/semantic_guard.rs"]
pub mod semantic_guard;
#[path = "kernel/telemetry.rs"]
pub mod telemetry;
#[path = "kernel/v3_math.rs"]
pub mod v3_math;

mod artifact;
mod error;
mod index;
#[cfg(feature = "idx_p1")]
mod compiled_format;
#[cfg(feature = "idx_p1")]
mod native;
#[cfg(feature = "idx_p1")]
mod refinery_config;

pub use acq_v01::{
    AcqV01Config, CompoundConfig, OovPolicy, StemConfig, StemWinnerPolicy, Tier2Config,
};
pub use artifact::{DocumentInput, PositionalProfile};
pub use error::GenesisError;
pub use index::{
    CompiledQuery, CoverageObservability, Index, QueryWorkspace, ScoredCandidate, SearchBudget,
    SearchResponse, WinnerRetention,
};
pub use pack_eval::{AtlasPacket, AtlasQuery, PassageRecord, SemanticFoil, SpanWitness};
pub use pipeline::{CandidatePoolPolicy, DeliveryBudget, GenEngine, QueryPlan};
pub use profile::{FrozenProfile, MechanismRepertoire, RepertoireEntry};
pub use telemetry::{
    AcqCounters, MechanismId, StageId, StageTelemetry, TelemetryOff, TraceBuffer, TraceEvent,
};
#[cfg(feature = "idx_p1")]
pub use native::{
    AuthorizedSearchResult, Capabilities as NativeCapabilities, CompiledAdmissionLimits,
    CompiledArtifactIdentity, GenerationIdentity, GenerationSpec, NativeIndex,
    NativeSearchResult, NativeWorkspace, OrganDescriptor, PhysicalBuildOptions, PhysicalFormat,
    PhysicalOpenOptions, PhysicalProfileId, ResolvedNativeHit, SourceIdentity,
    SourcePermissionGate, SourceResolutionError, SourceRevisionInput, SourceRevisionProvider,
    SUPPORTED_CONFIGURATION_ID,
};
#[cfg(feature = "idx_p1")]
pub use refinery_config::SUPPORTED_CONFIGURATION_IDS;
pub use v3_math::{
    MissReason, RelevanceMode, SelectionStep, StopReason, UtilityBreakdown, V3Admission, V3Config,
    V3Delivery, V3DiagnosticSummary,
};

#[cfg(test)]
mod api_tests;
#[cfg(all(test, feature = "idx_p1"))]
mod refinery_tests;
