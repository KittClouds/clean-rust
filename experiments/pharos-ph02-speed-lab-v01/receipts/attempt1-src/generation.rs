//! Lexical generations (PH-01 item 4): the Pharos-level identity of a published inventory.
//!
//! A Pharos generation wraps one Chrysalis generation (the compiled recognition bundle) and adds
//! what the bundle does not carry: the lexical profile, the pinned state of every authority the
//! inventory was built from, and the derived anchor view. Its digest is content-based, never
//! wall-clock, so equal inputs give equal generations (contract Alex H-4).

use crate::authority::Claim;
use crate::identity::IdentityRef;
use dragonfly_alex::{is_stop_word, Inventory, ScopeKey, SurfaceSource, TOK_SEP};
use dragonfly_chrysalis::Generation as ChrysalisGeneration;
use std::collections::{BTreeMap, HashMap};
use std::fmt::Write as _;
use std::sync::Arc;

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

/// Pre-decoded surface reference for O(1) recognition hot-path access without string splitting.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct DecodedSurfaceRef {
    pub(crate) identity: IdentityRef,
    pub(crate) scope: ScopeKey,
    pub(crate) is_default_scope: bool,
    pub(crate) source: SurfaceSource,
}

/// Contiguous CSR table of pre-decoded surface references, indexed directly by inventory slot
/// (`(kernel_id as usize) - 1`).
#[derive(Clone, Debug, Default)]
pub(crate) struct CompactRefs {
    pub(crate) offsets: Vec<u32>,
    pub(crate) entries: Vec<DecodedSurfaceRef>,
}

impl CompactRefs {
    #[inline]
    pub(crate) fn slice(&self, slot: usize) -> &[DecodedSurfaceRef] {
        let start = self.offsets[slot] as usize;
        let end = self.offsets[slot + 1] as usize;
        &self.entries[start..end]
    }
}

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
    pub(crate) anchors: Arc<BTreeMap<String, Vec<u64>>>,
    pub(crate) refs: Arc<BTreeMap<u64, Vec<SurfaceRef>>>,
    pub(crate) compact_refs: Arc<CompactRefs>,
    pub(crate) digest_suffix_wire: Arc<Vec<u8>>,
    pub(crate) mirror_epoch: u64,
    pub(crate) entries_epoch: u64,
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

    /// O(1) pre-decoded references for an inventory slot (`(kernel_id as usize) - 1`).
    #[inline]
    pub(crate) fn compact_refs_at(&self, slot: usize) -> &[DecodedSurfaceRef] {
        self.compact_refs.slice(slot)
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
///
/// Uses borrowed `&str` keys during accumulation so repeated tokens allocate only once instead
/// of once per surface occurrence.
pub fn derive_anchors(inventory: &Inventory, min_bytes: usize) -> BTreeMap<String, Vec<u64>> {
    let mut borrowed: HashMap<&str, Vec<u64>> = HashMap::with_capacity(inventory.surfaces.len());
    for surface in &inventory.surfaces {
        let bucket = &inventory.buckets[surface.bucket as usize];
        for token in bucket.phrase_key.split(TOK_SEP) {
            if token.len() >= min_bytes && !is_stop_word(token) {
                borrowed
                    .entry(token)
                    .or_default()
                    .push(surface.surface_id);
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
fn put_vec(buf: &mut Vec<u8>, bytes: &[u8]) {
    buf.extend_from_slice(&(bytes.len() as u64).to_le_bytes());
    buf.extend_from_slice(bytes);
}

/// Serializes the exact v1 wire suffix (`anchors` + `refs`) into one contiguous buffer without
/// per-entry `format!` heap allocations.
pub(crate) fn encode_digest_suffix(
    anchors: &BTreeMap<String, Vec<u64>>,
    refs: &BTreeMap<u64, Vec<SurfaceRef>>,
) -> Vec<u8> {
    let estimated = 16 + anchors.len() * 32 + refs.len() * 96;
    let mut buf = Vec::with_capacity(estimated);
    let mut scratch = String::with_capacity(128);

    buf.extend_from_slice(&(anchors.len() as u64).to_le_bytes());
    for (token, ids) in anchors {
        put_vec(&mut buf, token.as_bytes());
        buf.extend_from_slice(&(ids.len() as u64).to_le_bytes());
        for id in ids {
            buf.extend_from_slice(&id.to_le_bytes());
        }
    }

    buf.extend_from_slice(&(refs.len() as u64).to_le_bytes());
    for (surface_id, list) in refs {
        buf.extend_from_slice(&surface_id.to_le_bytes());
        buf.extend_from_slice(&(list.len() as u64).to_le_bytes());
        for r in list {
            put_vec(&mut buf, r.entity_id.as_bytes());
            scratch.clear();
            let _ = write!(&mut scratch, "{:?}", r.scope);
            put_vec(&mut buf, scratch.as_bytes());
            let source_dbg: &[u8] = match r.source {
                SurfaceSource::Canonical => b"Canonical",
                SurfaceSource::Alias => b"Alias",
                SurfaceSource::AutoAlias => b"AutoAlias",
            };
            put_vec(&mut buf, source_dbg);
        }
    }
    buf
}

/// Computes the exact v1 Pharos content digest given the pre-encoded suffix (`anchors` + `refs`).
pub(crate) fn compute_digest_with_suffix(
    profile_digest: &[u8; 32],
    chrysalis: &ChrysalisGeneration,
    pins: &[AuthorityPin],
    suffix_wire: &[u8],
) -> [u8; 32] {
    let mut hasher = blake3::Hasher::new();
    let mut prefix = Vec::with_capacity(256 + pins.len() * 96);
    prefix.extend_from_slice(b"pharos.lexical-generation/v1\0");
    prefix.extend_from_slice(profile_digest);
    prefix.extend_from_slice(&chrysalis.bundle_digest());
    prefix.extend_from_slice(&chrysalis.inventory_digest());
    prefix.extend_from_slice(&(chrysalis.surface_count() as u64).to_le_bytes());
    prefix.extend_from_slice(&(pins.len() as u64).to_le_bytes());
    for pin in pins {
        put_vec(&mut prefix, pin.authority.as_bytes());
        put_vec(&mut prefix, pin.namespace.as_bytes());
        prefix.extend_from_slice(&pin.revision.to_le_bytes());
        prefix.extend_from_slice(&pin.content_digest);
    }
    hasher.update(&prefix);
    hasher.update(suffix_wire);
    *hasher.finalize().as_bytes()
}

/// The Pharos content digest. Every input is length-prefixed in a fixed order.
pub(crate) fn compute_digest(
    profile_digest: &[u8; 32],
    chrysalis: &ChrysalisGeneration,
    pins: &[AuthorityPin],
    anchors: &BTreeMap<String, Vec<u64>>,
    refs: &BTreeMap<u64, Vec<SurfaceRef>>,
) -> [u8; 32] {
    let suffix = encode_digest_suffix(anchors, refs);
    compute_digest_with_suffix(profile_digest, chrysalis, pins, &suffix)
}

/// Appends canonical encoding of an assertion claim to a byte buffer.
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
