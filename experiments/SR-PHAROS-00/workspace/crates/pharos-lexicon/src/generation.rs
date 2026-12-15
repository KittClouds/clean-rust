//! Lexical generations (PH-01 item 4, PH-02, PH-03D): unified immutable generation for all
//! three recognition eyes, supporting both legacy Chrysalis (`v1`/`v2`) and Pharos-owned
//! generalized admission (`v3`).

use crate::authority::Claim;
use crate::eyes::{ApproximateIndex, ApproximatePopulation, StructuralProgramSet};
use crate::generalized::{GeneralizedBundle, PhraseExcludedSurface};
use crate::identity::IdentityRef;
use crate::profile::{BoundaryPolicy, LexicalProfile, NormalizationPolicy};
use dragonfly_aho::Automaton;
use dragonfly_alex::{is_stop_word, Inventory, ScopeKey, SurfaceSource, TOK_SEP};
use dragonfly_chrysalis::Generation as ChrysalisGeneration;
use std::collections::{BTreeMap, HashMap};
use std::hash::{BuildHasherDefault, Hasher};
use std::sync::{Arc, OnceLock};

/// Fast non-cryptographic FNV-1a hasher for internal non-adversarial lookup tables
/// (inherited from `dragonfly-aho`'s internal verification maps).
pub(crate) struct FnvHasher(u64);

impl Default for FnvHasher {
    #[inline]
    fn default() -> Self {
        Self(0xcbf2_9ce4_8422_2325)
    }
}

impl Hasher for FnvHasher {
    #[inline]
    fn finish(&self) -> u64 {
        self.0
    }

    #[inline]
    fn write(&mut self, bytes: &[u8]) {
        for &byte in bytes {
            self.0 ^= u64::from(byte);
            self.0 = self.0.wrapping_mul(0x0000_0100_0000_01b3);
        }
    }

    #[inline]
    fn write_u64(&mut self, i: u64) {
        self.0 ^= i;
        self.0 = self.0.wrapping_mul(0x0000_0100_0000_01b3);
    }
}

pub(crate) type FnvMap<K, V> = HashMap<K, V, BuildHasherDefault<FnvHasher>>;

/// One admitted reference from a surface to an identity, with its scope and lexical role.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct SurfaceRef {
    pub entity_id: String,
    pub scope: ScopeKey,
    pub source: SurfaceSource,
}

/// Dense lookup from `surface_id` to inventory slot (`0..surfaces.len()`).
#[derive(Clone, Debug)]
pub(crate) enum SurfaceIdLookup {
    Dense(Vec<u32>),
    Sparse(Vec<(u64, u32)>),
}

impl SurfaceIdLookup {
    pub(crate) fn from_inventory(inventory: &Inventory) -> Self {
        let n = inventory.surfaces.len();
        if n == 0 {
            return Self::Dense(Vec::new());
        }
        let max_id = inventory
            .surfaces
            .iter()
            .map(|s| s.surface_id)
            .max()
            .unwrap_or(0);
        if max_id <= (n as u64).saturating_mul(2).saturating_add(64) {
            let mut table = vec![u32::MAX; (max_id as usize) + 1];
            for (slot, s) in inventory.surfaces.iter().enumerate() {
                table[s.surface_id as usize] = slot as u32;
            }
            Self::Dense(table)
        } else {
            let mut pairs: Vec<(u64, u32)> = inventory
                .surfaces
                .iter()
                .enumerate()
                .map(|(slot, s)| (s.surface_id, slot as u32))
                .collect();
            pairs.sort_unstable_by_key(|&(id, _)| id);
            Self::Sparse(pairs)
        }
    }

    #[inline]
    pub(crate) fn get(&self, surface_id: u64) -> Option<usize> {
        match self {
            Self::Dense(table) => {
                let idx = usize::try_from(surface_id).ok()?;
                let slot = *table.get(idx)?;
                if slot == u32::MAX {
                    None
                } else {
                    Some(slot as usize)
                }
            }
            Self::Sparse(pairs) => pairs
                .binary_search_by_key(&surface_id, |&(id, _)| id)
                .ok()
                .map(|i| pairs[i].1 as usize),
        }
    }
}

/// Unified flat CSR index of all surface references in a generation.
#[derive(Clone, Debug)]
pub(crate) struct SurfaceRefIndex {
    pub(crate) offsets: Vec<u32>,
    pub(crate) surface_refs: Vec<SurfaceRef>,
    pub(crate) decoded_identities: Vec<IdentityRef>,
    pub(crate) default_scope_flags: Vec<u8>,
    pub(crate) id_lookup: SurfaceIdLookup,
    pub(crate) refs_digest: [u8; 32],
}

impl SurfaceRefIndex {
    #[inline]
    pub(crate) fn refs_by_surface_id(&self, surface_id: u64) -> &[SurfaceRef] {
        match self.id_lookup.get(surface_id) {
            Some(slot) => {
                let start = self.offsets[slot] as usize;
                let end = self.offsets[slot + 1] as usize;
                &self.surface_refs[start..end]
            }
            None => &[],
        }
    }

    #[inline]
    pub(crate) fn slot_range(&self, slot: usize) -> (usize, usize) {
        (self.offsets[slot] as usize, self.offsets[slot + 1] as usize)
    }

    pub(crate) fn to_btree_map(&self, inventory: &Inventory) -> BTreeMap<u64, Vec<SurfaceRef>> {
        let mut out = BTreeMap::new();
        for (slot, surface) in inventory.surfaces.iter().enumerate() {
            let (start, end) = self.slot_range(slot);
            if start < end {
                out.insert(surface.surface_id, self.surface_refs[start..end].to_vec());
            }
        }
        out
    }
}

/// The pinned state of one authority at the moment a generation was built.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AuthorityPin {
    pub authority: String,
    pub namespace: String,
    pub revision: u64,
    /// Compositional O(1) digest of the authority's state.
    pub content_digest: [u8; 32],
}

/// Underlying exact-recognition bundle backend (`v1`/`v2` Chrysalis vs `v3` Generalized).
pub(crate) enum GenerationBackend {
    LegacyChrysalis(Arc<ChrysalisGeneration>),
    Generalized(Arc<GeneralizedBundle>),
}

/// A published Pharos generation uniting all three recognition mechanisms and shared policies.
pub struct LexicalGeneration {
    pub(crate) publication: u64,
    pub(crate) store_incarnation: u64,
    pub(crate) profile: LexicalProfile,
    pub(crate) profile_digest: [u8; 32],
    pub(crate) pins: Vec<AuthorityPin>,
    pub(crate) backend: GenerationBackend,
    pub(crate) anchor_min_bytes: usize,
    pub(crate) anchors: Arc<OnceLock<BTreeMap<String, Vec<u64>>>>,
    pub(crate) ref_index: Arc<SurfaceRefIndex>,
    pub(crate) structural: Option<Arc<StructuralProgramSet>>,
    pub(crate) approximate: Arc<OnceLock<Result<Arc<ApproximateIndex>, String>>>,
    pub(crate) canonical_seal: Arc<OnceLock<[u8; 32]>>,
    pub(crate) mirror_epoch: u64,
    pub(crate) entries_epoch: u64,
    pub(crate) digest: [u8; 32],
}

impl LexicalGeneration {
    /// Pharos publication number, starting at 1. Equal content does not advance it.
    pub fn publication(&self) -> u64 {
        self.publication
    }

    /// Monotonic store incarnation number (advances when `resynchronise` replaces the store).
    pub fn store_incarnation(&self) -> u64 {
        self.store_incarnation
    }

    /// Compositional incremental content fingerprint (`v2` domain). Never silently substituted for
    /// a durable ordered cryptographic seal (`Self::canonical_seal`).
    pub fn digest(&self) -> [u8; 32] {
        self.digest
    }

    /// Durable ordered cryptographic seal (`pharos.lexical-generation-canonical-seal/v3\0`),
    /// materialized lazily at publication/export/verification boundaries rather than per query.
    pub fn canonical_seal(&self) -> [u8; 32] {
        *self
            .canonical_seal
            .get_or_init(|| self.compute_canonical_seal())
    }

    fn compute_canonical_seal(&self) -> [u8; 32] {
        let mut h = blake3::Hasher::new();
        h.update(b"pharos.lexical-generation-canonical-seal/v3\0");
        h.update(&self.profile_digest);
        h.update(&self.bundle_digest());
        h.update(&self.inventory_digest());
        h.update(&(self.surface_count() as u64).to_le_bytes());
        h.update(&(self.pins.len() as u64).to_le_bytes());
        for pin in &self.pins {
            h.update(&(pin.authority.len() as u64).to_le_bytes());
            h.update(pin.authority.as_bytes());
            h.update(&(pin.namespace.len() as u64).to_le_bytes());
            h.update(pin.namespace.as_bytes());
            h.update(&pin.revision.to_le_bytes());
            h.update(&pin.content_digest);
        }
        let inv = self.inventory();
        h.update(&(inv.surfaces.len() as u64).to_le_bytes());
        for (slot, s) in inv.surfaces.iter().enumerate() {
            h.update(&s.surface_id.to_le_bytes());
            h.update(&(s.pattern.len() as u64).to_le_bytes());
            h.update(&s.pattern);
            h.update(&[source_tag(s.source)]);
            let (rs, re) = self.ref_index.slot_range(slot);
            h.update(&((re - rs) as u64).to_le_bytes());
            for sr in &self.ref_index.surface_refs[rs..re] {
                h.update(&(sr.entity_id.len() as u64).to_le_bytes());
                h.update(sr.entity_id.as_bytes());
                h.update(&[source_tag(sr.source)]);
            }
        }
        if let Some(st) = &self.structural {
            h.update(&[1]);
            h.update(&st.digest());
        } else {
            h.update(&[0]);
        }
        *h.finalize().as_bytes()
    }

    pub fn profile(&self) -> &LexicalProfile {
        &self.profile
    }

    pub fn profile_digest(&self) -> [u8; 32] {
        self.profile_digest
    }

    pub fn boundary_policy(&self) -> BoundaryPolicy {
        self.profile.boundary
    }

    pub fn normalization_policy(&self) -> NormalizationPolicy {
        self.profile.normalization_policy
    }

    pub fn pins(&self) -> &[AuthorityPin] {
        &self.pins
    }

    /// Legacy Chrysalis generation accessor for `v1`/`v2` generations.
    /// Panics if called on a `v3` generalized generation; use [`Self::try_chrysalis`] or the
    /// unified [`Self::automaton`]/[`Self::inventory`] accessors for cross-profile code.
    pub fn chrysalis(&self) -> &Arc<ChrysalisGeneration> {
        match &self.backend {
            GenerationBackend::LegacyChrysalis(g) => g,
            GenerationBackend::Generalized(_) => {
                panic!("chrysalis() called on a v3 Generalized generation; use try_chrysalis() or automaton()/inventory()")
            }
        }
    }

    pub fn try_chrysalis(&self) -> Option<&Arc<ChrysalisGeneration>> {
        match &self.backend {
            GenerationBackend::LegacyChrysalis(g) => Some(g),
            GenerationBackend::Generalized(_) => None,
        }
    }

    pub fn try_generalized(&self) -> Option<&Arc<GeneralizedBundle>> {
        match &self.backend {
            GenerationBackend::LegacyChrysalis(_) => None,
            GenerationBackend::Generalized(g) => Some(g),
        }
    }

    pub fn automaton(&self) -> &Arc<Automaton> {
        match &self.backend {
            GenerationBackend::LegacyChrysalis(g) => g.automaton(),
            GenerationBackend::Generalized(g) => g.automaton(),
        }
    }

    pub fn automaton_reused(&self) -> bool {
        match &self.backend {
            GenerationBackend::LegacyChrysalis(g) => g.automaton_reused(),
            GenerationBackend::Generalized(g) => g.automaton_reused(),
        }
    }

    pub fn bundle_digest(&self) -> [u8; 32] {
        match &self.backend {
            GenerationBackend::LegacyChrysalis(g) => g.bundle_digest(),
            GenerationBackend::Generalized(g) => g.bundle_digest(),
        }
    }

    pub fn inventory_digest(&self) -> [u8; 32] {
        match &self.backend {
            GenerationBackend::LegacyChrysalis(g) => g.inventory_digest(),
            GenerationBackend::Generalized(g) => g.inventory_digest(),
        }
    }

    pub fn phrase_excluded(&self) -> &[PhraseExcludedSurface] {
        match &self.backend {
            GenerationBackend::LegacyChrysalis(_) => &[],
            GenerationBackend::Generalized(g) => g.phrase_excluded(),
        }
    }

    /// Anchor view: anchor token to the surface identifiers whose phrase keys carry it.
    /// Materialized lazily on first request.
    pub fn anchors(&self) -> &BTreeMap<String, Vec<u64>> {
        self.anchors
            .get_or_init(|| derive_anchors(self.inventory(), self.anchor_min_bytes))
    }

    /// The admitted references of a surface, in a fixed order. Empty for an unknown surface.
    #[inline]
    pub fn refs_of(&self, surface_id: u64) -> &[SurfaceRef] {
        self.ref_index.refs_by_surface_id(surface_id)
    }

    #[inline]
    pub(crate) fn ref_index(&self) -> &SurfaceRefIndex {
        &self.ref_index
    }

    pub fn surface_count(&self) -> usize {
        match &self.backend {
            GenerationBackend::LegacyChrysalis(g) => g.surface_count(),
            GenerationBackend::Generalized(g) => g.surface_count,
        }
    }

    /// Phrase/surface inventory across both legacy and generalized profiles.
    pub fn inventory(&self) -> &Inventory {
        match &self.backend {
            GenerationBackend::LegacyChrysalis(g) => g.inventory(),
            GenerationBackend::Generalized(g) => g.inventory(),
        }
    }

    pub fn structural_programs(&self) -> Option<&Arc<StructuralProgramSet>> {
        self.structural.as_ref()
    }

    pub fn approximate_initialized(&self) -> bool {
        self.approximate.get().is_some()
    }

    /// Lazily materializes the Chrysalis-FST approximate index on first demand.
    pub fn get_or_init_approximate(
        &self,
        population: ApproximatePopulation,
    ) -> Result<&Arc<ApproximateIndex>, String> {
        let res = self.approximate.get_or_init(|| {
            ApproximateIndex::build_from_generation(self, population).map(Arc::new)
        });
        match res {
            Ok(idx) => Ok(idx),
            Err(e) => Err(e.clone()),
        }
    }
}

/// Derives the anchor view from a compiled inventory.
pub fn derive_anchors(inventory: &Inventory, min_bytes: usize) -> BTreeMap<String, Vec<u64>> {
    let mut borrowed: FnvMap<&str, Vec<u64>> =
        HashMap::with_capacity_and_hasher(inventory.surfaces.len(), Default::default());
    for surface in &inventory.surfaces {
        let bucket = &inventory.buckets[surface.bucket as usize];
        for token in bucket.phrase_key.split(TOK_SEP) {
            if token.len() >= min_bytes && !is_stop_word(token) {
                borrowed.entry(token).or_default().push(surface.surface_id);
            }
        }
    }
    let mut anchors: BTreeMap<String, Vec<u64>> = BTreeMap::new();
    for (token, mut ids) in borrowed {
        ids.sort_unstable();
        ids.dedup();
        anchors.insert(token.to_owned(), ids);
    }
    anchors
}

#[inline]
pub(crate) fn put_vec(buf: &mut Vec<u8>, bytes: &[u8]) {
    buf.extend_from_slice(&(bytes.len() as u64).to_le_bytes());
    buf.extend_from_slice(bytes);
}

#[inline]
pub(crate) fn put_scope_bin(buf: &mut Vec<u8>, scope: &ScopeKey) {
    for field in [
        &scope.world_id,
        &scope.narrative_id,
        &scope.folder_id,
        &scope.folder_path,
    ] {
        match field {
            None => buf.push(0),
            Some(s) => {
                buf.push(1);
                put_vec(buf, s.as_bytes());
            }
        }
    }
}

#[inline]
pub(crate) fn source_tag(source: SurfaceSource) -> u8 {
    match source {
        SurfaceSource::Canonical => 0,
        SurfaceSource::Alias => 1,
        SurfaceSource::AutoAlias => 2,
    }
}

#[inline]
pub(crate) fn hash_to_u64x4(hash: blake3::Hash) -> [u64; 4] {
    let b = hash.as_bytes();
    [
        u64::from_le_bytes(b[0..8].try_into().expect("8 bytes")),
        u64::from_le_bytes(b[8..16].try_into().expect("8 bytes")),
        u64::from_le_bytes(b[16..24].try_into().expect("8 bytes")),
        u64::from_le_bytes(b[24..32].try_into().expect("8 bytes")),
    ]
}

#[inline]
pub(crate) fn xor_u64x4(acc: &mut [u64; 4], delta: [u64; 4]) {
    acc[0] ^= delta[0];
    acc[1] ^= delta[1];
    acc[2] ^= delta[2];
    acc[3] ^= delta[3];
}

#[inline]
pub(crate) fn put_u64x4(buf: &mut Vec<u8>, v: [u64; 4]) {
    for word in v {
        buf.extend_from_slice(&word.to_le_bytes());
    }
}

#[inline]
pub(crate) fn hash_surface_refs_slot(
    surface_id: u64,
    refs: &[SurfaceRef],
    scratch: &mut Vec<u8>,
) -> [u64; 4] {
    scratch.clear();
    scratch.extend_from_slice(b"pharos.surface-ref-slot/v2\0");
    scratch.extend_from_slice(&surface_id.to_le_bytes());
    scratch.extend_from_slice(&(refs.len() as u64).to_le_bytes());
    for r in refs {
        put_vec(scratch, r.entity_id.as_bytes());
        put_scope_bin(scratch, &r.scope);
        scratch.push(source_tag(r.source));
    }
    hash_to_u64x4(blake3::hash(scratch))
}

pub(crate) fn finalize_refs_digest(non_empty_slots: usize, xor_acc: [u64; 4]) -> [u8; 32] {
    let mut buf = Vec::with_capacity(64);
    buf.extend_from_slice(b"pharos.surface-refs/v2\0");
    buf.extend_from_slice(&(non_empty_slots as u64).to_le_bytes());
    put_u64x4(&mut buf, xor_acc);
    *blake3::hash(&buf).as_bytes()
}

pub(crate) fn compute_refs_digest_btree(refs: &BTreeMap<u64, Vec<SurfaceRef>>) -> [u8; 32] {
    let mut xor_acc = [0u64; 4];
    let mut scratch = Vec::with_capacity(128);
    let mut non_empty = 0usize;
    for (&surface_id, list) in refs {
        if !list.is_empty() {
            xor_u64x4(
                &mut xor_acc,
                hash_surface_refs_slot(surface_id, list, &mut scratch),
            );
            non_empty += 1;
        }
    }
    finalize_refs_digest(non_empty, xor_acc)
}

/// Compositional O(1) Pharos generation content fingerprint (`pharos.lexical-generation/v2\0`).
pub(crate) fn compute_digest_v2_from_parts(
    profile_digest: &[u8; 32],
    bundle_digest: &[u8; 32],
    inventory_digest: &[u8; 32],
    surface_count: usize,
    pins: &[AuthorityPin],
    refs_digest: &[u8; 32],
    structural_digest: Option<[u8; 32]>,
) -> [u8; 32] {
    let mut buf = Vec::with_capacity(288 + pins.len() * 96);
    buf.extend_from_slice(b"pharos.lexical-generation/v2\0");
    buf.extend_from_slice(profile_digest);
    buf.extend_from_slice(bundle_digest);
    buf.extend_from_slice(inventory_digest);
    buf.extend_from_slice(&(surface_count as u64).to_le_bytes());
    buf.extend_from_slice(&(pins.len() as u64).to_le_bytes());
    for pin in pins {
        put_vec(&mut buf, pin.authority.as_bytes());
        put_vec(&mut buf, pin.namespace.as_bytes());
        buf.extend_from_slice(&pin.revision.to_le_bytes());
        buf.extend_from_slice(&pin.content_digest);
    }
    buf.extend_from_slice(refs_digest);
    if let Some(sd) = structural_digest {
        buf.extend_from_slice(b"pharos.structural-ext/v3\0");
        buf.extend_from_slice(&sd);
    }
    *blake3::hash(&buf).as_bytes()
}

pub(crate) fn claim_bytes_vec(claim: &Claim, out: &mut Vec<u8>) {
    match claim {
        Claim::Fold { into } => {
            out.push(1);
            identity_bytes_vec(into, out);
        }
    }
}

pub(crate) fn identity_bytes_vec(identity: &IdentityRef, out: &mut Vec<u8>) {
    put_vec(out, identity.authority.as_bytes());
    put_vec(out, identity.namespace.as_bytes());
    out.extend_from_slice(&identity.local_id.to_le_bytes());
}
