pub mod auth;
pub mod canonical;
pub mod git_state;
pub mod governance;
pub mod pharos_v11;
pub mod runtime;
pub mod telemetry;

pub use auth::HostTokenRegistry;
pub use canonical::{
    ActiveEmbedBackend, CanonicalSymbolId, CanonicalSymbolRecord, ChrysalisV11, FirstBreathV11,
    GenesisHitV11, GenesisV11, LiveJina768Backend, PackedE1Row, PendingSemanticItem,
    SemanticTelemetryV11, SyntaxAwareDiff, compute_syntax_aware_diff, search_packed_e1_authorized,
};
pub use git_state::{GitWorktreeInspection, inspect_git_worktree_state};
pub use governance::{FoundryCapability, FoundryPrincipal, GovernancePolicy, WorkingStateClass};
pub use pharos_v11::{GraphEdgeViewV11, GraphPathResultV11, GraphTraversalResultV11, PharosV11};
pub use runtime::{
    EstateCoverageCountersV11, EventJournalV11, FileRevisionEntryV11, FoundryRuntimeV11,
    FoundrySnapshotV11, IndexedFileStateV11, JournalEventRow, PersistFaultMode, RepoMountInfoV11,
    RepoRootSpec, RuntimeConfigV11, WarmReopenProfileV11, now_millis,
};
pub use telemetry::{ProcessTelemetryV11, sample_current_process_telemetry};
