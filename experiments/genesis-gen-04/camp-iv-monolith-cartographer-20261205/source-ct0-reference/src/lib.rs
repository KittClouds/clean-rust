//! GEN's standalone execution and observation surface.
//!
//! The compatibility core is a byte-preserved snapshot of the qualified GEN-02/03
//! implementation. The public typed pipeline wraps that core without mutating the
//! historical research sources.

pub mod acq_v01;
pub mod competitive;
pub mod direct_runtime;
pub mod engine;
pub mod entropy_math;
pub mod ig01m_output;
#[cfg(feature = "idx_p2_alchemist")]
mod impact_codec;
#[cfg(feature = "idx_p2_quicksilver")]
mod impact_direct;
#[cfg(feature = "ig01m_instrument")]
pub mod ig01m_atlas;
pub mod osel;
pub mod pack_eval;
pub mod pipeline;
pub mod pos_store;
pub mod profile;
pub mod qs_access;
#[cfg(feature = "ct_access_diag")]
pub mod ct_access;
pub mod semantic_guard;
pub mod telemetry;
pub mod v3_math;

pub use acq_v01::{
    AcqV01Config, CompoundConfig, OovPolicy, StemConfig, StemWinnerPolicy, Tier2Config,
};
pub use pack_eval::{AtlasPacket, AtlasQuery, PassageRecord, SemanticFoil, SpanWitness};
pub use pipeline::{CandidatePoolPolicy, DeliveryBudget, GenEngine, QueryPlan, QueryWorkspace};
pub use profile::{FrozenProfile, MechanismRepertoire, RepertoireEntry};
pub use telemetry::{
    AcqCounters, MechanismId, StageId, StageTelemetry, TelemetryOff, TraceBuffer, TraceEvent,
};
pub use v3_math::{
    MissReason, RelevanceMode, SelectionStep, StopReason, UtilityBreakdown, V3Admission, V3Config,
    V3Delivery, V3DiagnosticSummary,
};
