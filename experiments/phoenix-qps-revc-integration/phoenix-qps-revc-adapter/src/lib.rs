//! Opt-in Phoenix integration adapter wrapping unchanged `phoenix-lexical-qps` V2.01 with
//! confirmed `It3_RevC_FastLazy_StrictRevC_T4IdfCov085` alternate-query retrieval.
//!
//! Default mode is `RetrievalMode::IncumbentL0` (RevC disabled by default).

pub mod adapter;
pub mod chunker;
pub mod context_expansion;
pub mod shared_vocab_guard;
pub mod staging_gate_ab;

pub use adapter::{
    AdapterBuildEconomics, AdapterSearchScratch, CandidateOriginRoute, DownstreamBoundaryContract,
    GuardDiagnostics, LatencyDiagnosticsUs, PhoenixQpsRevCAdapter, PhoenixRetrievalConfig,
    PhoenixRetrievalResponse, RetrievalMode, RetrievedCandidate, SourceDiversityTelemetry,
    TriggerDiagnostics, ADAPTER_SCHEMA_VERSION, CONFIRMED_REVC_CANDIDATE_ID,
    INCUMBENT_CANDIDATE_ID,
};
pub use chunker::{
    chunk_source_document, count_qps_segments, ChunkProvenance, ChunkingConfig, IndexedChunk,
    SourceDocument,
};
pub use context_expansion::{
    expand_candidate_context, expand_candidates_context_dedup, group_candidates_by_source,
    sha256_hex, BatchContextExpansionResult, ContextExpansionConfig, ContextExpansionError,
    ContextExpansionStatus, ExpandedCandidateContext, FilesystemSourceStore, InMemorySourceStore,
    SourceByteReader, SourceGroupedEntry,
};
pub use shared_vocab_guard::{
    SharedVocabGuardIndex, SimulatedQpsVocabView, VocabReuseEconomics,
};
pub use staging_gate_ab::{
    build_blinded_rank_diff_packet, verify_gate_a_live_rollback_and_boundaries,
    BlindedRankDiffCard, BlindedSlotEvidence, ControllerTelemetrySnapshot, GateALiveToggleReceipt,
    IsolatedShadowRunner, LiveRollbackController, ShadowComparisonRecord, ShadowRunnerConfig,
    ShadowRunnerTelemetrySnapshot, UnblindingKeyEntry,
};
