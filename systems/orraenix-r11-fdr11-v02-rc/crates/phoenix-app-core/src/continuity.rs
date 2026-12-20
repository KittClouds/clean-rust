//! Read-only continuity findings over verified source and author assertions.

mod rules;
mod source;

#[cfg(test)]
mod tests;

use crate::{KernelError, KernelSnapshot, PhoenixKernel};
use hashbrown::{HashMap, HashSet};
use phoenix_workspace::{
    ContinuityDecisions, DocumentLease, DocumentLeaseToken, EntityRegistry, EntryId, StoryBookId,
    WorkspaceError,
};
pub use phoenix_workspace::{ContinuityDismissal, ContinuityRule};
use std::{ops::Range, sync::Arc};

pub const RULE_VERSION: u8 = 1;
pub const ABSENT_CHAPTERS: usize = 3;
pub const MAJOR_CHARACTER_CHAPTERS: usize = 4;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Evidence {
    pub lease: DocumentLeaseToken,
    pub start: u32,
    pub end: u32,
}

impl Evidence {
    pub fn quote(self, lease: &DocumentLease) -> Option<&str> {
        (self.lease == lease.token())
            .then(|| lease.content.get(self.range()))
            .flatten()
    }

    fn range(self) -> Range<usize> {
        self.start as usize..self.end as usize
    }
}

#[derive(Debug)]
pub enum Reason {
    EndState { value: String },
    ConflictingFacts { key: String, a: String, b: String },
    NameVariant { other: u64 },
    LongAbsence { missed_chapters: usize },
}

impl Reason {
    pub const fn rule(&self) -> ContinuityRule {
        match self {
            Self::EndState { .. } => ContinuityRule::EndState,
            Self::ConflictingFacts { .. } => ContinuityRule::ConflictingFacts,
            Self::NameVariant { .. } => ContinuityRule::NameVariant,
            Self::LongAbsence { .. } => ContinuityRule::LongAbsence,
        }
    }

    pub const fn other_entity(&self) -> Option<u64> {
        if let Self::NameVariant { other } = self {
            Some(*other)
        } else {
            None
        }
    }
}

#[derive(Debug)]
pub struct Finding {
    pub id: [u8; 32],
    pub entity: u64,
    pub reason: Reason,
    pub a: Evidence,
    pub b: Evidence,
}

impl Finding {
    fn new(
        entity: u64,
        reason: Reason,
        a: Evidence,
        b: Evidence,
        assertions: &[(u64, u64)],
    ) -> Self {
        let mut hash = blake3::Hasher::new();
        hash.update(b"phoenix-continuity-finding");
        hash.update(&[RULE_VERSION, reason.rule() as u8]);
        hash.update(&entity.to_le_bytes());
        hash.update(&reason.other_entity().unwrap_or_default().to_le_bytes());
        for evidence in [a, b] {
            hash.update(&evidence.lease.entry_id.0.to_le_bytes());
            hash.update(&evidence.lease.revision.0.to_le_bytes());
            hash.update(&evidence.lease.content_hash.0);
            hash.update(&evidence.start.to_le_bytes());
            hash.update(&evidence.end.to_le_bytes());
        }
        for (id, revision) in assertions {
            hash.update(&id.to_le_bytes());
            hash.update(&revision.to_le_bytes());
        }
        Self {
            id: *hash.finalize().as_bytes(),
            entity,
            reason,
            a,
            b,
        }
    }
}

#[derive(Debug)]
pub struct ContinuityReview {
    pub book: StoryBookId,
    pub scanned_note: EntryId,
    pub has_verified_graph: bool,
    pub unresolved_assertions: usize,
    pub findings: Box<[Finding]>,
    pub decisions: DismissalIndex,
    pub search_key: ScanKey,
    sources: HashMap<EntryId, Arc<DocumentLease>>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct ScanKey {
    pub workspace_revision: u64,
    pub registry_revision: u64,
    pub bible_revision: u64,
    pub graph: Option<[u8; 32]>,
}

impl ScanKey {
    pub fn from_snapshot(snapshot: &KernelSnapshot) -> Option<Self> {
        Some(Self {
            workspace_revision: snapshot.workspace.revision(),
            registry_revision: snapshot.entity_registry.revision(),
            bible_revision: snapshot.story_bible.as_ref().ok()?.revision(),
            graph: snapshot
                .graph_generation_v2
                .as_ref()
                .map(|graph| graph.header().generation_hash),
        })
    }
}

impl ContinuityReview {
    pub fn quote(&self, evidence: Evidence) -> Option<&str> {
        evidence.quote(self.sources.get(&evidence.lease.entry_id)?)
    }

    pub fn source_token(&self, entry: EntryId) -> Option<DocumentLeaseToken> {
        Some(self.sources.get(&entry)?.token())
    }
}

#[derive(Debug)]
pub struct DismissalIndex {
    hidden: HashSet<ContinuityDismissal>,
    entity_keys: HashMap<(ContinuityRule, u64), Vec<ContinuityDismissal>>,
}

impl DismissalIndex {
    fn build(ledger: &ContinuityDecisions, book: StoryBookId, registry: &EntityRegistry) -> Self {
        let hidden: HashSet<_> = ledger.for_book(book).collect();
        let mut entity_keys: HashMap<_, Vec<_>> = HashMap::new();
        for &key in &hidden {
            if let ContinuityDismissal::Entity { rule, entity } = key {
                if let Some(canonical) = registry.resolve_identity(entity) {
                    entity_keys.entry((rule, canonical)).or_default().push(key);
                }
            }
        }
        for keys in entity_keys.values_mut() {
            keys.sort_unstable_by_key(|key| match key {
                ContinuityDismissal::Entity { entity, .. } => *entity,
                ContinuityDismissal::Finding(_) => 0,
            });
        }
        Self {
            hidden,
            entity_keys,
        }
    }

    pub fn finding_hidden(&self, finding: &Finding) -> bool {
        let rule = finding.reason.rule();
        self.hidden
            .contains(&ContinuityDismissal::Finding(finding.id))
            || self.entity_keys.contains_key(&(rule, finding.entity))
            || finding
                .reason
                .other_entity()
                .is_some_and(|id| self.entity_keys.contains_key(&(rule, id)))
    }

    pub fn finding_key(&self, finding: &Finding) -> Option<ContinuityDismissal> {
        let key = ContinuityDismissal::Finding(finding.id);
        self.hidden.contains(&key).then_some(key)
    }

    pub fn entity_dismissals(
        &self,
    ) -> impl Iterator<Item = (ContinuityRule, u64, ContinuityDismissal)> + '_ {
        self.entity_keys
            .iter()
            .flat_map(|(&(rule, entity), keys)| keys.iter().map(move |&key| (rule, entity, key)))
    }
}

impl PhoenixKernel {
    pub fn scan_continuity(&self) -> Result<ContinuityReview, KernelError> {
        source::scan(self.workspace_path(), &self.snapshot()?)
    }

    pub fn set_continuity_dismissal(
        &self,
        book: StoryBookId,
        key: ContinuityDismissal,
        hidden: bool,
    ) -> Result<DismissalIndex, KernelError> {
        let snapshot = self.snapshot()?;
        if snapshot.workspace.story_book_for(snapshot.active_entry) != Some(book) {
            return Err(WorkspaceError::InvalidContinuity(
                "open a note in this book to change its review",
            )
            .into());
        }
        let ledger = ContinuityDecisions::set_owned(self.workspace_writer(), book, key, hidden)?;
        Ok(DismissalIndex::build(
            &ledger,
            book,
            &snapshot.entity_registry,
        ))
    }
}
