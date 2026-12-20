//! Author-owned decisions for the continuity review. Findings are recomputed.

use crate::{
    move_new_file, replace_file, temporary_path, write_synced, StoryBookId, WorkspaceError,
};
use serde::{Deserialize, Serialize};
use std::fs::{self, OpenOptions};
use std::os::windows::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};

const FILE: &str = "story-continuity-review-v1.json";
const FORMAT: &str = "phoenix.native.story-continuity-review/v1";

#[derive(Clone, Copy, Debug, Deserialize, Eq, Hash, Ord, PartialEq, PartialOrd, Serialize)]
#[repr(u8)]
#[serde(rename_all = "snake_case")]
pub enum ContinuityRule {
    EndState,
    ConflictingFacts,
    NameVariant,
    LongAbsence,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, Hash, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum ContinuityDismissal {
    Finding([u8; 32]),
    Entity { rule: ContinuityRule, entity: u64 },
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
struct Decision {
    book: StoryBookId,
    dismissal: ContinuityDismissal,
}

#[derive(Debug, Deserialize, Serialize)]
pub struct ContinuityDecisions {
    format: String,
    decisions: Vec<Decision>,
}

impl ContinuityDecisions {
    pub fn for_book(&self, book: StoryBookId) -> impl Iterator<Item = ContinuityDismissal> + '_ {
        self.decisions
            .iter()
            .filter(move |row| row.book == book)
            .map(|row| row.dismissal)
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
                    decisions: Vec::new(),
                });
            }
            Err(source) => return Err(io_error(path, source)),
        };
        let ledger: Self =
            serde_json::from_slice(&bytes).map_err(|source| WorkspaceError::Json {
                path: path.into(),
                source,
            })?;
        if ledger.format != FORMAT {
            return Err(WorkspaceError::InvalidContinuity(
                "unsupported decision format",
            ));
        }
        Ok(ledger)
    }

    /// Read the latest decisions under the cross-process writer lock so that
    /// independent decisions from separate app instances cannot clobber each other.
    pub fn set(
        workspace: &Path,
        book: StoryBookId,
        dismissal: ContinuityDismissal,
        hidden: bool,
    ) -> Result<Self, WorkspaceError> {
        let lease = crate::WorkspaceRootLease::unmanaged(workspace, true)?;
        Self::set_at(lease.manifest(), book, dismissal, hidden)
    }

    pub fn set_owned(
        owner: &crate::WorkspaceWriteGuard,
        book: StoryBookId,
        dismissal: ContinuityDismissal,
        hidden: bool,
    ) -> Result<Self, WorkspaceError> {
        Self::set_at(owner.manifest(), book, dismissal, hidden)
    }

    fn set_at(
        workspace: &Path,
        book: StoryBookId,
        dismissal: ContinuityDismissal,
        hidden: bool,
    ) -> Result<Self, WorkspaceError> {
        let path = path(workspace)?;
        let lock = path.with_extension("lock");
        let _writer = OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(false)
            .share_mode(0)
            .open(&lock)
            .map_err(|source| io_error(&lock, source))?;
        let mut ledger = Self::read(&path)?;
        let decision = Decision { book, dismissal };
        if hidden == ledger.decisions.contains(&decision) {
            return Ok(ledger);
        }
        if hidden {
            ledger.decisions.push(decision);
        } else {
            ledger.decisions.retain(|row| *row != decision);
        }
        let bytes = serde_json::to_vec(&ledger).map_err(|source| WorkspaceError::Json {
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
        Ok(ledger)
    }
}

fn path(workspace: &Path) -> Result<PathBuf, WorkspaceError> {
    workspace
        .parent()
        .map(|parent| parent.join(FILE))
        .ok_or(WorkspaceError::InvalidContinuity(
            "workspace path has no parent",
        ))
}

fn io_error(path: &Path, source: std::io::Error) -> WorkspaceError {
    WorkspaceError::Io {
        path: path.into(),
        source,
    }
}
