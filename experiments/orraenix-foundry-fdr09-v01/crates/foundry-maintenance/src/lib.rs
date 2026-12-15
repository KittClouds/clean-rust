pub mod chrysalis;
pub mod classifier;
pub mod first_breath;
pub mod genesis;
pub mod health;
pub mod journal;
pub mod pharos;
pub mod scheduler;
pub mod supervisor;

pub use chrysalis::{ChrysalisMaintainer, ChrysalisMaintenanceStats};
pub use classifier::{
    ChangeClass, ChangeClassificationReport, FileMaintenanceFingerprint,
    SymbolStructuralSignature, classify_file_change, compute_maintenance_fingerprint,
    extract_doc_slice, parse_file_for_maintenance,
};
pub use first_breath::{
    CachedE1Entry, DeterministicEmbedBackend, E1SearchHit, EmbedBackend, FirstBreathMaintainer,
    FirstBreathMaintenanceStats, LivePlugBackend,
};
pub use genesis::{GenesisMaintainer, GenesisMaintenanceStats};
pub use health::{MaintenanceHealthSnapshot, OrganGenerationReport, OrganQueueDepths};
pub use journal::{
    IngestOutcome, JournalError, JournalEventRecord, JournalEventState, JournalWatermarkState,
    MaintenanceJournal, OrganKind, SingleWriterLock, now_millis,
};
pub use pharos::{PharosMaintainer, PharosWorkCounters};
pub use scheduler::{
    BackpressureMode, MaintenancePriority, PriorityScheduler, ResourceEnvelopeConfig,
    ScheduledWorkItem,
};
pub use supervisor::{
    MaintenanceSupervisor, RootMountState, SelfTriggerAudit, TrackedWorktreeMount,
    current_process_memory_mb,
};
