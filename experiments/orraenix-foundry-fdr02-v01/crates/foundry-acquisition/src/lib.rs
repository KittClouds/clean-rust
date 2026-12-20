use std::collections::{BTreeMap, BTreeSet};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::Instant;

use crossbeam_channel::{Receiver, unbounded};
use foundry_catalog::{CatalogStore, CommitGenerationStats, FileBindingWrite, WorktreeRegistration};
use foundry_content::{ContentLocation, ContentStore};
use foundry_contract::{
    ContentId, ExclusionPolicy, GenerationId, SourceError, WorkingState, WorktreeId,
};
use foundry_git::{DiscoveredWorktree, WalkedFile, discover_worktree, discover_worktree_offline_marker, walk_worktree};
use hashbrown::HashMap;
use notify::{Event, EventKind, RecommendedWatcher, RecursiveMode, Watcher};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum RawFsEventKind {
    Create,
    Modify,
    Remove,
    RenameFrom,
    RenameTo,
    OverflowRescan,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RawFsEvent {
    pub relative_path: String,
    pub kind: RawFsEventKind,
    pub timestamp_ms: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum CoalescedAction {
    Upsert { path: String, renamed_from: Option<String> },
    Delete { path: String },
    FullReconcile,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub enum UsnProbeStatus {
    Available { journal_id: u64, next_usn: i64 },
    UnavailableFallback { reason: String },
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AcquisitionReport {
    pub generation: GenerationId,
    pub worktree: WorktreeId,
    pub mechanism: String,
    pub files_scanned: usize,
    pub files_changed: usize,
    pub files_deduplicated: usize,
    pub files_excluded: usize,
    pub junction_loops_stopped: usize,
    pub duration_micros: u64,
    pub unstable_retries: usize,
}

pub struct Acquirer {
    pub content: Arc<ContentStore>,
    pub catalog: Arc<CatalogStore>,
    pub policy: ExclusionPolicy,
}

impl Acquirer {
    pub fn new(
        content: Arc<ContentStore>,
        catalog: Arc<CatalogStore>,
        policy: ExclusionPolicy,
    ) -> Self {
        Self {
            content,
            catalog,
            policy,
        }
    }

    pub fn initial_census(
        &self,
        worktree_path: impl AsRef<Path>,
        root_id: &str,
        estate: &str,
    ) -> Result<(DiscoveredWorktree, AcquisitionReport), SourceError> {
        self.acquire_full(worktree_path, root_id, estate, "initial_census", true)
    }

    pub fn reconcile_worktree(
        &self,
        worktree_path: impl AsRef<Path>,
        root_id: &str,
        estate: &str,
    ) -> Result<(DiscoveredWorktree, AcquisitionReport), SourceError> {
        self.acquire_full(worktree_path, root_id, estate, "reconciliation_scan", false)
    }

    fn acquire_full(
        &self,
        worktree_path: impl AsRef<Path>,
        root_id: &str,
        estate: &str,
        mechanism: &str,
        full_snapshot_mode: bool,
    ) -> Result<(DiscoveredWorktree, AcquisitionReport), SourceError> {
        let t0 = Instant::now();
        let wt = discover_worktree(worktree_path.as_ref(), estate)?;
        let reg = to_registration(&wt, root_id, estate);
        let walk = walk_worktree(&wt, &self.policy)?;

        // Parallel stable byte acquisition & BLAKE3/SHA-256 ingestion via ContentStore.
        let results: Vec<Result<(WalkedFile, ContentLocation, bool, usize), SourceError>> = walk
            .files
            .par_iter()
            .filter_map(|wf| {
                match read_stable_file(&wf.absolute_path) {
                    Ok((bytes, retries)) => {
                        match self.content.put_bytes(&bytes) {
                            Ok((loc, out)) => Some(Ok((wf.clone(), loc, out.deduplicated, retries))),
                            Err(e) => Some(Err(e)),
                        }
                    }
                    Err(SourceError::NotFound(_)) => None, // File vanished during walk; excluded from snapshot cleanly
                    Err(e) => Some(Err(e)),
                }
            })
            .collect();

        let mut writes = Vec::with_capacity(results.len() + walk.deleted_tracked_paths.len());
        let mut files_dedup = 0usize;
        let mut retries_total = 0usize;

        for item in results {
            let (wf, loc, dedup, retries) = item?;
            if dedup {
                files_dedup += 1;
            }
            retries_total += retries;
            writes.push(FileBindingWrite {
                relative_path: wf.relative_path,
                content: Some(loc),
                working_state: wf.working_state,
                renamed_from: None,
            });
        }

        // Also detect deletions by diffing against prior live catalog state for this worktree!
        let prior_live = self.snapshot_live_paths(&wt.worktree_id)?;
        let current_set: BTreeSet<String> = writes.iter().map(|w| w.relative_path.clone()).collect();
        let mut deleted_paths: Vec<String> = walk.deleted_tracked_paths;
        for prior_path in prior_live.keys() {
            if !current_set.contains(prior_path) && !deleted_paths.contains(prior_path) {
                deleted_paths.push(prior_path.clone());
            }
        }

        // Match deleted prior path -> newly added identical-blake3 path as rename!
        let mut deleted_by_hash: HashMap<[u8; 32], String> = HashMap::new();
        for d in &deleted_paths {
            if let Some(cid) = prior_live.get(d) {
                deleted_by_hash.insert(cid.blake3.0, d.clone());
            }
        }
        let mut handled_deletes = BTreeSet::new();
        for w in &mut writes {
            if !prior_live.contains_key(&w.relative_path)
                && let Some(loc) = &w.content
                && let Some(old_path) = deleted_by_hash.remove(&loc.content_id.blake3.0)
            {
                w.renamed_from = Some(old_path.clone());
                handled_deletes.insert(old_path);
            }
        }
        for del in deleted_paths {
            if !handled_deletes.contains(&del) {
                writes.push(FileBindingWrite {
                    relative_path: del,
                    content: None,
                    working_state: WorkingState::Deleted,
                    renamed_from: None,
                });
            }
        }

        let elapsed = t0.elapsed().as_micros() as u64;
        let stats: CommitGenerationStats = self.catalog.publish_worktree_generation(
            &reg,
            wt.branch.as_deref(),
            wt.detached_head,
            wt.head_commit.as_ref(),
            wt.index_digest,
            &writes,
            full_snapshot_mode,
            mechanism,
            walk.files.len(),
            files_dedup,
            walk.excluded_count,
            elapsed,
            false,
        )?;

        Ok((
            wt.clone(),
            AcquisitionReport {
                generation: stats.generation,
                worktree: wt.worktree_id,
                mechanism: mechanism.into(),
                files_scanned: walk.files.len(),
                files_changed: stats.upserts + stats.deletes,
                files_deduplicated: files_dedup,
                files_excluded: walk.excluded_count,
                junction_loops_stopped: walk.junction_loops_stopped,
                duration_micros: elapsed,
                unstable_retries: retries_total,
            },
        ))
    }

    /// Processes coalesced filesystem events incrementally without re-walking untouched files.
    pub fn apply_raw_events(
        &self,
        wt: &DiscoveredWorktree,
        root_id: &str,
        estate: &str,
        raw_events: &[RawFsEvent],
    ) -> Result<Option<AcquisitionReport>, SourceError> {
        let t0 = Instant::now();
        if discover_worktree_offline_marker(&wt.worktree_path, &wt.volume_identity) {
            self.catalog.mark_worktree_offline(&wt.worktree_id, true)?;
            return Ok(None);
        }
        let actions = coalesce_events(raw_events);
        if actions.iter().any(|a| matches!(a, CoalescedAction::FullReconcile)) {
            let (_, rep) = self.reconcile_worktree(&wt.worktree_path, root_id, estate)?;
            return Ok(Some(rep));
        }
        if actions.is_empty() {
            return Ok(None);
        }

        let reg = to_registration(wt, root_id, estate);
        let touched_paths: Vec<String> = actions
            .iter()
            .filter_map(|a| match a {
                CoalescedAction::Upsert { path, .. } | CoalescedAction::Delete { path } => Some(path.clone()),
                CoalescedAction::FullReconcile => None,
            })
            .collect();
        let prior_live = self.catalog.live_content_for_paths(&wt.worktree_id, &touched_paths)?;
        let mut writes = Vec::new();
        let mut dedup = 0usize;
        let mut excluded = 0usize;
        let mut retries_total = 0usize;
        let mut scanned = 0usize;

        for act in actions {
            match act {
                CoalescedAction::Delete { path } => {
                    writes.push(FileBindingWrite {
                        relative_path: path,
                        content: None,
                        working_state: WorkingState::Deleted,
                        renamed_from: None,
                    });
                }
                CoalescedAction::Upsert { path, renamed_from } => {
                    let fname = Path::new(&path)
                        .file_name()
                        .map(|n| n.to_string_lossy().into_owned())
                        .unwrap_or_default();
                    let full = wt.worktree_path.join(path.replace('/', std::path::MAIN_SEPARATOR_STR));
                    let Ok(meta) = fs::symlink_metadata(&full) else {
                        // Disappeared before ingestion: reconcile cleanly as deleted if tracked.
                        if prior_live.contains_key(&path) {
                            writes.push(FileBindingWrite {
                                relative_path: path,
                                content: None,
                                working_state: WorkingState::Deleted,
                                renamed_from: None,
                            });
                        }
                        continue;
                    };
                    if !meta.is_file() {
                        continue;
                    }
                    if self.policy.is_file_excluded(&fname, meta.len()).is_some()
                        || path.split('/').any(|seg| self.policy.is_dir_excluded(seg))
                    {
                        excluded += 1;
                        continue;
                    }
                    scanned += 1;
                    match read_stable_file(&full) {
                        Ok((bytes, retries)) => {
                            retries_total += retries;
                            let (loc, out) = self.content.put_bytes(&bytes)?;
                            if out.deduplicated {
                                dedup += 1;
                            }
                            let ws = if wt.common_dir.is_some() {
                                if prior_live.contains_key(&path) {
                                    WorkingState::Modified
                                } else {
                                    WorkingState::Untracked
                                }
                            } else {
                                WorkingState::Committed
                            };
                            writes.push(FileBindingWrite {
                                relative_path: path,
                                content: Some(loc),
                                working_state: ws,
                                renamed_from,
                            });
                        }
                        Err(SourceError::NotFound(_)) => {
                            if prior_live.contains_key(&path) {
                                writes.push(FileBindingWrite {
                                    relative_path: path,
                                    content: None,
                                    working_state: WorkingState::Deleted,
                                    renamed_from: None,
                                });
                            }
                        }
                        Err(e) => return Err(e),
                    }
                }
                CoalescedAction::FullReconcile => {}
            }
        }

        if writes.is_empty() {
            return Ok(None);
        }

        // Refresh branch/head info if .git switched concurrently.
        let latest_wt = discover_worktree(&wt.worktree_path, estate)?;
        let elapsed = t0.elapsed().as_micros() as u64;
        let stats = self.catalog.publish_worktree_generation(
            &reg,
            latest_wt.branch.as_deref(),
            latest_wt.detached_head,
            latest_wt.head_commit.as_ref(),
            latest_wt.index_digest,
            &writes,
            false,
            "incremental_event",
            scanned,
            dedup,
            excluded,
            elapsed,
            false,
        )?;
        Ok(Some(AcquisitionReport {
            generation: stats.generation,
            worktree: latest_wt.worktree_id,
            mechanism: "incremental_event".into(),
            files_scanned: scanned,
            files_changed: stats.upserts + stats.deletes,
            files_deduplicated: dedup,
            files_excluded: excluded,
            junction_loops_stopped: 0,
            duration_micros: elapsed,
            unstable_retries: retries_total,
        }))
    }

    fn snapshot_live_paths(&self, worktree: &WorktreeId) -> Result<HashMap<String, ContentId>, SourceError> {
        let active = self.catalog.active_generation()?;
        if active.0 == 0 {
            return Ok(HashMap::new());
        }
        self.catalog.live_paths_map(worktree)
    }
}

/// Coalesces bursts of raw filesystem events (atomic saves, temp-file swaps, duplicate events)
/// into deterministic minimal worktree actions.
pub fn coalesce_events(events: &[RawFsEvent]) -> Vec<CoalescedAction> {
    if events.iter().any(|e| e.kind == RawFsEventKind::OverflowRescan) {
        return vec![CoalescedAction::FullReconcile];
    }
    let mut per_path: BTreeMap<String, RawFsEventKind> = BTreeMap::new();
    let mut last_rename_from: Option<String> = None;
    let mut rename_pairs: BTreeMap<String, String> = BTreeMap::new();

    for ev in events {
        let p = ev.relative_path.replace('\\', "/");
        match ev.kind {
            RawFsEventKind::RenameFrom => {
                last_rename_from = Some(p.clone());
                per_path.insert(p, RawFsEventKind::Remove);
            }
            RawFsEventKind::RenameTo => {
                if let Some(old) = last_rename_from.take() {
                    per_path.remove(&old);
                    rename_pairs.insert(p.clone(), old);
                }
                per_path.insert(p, RawFsEventKind::Create);
            }
            RawFsEventKind::Remove => {
                rename_pairs.remove(&p);
                per_path.insert(p, RawFsEventKind::Remove);
            }
            RawFsEventKind::Create | RawFsEventKind::Modify => {
                per_path.insert(p, RawFsEventKind::Modify);
            }
            RawFsEventKind::OverflowRescan => {}
        }
    }

    let mut actions = Vec::with_capacity(per_path.len());
    for (path, kind) in per_path {
        // Ignore transient temp/swap editor noise that didn't survive to final path
        let is_tmp = path.ends_with(".tmp") || path.ends_with(".swp") || path.ends_with('~');
        if is_tmp && kind == RawFsEventKind::Remove {
            continue;
        }
        match kind {
            RawFsEventKind::Remove => actions.push(CoalescedAction::Delete { path }),
            _ => actions.push(CoalescedAction::Upsert {
                renamed_from: rename_pairs.remove(&path),
                path,
            }),
        }
    }
    actions
}

/// Reads file bytes stably, retrying up to 3 times if size/mtime shifts mid-read.
pub fn read_stable_file(path: &Path) -> Result<(Vec<u8>, usize), SourceError> {
    for attempt in 0..3usize {
        let m1 = fs::metadata(path).map_err(|e| {
            if e.kind() == std::io::ErrorKind::NotFound {
                SourceError::NotFound(path.display().to_string())
            } else {
                SourceError::Io(e)
            }
        })?;
        let bytes = fs::read(path).map_err(|e| {
            if e.kind() == std::io::ErrorKind::NotFound {
                SourceError::NotFound(path.display().to_string())
            } else {
                SourceError::Io(e)
            }
        })?;
        let m2 = fs::metadata(path).map_err(|e| {
            if e.kind() == std::io::ErrorKind::NotFound {
                SourceError::NotFound(path.display().to_string())
            } else {
                SourceError::Io(e)
            }
        })?;
        let same_size = m1.len() == m2.len() && bytes.len() as u64 == m2.len();
        let same_mtime = m1.modified().ok() == m2.modified().ok();
        if same_size && same_mtime {
            return Ok((bytes, attempt));
        }
        std::thread::sleep(std::time::Duration::from_millis(2));
    }
    Err(SourceError::Unavailable(format!(
        "file mutated repeatedly while reading: {}",
        path.display()
    )))
}

fn to_registration(wt: &DiscoveredWorktree, root_id: &str, estate: &str) -> WorktreeRegistration {
    let wp = wt.worktree_path.to_string_lossy().replace('\\', "/");
    WorktreeRegistration {
        root_id: root_id.to_owned(),
        root_path: wp.clone(),
        root_volume_identity: wt.volume_identity.clone(),
        estate: estate.to_owned(),
        repository_id: wt.repository_id.clone(),
        repository_kind: wt.repository_kind.clone(),
        repository_anchor: wt.repository_anchor.clone(),
        repository_name: wt.repository_name.clone(),
        worktree_id: wt.worktree_id.clone(),
        worktree_path: wp,
        worktree_volume_identity: wt.volume_identity.clone(),
        is_linked_worktree: wt.is_linked_worktree,
    }
}

/// Native Win32 ReadDirectoryChangesW-backed live watcher converting OS events to RawFsEvent.
pub struct LiveWorktreeWatcher {
    _watcher: RecommendedWatcher,
    rx: Receiver<notify::Result<Event>>,
    root: PathBuf,
}

impl LiveWorktreeWatcher {
    pub fn watch(root: impl AsRef<Path>) -> Result<Self, SourceError> {
        let root_path = root.as_ref().to_path_buf();
        let (tx, rx) = unbounded();
        let mut watcher = RecommendedWatcher::new(
            move |res| {
                let _ = tx.send(res);
            },
            notify::Config::default(),
        )
        .map_err(|e| SourceError::Storage(format!("start watcher: {e}")))?;
        watcher
            .watch(&root_path, RecursiveMode::Recursive)
            .map_err(|e| SourceError::Storage(format!("watch {}: {e}", root_path.display())))?;
        Ok(Self {
            _watcher: watcher,
            rx,
            root: root_path,
        })
    }

    pub fn drain_events(&self, timeout: std::time::Duration) -> Vec<RawFsEvent> {
        let mut out = Vec::new();
        let deadline = std::time::Instant::now() + timeout;
        loop {
            let rem = deadline.saturating_duration_since(std::time::Instant::now());
            match self.rx.recv_timeout(rem) {
                Ok(Ok(ev)) => {
                    let kind = match ev.kind {
                        EventKind::Create(_) => RawFsEventKind::Create,
                        EventKind::Modify(_) => RawFsEventKind::Modify,
                        EventKind::Remove(_) => RawFsEventKind::Remove,
                        EventKind::Any | EventKind::Other | EventKind::Access(_) => {
                            if ev.need_rescan() {
                                RawFsEventKind::OverflowRescan
                            } else {
                                continue;
                            }
                        }
                    };
                    if ev.need_rescan() {
                        out.push(RawFsEvent {
                            relative_path: String::new(),
                            kind: RawFsEventKind::OverflowRescan,
                            timestamp_ms: 0,
                        });
                        continue;
                    }
                    for p in ev.paths {
                        if let Ok(rel) = p.strip_prefix(&self.root) {
                            let s = rel.to_string_lossy().replace('\\', "/");
                            if !s.is_empty() && !s.starts_with(".git/") {
                                out.push(RawFsEvent {
                                    relative_path: s,
                                    kind: kind.clone(),
                                    timestamp_ms: 0,
                                });
                            }
                        }
                    }
                }
                Ok(Err(_)) => {
                    out.push(RawFsEvent {
                        relative_path: String::new(),
                        kind: RawFsEventKind::OverflowRescan,
                        timestamp_ms: 0,
                    });
                    break;
                }
                Err(_) => break,
            }
        }
        out
    }
}

/// Probes NTFS USN Journal availability via `FSCTL_QUERY_USN_JOURNAL`. Falls back cleanly if unprivileged.
#[cfg(windows)]
pub fn probe_usn_journal(path: impl AsRef<Path>) -> UsnProbeStatus {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Foundation::{CloseHandle, INVALID_HANDLE_VALUE};
    use windows_sys::Win32::Storage::FileSystem::{
        CreateFileW, FILE_SHARE_DELETE, FILE_SHARE_READ, FILE_SHARE_WRITE, OPEN_EXISTING,
    };
    use windows_sys::Win32::System::IO::DeviceIoControl;
    use windows_sys::Win32::System::Ioctl::{FSCTL_QUERY_USN_JOURNAL, USN_JOURNAL_DATA_V0};

    let s = path.as_ref().to_string_lossy();
    let stripped = s.strip_prefix(r"\\?\").unwrap_or(&s);
    let vol_path = if stripped.len() >= 2 && stripped.as_bytes()[1] == b':' {
        format!(r"\\.\{}:", &stripped[..1])
    } else {
        return UsnProbeStatus::UnavailableFallback {
            reason: "non-drive path".into(),
        };
    };
    let wide: Vec<u16> = std::ffi::OsStr::new(&vol_path)
        .encode_wide()
        .chain(Some(0))
        .collect();
    // SAFETY: Read-only handle + DeviceIoControl query on fixed-size USN_JOURNAL_DATA_V0 struct.
    unsafe {
        let handle = CreateFileW(
            wide.as_ptr(),
            0,
            FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
            std::ptr::null(),
            OPEN_EXISTING,
            0,
            std::ptr::null_mut(),
        );
        if handle == INVALID_HANDLE_VALUE {
            return UsnProbeStatus::UnavailableFallback {
                reason: format!("volume handle unavailable ({})", std::io::Error::last_os_error()),
            };
        }
        let mut data: USN_JOURNAL_DATA_V0 = std::mem::zeroed();
        let mut returned: u32 = 0;
        let ok = DeviceIoControl(
            handle,
            FSCTL_QUERY_USN_JOURNAL,
            std::ptr::null(),
            0,
            (&mut data as *mut USN_JOURNAL_DATA_V0).cast(),
            std::mem::size_of::<USN_JOURNAL_DATA_V0>() as u32,
            &mut returned,
            std::ptr::null_mut(),
        ) != 0;
        let err = std::io::Error::last_os_error();
        let _ = CloseHandle(handle);
        if ok {
            UsnProbeStatus::Available {
                journal_id: data.UsnJournalID,
                next_usn: data.NextUsn,
            }
        } else {
            UsnProbeStatus::UnavailableFallback {
                reason: format!("USN query declined ({err}); ReadDirectoryChangesW fallback active"),
            }
        }
    }
}

#[cfg(not(windows))]
pub fn probe_usn_journal(_path: impl AsRef<Path>) -> UsnProbeStatus {
    UsnProbeStatus::UnavailableFallback {
        reason: "non-Windows OS".into(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn coalescer_resolves_atomic_editor_save_and_overflow() {
        let events = vec![
            RawFsEvent { relative_path: "src/lib.rs.tmp".into(), kind: RawFsEventKind::Create, timestamp_ms: 1 },
            RawFsEvent { relative_path: "src/lib.rs.tmp".into(), kind: RawFsEventKind::Modify, timestamp_ms: 2 },
            RawFsEvent { relative_path: "src/lib.rs".into(), kind: RawFsEventKind::Remove, timestamp_ms: 3 },
            RawFsEvent { relative_path: "src/lib.rs.tmp".into(), kind: RawFsEventKind::RenameFrom, timestamp_ms: 4 },
            RawFsEvent { relative_path: "src/lib.rs".into(), kind: RawFsEventKind::RenameTo, timestamp_ms: 5 },
        ];
        let actions = coalesce_events(&events);
        assert_eq!(actions.len(), 1);
        assert!(matches!(&actions[0], CoalescedAction::Upsert { path, .. } if path == "src/lib.rs"));

        let overflow = coalesce_events(&[RawFsEvent {
            relative_path: String::new(),
            kind: RawFsEventKind::OverflowRescan,
            timestamp_ms: 10,
        }]);
        assert_eq!(overflow, vec![CoalescedAction::FullReconcile]);
    }
}
