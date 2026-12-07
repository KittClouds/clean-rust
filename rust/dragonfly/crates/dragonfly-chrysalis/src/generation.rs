//! Generations and the compare-and-publish publisher (DA-04 generation ABI).
//!
//! A generation is compiled from one coherent snapshot. It is the recognition publication unit:
//!
//! - logical snapshot identity: `lexical_revision` (the store revision) and `map_generation` (the
//!   Chrysalis checkpoint generation), carried beside the digests;
//! - effective recognition inventory: the surfaces, their identifiers, sources and buckets;
//! - compiled automaton: a kernel automaton built from that inventory, or reused from the
//!   predecessor when the inventory digest is equal;
//! - configuration: the normalization profile and the kernel limits the automaton was built under;
//! - publication identity: `publication_id`, assigned at publication.
//!
//! Two digests identify it:
//!
//! - the inventory digest covers the automaton identity: profile, the ordered patterns and their
//!   surface identifiers. Equal inventory digests mean equal automata, so a renewal that changes
//!   only references, sources or scopes reuses the automaton;
//! - the bundle digest covers everything a scan reads: the inventory digest, the configuration,
//!   the source of every surface, and every bucket entry with its scope. It does not cover the
//!   lexical revision, so a change that leaves the recognition unchanged is recognized as
//!   redundant.
//!
//! Publication is validated before it is compared. A candidate whose digests do not verify, or
//! whose automaton does not match its inventory, is refused as `Invalid` and the current
//! generation stays in place. A previously published generation is retired when its last reader
//! drops it.

use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, RwLock};

use dragonfly_aho::{Automaton, BuildError as KernelBuildError, Limits, Pattern};
use dragonfly_alex::{compile_with, Inventory, InventoryError, ScopeKey, SurfaceSource, PROFILE};

use crate::store::{Snapshot, StoreError};

/// Resource limits and kernel configuration for a build.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct BuildLimits {
    pub max_surfaces: usize,
    pub kernel: Limits,
}

impl BuildLimits {
    /// The consumer obligation: 200,000 keys, under the kernel's qualified envelope.
    pub const CONSUMER: BuildLimits = BuildLimits {
        max_surfaces: crate::MAX_LIVE_KEYS,
        kernel: Limits::ENVELOPE,
    };
}

/// Why a generation could not be built. The previous generation is never affected.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum BuildFailure {
    Store(StoreError),
    Inventory(InventoryError),
    Kernel(KernelBuildError),
    ResourceRefused { surfaces: usize, max: usize },
}

impl From<StoreError> for BuildFailure {
    fn from(error: StoreError) -> Self {
        BuildFailure::Store(error)
    }
}

/// A compiled recognition bundle derived from one snapshot.
///
/// The fields are private. A generation exists only as the product of the build entry points or of
/// publication, so every claim it makes (its revision, fingerprint and digests) is the crate's own.
/// External code reads them through the accessors below, and cannot construct or alter one to pass
/// publication.
pub struct Generation {
    publication_id: u64,
    lexical_revision: u64,
    map_generation: u64,
    profile: &'static str,
    kernel_limits: Limits,
    surface_count: usize,
    inventory_digest: [u8; 32],
    bundle_digest: [u8; 32],
    recognition_fingerprint: u128,
    automaton_reused: bool,
    automaton: Arc<Automaton>,
    inventory: Arc<Inventory>,
}

impl Generation {
    /// Zero until the generation is published; then the publication identifier.
    pub fn publication_id(&self) -> u64 {
        self.publication_id
    }

    /// The lexical revision of the snapshot this generation was built from.
    pub fn lexical_revision(&self) -> u64 {
        self.lexical_revision
    }

    /// The Chrysalis map generation of that snapshot.
    pub fn map_generation(&self) -> u64 {
        self.map_generation
    }

    /// The normalization and admission profile the inventory was admitted under.
    pub fn profile(&self) -> &'static str {
        self.profile
    }

    /// The kernel limits the automaton was built under.
    pub fn kernel_limits(&self) -> Limits {
        self.kernel_limits
    }

    /// Number of surfaces; equal to the inventory length.
    pub fn surface_count(&self) -> usize {
        self.surface_count
    }

    /// The inventory digest (automaton identity).
    pub fn inventory_digest(&self) -> [u8; 32] {
        self.inventory_digest
    }

    /// The bundle digest (everything a scan reads).
    pub fn bundle_digest(&self) -> [u8; 32] {
        self.bundle_digest
    }

    /// The recognition fingerprint of the snapshot this generation was built from.
    pub fn recognition_fingerprint(&self) -> u128 {
        self.recognition_fingerprint
    }

    /// True when this generation reuses the automaton of its predecessor.
    pub fn automaton_reused(&self) -> bool {
        self.automaton_reused
    }

    /// The kernel automaton.
    pub fn automaton(&self) -> &Arc<Automaton> {
        &self.automaton
    }

    /// The Alex inventory the automaton was compiled from.
    pub fn inventory(&self) -> &Arc<Inventory> {
        &self.inventory
    }

    /// Builds a generation from a snapshot.
    pub fn build(snapshot: &Snapshot, limits: BuildLimits) -> Result<Generation, BuildFailure> {
        assemble(snapshot, limits, None)
    }

    /// Builds a generation, reusing the predecessor's automaton when the inventory digest is equal.
    pub fn build_reusing(
        snapshot: &Snapshot,
        limits: BuildLimits,
        previous: &Generation,
    ) -> Result<Generation, BuildFailure> {
        assemble(snapshot, limits, Some(previous))
    }
}

fn assemble(
    snapshot: &Snapshot,
    limits: BuildLimits,
    previous: Option<&Generation>,
) -> Result<Generation, BuildFailure> {
    // Fast path. The recognition fingerprint is the writer's ledger of the effective contract. An
    // equal fingerprint, with the same profile and kernel limits, means the inventory, the
    // automaton and both digests are the predecessor's, so nothing is derived again.
    if let Some(prior) = previous {
        if prior.profile == PROFILE
            && prior.kernel_limits == limits.kernel
            && prior.recognition_fingerprint == snapshot.recognition_fingerprint()
            && prior.surface_count <= limits.max_surfaces
        {
            return Ok(Generation {
                publication_id: 0,
                lexical_revision: snapshot.revision(),
                map_generation: snapshot.map_generation(),
                profile: PROFILE,
                kernel_limits: limits.kernel,
                surface_count: prior.surface_count,
                inventory_digest: prior.inventory_digest,
                bundle_digest: prior.bundle_digest,
                recognition_fingerprint: prior.recognition_fingerprint,
                automaton_reused: true,
                automaton: Arc::clone(&prior.automaton),
                inventory: Arc::clone(&prior.inventory),
            });
        }
    }
    let records = snapshot.surface_records()?;
    if records.len() > limits.max_surfaces {
        return Err(BuildFailure::ResourceRefused {
            surfaces: records.len(),
            max: limits.max_surfaces,
        });
    }
    let inventory = Inventory::build(&records).map_err(BuildFailure::Inventory)?;
    let inventory_digest = inventory_digest(&inventory);
    let (automaton, automaton_reused) = match previous {
        Some(prior)
            if prior.inventory_digest == inventory_digest
                && prior.profile == PROFILE
                && prior.kernel_limits == limits.kernel =>
        {
            (Arc::clone(&prior.automaton), true)
        }
        _ => (
            Arc::new(compile_with(&inventory, limits.kernel).map_err(BuildFailure::Kernel)?),
            false,
        ),
    };
    let bundle_digest = bundle_digest(&inventory, &inventory_digest, PROFILE, limits.kernel);
    Ok(Generation {
        publication_id: 0,
        lexical_revision: snapshot.revision(),
        map_generation: snapshot.map_generation(),
        profile: PROFILE,
        kernel_limits: limits.kernel,
        surface_count: inventory.surfaces.len(),
        inventory_digest,
        bundle_digest,
        recognition_fingerprint: snapshot.recognition_fingerprint(),
        automaton_reused,
        automaton,
        inventory: Arc::new(inventory),
    })
}

/// Digest input staged in a fixed block and hashed incrementally, one block at a time. The byte stream
/// is exactly the one the one-shot hasher would consume, so digests are unchanged. Staging keeps the
/// hashing calls to one per block instead of one per field, and the digest never holds the whole
/// stream in memory.
struct Stream {
    hasher: blake3::Hasher,
    block: Vec<u8>,
}

const STREAM_BLOCK: usize = 1 << 16;

impl Stream {
    fn new() -> Self {
        Stream {
            hasher: blake3::Hasher::new(),
            block: Vec::with_capacity(STREAM_BLOCK + 64),
        }
    }

    fn update(&mut self, bytes: &[u8]) {
        self.block.extend_from_slice(bytes);
        if self.block.len() >= STREAM_BLOCK {
            self.hasher.update(&self.block);
            self.block.clear();
        }
    }

    fn finish(mut self) -> [u8; 32] {
        self.hasher.update(&self.block);
        *self.hasher.finalize().as_bytes()
    }
}

fn put_bytes(hasher: &mut Stream, bytes: &[u8]) {
    hasher.update(&(bytes.len() as u64).to_le_bytes());
    hasher.update(bytes);
}

fn put_scope(hasher: &mut Stream, scope: &ScopeKey) {
    for field in [
        &scope.world_id,
        &scope.narrative_id,
        &scope.folder_id,
        &scope.folder_path,
    ] {
        match field {
            None => {
                hasher.update(&[0]);
            }
            Some(value) => {
                hasher.update(&[1]);
                put_bytes(hasher, value.as_bytes());
            }
        }
    }
}

fn source_byte(source: SurfaceSource) -> u8 {
    match source {
        SurfaceSource::Canonical => 0,
        SurfaceSource::Alias => 1,
        SurfaceSource::AutoAlias => 2,
    }
}

fn put_limits(hasher: &mut Stream, limits: &Limits) {
    hasher.update(&(limits.max_pattern_bytes as u64).to_le_bytes());
    hasher.update(&(limits.max_patterns as u64).to_le_bytes());
    hasher.update(&(limits.max_total_pattern_bytes as u64).to_le_bytes());
    hasher.update(&(limits.max_states as u64).to_le_bytes());
}

/// Digest of the automaton identity: profile, then the ordered patterns and their identifiers.
pub fn inventory_digest(inventory: &Inventory) -> [u8; 32] {
    let mut hasher = Stream::new();
    put_bytes(&mut hasher, b"dragonfly-inventory-v1");
    put_bytes(&mut hasher, PROFILE.as_bytes());
    hasher.update(&(inventory.surfaces.len() as u64).to_le_bytes());
    for surface in &inventory.surfaces {
        put_bytes(&mut hasher, &surface.pattern);
        hasher.update(&surface.surface_id.to_le_bytes());
    }
    hasher.finish()
}

/// Digest of everything a scan reads: the inventory digest, the configuration, the surface
/// sources and buckets, and every bucket entry with its scope.
pub fn bundle_digest(
    inventory: &Inventory,
    inventory_digest: &[u8; 32],
    profile: &str,
    kernel: Limits,
) -> [u8; 32] {
    let mut hasher = Stream::new();
    put_bytes(&mut hasher, b"dragonfly-bundle-v1");
    hasher.update(inventory_digest);
    put_bytes(&mut hasher, profile.as_bytes());
    put_limits(&mut hasher, &kernel);
    for surface in &inventory.surfaces {
        hasher.update(&[source_byte(surface.source)]);
        hasher.update(&(surface.bucket as u64).to_le_bytes());
    }
    hasher.update(&(inventory.buckets.len() as u64).to_le_bytes());
    for bucket in &inventory.buckets {
        put_bytes(&mut hasher, bucket.phrase_key.as_bytes());
        hasher.update(&(bucket.entries.len() as u64).to_le_bytes());
        for entry in &bucket.entries {
            put_bytes(&mut hasher, entry.entity_id.as_bytes());
            put_scope(&mut hasher, &entry.scope);
        }
    }
    hasher.finish()
}

/// The outcome of one publication attempt.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum PublishDecision {
    Published {
        publication_id: u64,
    },
    /// The candidate's bundle equals the current generation's. Nothing was published.
    Redundant {
        current_publication_id: u64,
    },
    /// The candidate is older than the current generation.
    Stale {
        candidate_revision: u64,
        current_revision: u64,
    },
    /// The publication the candidate was built against is no longer current.
    ExpectationMismatch {
        expected: Option<u64>,
        current: Option<u64>,
    },
    /// The candidate failed validation. The current generation is unchanged.
    Invalid(String),
}

/// The relationship of the serving generation to the live store, as one question with one answer.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Currency {
    /// The serving generation was built at the live lexical revision.
    Current,
    /// The live dictionary has moved on, but the recognition inventory has not. The serving
    /// automaton answers every query exactly as one built now would (up to fingerprint collision).
    RecognitionCurrent,
    /// The recognition inventory differs from the live dictionary. The serving generation answers
    /// with the old recognition and must not be presented as current.
    RecognitionStale,
}

/// The serving generation's identity, measured against one coherent live snapshot. It separates two
/// facts that a revision number alone conflates: how far the lexical revision has moved, and whether
/// the recognition the serving automaton represents still equals the live recognition.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct GenerationStatus {
    pub publication_id: u64,
    /// Lexical revision the serving generation was built from.
    pub lexical_revision: u64,
    /// Lexical revision of the live snapshot the status was taken against.
    pub live_revision: u64,
    /// Recognition fingerprint of the serving generation.
    pub serving_fingerprint: u128,
    /// Recognition fingerprint of the live snapshot.
    pub live_fingerprint: u128,
}

impl GenerationStatus {
    /// Lexical revisions the serving generation lags behind the live dictionary. Zero does not imply
    /// recognition currency, and a non-zero lag does not imply recognition staleness; use
    /// [`GenerationStatus::currency`] for the recognition answer.
    pub fn lexical_behind_by(&self) -> u64 {
        self.live_revision.saturating_sub(self.lexical_revision)
    }

    /// True when the serving recognition equals the live recognition (up to fingerprint collision).
    pub fn recognition_current(&self) -> bool {
        self.serving_fingerprint == self.live_fingerprint
    }

    /// The combined answer.
    pub fn currency(&self) -> Currency {
        match (self.recognition_current(), self.lexical_behind_by() == 0) {
            (false, _) => Currency::RecognitionStale,
            (true, true) => Currency::Current,
            (true, false) => Currency::RecognitionCurrent,
        }
    }
}

/// Holds the current generation and publishes candidates by compare-and-publish.
pub struct Publisher {
    current: RwLock<Option<Arc<Generation>>>,
    next_publication: AtomicU64,
}

impl Default for Publisher {
    fn default() -> Self {
        Self::new()
    }
}

impl Publisher {
    pub fn new() -> Self {
        Self {
            current: RwLock::new(None),
            next_publication: AtomicU64::new(1),
        }
    }

    /// The current generation. A reader keeps the generation it received, whatever is published
    /// afterwards.
    pub fn current(&self) -> Option<Arc<Generation>> {
        self.current
            .read()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .clone()
    }

    /// The serving generation's identity measured against one coherent live snapshot. The revision and
    /// the fingerprint come from the same snapshot, so the answer cannot mix two store states.
    pub fn status(&self, live: &Snapshot) -> Option<GenerationStatus> {
        self.current().map(|generation| GenerationStatus {
            publication_id: generation.publication_id,
            lexical_revision: generation.lexical_revision,
            live_revision: live.revision(),
            serving_fingerprint: generation.recognition_fingerprint,
            live_fingerprint: live.recognition_fingerprint(),
        })
    }

    /// Publishes `candidate` if it verifies, if `expected` still names the current publication,
    /// if it is not older than the current generation, and if its bundle differs from the current
    /// one. `expected` is the publication identifier the candidate was built against, or `None`
    /// when nothing had been published then.
    pub fn publish(&self, mut candidate: Generation, expected: Option<u64>) -> PublishDecision {
        let serving = self.current();
        if let Err(reason) = validate(&candidate, serving.as_deref()) {
            return PublishDecision::Invalid(reason);
        }
        let mut slot = self
            .current
            .write()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        let current_id = slot.as_ref().map(|generation| generation.publication_id);
        if expected != current_id {
            return PublishDecision::ExpectationMismatch {
                expected,
                current: current_id,
            };
        }
        if let Some(current) = slot.as_ref() {
            if candidate.lexical_revision < current.lexical_revision {
                return PublishDecision::Stale {
                    candidate_revision: candidate.lexical_revision,
                    current_revision: current.lexical_revision,
                };
            }
            if candidate.bundle_digest == current.bundle_digest {
                return PublishDecision::Redundant {
                    current_publication_id: current.publication_id,
                };
            }
        }
        let publication_id = self.next_publication.fetch_add(1, Ordering::SeqCst);
        candidate.publication_id = publication_id;
        *slot = Some(Arc::new(candidate));
        PublishDecision::Published { publication_id }
    }
}

/// Validation before publication: counts, both digests, and the automaton against its inventory.
///
/// A candidate that shares the serving generation's automaton and inventory (the same `Arc`s),
/// with the same digests, profile and limits, has nothing new to verify. Those objects were verified
/// when the serving generation was published, and they are immutable. Only the count is checked.
fn validate(candidate: &Generation, serving: Option<&Generation>) -> Result<(), String> {
    if candidate.surface_count != candidate.inventory.surfaces.len() {
        return Err("surface count disagrees with the inventory".to_owned());
    }
    if let Some(serving) = serving {
        if Arc::ptr_eq(&candidate.inventory, &serving.inventory)
            && Arc::ptr_eq(&candidate.automaton, &serving.automaton)
            && candidate.inventory_digest == serving.inventory_digest
            && candidate.bundle_digest == serving.bundle_digest
            && candidate.profile == serving.profile
            && candidate.kernel_limits == serving.kernel_limits
        {
            return Ok(());
        }
    }
    if inventory_digest(&candidate.inventory) != candidate.inventory_digest {
        return Err("inventory digest does not verify".to_owned());
    }
    if bundle_digest(
        &candidate.inventory,
        &candidate.inventory_digest,
        candidate.profile,
        candidate.kernel_limits,
    ) != candidate.bundle_digest
    {
        return Err("bundle digest does not verify".to_owned());
    }
    let patterns: Vec<Pattern<'_>> = candidate
        .inventory
        .surfaces
        .iter()
        .enumerate()
        .map(|(index, surface)| Pattern {
            bytes: &surface.pattern,
            id: index as u32 + 1,
        })
        .collect();
    candidate
        .automaton
        .verify_structure(&patterns)
        .map_err(|reason| format!("automaton does not match its inventory: {reason}"))
}

/// Refusal of candidates that do not verify. These tests alter private fields, which only this module
/// can do: an external candidate cannot be made to carry a false claim.
#[cfg(test)]
mod stream_tests {
    use super::*;

    /// Staging the digest input in blocks must hash the same bytes as one shot. The input here spans
    /// several blocks and ends with a partial block, with fields of every size.
    #[test]
    fn staged_stream_equals_the_one_shot_hash() {
        let mut bytes = Vec::new();
        let mut stream = Stream::new();
        let mut seed = 0x9E37_79B9_7F4A_7C15u64;
        for step in 0..20_000usize {
            seed ^= seed << 13;
            seed ^= seed >> 7;
            seed ^= seed << 17;
            let len = (seed % 97) as usize + (step % 3);
            let field: Vec<u8> = (0..len)
                .map(|i| (seed.wrapping_add(i as u64) >> 3) as u8)
                .collect();
            stream.update(&field);
            bytes.extend_from_slice(&field);
        }
        assert!(
            bytes.len() > 3 * STREAM_BLOCK,
            "the input must span several blocks"
        );
        assert_eq!(stream.finish(), *blake3::hash(&bytes).as_bytes());
    }

    #[test]
    fn an_empty_stream_equals_the_empty_one_shot_hash() {
        assert_eq!(Stream::new().finish(), *blake3::hash(&[]).as_bytes());
    }
}

#[cfg(test)]
mod tamper_tests {
    use super::*;
    use crate::store::LexiconStore;
    use dragonfly_alex::{EntityKind, LexiconInput, ScopeKey};

    fn input(entity: &str, label: &str) -> LexiconInput {
        LexiconInput {
            entity_id: entity.to_owned(),
            label: label.to_owned(),
            aliases: Vec::new(),
            kind: Some(EntityKind::Character),
            scope: ScopeKey::default(),
        }
    }

    #[test]
    fn a_candidate_whose_inventory_was_tampered_with_is_invalid_and_the_current_is_kept() {
        let store = LexiconStore::new().unwrap();
        store.upsert(input("e1", "Ann Smith")).unwrap();
        let publisher = Publisher::new();
        let good = Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
        assert!(matches!(
            publisher.publish(good, None),
            PublishDecision::Published { publication_id: 1 }
        ));
        let before = publisher.current().unwrap();

        store.upsert(input("e2", "Ember Gate")).unwrap();
        let mut tampered =
            Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
        let mut inventory = (*tampered.inventory).clone();
        inventory.buckets[0].entries.clear();
        tampered.inventory = Arc::new(inventory);

        match publisher.publish(tampered, Some(1)) {
            PublishDecision::Invalid(reason) => assert!(reason.contains("does not verify")),
            other => panic!("expected Invalid, got {other:?}"),
        }
        assert!(Arc::ptr_eq(&before, &publisher.current().unwrap()));
    }

    #[test]
    fn a_shared_candidate_with_an_altered_digest_is_still_refused() {
        let store = LexiconStore::new().unwrap();
        store.upsert(input("e1", "Ann Smith")).unwrap();
        let publisher = Publisher::new();
        let first = Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
        assert!(matches!(
            publisher.publish(first, None),
            PublishDecision::Published { publication_id: 1 }
        ));
        let serving = publisher.current().unwrap();
        // A metadata-only change: the candidate shares the serving automaton and inventory, so the
        // shared-object path applies, and only the altered digest can refuse it.
        store.upsert(input("e1", "ANN SMITH")).unwrap();
        let mut tampered =
            Generation::build_reusing(&store.snapshot().unwrap(), BuildLimits::CONSUMER, &serving)
                .unwrap();
        assert!(Arc::ptr_eq(&tampered.inventory, &serving.inventory));
        tampered.bundle_digest[0] ^= 1;
        match publisher.publish(tampered, Some(1)) {
            PublishDecision::Invalid(reason) => assert!(reason.contains("bundle digest")),
            other => panic!("an altered digest must be refused, got {other:?}"),
        }
        assert_eq!(publisher.current().unwrap().publication_id, 1);
    }

    #[test]
    fn a_predecessor_with_another_profile_refuses_reuse() {
        let store = LexiconStore::new().unwrap();
        store.upsert(input("e1", "Ann Smith")).unwrap();
        let snapshot = store.snapshot().unwrap();
        let current = Generation::build(&snapshot, BuildLimits::CONSUMER).unwrap();
        let mut foreign = Generation::build(&snapshot, BuildLimits::CONSUMER).unwrap();
        foreign.profile = "alex-surface-v0";
        let by_profile =
            Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, &foreign).unwrap();
        assert!(!by_profile.automaton_reused);
        assert_eq!(by_profile.inventory_digest, current.inventory_digest);
    }

    #[test]
    fn a_candidate_whose_automaton_belongs_to_another_inventory_is_invalid() {
        let store = LexiconStore::new().unwrap();
        store.upsert(input("e1", "Ann Smith")).unwrap();
        let publisher = Publisher::new();
        let current = Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
        assert!(matches!(
            publisher.publish(current, None),
            PublishDecision::Published { publication_id: 1 }
        ));

        store.upsert(input("e2", "Ember Gate")).unwrap();
        let mut candidate =
            Generation::build(&store.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
        // Swap in the automaton of a smaller inventory. The digests still verify, because they cover
        // the inventory and not the automaton, so only the structural check can refuse it.
        let fresh = LexiconStore::new().unwrap();
        fresh.upsert(input("e9", "Ann Smith")).unwrap();
        let smaller = Generation::build(&fresh.snapshot().unwrap(), BuildLimits::CONSUMER).unwrap();
        candidate.automaton = Arc::clone(&smaller.automaton);

        match publisher.publish(candidate, Some(1)) {
            PublishDecision::Invalid(reason) => assert!(reason.contains("automaton")),
            other => panic!("expected Invalid, got {other:?}"),
        }
        assert_eq!(publisher.current().unwrap().publication_id, 1);
    }
}
