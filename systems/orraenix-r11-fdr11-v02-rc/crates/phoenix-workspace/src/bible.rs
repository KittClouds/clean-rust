//! Author-owned assertions. Derived graph records never enter this ledger automatically.

use crate::{
    move_new_file, replace_file, temporary_path, write_synced, DocumentLease, EntityRegistry,
    StoryBookId, StoryEvidenceAnchor, StoryEvidenceResolution, WorkspaceError,
};
use serde::{Deserialize, Serialize};
use std::fs::{self, OpenOptions};
use std::os::windows::fs::OpenOptionsExt;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

const FORMAT: &str = "phoenix.native.story-bible/v1";
const FILE: &str = "story-bible-v1.json";
const MAX_KEY: usize = 80;
const MAX_VALUE: usize = 4096;
pub const MAX_BIBLE_QUOTE: usize = 4096;

#[derive(Clone, Copy, Debug, Default, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum BibleKind {
    #[default]
    Established,
    Belief,
    Rumor,
    AuthorNote,
}

#[derive(Clone, Copy, Debug, Default, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum BibleScope {
    #[default]
    Book,
    Passage,
}

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
pub struct BibleFields {
    pub key: String,
    pub value: String,
    pub kind: BibleKind,
    pub scope: BibleScope,
}

impl BibleFields {
    fn normalize(mut self) -> Result<Self, WorkspaceError> {
        self.key = self.key.trim().to_owned();
        self.value = self.value.trim().to_owned();
        if !self.valid() {
            return Err(WorkspaceError::InvalidBible(
                "enter a key of up to 80 bytes and a fact of up to 4,096 bytes",
            ));
        }
        Ok(self)
    }

    fn valid(&self) -> bool {
        !self.key.trim().is_empty()
            && self.key.len() <= MAX_KEY
            && !self.key.chars().any(char::is_control)
            && !self.value.trim().is_empty()
            && self.value.len() <= MAX_VALUE
    }
}

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
pub struct BibleFact {
    /// Stable insertion identity. Edit revisions never change it.
    pub id: u64,
    pub revision: u64,
    pub book: StoryBookId,
    pub entity_id: u64,
    pub fields: BibleFields,
    pub evidence: StoryEvidenceAnchor,
    pub supersedes: Option<u64>,
    pub created_utc_unix: u64,
    pub removed: bool,
}

impl BibleFact {
    /// The workspace sidecar is the owning namespace, so moving the entire
    /// workspace retains its anchors. The current book membership is still required.
    pub fn resolve_evidence(
        &self,
        book: Option<StoryBookId>,
        lease: &DocumentLease,
    ) -> StoryEvidenceResolution {
        if book != Some(self.book) {
            return StoryEvidenceResolution::OutsideScope;
        }
        self.evidence.resolve(self.evidence.captured_scope(), lease)
    }
}

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
pub struct StoryBible {
    format: String,
    revision: u64,
    facts: Vec<BibleFact>,
}

impl StoryBible {
    pub fn revision(&self) -> u64 {
        self.revision
    }

    pub fn fact(&self, id: u64) -> Option<&BibleFact> {
        let index = self.facts.binary_search_by_key(&id, |fact| fact.id).ok()?;
        self.facts.get(index).filter(|fact| !fact.removed)
    }

    pub fn facts_in_book(&self, book: StoryBookId) -> impl Iterator<Item = &BibleFact> {
        self.facts
            .iter()
            .filter(move |fact| fact.book == book && !fact.removed)
    }

    pub fn facts_for<'a>(
        &'a self,
        book: StoryBookId,
        entity: u64,
        registry: &'a EntityRegistry,
    ) -> impl Iterator<Item = &'a BibleFact> {
        let target = registry.resolve_identity(entity).unwrap_or(entity);
        self.facts_in_book(book).filter(move |fact| {
            registry
                .resolve_identity(fact.entity_id)
                .unwrap_or(fact.entity_id)
                == target
        })
    }

    pub fn load(workspace: &Path) -> Result<Self, WorkspaceError> {
        Self::read(&bible_path(workspace)?)
    }

    fn read(path: &Path) -> Result<Self, WorkspaceError> {
        let bytes = match fs::read(path) {
            Ok(bytes) => bytes,
            Err(err) if err.kind() == std::io::ErrorKind::NotFound => {
                return Ok(Self {
                    format: FORMAT.into(),
                    revision: 0,
                    facts: Vec::new(),
                });
            }
            Err(source) => return Err(io_error(path, source)),
        };
        let bible: Self =
            serde_json::from_slice(&bytes).map_err(|source| WorkspaceError::Json {
                path: path.into(),
                source,
            })?;
        bible.validate()?;
        Ok(bible)
    }

    /// Serialize writers across Phoenix processes. A second process with a
    /// stale revision cannot replace the first process's committed ledger.
    pub fn update<T>(
        workspace: &Path,
        expected: u64,
        mutate: impl FnOnce(&mut Self) -> Result<T, WorkspaceError>,
    ) -> Result<(Self, T), WorkspaceError> {
        let lease = crate::WorkspaceRootLease::unmanaged(workspace, true)?;
        Self::update_at(lease.manifest(), expected, mutate)
    }

    pub fn update_owned<T>(
        owner: &crate::WorkspaceWriteGuard,
        expected: u64,
        mutate: impl FnOnce(&mut Self) -> Result<T, WorkspaceError>,
    ) -> Result<(Self, T), WorkspaceError> {
        Self::update_at(owner.manifest(), expected, mutate)
    }

    fn update_at<T>(
        workspace: &Path,
        expected: u64,
        mutate: impl FnOnce(&mut Self) -> Result<T, WorkspaceError>,
    ) -> Result<(Self, T), WorkspaceError> {
        let path = bible_path(workspace)?;
        let lock_path = path.with_extension("lock");
        let _writer = OpenOptions::new()
            .write(true)
            .create(true)
            .truncate(false)
            .share_mode(0)
            .open(&lock_path)
            .map_err(|source| io_error(&lock_path, source))?;
        let mut bible = Self::read(&path)?;
        if bible.revision != expected {
            return Err(WorkspaceError::StaleBible {
                expected,
                actual: bible.revision,
            });
        }
        bible.revision = expected.checked_add(1).ok_or(WorkspaceError::InvalidBible(
            "annotation revisions exhausted",
        ))?;
        let result = mutate(&mut bible)?;
        bible.validate()?;
        let bytes = serde_json::to_vec(&bible).map_err(|source| WorkspaceError::Json {
            path: path.clone(),
            source,
        })?;
        let temp = temporary_path(&path);
        let write = write_synced(&temp, &bytes).and_then(|()| {
            if path.exists() {
                replace_file(&path, &temp)
            } else {
                move_new_file(&path, &temp)
            }
        });
        if write.is_err() {
            let _ = fs::remove_file(&temp);
        }
        write?;
        Ok((bible, result))
    }

    pub fn pin(
        &mut self,
        registry: &EntityRegistry,
        entity_id: u64,
        fields: BibleFields,
        evidence: StoryEvidenceAnchor,
        supersedes: Option<u64>,
    ) -> Result<u64, WorkspaceError> {
        let fields = fields.normalize()?;
        let entity_id = registry
            .resolve_identity(entity_id)
            .filter(|id| registry.entities().iter().any(|entity| entity.id == *id))
            .ok_or(WorkspaceError::EntityNotFound(entity_id))?;
        let book = evidence.captured_scope().book;
        if let Some(id) = supersedes {
            let previous = self
                .fact(id)
                .ok_or(WorkspaceError::InvalidBible("unknown earlier assertion"))?;
            if previous.book != book
                || registry.resolve_identity(previous.entity_id) != Some(entity_id)
                || !previous.fields.key.eq_ignore_ascii_case(&fields.key)
                || previous.fields.scope != fields.scope
                || (fields.scope == BibleScope::Passage && previous.evidence != evidence)
            {
                return Err(WorkspaceError::InvalidBible(
                    "earlier assertion has a different subject, key, or scope",
                ));
            }
        }
        let id = self.revision;
        let created_utc_unix = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs();
        self.facts.push(BibleFact {
            id,
            revision: id,
            book,
            entity_id,
            fields,
            evidence,
            supersedes,
            created_utc_unix,
            removed: false,
        });
        Ok(id)
    }

    pub fn edit(
        &mut self,
        book: StoryBookId,
        id: u64,
        fields: BibleFields,
    ) -> Result<u64, WorkspaceError> {
        let fields = fields.normalize()?;
        let has_successor = self.facts.iter().any(|fact| fact.supersedes == Some(id));
        let fact = self.fact_mut(book, id)?;
        if (fact.supersedes.is_some() || has_successor)
            && (!fact.fields.key.eq_ignore_ascii_case(&fields.key)
                || fact.fields.scope != fields.scope)
        {
            return Err(WorkspaceError::InvalidBible(
                "linked assertions must keep their key and scope",
            ));
        }
        fact.fields = fields;
        Ok(id)
    }

    pub fn remove(&mut self, book: StoryBookId, id: u64) -> Result<u64, WorkspaceError> {
        self.fact_mut(book, id)?.removed = true;
        Ok(id)
    }

    fn fact_mut(&mut self, book: StoryBookId, id: u64) -> Result<&mut BibleFact, WorkspaceError> {
        let fact = self
            .facts
            .binary_search_by_key(&id, |fact| fact.id)
            .ok()
            .and_then(|index| self.facts.get_mut(index))
            .filter(|fact| !fact.removed && fact.book == book)
            .ok_or(WorkspaceError::InvalidBible(
                "assertion is unavailable in this book",
            ))?;
        fact.revision = self.revision;
        Ok(fact)
    }

    fn validate(&self) -> Result<(), WorkspaceError> {
        if self.format != FORMAT {
            return Err(WorkspaceError::InvalidBible("unsupported ledger format"));
        }
        let mut previous_id = 0;
        for (index, fact) in self.facts.iter().enumerate() {
            if fact.id <= previous_id
                || fact.revision < fact.id
                || fact.revision > self.revision
                || fact.entity_id == 0
                || !fact.fields.valid()
                || fact.evidence.captured_scope().book != fact.book
                || fact.evidence.quote().trim().is_empty()
                || fact.evidence.quote().len() > MAX_BIBLE_QUOTE
                || fact.supersedes.is_some_and(|id| {
                    self.facts[..index]
                        .binary_search_by_key(&id, |f| f.id)
                        .ok()
                        .is_none_or(|other| self.facts[other].book != fact.book)
                })
            {
                return Err(WorkspaceError::InvalidBible("invalid assertion ledger"));
            }
            previous_id = fact.id;
        }
        Ok(())
    }
}

fn bible_path(workspace: &Path) -> Result<PathBuf, WorkspaceError> {
    workspace
        .parent()
        .map(|parent| parent.join(FILE))
        .ok_or(WorkspaceError::InvalidBible("workspace path has no parent"))
}

fn io_error(path: &Path, source: std::io::Error) -> WorkspaceError {
    WorkspaceError::Io {
        path: path.into(),
        source,
    }
}

#[cfg(test)]
mod performance {
    use super::*;
    use crate::{ContentHash, DocumentRevision, EntryId, StoryScope};
    use std::{hint::black_box, time::Instant};

    #[test]
    #[ignore = "run explicitly for a local ledger benchmark"]
    fn benchmark_bible_lookup_and_book_iteration() {
        let text = "Mara waits in the lighthouse.";
        let entry_id = EntryId(3);
        let lease = DocumentLease {
            entry_id,
            revision: DocumentRevision(1),
            content: text.into(),
            content_hash: ContentHash::of(text.as_bytes()),
        };
        let book = StoryBookId::SingleNote(entry_id);
        let anchor = StoryEvidenceAnchor::capture(
            StoryScope {
                workspace: [1; 32],
                book,
            },
            &lease,
            0..text.len(),
        )
        .unwrap();
        let fact = BibleFact {
            id: 1,
            revision: 1,
            book,
            entity_id: 7,
            fields: BibleFields {
                key: "Location".into(),
                value: "Lighthouse".into(),
                kind: BibleKind::Established,
                scope: BibleScope::Book,
            },
            evidence: anchor,
            supersedes: None,
            created_utc_unix: 1,
            removed: false,
        };
        let count = 16_384;
        let bible = StoryBible {
            format: FORMAT.into(),
            revision: count,
            facts: (1..=count)
                .map(|id| BibleFact {
                    id,
                    revision: id,
                    entity_id: 7 + id % 128,
                    ..fact.clone()
                })
                .collect(),
        };
        bible.validate().unwrap();
        let start = Instant::now();
        let mut hits = 0;
        for i in 0..100_000 {
            let id = (i * 1049) % count + 1;
            hits += usize::from(black_box(bible.fact(black_box(id))).is_some());
        }
        let lookup_time = start.elapsed();
        let registry = EntityRegistry::empty();
        let start = Instant::now();
        let mut found = 0;
        for _ in 0..100 {
            found += black_box(bible.facts_for(book, 7, &registry)).count();
        }
        assert_eq!(hits, 100_000);
        assert_eq!(found, 12_800);
        eprintln!("Bible on {count} facts: {lookup_time:?} for 100,000 ID lookups; {:?} for 100 entity scans", start.elapsed());
    }
}
