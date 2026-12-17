use crate::{
    move_new_file, replace_file, temporary_path, write_synced, DocumentLease, StoryBookId,
    StoryEvidenceAnchor, StoryEvidenceResolution, WorkspaceError,
};
use serde::{Deserialize, Serialize};
use std::fs::{self, OpenOptions};
use std::os::windows::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};

const FORMAT: &str = "phoenix.native.plot-threads/v1";
pub const DEFAULT_GAP: u16 = 5;

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ThreadStatus {
    Open,
    Resolved,
    Dropped,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AnchorKind {
    Setup,
    Development,
    Payoff,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct ThreadAnchor {
    pub kind: AnchorKind,
    pub source: StoryEvidenceAnchor,
}

impl ThreadAnchor {
    pub fn resolve(&self, book: StoryBookId, lease: &DocumentLease) -> StoryEvidenceResolution {
        let scope = self.source.captured_scope();
        if scope.book == book {
            self.source.resolve(scope, lease)
        } else {
            StoryEvidenceResolution::OutsideScope
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PlotThread {
    pub id: u64,
    pub book: StoryBookId,
    pub title: String,
    pub status: ThreadStatus,
    pub anchors: Vec<ThreadAnchor>,
    pub entities: Vec<u64>,
    pub notes: String,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct PlotThreads {
    format: String,
    pub revision: u64,
    pub threads: Vec<PlotThread>,
    gaps: Vec<(StoryBookId, u16)>,
}

impl PlotThreads {
    pub fn gap(&self, book: StoryBookId) -> u16 {
        self.gaps
            .iter()
            .find(|row| row.0 == book)
            .map_or(DEFAULT_GAP, |row| row.1)
    }

    pub fn for_book(&self, book: StoryBookId) -> impl Iterator<Item = &PlotThread> {
        self.threads.iter().filter(move |row| row.book == book)
    }

    pub fn load(workspace: &Path) -> Result<Self, WorkspaceError> {
        Self::read(&path(workspace)?)
    }

    fn read(path: &Path) -> Result<Self, WorkspaceError> {
        let bytes = match fs::read(path) {
            Ok(bytes) => bytes,
            Err(err) if err.kind() == std::io::ErrorKind::NotFound => {
                return Ok(Self {
                    format: FORMAT.into(),
                    revision: 0,
                    threads: Vec::new(),
                    gaps: Vec::new(),
                });
            }
            Err(source) => return Err(io_error(path, source)),
        };
        let store: Self =
            serde_json::from_slice(&bytes).map_err(|source| WorkspaceError::Json {
                path: path.into(),
                source,
            })?;
        if store.format != FORMAT {
            return Err(WorkspaceError::InvalidPlotThread(
                "unsupported plot thread format",
            ));
        }
        Ok(store)
    }

    pub fn update(
        workspace: &Path,
        book: StoryBookId,
        expected: u64,
        action: PlotThreadAction,
    ) -> Result<(Self, Option<u64>), WorkspaceError> {
        let lease = crate::WorkspaceRootLease::unmanaged(workspace, true)?;
        Self::update_at(lease.manifest(), book, expected, action)
    }

    pub fn update_owned(
        owner: &crate::WorkspaceWriteGuard,
        book: StoryBookId,
        expected: u64,
        action: PlotThreadAction,
    ) -> Result<(Self, Option<u64>), WorkspaceError> {
        Self::update_at(owner.manifest(), book, expected, action)
    }

    fn update_at(
        workspace: &Path,
        book: StoryBookId,
        expected: u64,
        action: PlotThreadAction,
    ) -> Result<(Self, Option<u64>), WorkspaceError> {
        let path = path(workspace)?;
        let lock = path.with_extension("lock");
        let _writer = OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(false)
            .share_mode(0)
            .open(&lock)
            .map_err(|source| io_error(&lock, source))?;
        let mut store = Self::read(&path)?;
        if store.revision != expected {
            return Err(WorkspaceError::InvalidPlotThread(
                "the thread list changed. Refresh it and retry",
            ));
        }
        store.revision = expected
            .checked_add(1)
            .ok_or(WorkspaceError::InvalidPlotThread("revision limit reached"))?;
        let selected = store.apply(book, action)?;
        let bytes = serde_json::to_vec(&store).map_err(|source| WorkspaceError::Json {
            path: path.clone(),
            source,
        })?;
        let temp = temporary_path(&path);
        let result = write_synced(&temp, &bytes).and_then(|()| {
            if path.exists() {
                replace_file(&path, &temp)
            } else {
                move_new_file(&path, &temp)
            }
        });
        if result.is_err() {
            let _ = fs::remove_file(&temp);
        }
        result?;
        Ok((store, selected))
    }

    fn apply(
        &mut self,
        book: StoryBookId,
        action: PlotThreadAction,
    ) -> Result<Option<u64>, WorkspaceError> {
        match action {
            PlotThreadAction::Start { title, anchor } => {
                let id = self.revision;
                validate_anchor(book, &anchor)?;
                let (title, notes, entities) = validate_details(title, String::new(), Vec::new())?;
                self.threads.push(PlotThread {
                    id,
                    book,
                    title,
                    status: ThreadStatus::Open,
                    anchors: vec![anchor],
                    entities,
                    notes,
                });
                Ok(Some(id))
            }
            PlotThreadAction::Add { id, anchor } => {
                validate_anchor(book, &anchor)?;
                let thread = self.thread_mut(book, id)?;
                if !thread.anchors.contains(&anchor) {
                    thread.anchors.push(anchor);
                }
                Ok(Some(id))
            }
            PlotThreadAction::Edit {
                id,
                title,
                notes,
                entities,
            } => {
                let (title, notes, entities) = validate_details(title, notes, entities)?;
                let thread = self.thread_mut(book, id)?;
                thread.title = title;
                thread.notes = notes;
                thread.entities = entities;
                Ok(Some(id))
            }
            PlotThreadAction::Status { id, status } => {
                self.thread_mut(book, id)?.status = status;
                Ok(Some(id))
            }
            PlotThreadAction::Gap(gap) => {
                if !(1..=99).contains(&gap) {
                    return Err(WorkspaceError::InvalidPlotThread(
                        "choose a gap from 1 to 99 chapters",
                    ));
                }
                if let Some(row) = self.gaps.iter_mut().find(|row| row.0 == book) {
                    row.1 = gap;
                } else {
                    self.gaps.push((book, gap));
                }
                Ok(None)
            }
        }
    }

    fn thread_mut(
        &mut self,
        book: StoryBookId,
        id: u64,
    ) -> Result<&mut PlotThread, WorkspaceError> {
        self.threads
            .iter_mut()
            .find(|row| row.book == book && row.id == id)
            .ok_or(WorkspaceError::InvalidPlotThread(
                "thread is outside this book",
            ))
    }
}

#[derive(Debug)]
pub enum PlotThreadAction {
    Start {
        title: String,
        anchor: ThreadAnchor,
    },
    Add {
        id: u64,
        anchor: ThreadAnchor,
    },
    Edit {
        id: u64,
        title: String,
        notes: String,
        entities: Vec<u64>,
    },
    Status {
        id: u64,
        status: ThreadStatus,
    },
    Gap(u16),
}

fn validate_anchor(book: StoryBookId, anchor: &ThreadAnchor) -> Result<(), WorkspaceError> {
    if anchor.source.captured_scope().book != book || anchor.source.quote().trim().is_empty() {
        return Err(WorkspaceError::InvalidPlotThread(
            "evidence is outside this book",
        ));
    }
    Ok(())
}

fn validate_details(
    title: String,
    notes: String,
    mut entities: Vec<u64>,
) -> Result<(String, String, Vec<u64>), WorkspaceError> {
    if title.trim().is_empty() || title.len() > 160 || notes.len() > 4096 || entities.len() > 128 {
        return Err(WorkspaceError::InvalidPlotThread(
            "enter a title and keep thread details within their limits",
        ));
    }
    entities.sort_unstable();
    entities.dedup();
    Ok((title.trim().to_owned(), notes, entities))
}

fn path(workspace: &Path) -> Result<PathBuf, WorkspaceError> {
    workspace
        .parent()
        .map(|parent| parent.join("plot-threads-v1.json"))
        .ok_or(WorkspaceError::InvalidPlotThread("workspace has no parent"))
}

fn io_error(path: &Path, source: std::io::Error) -> WorkspaceError {
    WorkspaceError::Io {
        path: path.into(),
        source,
    }
}
