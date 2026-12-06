//! The lexicon store: a Chrysalis map of surfaces and an in-memory catalog of their references.
//!
//! Identity: an entry is identified by `(entity_id, scope)`. Upserting an entry with the same
//! identity replaces it. A surface keeps its id for as long as it has at least one reference;
//! a surface id is never reused within one store.
//!
//! Mutations: each call computes a working catalog, derives the exact map operations from the
//! difference, applies them, and commits the catalog only when every map operation succeeded.
//! A failed map operation rolls back the operations already applied, in reverse. If a rollback
//! fails, the store is poisoned and refuses further work.
//!
//! Bulk: a batch admits all of its inputs or none of them, applies its inserts with one
//! `bulk_insert`, and then calls `finish`. A failed `finish` leaves the batch committed and
//! visible, and records a deferred rebuild in the report (directive section 8, Chrysalis
//! contract: entries committed by `bulk_insert` stay committed).

use std::collections::{BTreeMap, BTreeSet};
use std::fmt;
use std::sync::{Arc, Mutex, MutexGuard};

use dragonfly_alex::{plan_entry, LexiconInput, Ref, Refused, ScopeKey, SurfaceRecord};
use incremental_fst::{
    FstChangeType, FstConfigOptions, FstMetricsSnapshot, IncrementalFstMap, MapCheckpoint,
};

#[cfg(test)]
mod tests;

use crate::{MAX_BULK_KEYS, MAX_LIVE_KEYS};

/// Identity of an entry: the entity and its scope.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct EntryKey {
    pub entity_id: String,
    pub scope: ScopeKey,
}

impl EntryKey {
    pub fn of(input: &LexiconInput) -> Self {
        Self {
            entity_id: input.entity_id.clone(),
            scope: input.scope.clone(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
struct SurfaceEntry {
    id: u64,
    phrase_key: String,
    refs: BTreeSet<Ref>,
}

/// Authoritative references, kept beside the map. Copied on write, so a snapshot holds the
/// catalog it was taken with.
#[derive(Clone, Debug, PartialEq, Eq)]
struct Catalog {
    next_id: u64,
    surfaces: BTreeMap<Vec<u8>, SurfaceEntry>,
    entries: BTreeMap<EntryKey, LexiconInput>,
}

impl Catalog {
    fn fresh() -> Self {
        Self {
            next_id: 1,
            surfaces: BTreeMap::new(),
            entries: BTreeMap::new(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
enum MapOp {
    Insert { pattern: Vec<u8>, id: u64 },
    Remove { pattern: Vec<u8>, id: u64 },
}

enum Change {
    Upsert(LexiconInput),
    Remove(EntryKey),
}

/// Applies one change to a working catalog. Returns whether the catalog changed.
fn apply(
    working: &mut Catalog,
    change: &Change,
    refused: &mut Vec<Refused>,
) -> Result<bool, StoreError> {
    match change {
        Change::Upsert(input) => {
            if input.entity_id.is_empty() {
                return Err(StoreError::EmptyEntityId);
            }
            let key = EntryKey::of(input);
            if working.entries.get(&key) == Some(input) {
                return Ok(false);
            }
            let old_patterns: Vec<Vec<u8>> = match working.entries.get(&key) {
                Some(old) => plan_entry(old).0.into_iter().map(|p| p.pattern).collect(),
                None => Vec::new(),
            };
            for pattern in &old_patterns {
                if let Some(surface) = working.surfaces.get_mut(pattern) {
                    surface
                        .refs
                        .retain(|r| !(r.entity_id == key.entity_id && r.scope == key.scope));
                }
            }
            let (planned, rejected) = plan_entry(input);
            refused.extend(rejected);
            for surface_plan in planned {
                if !working.surfaces.contains_key(&surface_plan.pattern) {
                    let id = working.next_id;
                    working.next_id += 1;
                    working.surfaces.insert(
                        surface_plan.pattern.clone(),
                        SurfaceEntry {
                            id,
                            phrase_key: surface_plan.phrase_key.clone(),
                            refs: BTreeSet::new(),
                        },
                    );
                }
                if let Some(surface) = working.surfaces.get_mut(&surface_plan.pattern) {
                    surface.refs.insert(Ref {
                        entity_id: key.entity_id.clone(),
                        scope: key.scope.clone(),
                        source: surface_plan.source,
                    });
                }
            }
            working.entries.insert(key, input.clone());
            Ok(true)
        }
        Change::Remove(key) => {
            let Some(old) = working.entries.remove(key) else {
                return Ok(false);
            };
            for surface_plan in plan_entry(&old).0 {
                if let Some(surface) = working.surfaces.get_mut(&surface_plan.pattern) {
                    surface
                        .refs
                        .retain(|r| !(r.entity_id == key.entity_id && r.scope == key.scope));
                }
            }
            Ok(true)
        }
    }
}

/// The exact map operations that turn `base` into `working`. Removals come first.
fn net_ops(base: &Catalog, working: &Catalog) -> Vec<MapOp> {
    let mut ops = Vec::new();
    for (pattern, old) in &base.surfaces {
        match working.surfaces.get(pattern) {
            Some(new) if new.id == old.id => {}
            _ => ops.push(MapOp::Remove {
                pattern: pattern.clone(),
                id: old.id,
            }),
        }
    }
    for (pattern, new) in &working.surfaces {
        match base.surfaces.get(pattern) {
            Some(old) if old.id == new.id => {}
            _ => ops.push(MapOp::Insert {
                pattern: pattern.clone(),
                id: new.id,
            }),
        }
    }
    ops
}

struct Writer {
    map: IncrementalFstMap,
    catalog: Arc<Catalog>,
    revision: u64,
    poisoned: bool,
    deferred_rebuild: Option<String>,
}

/// Outcome of one mutation call.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Outcome {
    /// The logical state changed and the revision advanced.
    Applied,
    /// The request already held. Nothing was written and the revision did not advance.
    Redundant,
}

/// Report of one mutation call.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct MutationReport {
    pub outcome: Outcome,
    pub revision: u64,
    pub inserted: usize,
    pub removed: usize,
    /// Candidate surfaces refused at admission (reported, never silently dropped).
    pub refused: Vec<Refused>,
    /// Set when a bulk `finish` failed after its entries were committed. The rebuild is still due.
    pub deferred_rebuild: Option<String>,
}

/// Errors of the store. Every error means the logical state is unchanged, except
/// [`MutationReport::deferred_rebuild`], which reports a committed batch.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum StoreError {
    Map(String),
    BatchTooLarge { keys: usize, max: usize },
    KeyLimit { keys: usize, max: usize },
    DuplicateEntry(EntryKey),
    EmptyEntityId,
    Incoherent(String),
    Poisoned,
    RollbackFailed { original: String, rollback: String },
}

impl fmt::Display for StoreError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            StoreError::Map(message) => write!(f, "chrysalis map error: {message}"),
            StoreError::BatchTooLarge { keys, max } => {
                write!(f, "bulk batch of {keys} keys exceeds the limit of {max}")
            }
            StoreError::KeyLimit { keys, max } => {
                write!(f, "{keys} live keys exceed the limit of {max}")
            }
            StoreError::DuplicateEntry(key) => {
                write!(f, "entry {:?} appears twice in one batch", key.entity_id)
            }
            StoreError::EmptyEntityId => write!(f, "entry has an empty entity id"),
            StoreError::Incoherent(message) => write!(f, "snapshot is incoherent: {message}"),
            StoreError::Poisoned => write!(f, "store is poisoned; a rollback failed earlier"),
            StoreError::RollbackFailed { original, rollback } => write!(
                f,
                "mutation failed ({original}) and rollback failed ({rollback}); store poisoned"
            ),
        }
    }
}

impl std::error::Error for StoreError {}

fn map_err(error: incremental_fst::IncrementalFstError) -> StoreError {
    StoreError::Map(error.to_string())
}

/// Applies a net operation list to the map. Returns a deferred-rebuild reason when a bulk
/// `finish` failed after its inserts were committed.
fn apply_map_ops(
    writer: &mut Writer,
    ops: &[MapOp],
    bulk: bool,
) -> Result<Option<String>, StoreError> {
    let mut journal: Vec<&MapOp> = Vec::new();
    let mut failure: Option<String> = None;
    // A successful rebuild folds the whole buffer, so it settles any deferred rebuild.
    let mut rebuilt = false;

    for op in ops {
        if let MapOp::Remove { pattern, .. } = op {
            match writer.map.remove(pattern) {
                Ok(result) => {
                    rebuilt |= result.change_type == FstChangeType::FstRebuilt;
                    journal.push(op);
                }
                Err(error) => {
                    failure = Some(error.to_string());
                    break;
                }
            }
        }
    }

    if failure.is_none() && bulk {
        let entries: Vec<(Vec<u8>, u64)> = ops
            .iter()
            .filter_map(|op| match op {
                MapOp::Insert { pattern, id } => Some((pattern.clone(), *id)),
                MapOp::Remove { .. } => None,
            })
            .collect();
        if !entries.is_empty() {
            if let Err(error) = writer.map.bulk_insert(entries) {
                failure = Some(error.to_string());
            }
        }
    } else if failure.is_none() {
        for op in ops {
            if let MapOp::Insert { pattern, id } = op {
                match writer.map.insert(pattern.as_slice(), *id) {
                    Ok(result) => {
                        rebuilt |= result.change_type == FstChangeType::FstRebuilt;
                        journal.push(op);
                    }
                    Err(error) => {
                        failure = Some(error.to_string());
                        break;
                    }
                }
            }
        }
    }

    if let Some(original) = failure {
        for op in journal.iter().rev() {
            let undone = match op {
                MapOp::Insert { pattern, .. } => writer.map.remove(pattern).map(|_| ()),
                MapOp::Remove { pattern, id } => {
                    writer.map.insert(pattern.as_slice(), *id).map(|_| ())
                }
            };
            if let Err(error) = undone {
                writer.poisoned = true;
                return Err(StoreError::RollbackFailed {
                    original,
                    rollback: error.to_string(),
                });
            }
        }
        return Err(StoreError::Map(original));
    }

    let mut deferred: Option<String> = None;
    if bulk && !ops.is_empty() {
        match writer.map.finish_bulk_operations_and_rebuild_if_needed() {
            Ok(result) => rebuilt |= result.change_type == FstChangeType::FstRebuilt,
            Err(error) => deferred = Some(error.to_string()),
        }
    }
    if rebuilt {
        writer.deferred_rebuild = None;
    }
    Ok(deferred)
}

/// A snapshot of one coherent store state: the map checkpoint and the catalog, taken together.
#[derive(Clone)]
pub struct Snapshot {
    revision: u64,
    checkpoint: MapCheckpoint,
    catalog: Arc<Catalog>,
}

impl Snapshot {
    /// The lexical revision this snapshot was taken at.
    pub fn revision(&self) -> u64 {
        self.revision
    }

    /// The Chrysalis map generation captured in the checkpoint.
    pub fn map_generation(&self) -> u64 {
        self.checkpoint.generation()
    }

    /// Bytes of the persisted base FST captured in the checkpoint.
    pub fn base_bytes(&self) -> usize {
        self.checkpoint.base_bytes().len()
    }

    /// The live entries, in identity order.
    pub fn entries(&self) -> Vec<LexiconInput> {
        self.catalog.entries.values().cloned().collect()
    }

    /// The logical surface records of this snapshot, in pattern order.
    ///
    /// The map is restored from the checkpoint and streamed; every key must be in the catalog
    /// with the same surface id, every catalog surface must be in the map, and every surface
    /// must have at least one reference. Any disagreement is reported as `Incoherent`.
    pub fn surface_records(&self) -> Result<Vec<SurfaceRecord>, StoreError> {
        let map =
            IncrementalFstMap::from_checkpoint(self.checkpoint.clone(), None).map_err(map_err)?;
        let logical: Vec<(Vec<u8>, u64)> = map.stream().map_err(map_err)?.collect();
        if logical.len() != self.catalog.surfaces.len() {
            return Err(StoreError::Incoherent(format!(
                "map holds {} keys but the catalog holds {}",
                logical.len(),
                self.catalog.surfaces.len()
            )));
        }
        let mut records = Vec::with_capacity(logical.len());
        for (pattern, id) in logical {
            let Some(surface) = self.catalog.surfaces.get(&pattern) else {
                return Err(StoreError::Incoherent(
                    "a map key is missing from the catalog".to_owned(),
                ));
            };
            if surface.id != id {
                return Err(StoreError::Incoherent(format!(
                    "surface id {} in the map, {} in the catalog",
                    id, surface.id
                )));
            }
            if surface.refs.is_empty() {
                return Err(StoreError::Incoherent(
                    "a surface has no references".to_owned(),
                ));
            }
            records.push(SurfaceRecord {
                surface_id: id,
                pattern,
                phrase_key: surface.phrase_key.clone(),
                refs: surface.refs.iter().cloned().collect(),
            });
        }
        Ok(records)
    }
}

/// The lexicon store. Mutations are serialized by one writer lock.
pub struct LexiconStore {
    writer: Mutex<Writer>,
}

impl LexiconStore {
    pub fn new() -> Result<Self, StoreError> {
        Self::with_map_options(None)
    }

    /// Creates a store whose map uses the given Chrysalis configuration. Production uses `None`
    /// (the qualified defaults); tests pass thresholds to force rebuilds deterministically.
    pub fn with_map_options(options: Option<FstConfigOptions>) -> Result<Self, StoreError> {
        let map = IncrementalFstMap::new(options).map_err(map_err)?;
        Ok(Self {
            writer: Mutex::new(Writer {
                map,
                catalog: Arc::new(Catalog::fresh()),
                revision: 0,
                poisoned: false,
                deferred_rebuild: None,
            }),
        })
    }

    fn lock(&self) -> Result<MutexGuard<'_, Writer>, StoreError> {
        let guard = self.writer.lock().map_err(|_| StoreError::Poisoned)?;
        if guard.poisoned {
            return Err(StoreError::Poisoned);
        }
        Ok(guard)
    }

    /// Inserts or replaces one entry.
    pub fn upsert(&self, input: LexiconInput) -> Result<MutationReport, StoreError> {
        self.apply_changes(vec![Change::Upsert(input)], false)
    }

    /// Removes one entry. Removing an absent entry is a redundant mutation.
    pub fn remove(&self, key: &EntryKey) -> Result<MutationReport, StoreError> {
        self.apply_changes(vec![Change::Remove(key.clone())], false)
    }

    /// Replaces an entry in one atomic change: removes `old`, then upserts `new`. Surfaces the
    /// two entries share keep their ids.
    pub fn replace(&self, old: &EntryKey, new: LexiconInput) -> Result<MutationReport, StoreError> {
        self.apply_changes(
            vec![Change::Remove(old.clone()), Change::Upsert(new)],
            false,
        )
    }

    /// Upserts a batch, all or nothing, with one `bulk_insert` and one `finish`.
    pub fn bulk_upsert(&self, inputs: Vec<LexiconInput>) -> Result<MutationReport, StoreError> {
        let mut seen = BTreeSet::new();
        for input in &inputs {
            let key = EntryKey::of(input);
            if !seen.insert(key.clone()) {
                return Err(StoreError::DuplicateEntry(key));
            }
        }
        self.apply_changes(inputs.into_iter().map(Change::Upsert).collect(), true)
    }

    /// Physical reconstruction: folds the buffer into a fresh base. The logical state is unchanged.
    pub fn reconstruct(&self) -> Result<FstChangeType, StoreError> {
        let mut writer = self.lock()?;
        let change = writer.map.force_rebuild().map_err(map_err)?.change_type;
        if change != FstChangeType::BuffersModified {
            writer.deferred_rebuild = None;
        }
        Ok(change)
    }

    /// Takes a coherent snapshot: the map checkpoint and the catalog, under one lock.
    pub fn snapshot(&self) -> Result<Snapshot, StoreError> {
        let writer = self.lock()?;
        Ok(Snapshot {
            revision: writer.revision,
            checkpoint: writer.map.checkpoint(),
            catalog: Arc::clone(&writer.catalog),
        })
    }

    pub fn revision(&self) -> Result<u64, StoreError> {
        Ok(self.lock()?.revision)
    }

    /// Live surfaces, as the map reports them.
    pub fn live_keys(&self) -> Result<usize, StoreError> {
        self.lock()?.map.len().map_err(map_err)
    }

    /// Cumulative Chrysalis counters: rebuilds, failed rebuilds, logical mutations and so on.
    pub fn metrics(&self) -> Result<FstMetricsSnapshot, StoreError> {
        self.lock()?.map.get_metrics().map_err(map_err)
    }

    fn apply_changes(
        &self,
        changes: Vec<Change>,
        bulk: bool,
    ) -> Result<MutationReport, StoreError> {
        let mut writer = self.lock()?;
        let mut working: Catalog = (*writer.catalog).clone();
        let mut refused = Vec::new();
        let mut changed = false;
        for change in &changes {
            changed |= apply(&mut working, change, &mut refused)?;
        }
        // A surface leaves the catalog only when no entry references it at the end of the change
        // set, so a surface that is removed and re-referenced in one set keeps its id.
        working
            .surfaces
            .retain(|_, surface| !surface.refs.is_empty());
        if !changed {
            return Ok(MutationReport {
                outcome: Outcome::Redundant,
                revision: writer.revision,
                inserted: 0,
                removed: 0,
                refused,
                deferred_rebuild: writer.deferred_rebuild.clone(),
            });
        }

        let ops = net_ops(&writer.catalog, &working);
        let inserted = ops
            .iter()
            .filter(|op| matches!(op, MapOp::Insert { .. }))
            .count();
        let removed = ops.len() - inserted;
        if bulk && inserted > MAX_BULK_KEYS {
            return Err(StoreError::BatchTooLarge {
                keys: inserted,
                max: MAX_BULK_KEYS,
            });
        }
        if working.surfaces.len() > MAX_LIVE_KEYS {
            return Err(StoreError::KeyLimit {
                keys: working.surfaces.len(),
                max: MAX_LIVE_KEYS,
            });
        }

        let deferred = apply_map_ops(&mut writer, &ops, bulk)?;
        writer.catalog = Arc::new(working);
        writer.revision += 1;
        if let Some(reason) = deferred {
            writer.deferred_rebuild = Some(reason);
        }
        Ok(MutationReport {
            outcome: Outcome::Applied,
            revision: writer.revision,
            inserted,
            removed,
            refused,
            deferred_rebuild: writer.deferred_rebuild.clone(),
        })
    }
}
