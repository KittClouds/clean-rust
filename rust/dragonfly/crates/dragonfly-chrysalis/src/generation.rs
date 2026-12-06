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
pub struct Generation {
    /// Zero until the generation is published; then the publication identifier.
    pub publication_id: u64,
    /// Logical snapshot identity.
    pub lexical_revision: u64,
    pub map_generation: u64,
    /// Normalization and admission profile the inventory was admitted under.
    pub profile: &'static str,
    /// Kernel limits the automaton was built under.
    pub kernel_limits: Limits,
    pub surface_count: usize,
    pub inventory_digest: [u8; 32],
    pub bundle_digest: [u8; 32],
    /// The recognition fingerprint of the snapshot this generation was built from.
    pub recognition_fingerprint: u128,
    /// True when this generation reuses the automaton of its predecessor.
    pub automaton_reused: bool,
    pub automaton: Arc<Automaton>,
    pub inventory: Arc<Inventory>,
}

impl Generation {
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

/// Digest input collected in memory and hashed once. It is the same byte stream the incremental
/// hasher would consume, so digests are unchanged, but it avoids a hashing call per field.
struct Stream(Vec<u8>);

impl Stream {
    fn new() -> Self {
        Stream(Vec::with_capacity(1 << 16))
    }

    fn update(&mut self, bytes: &[u8]) {
        self.0.extend_from_slice(bytes);
    }

    fn finish(self) -> [u8; 32] {
        *blake3::hash(&self.0).as_bytes()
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

/// Which generation is serving, and how far it lags the live dictionary. A stale generation is
/// reported as stale, never as current.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct GenerationStatus {
    pub publication_id: u64,
    pub lexical_revision: u64,
    pub live_revision: u64,
}

impl GenerationStatus {
    /// Lexical revisions the serving generation lags behind the live dictionary.
    pub fn behind_by(&self) -> u64 {
        self.live_revision.saturating_sub(self.lexical_revision)
    }

    /// True only when the serving generation reflects the live dictionary exactly.
    pub fn is_current(&self) -> bool {
        self.behind_by() == 0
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

    /// The serving generation's identity and freshness against the live store revision.
    pub fn status(&self, live_revision: u64) -> Option<GenerationStatus> {
        self.current().map(|generation| GenerationStatus {
            publication_id: generation.publication_id,
            lexical_revision: generation.lexical_revision,
            live_revision,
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
