use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::time::Duration;

use foundry_acquisition::{
    Acquirer, AcquisitionReport, CoalescedAction, LiveWorktreeWatcher, coalesce_events,
    read_stable_file,
};
use foundry_catalog::{CatalogStore, WorktreeRegistration};
use foundry_content::ContentStore;
use foundry_contract::{Digest, ExclusionPolicy, SourceError, WorktreeId};
use foundry_git::{DiscoveredWorktree, discover_worktree};
use serde::{Deserialize, Serialize};

use crate::journal::{MaintenanceJournal, SingleWriterLock};
use crate::scheduler::{MaintenancePriority, PriorityScheduler, ResourceEnvelopeConfig};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum RootMountState {
    MountedVerified,
    OfflineDisconnected,
    VolumeMismatchQuarantined,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TrackedWorktreeMount {
    pub registration: WorktreeRegistration,
    pub mount_state: RootMountState,
    pub observed_volume_identity: String,
    pub consecutive_empty_polls: u32,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct SelfTriggerAudit {
    pub output_root: String,
    pub inside_any_watched_root: bool,
    pub filtered_self_events: u64,
}

/// Maintenance Supervisor (Camp 09-01 & 09-09): owns the single `LiveWorktreeWatcher` instance,
/// wraps `Acquirer` reconciliation, enforces single-writer lock & self-trigger exclusions, and
/// validates drive/volume identity before applying deletions.
pub struct MaintenanceSupervisor {
    pub maintenance_root: PathBuf,
    _writer_lock: SingleWriterLock,
    pub journal: MaintenanceJournal,
    pub scheduler: PriorityScheduler,
    pub policy: ExclusionPolicy,
    pub mounts: BTreeMap<WorktreeId, TrackedWorktreeMount>,
    discovered: BTreeMap<WorktreeId, DiscoveredWorktree>,
    watchers: BTreeMap<WorktreeId, LiveWorktreeWatcher>,
    pub filtered_self_events: u64,
    pub reconciliation_cycles: u64,
    pub missing_history_repairs: u64,
}

impl MaintenanceSupervisor {
    pub fn open(maintenance_root: impl AsRef<Path>, env_cfg: ResourceEnvelopeConfig) -> Result<Self, String> {
        let root = maintenance_root.as_ref().to_path_buf();
        let writer_lock = SingleWriterLock::acquire(&root).map_err(|e| e.to_string())?;
        let (journal, recovered) = MaintenanceJournal::verify_or_recreate(&root).map_err(|e| e.to_string())?;
        Ok(Self {
            maintenance_root: root,
            _writer_lock: writer_lock,
            journal,
            scheduler: PriorityScheduler::new(env_cfg),
            policy: ExclusionPolicy::default(),
            mounts: BTreeMap::new(),
            discovered: BTreeMap::new(),
            watchers: BTreeMap::new(),
            filtered_self_events: 0,
            reconciliation_cycles: if recovered { 1 } else { 0 },
            missing_history_repairs: if recovered { 1 } else { 0 },
        })
    }

    /// Enforces self-trigger prevention: the maintenance root / cache / journal MUST NOT live inside
    /// any watched worktree unless explicitly normalized and rejected by `is_excluded_output_path`.
    pub fn register_worktree(&mut self, reg: WorktreeRegistration, attach_live_watcher: bool) -> Result<(), String> {
        let wt_path = Path::new(&reg.worktree_path);
        let canonical_wt = wt_path.canonicalize().unwrap_or_else(|_| wt_path.to_path_buf());
        let canonical_maint = self
            .maintenance_root
            .canonicalize()
            .unwrap_or_else(|_| self.maintenance_root.clone());

        if canonical_maint.starts_with(&canonical_wt) {
            return Err(format!(
                "self-trigger guard violation: maintenance_root {} is inside watched worktree {}",
                canonical_maint.display(),
                canonical_wt.display()
            ));
        }

        if wt_path.exists() {
            if let Ok(disc) = discover_worktree(wt_path, &reg.estate) {
                self.discovered.insert(reg.worktree_id.clone(), disc);
            }
            if attach_live_watcher {
                let watcher = LiveWorktreeWatcher::watch(wt_path).map_err(|e| format!("{e}"))?;
                self.watchers.insert(reg.worktree_id.clone(), watcher);
            }
        }

        let obs_vol = reg.worktree_volume_identity.clone();
        self.mounts.insert(
            reg.worktree_id.clone(),
            TrackedWorktreeMount {
                registration: reg,
                mount_state: RootMountState::MountedVerified,
                observed_volume_identity: obs_vol,
                consecutive_empty_polls: 0,
            },
        );
        Ok(())
    }

    /// Verifies volume identity before any delete/reconcile step (Failure classes 12 & 13).
    pub fn verify_volume_identity(
        &mut self,
        worktree_id: &WorktreeId,
        current_volume_identity: Option<&str>,
    ) -> RootMountState {
        let Some(mount) = self.mounts.get_mut(worktree_id) else {
            return RootMountState::OfflineDisconnected;
        };
        let state = match current_volume_identity {
            None => RootMountState::OfflineDisconnected,
            Some(vol) if vol != mount.registration.worktree_volume_identity => {
                mount.observed_volume_identity = vol.to_owned();
                RootMountState::VolumeMismatchQuarantined
            }
            Some(vol) => {
                mount.observed_volume_identity = vol.to_owned();
                RootMountState::MountedVerified
            }
        };
        mount.mount_state = state;
        state
    }

    /// Returns true if an event path points inside the maintenance output root, index cache, or log dir.
    pub fn is_excluded_self_output_path(&mut self, abs_or_rel: &Path) -> bool {
        let norm_target = abs_or_rel.to_string_lossy().to_ascii_lowercase().replace('\\', "/");
        let norm_maint = self.maintenance_root.to_string_lossy().to_ascii_lowercase().replace('\\', "/");
        if norm_target.starts_with(&norm_maint)
            || norm_target.contains("maintenance-journal.sqlite")
            || norm_target.contains("foundry-maintenance.writer.lock")
            || norm_target.contains("vector-cache.sqlite")
        {
            self.filtered_self_events += 1;
            return true;
        }
        false
    }

    /// Drains the inherited `LiveWorktreeWatcher`, applies `coalesce_events` + `read_stable_file` +
    /// self-trigger filtering, records durable journal entries, and updates `Acquirer` cleanly.
    pub fn poll_and_sync_worktree(
        &mut self,
        worktree_id: &WorktreeId,
        content: std::sync::Arc<ContentStore>,
        catalog: std::sync::Arc<CatalogStore>,
        wait: Duration,
    ) -> Result<Option<AcquisitionReport>, SourceError> {
        let mount = self
            .mounts
            .get(worktree_id)
            .ok_or_else(|| SourceError::NotFound(worktree_id.0.clone()))?
            .clone();
        if mount.mount_state != RootMountState::MountedVerified {
            return Ok(None);
        }
        let watcher = match self.watchers.get_mut(worktree_id) {
            Some(w) => w,
            None => return Ok(None),
        };
        let raw_events = watcher.drain_events(wait);
        if raw_events.is_empty() {
            return Ok(None);
        }
        let filtered: Vec<_> = raw_events
            .into_iter()
            .filter(|ev| !self.is_excluded_self_output_path(Path::new(&ev.relative_path)))
            .collect();
        if filtered.is_empty() {
            return Ok(None);
        }
        let coalesced = coalesce_events(&filtered);
        let needs_reconcile = coalesced.iter().any(|a| matches!(a, CoalescedAction::FullReconcile));

        let acquirer = Acquirer::new(content, catalog, self.policy.clone());
        let outcome = if needs_reconcile || !self.discovered.contains_key(worktree_id) {
            self.reconciliation_cycles += 1;
            let (disc, rep) = acquirer.reconcile_worktree(
                &mount.registration.worktree_path,
                &mount.registration.root_id,
                &mount.registration.estate,
            )?;
            self.discovered.insert(worktree_id.clone(), disc);
            Some(rep)
        } else {
            let wt = &self.discovered[worktree_id];
            acquirer.apply_raw_events(wt, &mount.registration.root_id, &mount.registration.estate, &filtered)?
        };

        let gen_val = outcome.as_ref().map(|r| r.generation.0).unwrap_or(0);
        for action in &coalesced {
            if let CoalescedAction::Upsert { path: rel, .. } | CoalescedAction::Delete { path: rel } = action {
                let full_p = Path::new(&mount.registration.worktree_path).join(rel);
                let dig = read_stable_file(&full_p)
                    .ok()
                    .map(|(b, _)| Digest::from_blake3(&b))
                    .unwrap_or(Digest::ZERO);
                let _ = self.journal.ingest_event(
                    worktree_id,
                    rel,
                    "fs_change",
                    "pending_classification",
                    gen_val,
                    1,
                    dig,
                );
                self.scheduler.enqueue(
                    MaintenancePriority::P2ActiveWorktreeSourceAndStructure,
                    worktree_id.clone(),
                    rel.clone(),
                    1,
                );
            }
        }
        Ok(outcome)
    }
}

/// Samples Windows process WorkingSetSize in MiB using inherited `windows-sys`.
pub fn current_process_memory_mb() -> u64 {
    use windows_sys::Win32::System::ProcessStatus::{GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS};
    use windows_sys::Win32::System::Threading::GetCurrentProcess;

    unsafe {
        let mut pmc: PROCESS_MEMORY_COUNTERS = std::mem::zeroed();
        pmc.cb = std::mem::size_of::<PROCESS_MEMORY_COUNTERS>() as u32;
        if GetProcessMemoryInfo(GetCurrentProcess(), &mut pmc, pmc.cb) != 0 {
            (pmc.WorkingSetSize as u64) / (1024 * 1024)
        } else {
            0
        }
    }
}
