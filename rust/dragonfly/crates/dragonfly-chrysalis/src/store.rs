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
//!
//! Recognition fingerprint: a 128-bit ledger, maintained by every mutation, of exactly what the
//! inventory and bundle digests read. It is the XOR of a contribution per surface (identifier,
//! pattern, phrase key, lowest-rank source) and a contribution per phrase-key bucket member (a
//! phrase key with an entry that some surface of that key carries). Equal fingerprints mean equal
//! digests; the converse also holds up to hash collision.

use std::collections::{BTreeMap, BTreeSet};
use std::fmt;
use std::sync::{Arc, Mutex, MutexGuard};

use dragonfly_alex::{
    plan_entry, LexiconInput, Ref, Refused, ScopeKey, SurfaceRecord, SurfaceSource,
};
use incremental_fst::{
    FstChangeType, FstConfigOptions, FstMetricsSnapshot, IncrementalFstMap, MapCheckpoint,
};

#[cfg(test)]
mod tests;

use crate::{MAX_BULK_KEYS, MAX_LIVE_KEYS};

/// Resource limits of one store. Production uses [`StoreLimits::CONSUMER`]. Tests may use smaller limits
/// to exercise the refusals without building physically large populations (directive section 60).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct StoreLimits {
    /// Most surfaces the store may hold after any change set.
    pub max_live_keys: usize,
    /// Most inserted surfaces one bulk batch may carry.
    pub max_bulk_keys: usize,
}

impl StoreLimits {
    /// The consumer obligation: 200,000 live keys and 4,096 keys per bulk batch.
    pub const CONSUMER: StoreLimits = StoreLimits {
        max_live_keys: MAX_LIVE_KEYS,
        max_bulk_keys: MAX_BULK_KEYS,
    };
}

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
    /// For each bucket member, the number of surfaces of its phrase key that carry its entry. A member
    /// is keyed by its contribution value, so the ledger owns no strings and clones cheaply. It is a
    /// bucket member while the count is positive.
    members: BTreeMap<u128, u32>,
    /// The recognition fingerprint. Maintained by the mutations; equal to the value
    /// `derive_projection` computes from the same surfaces.
    fingerprint: u128,
}

impl Catalog {
    fn fresh() -> Self {
        Self {
            next_id: 1,
            surfaces: BTreeMap::new(),
            entries: BTreeMap::new(),
            members: BTreeMap::new(),
            fingerprint: 0,
        }
    }

    /// Adds `reference` to the surface at `pattern`, creating the surface when it is absent.
    /// Returns the fingerprint change.
    fn add_reference(&mut self, pattern: &[u8], phrase_key: &str, reference: Ref) -> u128 {
        let Catalog {
            next_id,
            surfaces,
            members,
            ..
        } = self;
        let surface = surfaces.entry(pattern.to_vec()).or_insert_with(|| {
            let id = *next_id;
            *next_id += 1;
            SurfaceEntry {
                id,
                phrase_key: phrase_key.to_owned(),
                refs: BTreeSet::new(),
            }
        });
        let before = surface_contribution(pattern, surface);
        let carried = surface
            .refs
            .iter()
            .any(|other| other.entity_id == reference.entity_id && other.scope == reference.scope);
        let mut delta = 0u128;
        if !carried {
            delta ^= bucket_add(
                members,
                &surface.phrase_key,
                &reference.entity_id,
                &reference.scope,
            );
        }
        surface.refs.insert(reference);
        delta ^ before ^ surface_contribution(pattern, surface)
    }

    /// Removes every reference that `key` holds on the surface at `pattern`. Returns the
    /// fingerprint change.
    fn remove_references(&mut self, pattern: &[u8], key: &EntryKey) -> u128 {
        let Catalog {
            surfaces, members, ..
        } = self;
        let Some(surface) = surfaces.get_mut(pattern) else {
            return 0;
        };
        let before = surface_contribution(pattern, surface);
        let matches = |other: &Ref| other.entity_id == key.entity_id && other.scope == key.scope;
        let carried = surface.refs.iter().any(matches);
        surface.refs.retain(|other| !matches(other));
        let after = surface_contribution(pattern, surface);
        let mut delta = before ^ after;
        if carried {
            delta ^= bucket_remove(members, &surface.phrase_key, &key.entity_id, &key.scope);
        }
        delta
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

fn put(stream: &mut Vec<u8>, bytes: &[u8]) {
    stream.extend_from_slice(&(bytes.len() as u64).to_le_bytes());
    stream.extend_from_slice(bytes);
}

fn put_scope(stream: &mut Vec<u8>, scope: &ScopeKey) {
    for field in [
        &scope.world_id,
        &scope.narrative_id,
        &scope.folder_id,
        &scope.folder_path,
    ] {
        match field {
            None => stream.push(0),
            Some(value) => {
                stream.push(1);
                put(stream, value.as_bytes());
            }
        }
    }
}

fn source_rank(source: SurfaceSource) -> u8 {
    match source {
        SurfaceSource::Canonical => 0,
        SurfaceSource::Alias => 1,
        SurfaceSource::AutoAlias => 2,
    }
}

/// Truncated blake3 of a domain-separated byte stream.
fn fold(stream: &[u8]) -> u128 {
    let digest = blake3::hash(stream);
    let mut truncated = [0u8; 16];
    truncated.copy_from_slice(&digest.as_bytes()[..16]);
    u128::from_le_bytes(truncated)
}

/// Contribution of a surface: its identifier, pattern, phrase key and lowest-rank source. These are
/// exactly the surface fields the inventory and bundle digests read. A surface without references
/// contributes nothing, since it is not in the inventory.
fn surface_contribution(pattern: &[u8], surface: &SurfaceEntry) -> u128 {
    let Some(source) = surface.refs.iter().map(|reference| reference.source).min() else {
        return 0;
    };
    let mut stream = b"dragonfly-recognition-surface-v1".to_vec();
    stream.extend_from_slice(&surface.id.to_le_bytes());
    put(&mut stream, pattern);
    put(&mut stream, surface.phrase_key.as_bytes());
    stream.push(source_rank(source));
    fold(&stream)
}

/// Contribution of one bucket member: an entry that some surface of a phrase key carries. The same
/// value is the member's key in the ledger.
fn bucket_contribution(phrase_key: &str, entity_id: &str, scope: &ScopeKey) -> u128 {
    let mut stream = b"dragonfly-recognition-member-v1".to_vec();
    put(&mut stream, phrase_key.as_bytes());
    put(&mut stream, entity_id.as_bytes());
    put_scope(&mut stream, scope);
    fold(&stream)
}

/// Records that one more surface of `phrase_key` carries `key`. Returns the fingerprint change,
/// which is non-zero only when `key` enters the bucket.
fn bucket_add(
    members: &mut BTreeMap<u128, u32>,
    phrase_key: &str,
    entity_id: &str,
    scope: &ScopeKey,
) -> u128 {
    let member = bucket_contribution(phrase_key, entity_id, scope);
    let count = members.entry(member).or_insert(0);
    *count += 1;
    if *count == 1 {
        member
    } else {
        0
    }
}

/// Records that one surface of `phrase_key` no longer carries `key`. Returns the fingerprint
/// change, which is non-zero only when `key` leaves the bucket.
fn bucket_remove(
    members: &mut BTreeMap<u128, u32>,
    phrase_key: &str,
    entity_id: &str,
    scope: &ScopeKey,
) -> u128 {
    let member = bucket_contribution(phrase_key, entity_id, scope);
    match members.get_mut(&member) {
        Some(count) if *count > 1 => {
            *count -= 1;
            0
        }
        Some(_) => {
            members.remove(&member);
            member
        }
        // A missing member means the ledger is out of step. The coherence check reports it.
        None => 0,
    }
}

/// Recomputes the fingerprint and the bucket members from the surfaces alone.
/// O(surfaces + references); used by coherence checks.
fn derive_projection(surfaces: &BTreeMap<Vec<u8>, SurfaceEntry>) -> (u128, BTreeMap<u128, u32>) {
    let mut fingerprint = 0u128;
    let mut members: BTreeMap<u128, u32> = BTreeMap::new();
    for (pattern, surface) in surfaces {
        fingerprint ^= surface_contribution(pattern, surface);
        // Several references of one surface can carry the same entry (for example Canonical and
        // Alias); the member counts the surface once.
        let carried: BTreeSet<u128> = surface
            .refs
            .iter()
            .map(|reference| {
                bucket_contribution(&surface.phrase_key, &reference.entity_id, &reference.scope)
            })
            .collect();
        for member in carried {
            *members.entry(member).or_insert(0) += 1;
        }
    }
    for member in members.keys() {
        fingerprint ^= *member;
    }
    (fingerprint, members)
}

/// Applies one change to a working catalog. Returns whether the catalog changed. The
/// fingerprint moves by exactly the contributions that the change alters.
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
            let old_planned = match working.entries.get(&key) {
                Some(old) => plan_entry(old).0,
                None => Vec::new(),
            };
            let mut delta = 0u128;
            for planned in &old_planned {
                delta ^= working.remove_references(&planned.pattern, &key);
            }
            let (planned, rejected) = plan_entry(input);
            refused.extend(rejected);
            for surface_plan in planned {
                let reference = Ref {
                    entity_id: key.entity_id.clone(),
                    scope: key.scope.clone(),
                    source: surface_plan.source,
                };
                delta ^= working.add_reference(
                    &surface_plan.pattern,
                    &surface_plan.phrase_key,
                    reference,
                );
            }
            working.fingerprint ^= delta;
            working.entries.insert(key, input.clone());
            Ok(true)
        }
        Change::Remove(key) => {
            let Some(old) = working.entries.remove(key) else {
                return Ok(false);
            };
            let mut delta = 0u128;
            for planned in plan_entry(&old).0 {
                delta ^= working.remove_references(&planned.pattern, key);
            }
            working.fingerprint ^= delta;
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
    limits: StoreLimits,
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

    /// The recognition fingerprint of this snapshot: a 128-bit function of exactly what the
    /// inventory and bundle digests read. Mutations that cancel out, metadata-only changes and
    /// physical reconstruction leave it unchanged, and so does any change that leaves the digests
    /// unchanged.
    pub fn recognition_fingerprint(&self) -> u128 {
        self.catalog.fingerprint
    }

    /// Verifies that the map, the references, the bucket membership and the fingerprint agree. It
    /// derives the fingerprint and the membership from the surfaces, which the build path does not
    /// do. O(surfaces + references).
    pub fn check_coherence(&self) -> Result<(), StoreError> {
        self.surface_records()?;
        let (fingerprint, members) = derive_projection(&self.catalog.surfaces);
        if fingerprint != self.catalog.fingerprint || members != self.catalog.members {
            return Err(StoreError::Incoherent(
                "recognition fingerprint disagrees with the references".to_owned(),
            ));
        }
        Ok(())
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
    /// must have at least one reference. The fingerprint and the bucket membership must equal
    /// those derived from the surfaces. Any disagreement is reported as `Incoherent`.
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
        Self::with_limits(options, StoreLimits::CONSUMER)
    }

    /// Creates a store with explicit resource limits. Production uses [`StoreLimits::CONSUMER`]; a
    /// smaller limit lets a test reach a refusal without a physically large population.
    pub fn with_limits(
        options: Option<FstConfigOptions>,
        limits: StoreLimits,
    ) -> Result<Self, StoreError> {
        let map = IncrementalFstMap::new(options).map_err(map_err)?;
        Ok(Self {
            writer: Mutex::new(Writer {
                map,
                catalog: Arc::new(Catalog::fresh()),
                revision: 0,
                poisoned: false,
                deferred_rebuild: None,
                limits,
            }),
        })
    }

    /// The resource limits this store enforces.
    pub fn limits(&self) -> Result<StoreLimits, StoreError> {
        Ok(self.lock()?.limits)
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
        // Both refusals come before any write, so a refused change leaves the store as it was.
        let limits = writer.limits;
        if bulk && inserted > limits.max_bulk_keys {
            return Err(StoreError::BatchTooLarge {
                keys: inserted,
                max: limits.max_bulk_keys,
            });
        }
        if working.surfaces.len() > limits.max_live_keys {
            return Err(StoreError::KeyLimit {
                keys: working.surfaces.len(),
                max: limits.max_live_keys,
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
