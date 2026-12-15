//! Lexical generations (PH-01 item 4): the Pharos-level identity of a published inventory.
//!
//! A Pharos generation wraps one Chrysalis generation (the compiled recognition bundle) and adds
//! what the bundle does not carry: the lexical profile, the pinned state of every authority the
//! inventory was built from, and the derived anchor view. Its digest is content-based, never
//! wall-clock, so equal inputs give equal generations (contract Alex H-4).

use crate::authority::Claim;
use crate::identity::IdentityRef;
use crate::profile::put;
use dragonfly_alex::{is_stop_word, Inventory, ScopeKey, SurfaceSource, TOK_SEP};

/// One admitted reference from a surface to an identity, with its scope and lexical role.
/// Derived from the mirror at build time; carried by the generation so that acquisition over an
/// older generation needs no mirror.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct SurfaceRef {
    /// Encoded `IdentityRef` (the store's entity id).
    pub entity_id: String,
    pub scope: ScopeKey,
    pub source: SurfaceSource,
}
use dragonfly_chrysalis::Generation as ChrysalisGeneration;
use std::collections::BTreeMap;
use std::sync::Arc;

/// The pinned state of one authority at the moment a generation was built.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AuthorityPin {
    pub authority: String,
    pub namespace: String,
    pub revision: u64,
    /// Digest of the authority's complete state: identities, lifecycles, assertions, governance.
    pub content_digest: [u8; 32],
}

/// A published Pharos generation.
pub struct LexicalGeneration {
    pub(crate) publication: u64,
    pub(crate) profile_digest: [u8; 32],
    pub(crate) pins: Vec<AuthorityPin>,
    pub(crate) chrysalis: Arc<ChrysalisGeneration>,
    pub(crate) anchors: BTreeMap<String, Vec<u64>>,
    pub(crate) refs: BTreeMap<u64, Vec<SurfaceRef>>,
    pub(crate) digest: [u8; 32],
}

impl LexicalGeneration {
    /// Pharos publication number, starting at 1. Equal content does not advance it.
    pub fn publication(&self) -> u64 {
        self.publication
    }

    /// The content digest that identifies this generation.
    pub fn digest(&self) -> [u8; 32] {
        self.digest
    }

    pub fn profile_digest(&self) -> [u8; 32] {
        self.profile_digest
    }

    pub fn pins(&self) -> &[AuthorityPin] {
        &self.pins
    }

    /// The underlying Chrysalis generation: automaton, inventory and its own digests.
    pub fn chrysalis(&self) -> &Arc<ChrysalisGeneration> {
        &self.chrysalis
    }

    /// Anchor view: anchor token to the surface identifiers whose phrase keys carry it.
    pub fn anchors(&self) -> &BTreeMap<String, Vec<u64>> {
        &self.anchors
    }

    /// The admitted references of a surface, in a fixed order. Empty for an unknown surface.
    pub fn refs_of(&self, surface_id: u64) -> &[SurfaceRef] {
        self.refs.get(&surface_id).map_or(&[], Vec::as_slice)
    }

    pub fn surface_count(&self) -> usize {
        self.chrysalis.surface_count()
    }

    /// Phrase view: the phrase-key buckets of the compiled inventory, in pattern order.
    pub fn inventory(&self) -> &Inventory {
        self.chrysalis.inventory()
    }
}

/// Derives the anchor view from a compiled inventory. Anchors are selective: a phrase token
/// becomes an anchor only if it is at least `min_bytes` long and is not a stop word.
pub fn derive_anchors(inventory: &Inventory, min_bytes: usize) -> BTreeMap<String, Vec<u64>> {
    let mut anchors: BTreeMap<String, Vec<u64>> = BTreeMap::new();
    for surface in &inventory.surfaces {
        let bucket = &inventory.buckets[surface.bucket as usize];
        for token in bucket.phrase_key.split(TOK_SEP) {
            if token.len() >= min_bytes && !is_stop_word(token) {
                anchors
                    .entry(token.to_owned())
                    .or_default()
                    .push(surface.surface_id);
            }
        }
    }
    for ids in anchors.values_mut() {
        ids.sort_unstable();
        ids.dedup();
    }
    anchors
}

/// The Pharos content digest. Every input is length-prefixed in a fixed order.
pub(crate) fn compute_digest(
    profile_digest: &[u8; 32],
    chrysalis: &ChrysalisGeneration,
    pins: &[AuthorityPin],
    anchors: &BTreeMap<String, Vec<u64>>,
    refs: &BTreeMap<u64, Vec<SurfaceRef>>,
) -> [u8; 32] {
    let mut hasher = blake3::Hasher::new();
    hasher.update(b"pharos.lexical-generation/v1\0");
    hasher.update(profile_digest);
    hasher.update(&chrysalis.bundle_digest());
    hasher.update(&chrysalis.inventory_digest());
    hasher.update(&(chrysalis.surface_count() as u64).to_le_bytes());
    hasher.update(&(pins.len() as u64).to_le_bytes());
    for pin in pins {
        put(&mut hasher, pin.authority.as_bytes());
        put(&mut hasher, pin.namespace.as_bytes());
        hasher.update(&pin.revision.to_le_bytes());
        hasher.update(&pin.content_digest);
    }
    hasher.update(&(anchors.len() as u64).to_le_bytes());
    for (token, ids) in anchors {
        put(&mut hasher, token.as_bytes());
        hasher.update(&(ids.len() as u64).to_le_bytes());
        for id in ids {
            hasher.update(&id.to_le_bytes());
        }
    }
    hasher.update(&(refs.len() as u64).to_le_bytes());
    for (surface_id, list) in refs {
        hasher.update(&surface_id.to_le_bytes());
        hasher.update(&(list.len() as u64).to_le_bytes());
        for r in list {
            put(&mut hasher, r.entity_id.as_bytes());
            put(&mut hasher, format!("{:?}", r.scope).as_bytes());
            put(&mut hasher, format!("{:?}", r.source).as_bytes());
        }
    }
    *hasher.finalize().as_bytes()
}

/// Canonical encoding of an assertion claim, for content digests.
pub(crate) fn claim_bytes(claim: &Claim, out: &mut blake3::Hasher) {
    match claim {
        Claim::Fold { into } => {
            out.update(&[1]);
            identity_bytes(into, out);
        }
    }
}

pub(crate) fn identity_bytes(identity: &IdentityRef, out: &mut blake3::Hasher) {
    put(out, identity.authority.as_bytes());
    put(out, identity.namespace.as_bytes());
    out.update(&identity.local_id.to_le_bytes());
}
