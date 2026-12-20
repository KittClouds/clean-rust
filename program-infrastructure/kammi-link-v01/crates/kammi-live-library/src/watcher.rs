//! Native filesystem notifications (ReadDirectoryChangesW via `notify`) for every lab root and
//! opted-in Phoenix vault. The OS callback never blocks and never touches the disk: it applies
//! the Library's I/O-free pre-filter and hands accepted paths to the async ingest task through a
//! bounded channel. A full channel, a watcher error, or an OS overflow (`Rescan`) requests a
//! full reconciliation instead of dropping work silently.

use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

use kammi_link_library::{EventTarget, LabLibrary, WatchKind, WatchTarget};
use notify::event::{EventKind, ModifyKind};
use notify::{Config, Event, RecommendedWatcher, RecursiveMode, Watcher};
use serde::{Deserialize, Serialize};
use tokio::sync::{mpsc, Notify};

#[derive(Clone, Debug)]
pub struct RawEvent {
    pub path: PathBuf,
    pub target: EventTarget,
    pub kind: &'static str,
    pub at_ms: i64,
}

#[derive(Default)]
pub struct WatchCounters {
    pub raw_events: AtomicU64,
    pub accepted_paths: AtomicU64,
    pub filtered_paths: AtomicU64,
    pub channel_overflows: AtomicU64,
    pub os_rescans: AtomicU64,
    pub errors: AtomicU64,
    pub rescan_requested: AtomicBool,
    /// While set, the OS callback drops every event. `unwatch` on Windows completes
    /// asynchronously, so this makes suspension take effect immediately.
    pub suspended: AtomicBool,
    pub dropped_while_suspended: AtomicU64,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct TargetStatus {
    pub label: String,
    pub path: String,
    pub recursive: bool,
    pub kind: WatchKind,
    pub active: bool,
    pub last_error: Option<String>,
}

pub struct WatchSet {
    watcher: Mutex<Option<RecommendedWatcher>>,
    targets: Mutex<Vec<TargetStatus>>,
}

fn kind_label(kind: &EventKind) -> Option<&'static str> {
    match kind {
        EventKind::Access(_) => None,
        EventKind::Create(_) => Some("create"),
        EventKind::Remove(_) => Some("remove"),
        EventKind::Modify(ModifyKind::Name(_)) => Some("rename"),
        EventKind::Modify(_) => Some("modify"),
        EventKind::Any | EventKind::Other => Some("other"),
    }
}

impl WatchSet {
    pub fn start(
        library: LabLibrary,
        targets: Vec<WatchTarget>,
        tx: mpsc::Sender<RawEvent>,
        counters: Arc<WatchCounters>,
        wake: Arc<Notify>,
    ) -> Self {
        let cb_counters = Arc::clone(&counters);
        let handler = move |res: notify::Result<Event>| {
            let c = &cb_counters;
            match res {
                Ok(event) => {
                    c.raw_events.fetch_add(1, Ordering::Relaxed);
                    if c.suspended.load(Ordering::Acquire) {
                        c.dropped_while_suspended.fetch_add(1, Ordering::Relaxed);
                        return;
                    }
                    if event.need_rescan() {
                        c.os_rescans.fetch_add(1, Ordering::Relaxed);
                        c.rescan_requested.store(true, Ordering::Release);
                        wake.notify_one();
                    }
                    let Some(kind) = kind_label(&event.kind) else {
                        return;
                    };
                    let at_ms = chrono::Utc::now().timestamp_millis();
                    let mut sent = false;
                    for path in event.paths {
                        match library.classify_event_path(&path) {
                            Some(target) => {
                                c.accepted_paths.fetch_add(1, Ordering::Relaxed);
                                if tx
                                    .try_send(RawEvent {
                                        path,
                                        target,
                                        kind,
                                        at_ms,
                                    })
                                    .is_err()
                                {
                                    c.channel_overflows.fetch_add(1, Ordering::Relaxed);
                                    c.rescan_requested.store(true, Ordering::Release);
                                }
                                sent = true;
                            }
                            None => {
                                c.filtered_paths.fetch_add(1, Ordering::Relaxed);
                            }
                        }
                    }
                    if sent {
                        wake.notify_one();
                    }
                }
                Err(_) => {
                    c.errors.fetch_add(1, Ordering::Relaxed);
                    c.rescan_requested.store(true, Ordering::Release);
                    wake.notify_one();
                }
            }
        };
        let watcher = RecommendedWatcher::new(handler, Config::default()).ok();
        let set = Self {
            watcher: Mutex::new(watcher),
            targets: Mutex::new(
                targets
                    .into_iter()
                    .map(|t| TargetStatus {
                        label: t.label,
                        path: t.path.to_string_lossy().to_string(),
                        recursive: t.recursive,
                        kind: t.kind,
                        active: false,
                        last_error: None,
                    })
                    .collect(),
            ),
        };
        set.ensure_watching();
        set
    }

    /// (Re)establishes watches for targets that are not active (initial start, a root that was
    /// missing or deleted and recreated, a watch that errored). Returns how many were (re)armed.
    pub fn ensure_watching(&self) -> usize {
        let mut guard = self.watcher.lock().unwrap();
        let Some(w) = guard.as_mut() else {
            for t in self.targets.lock().unwrap().iter_mut() {
                t.active = false;
                t.last_error = Some("native watcher could not be created".into());
            }
            return 0;
        };
        let mut armed = 0;
        for t in self.targets.lock().unwrap().iter_mut() {
            let p = PathBuf::from(&t.path);
            if t.active {
                if p.is_dir() {
                    continue;
                }
                let _ = w.unwatch(&p);
                t.active = false;
                t.last_error = Some("watched directory disappeared".into());
                continue;
            }
            if !p.is_dir() {
                t.last_error = Some("directory not present".into());
                continue;
            }
            let mode = if t.recursive {
                RecursiveMode::Recursive
            } else {
                RecursiveMode::NonRecursive
            };
            match w.watch(&p, mode) {
                Ok(()) => {
                    t.active = true;
                    t.last_error = None;
                    armed += 1;
                }
                Err(e) => {
                    t.active = false;
                    t.last_error = Some(e.to_string());
                }
            }
        }
        armed
    }

    /// Stops a single watch (qualification hook for missed-event recovery).
    pub fn suspend_all(&self) {
        let mut guard = self.watcher.lock().unwrap();
        if let Some(w) = guard.as_mut() {
            for t in self.targets.lock().unwrap().iter_mut() {
                if t.active {
                    let _ = w.unwatch(&PathBuf::from(&t.path));
                    t.active = false;
                    t.last_error = Some("suspended by administrator".into());
                }
            }
        }
    }

    pub fn statuses(&self) -> Vec<TargetStatus> {
        self.targets.lock().unwrap().clone()
    }

    pub fn active_count(&self) -> usize {
        self.targets
            .lock()
            .unwrap()
            .iter()
            .filter(|t| t.active)
            .count()
    }
}
