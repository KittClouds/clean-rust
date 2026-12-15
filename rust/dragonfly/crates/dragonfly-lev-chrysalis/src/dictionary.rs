//! The approximate dictionary: Chrysalis storage, budgeted traversal and explicit status.

use std::rc::Rc;

use dragonfly_lev::{ByteMatcher, LevError, Policy, Radius};
use incremental_fst::{FstChangeType, IncrementalFstMap, MapCheckpoint};

use crate::automaton::{Budget, BudgetedAutomaton};
use crate::error::DictError;
use crate::{MAX_BATCH_QUERIES, MAX_KEY_BYTES};

/// One query: the text, the policy and the radius.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Query<'a> {
    /// The query text. Its scalar count is refused above 32.
    pub text: &'a str,
    /// The distance policy.
    pub policy: Policy,
    /// The edit radius, `0..=2`.
    pub radius: Radius,
}

/// The execution limits applied to each query.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Limits {
    /// Work budget: automaton `accept` calls per query.
    pub work: u64,
    /// Result cap per query, applied after materialization.
    pub results: usize,
}

impl Limits {
    /// The V01 envelope (DL-00 section 11). These are proposed engineering values, not
    /// measured guarantees.
    pub const ENVELOPE: Limits = Limits {
        work: 20_000_000,
        results: 10_000,
    };
}

/// Why a search is incomplete.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Incompleteness {
    /// The work budget refused transitions. Matches returned are still genuine.
    Work,
    /// The result cap truncated the set, keeping the first matches in key order.
    Results,
}

/// The explicit completion status of a search (DL-00 section 12).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Status {
    /// Every admitted key was considered and returned.
    Complete,
    /// The search stopped early for the stated reason.
    Incomplete(Incompleteness),
}

/// The identity of a snapshot: its generation and revision under the live map's lock.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SnapshotId {
    /// The rebuild generation the snapshot was taken in.
    pub generation: u64,
    /// The revision the snapshot was taken at.
    pub revision: u64,
}

/// One returned key.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Match {
    /// The key, which is valid UTF-8 by construction.
    pub key: String,
    /// The stored value.
    pub value: u64,
    /// The edit distance of the key from the query, within the query's radius.
    pub distance: u8,
}

/// The answer to one query.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Answer {
    /// The matches, in key order.
    pub matches: Vec<Match>,
    /// The explicit completion status.
    pub status: Status,
    /// The snapshot the answer was read from. `None` for a live search.
    pub snapshot: Option<SnapshotId>,
}

/// A mutable approximate dictionary over a Chrysalis map.
pub struct ApproximateDictionary {
    map: IncrementalFstMap,
}

/// A read-only view of the dictionary as it was at one checkpoint. Writes to the live
/// dictionary do not reach it.
pub struct Snapshot {
    map: IncrementalFstMap,
    id: SnapshotId,
}

impl ApproximateDictionary {
    /// An empty dictionary.
    pub fn new() -> Result<Self, DictError> {
        Ok(Self {
            map: IncrementalFstMap::new(None)?,
        })
    }

    /// Restores a dictionary from a checkpoint.
    pub fn restore(checkpoint: MapCheckpoint) -> Result<Self, DictError> {
        Ok(Self {
            map: IncrementalFstMap::from_checkpoint(checkpoint, None)?,
        })
    }

    /// Inserts or replaces `key`. Keys longer than [`MAX_KEY_BYTES`] are refused. The returned
    /// change type reports whether the write only touched the buffer or also rebuilt the FST.
    pub fn insert(&self, key: &str, value: u64) -> Result<FstChangeType, DictError> {
        check_key(key)?;
        Ok(self.map.insert(key.as_bytes(), value)?.change_type)
    }

    /// Removes `key` if present. The returned change type is as for [`Self::insert`].
    pub fn remove(&self, key: &str) -> Result<FstChangeType, DictError> {
        Ok(self.map.remove(key.as_bytes())?.change_type)
    }

    /// The stored value of `key`, if any.
    pub fn get(&self, key: &str) -> Result<Option<u64>, DictError> {
        Ok(self.map.get(key.as_bytes())?)
    }

    /// The number of live entries.
    pub fn entry_count(&self) -> Result<usize, DictError> {
        Ok(self.map.len()?)
    }

    /// Inserts many entries under one lock, then folds the buffer into the persisted FST when
    /// the store's rebuild policy says so. Every key is validated before anything is written.
    pub fn insert_all<'a, I>(&self, entries: I) -> Result<(), DictError>
    where
        I: IntoIterator<Item = (&'a str, u64)>,
    {
        let entries: Vec<(&str, u64)> = entries.into_iter().collect();
        for (key, _) in &entries {
            check_key(key)?;
        }
        self.map
            .bulk_insert(entries.iter().map(|(key, value)| (key.as_bytes(), *value)))?;
        self.map.finish_bulk_operations_and_rebuild_if_needed()?;
        Ok(())
    }

    /// Folds the mutation buffer into the persisted FST now, ignoring the thresholds. The
    /// returned change type reports whether a rebuild happened: a configured minimum interval
    /// can defer it.
    pub fn force_rebuild(&self) -> Result<FstChangeType, DictError> {
        Ok(self.map.force_rebuild()?.change_type)
    }

    /// Captures the base, buffer and revision together. Restore with [`Self::restore`].
    pub fn checkpoint(&self) -> MapCheckpoint {
        self.map.checkpoint()
    }

    /// A read-only snapshot at the current revision.
    pub fn snapshot(&self) -> Result<Snapshot, DictError> {
        let checkpoint = self.map.checkpoint();
        let id = SnapshotId {
            generation: checkpoint.generation(),
            revision: checkpoint.revision(),
        };
        Ok(Snapshot {
            map: IncrementalFstMap::from_checkpoint(checkpoint, None)?,
            id,
        })
    }

    /// Searches the live dictionary for one query.
    pub fn search(&self, query: Query<'_>, limits: Limits) -> Result<Answer, DictError> {
        single(run_batch(&self.map, &[query], limits, None)?)
    }

    /// Searches the live dictionary for a batch. Every query is validated before any runs.
    pub fn search_batch(
        &self,
        queries: &[Query<'_>],
        limits: Limits,
    ) -> Result<Vec<Answer>, DictError> {
        run_batch(&self.map, queries, limits, None)
    }
}

impl Snapshot {
    /// The identity of this snapshot.
    pub fn id(&self) -> SnapshotId {
        self.id
    }

    /// Searches the snapshot for one query.
    pub fn search(&self, query: Query<'_>, limits: Limits) -> Result<Answer, DictError> {
        single(run_batch(&self.map, &[query], limits, Some(self.id))?)
    }

    /// Searches the snapshot for a batch.
    pub fn search_batch(
        &self,
        queries: &[Query<'_>],
        limits: Limits,
    ) -> Result<Vec<Answer>, DictError> {
        run_batch(&self.map, queries, limits, Some(self.id))
    }
}

fn check_key(key: &str) -> Result<(), DictError> {
    if key.len() > MAX_KEY_BYTES {
        return Err(LevError::KeyTooLong {
            bytes: key.len(),
            limit: MAX_KEY_BYTES,
        }
        .into());
    }
    Ok(())
}

fn single(mut answers: Vec<Answer>) -> Result<Answer, DictError> {
    answers.pop().ok_or(DictError::Inconsistent)
}

fn run_batch(
    map: &IncrementalFstMap,
    queries: &[Query<'_>],
    limits: Limits,
    snapshot: Option<SnapshotId>,
) -> Result<Vec<Answer>, DictError> {
    if queries.len() > MAX_BATCH_QUERIES {
        return Err(LevError::BatchTooLarge {
            queries: queries.len(),
            limit: MAX_BATCH_QUERIES,
        }
        .into());
    }
    let matchers = queries
        .iter()
        .map(|q| ByteMatcher::new(q.text, q.policy, q.radius))
        .collect::<Result<Vec<_>, LevError>>()?;
    matchers
        .into_iter()
        .map(|matcher| run_one(map, matcher, limits, snapshot))
        .collect()
}

fn run_one(
    map: &IncrementalFstMap,
    matcher: ByteMatcher,
    limits: Limits,
    snapshot: Option<SnapshotId>,
) -> Result<Answer, DictError> {
    let budget = Budget::new(limits.work);
    let automaton = BudgetedAutomaton::new(matcher, Rc::clone(&budget));
    let found = map.search(automaton)?;

    let mut matches = Vec::with_capacity(found.len().min(limits.results));
    let mut capped = false;
    for (key, value) in found {
        if matches.len() == limits.results {
            capped = true;
            break;
        }
        let key = String::from_utf8(key).map_err(|_| DictError::Inconsistent)?;
        let distance = matcher
            .distance(key.as_bytes())
            .ok_or(DictError::Inconsistent)?;
        matches.push(Match {
            key,
            value,
            distance,
        });
    }

    let status = if budget.refused() {
        Status::Incomplete(Incompleteness::Work)
    } else if capped {
        Status::Incomplete(Incompleteness::Results)
    } else {
        Status::Complete
    };
    Ok(Answer {
        matches,
        status,
        snapshot,
    })
}
