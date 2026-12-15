use serde::{Deserialize, Serialize};
use thiserror::Error;

use orraea_foundation::{
    DatabaseError, Family, Lifecycle, RecordKey, RecordRef, ResolutionKind, StoredCapsule,
    StoredRecord,
};

pub const RECALL_REQUEST_CONTRACT: &str = "orraea.recall.request/v2";
pub const RECALL_PACKET_CONTRACT: &str = "orraea.recall.packet/v2";

#[derive(Debug, Error)]
pub enum RecallError {
    #[error("foundation error: {0}")]
    Foundation(#[from] DatabaseError),
    #[error("invalid recall request: {0}")]
    InvalidRequest(String),
    #[error("embedding pipe error: {0}")]
    Plug(String),
    #[error("computational organ error: {0}")]
    Organ(String),
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AccessPolicy {
    CurrentOnly,
    AllowHistorical,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct TemporalFilter {
    pub as_of_event_unix_ms: Option<i64>,
    pub as_of_recorded_unix_ms: Option<i64>,
    pub as_of_knowledge_unix_ms: Option<i64>,
    pub valid_start_unix_ms: Option<i64>,
    pub valid_end_unix_ms: Option<i64>,
    pub max_disclosure_ordinal: Option<u64>,
    pub holder_id: Option<String>,
    pub include_world_truth: bool,
    pub reference_time_unix_ms: Option<i64>,
    pub calendar_id: Option<String>,
}

impl Default for TemporalFilter {
    fn default() -> Self {
        Self {
            as_of_event_unix_ms: None,
            as_of_recorded_unix_ms: None,
            as_of_knowledge_unix_ms: None,
            valid_start_unix_ms: None,
            valid_end_unix_ms: None,
            max_disclosure_ordinal: None,
            holder_id: None,
            include_world_truth: false,
            reference_time_unix_ms: None,
            calendar_id: Some("gregorian".into()),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct AcquisitionObligation {
    pub obligation_id: String,
    pub description: String,
    pub required_families: Vec<Family>,
    pub required_identities: Vec<String>,
    pub require_temporal: bool,
    pub min_witnesses: usize,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct RecallBudgets {
    pub max_candidates_per_organ: usize,
    pub max_total_candidates: usize,
    pub max_graph_hops: usize,
    pub shortlist_depth: usize,
    pub enable_lexical: bool,
    pub enable_numerical: bool,
    pub enable_temporal: bool,
    pub enable_graph: bool,
    pub enable_pharos_organ: bool,
    pub allow_raw_fallback: bool,
}

impl Default for RecallBudgets {
    fn default() -> Self {
        Self {
            max_candidates_per_organ: 64,
            max_total_candidates: 128,
            max_graph_hops: 2,
            shortlist_depth: 64,
            enable_lexical: true,
            enable_numerical: true,
            enable_temporal: true,
            enable_graph: true,
            enable_pharos_organ: false,
            allow_raw_fallback: true,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct OutputBudget {
    pub max_items: usize,
    pub max_bytes: usize,
    pub max_estimated_tokens: Option<usize>,
    pub per_source_limit: usize,
    pub per_family_limit: Option<usize>,
}

impl Default for OutputBudget {
    fn default() -> Self {
        Self {
            max_items: 24,
            max_bytes: 32_768,
            max_estimated_tokens: None,
            per_source_limit: 4,
            per_family_limit: None,
        }
    }
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(tag = "profile", rename_all = "snake_case")]
pub enum OutputProfile {
    AgentContext,
    LibraryEvidence,
    NotebookContinuity,
    FoxglovePerspective,
    LifeboatResume { capsule: RecordRef },
    StructuredEnvironment,
    Inspection,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct ContinuationToken {
    pub cursor_offset: usize,
    pub domain_id: String,
    pub request_digest: String,
    pub lexical_generation_id: Option<String>,
    pub numerical_generation_id: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct RecallRequest {
    pub contract_version: String,
    pub domain_id: String,
    pub project_id: Option<String>,
    pub query_text: Option<String>,
    pub exact_refs: Vec<RecordRef>,
    pub exact_keys: Vec<RecordKey>,
    pub families: Vec<Family>,
    pub identities: Vec<String>,
    pub branch_id: Option<String>,
    pub temporal: TemporalFilter,
    pub obligations: Vec<AcquisitionObligation>,
    pub access_policy: AccessPolicy,
    pub budgets: RecallBudgets,
    pub output_budget: OutputBudget,
    pub profile: OutputProfile,
    pub rrf_k: f64,
    pub continuation: Option<ContinuationToken>,
}

impl RecallRequest {
    pub fn simple(domain_id: impl Into<String>, query: impl Into<String>) -> Self {
        Self {
            contract_version: RECALL_REQUEST_CONTRACT.into(),
            domain_id: domain_id.into(),
            project_id: None,
            query_text: Some(query.into()),
            exact_refs: vec![],
            exact_keys: vec![],
            families: vec![],
            identities: vec![],
            branch_id: None,
            temporal: TemporalFilter::default(),
            obligations: vec![],
            access_policy: AccessPolicy::CurrentOnly,
            budgets: RecallBudgets::default(),
            output_budget: OutputBudget::default(),
            profile: OutputProfile::AgentContext,
            rrf_k: 60.0,
            continuation: None,
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, Hash, Ord, PartialEq, PartialOrd, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AcquisitionOrgan {
    DirectRecord,
    ContextualLexical,
    RawSourceFallback,
    NumericalPlug,
    PharosExact,
    PharosReverse,
    PharosStructural,
    PharosApproximate,
    RealityGraph,
    RegisteredGraph,
    TemporalIndex,
    LifeboatCapsule,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct OrganContribution {
    pub organ: AcquisitionOrgan,
    pub raw_score: f64,
    pub raw_rank: usize,
    pub generation_id: Option<String>,
    pub note: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct RecallCandidate {
    pub key: RecordKey,
    pub revision_id: String,
    pub is_current: bool,
    pub branch_id: Option<String>,
    pub family: Family,
    pub lifecycle: Lifecycle,
    pub resolution: ResolutionKind,
    pub span: Option<(u64, u64)>,
    pub observation_id: Option<String>,
    pub organ: AcquisitionOrgan,
    pub raw_score: f64,
    pub raw_rank: usize,
    pub fused_rrf_score: f64,
    pub generation_id: Option<String>,
    pub title: String,
    pub speaker_or_author: Option<String>,
    pub temporal_min: Option<i64>,
    pub temporal_max: Option<i64>,
    pub relationships: Vec<String>,
    pub contributing_organs: Vec<OrganContribution>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct QueryHint {
    pub kind: String,
    pub value: String,
    pub inferred: bool,
    pub ambiguity: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct PreparedQuery {
    pub original_query: String,
    pub explicit_families: Vec<Family>,
    pub explicit_identities: Vec<String>,
    pub explicit_temporal: TemporalFilter,
    pub hints: Vec<QueryHint>,
    pub expanded_terms: Vec<String>,
    pub parsed_date_bounds: Option<(i64, i64)>,
    pub direct_fast_path: bool,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum OrganExecutionStatus {
    Executed,
    SkippedFastPath,
    Unavailable,
    FallbackRaw,
    DegradedStale,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct OrganTraceEntry {
    pub organ: AcquisitionOrgan,
    pub status: OrganExecutionStatus,
    pub candidate_count: usize,
    pub elapsed_micros: u64,
    pub detail: String,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct ContextBlock {
    pub key: RecordKey,
    pub revision_id: String,
    pub title: String,
    pub family: Family,
    pub lifecycle: Lifecycle,
    pub is_current: bool,
    pub resolution: ResolutionKind,
    pub intervals: Vec<(u64, u64)>,
    pub speaker_or_author: Option<String>,
    pub temporal_label: Option<String>,
    pub negation_or_correction_flags: Vec<String>,
    pub derived_context_keys: Vec<String>,
    pub source_excerpt: String,
    pub provenance_organs: Vec<AcquisitionOrgan>,
    pub fused_score: f64,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct SourceHandle {
    pub handle_id: String,
    pub reference: RecordRef,
    pub byte_ranges: Vec<(u64, u64)>,
    pub total_bytes: Option<usize>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct AcquiredRelationship {
    pub relation_id: String,
    pub kind: String,
    pub from: RecordRef,
    pub to: RecordRef,
    pub rationale: String,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct ObligationCoverage {
    pub obligation_id: String,
    pub description: String,
    pub satisfied: bool,
    pub witness_count: usize,
    pub supporting_refs: Vec<RecordRef>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct StageLossMetrics {
    pub discovered: usize,
    pub exposed_after_eligibility: usize,
    pub ranked_after_fusion_dedup: usize,
    pub context_constructed: usize,
    pub context_fit_before_budget: usize,
    pub final_delivered: usize,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RecallCompleteness {
    Complete,
    PartialBudgetExhausted,
    PartialOrganUnavailable,
    PartialStaleFallback,
    EmptyAuthorizedPopulation,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
pub struct RecallPacket {
    pub contract: String,
    pub profile: OutputProfile,
    pub prepared_query: Option<PreparedQuery>,
    pub ranked_candidates: Vec<RecallCandidate>,
    pub context_blocks: Vec<ContextBlock>,
    pub source_handles: Vec<SourceHandle>,
    pub structured_records: Vec<StoredRecord>,
    pub capsule_resume: Option<StoredCapsule>,
    pub relationships: Vec<AcquiredRelationship>,
    pub obligations: Vec<ObligationCoverage>,
    pub stage_metrics: StageLossMetrics,
    pub acquisition_trace: Vec<OrganTraceEntry>,
    pub warnings: Vec<String>,
    pub rendered_bytes: usize,
    pub estimated_tokens: usize,
    pub tokenizer_kind: String,
    pub completeness: RecallCompleteness,
    pub continuation: Option<ContinuationToken>,
}
