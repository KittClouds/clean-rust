//! The living lexicon (PH-01): one Chrysalis-backed store, a mirror of every authority it reads,
//! generation publication, mutation consumption and integrity checks.
//!
//! Authority is split exactly as the qualified Chrysalis contract records. The store is
//! authoritative for surface membership and surface identifiers. The mirror is Pharos's copy of
//! what each authority reported, and it is the only input to the store. Pharos never writes to an
//! authority, and it never picks between conflicting assertions.

use crate::authority::{
    Assertion, AuthorityChangeSet, AuthorityEntry, AuthorityError, AuthoritySnapshot, Change,
    Claim, IdentityAuthority, Lifecycle,
};
use crate::generation::{
    claim_bytes_vec, compute_digest_v2, compute_refs_digest_btree, derive_anchors, hash_to_u64x4,
    identity_bytes_vec, put_scope_bin, put_u64x4, put_vec, xor_u64x4, AuthorityPin, FnvMap,
    LexicalGeneration,
};
use crate::identity::{
    validate_token, AuthorityInstance, IdentityError, IdentityRef, FIELD_SEPARATOR,
};
use crate::profile::{LexicalProfile, ProfileError};
use crate::recognition::{
    self, AcquisitionBudget, Evidence, RecognitionError, Selection, SourceBinding,
};
use dragonfly_alex::{EntityKind, IdMode, LexiconInput, Refusal, ScopeKey, SurfaceSource};
use dragonfly_chrysalis::generation::{
    BuildFailure, BuildLimits, Generation, PublishDecision, Publisher,
};
use dragonfly_chrysalis::{EntryKey, LexiconStore, StoreError, StoreLimits};
use incremental_fst::FstConfigOptions;
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::fmt;
use std::fmt::Write as _;
use std::sync::{Arc, OnceLock};

#[derive(Debug)]
pub enum LexiconError {
    Profile(ProfileError),
    Identity(IdentityError),
    Authority(AuthorityError),
    AlreadyRegistered(String),
    UnknownAuthority(String),
    DuplicateLocalId {
        authority: String,
        local_id: u64,
    },
    RevisionGap {
        authority: String,
        expected: u64,
        got: u64,
    },
    RevisionOrder {
        authority: String,
        from: u64,
        to: u64,
    },
    Store(StoreError),
    Build(BuildFailure),
    Publication(String),
    Scan(dragonfly_alex::ScanError),
    NoGeneration,
    /// The authority's last change set stopped part-way. Publication is refused until it is
    /// resynchronised (amendment section 6).
    Quarantined {
        authorities: Vec<String>,
    },
    /// The generation no longer describes the mirror, or the evidence is from another generation.
    StaleGeneration,
    Recognition(RecognitionError),
    /// A change set stopped part-way. `applied` changes were committed before the failure.
    PartialApplication {
        applied: usize,
        cause: Box<LexiconError>,
    },
}

impl fmt::Display for LexiconError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            LexiconError::Profile(e) => write!(f, "profile: {e}"),
            LexiconError::Identity(e) => write!(f, "identity: {e}"),
            LexiconError::Authority(e) => write!(f, "authority: {e}"),
            LexiconError::AlreadyRegistered(id) => write!(f, "authority {id:?} is already registered"),
            LexiconError::UnknownAuthority(id) => write!(f, "authority {id:?} is not registered"),
            LexiconError::DuplicateLocalId {
                authority,
                local_id,
            } => write!(f, "authority {authority:?} reported local id {local_id} twice"),
            LexiconError::RevisionGap {
                authority,
                expected,
                got,
            } => write!(
                f,
                "authority {authority:?} change set starts at {got}; Pharos is at {expected}"
            ),
            LexiconError::RevisionOrder {
                authority,
                from,
                to,
            } => write!(
                f,
                "authority {authority:?} change set runs backwards: {from} to {to}"
            ),
            LexiconError::Store(e) => write!(f, "store: {e:?}"),
            LexiconError::Build(e) => write!(f, "generation build: {e:?}"),
            LexiconError::Publication(reason) => write!(f, "publication: {reason}"),
            LexiconError::Scan(e) => write!(f, "scan: {e:?}"),
            LexiconError::NoGeneration => write!(f, "no generation is published"),
            LexiconError::Quarantined { authorities } => write!(
                f,
                "authorities {authorities:?} are quarantined after a partial change set; resynchronise them"
            ),
            LexiconError::StaleGeneration => {
                write!(f, "the generation does not describe the current mirror")
            }
            LexiconError::Recognition(e) => write!(f, "recognition: {e}"),
            LexiconError::PartialApplication { applied, cause } => {
                write!(f, "{applied} changes committed before failure: {cause}")
            }
        }
    }
}

impl std::error::Error for LexiconError {}

impl From<ProfileError> for LexiconError {
    fn from(e: ProfileError) -> Self {
        LexiconError::Profile(e)
    }
}

impl From<IdentityError> for LexiconError {
    fn from(e: IdentityError) -> Self {
        LexiconError::Identity(e)
    }
}

impl From<AuthorityError> for LexiconError {
    fn from(e: AuthorityError) -> Self {
        LexiconError::Authority(e)
    }
}

impl From<RecognitionError> for LexiconError {
    fn from(e: RecognitionError) -> Self {
        LexiconError::Recognition(e)
    }
}

impl From<StoreError> for LexiconError {
    fn from(e: StoreError) -> Self {
        LexiconError::Store(e)
    }
}

/// Why an assertion was not recorded. The assertion is reported, not discarded silently.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AssertionRefusal {
    /// The asserting authority does not govern the subject's authority.
    UngovernedAuthority { authority: String },
    /// The subject's authority is governed but not registered with Pharos yet.
    UnregisteredAuthority { authority: String },
    /// The subject's namespace is not the namespace of its authority.
    NamespaceMismatch { expected: String, got: String },
}

/// One outcome of consuming a change. Every change produces at least one outcome.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ChangeOutcome {
    /// The recognition inventory changed: a new surface set was admitted.
    Recognition {
        identity: IdentityRef,
        inserted: usize,
        removed: usize,
    },
    /// Only the scope changed. Recognition is unchanged, eligibility changed.
    Eligibility {
        identity: IdentityRef,
    },
    /// The identity's lifecycle changed. The inventory is unchanged; the fold is reported.
    Lifecycle {
        identity: IdentityRef,
        lifecycle: Lifecycle,
    },
    /// The identity left the inventory.
    Withdrawn {
        identity: IdentityRef,
        removed: usize,
    },
    /// The change restated what was already held.
    Redundant {
        identity: IdentityRef,
    },
    Asserted {
        subject: IdentityRef,
        claim: Claim,
    },
    AssertionRefused {
        subject: IdentityRef,
        reason: AssertionRefusal,
    },
    Unasserted {
        subject: IdentityRef,
    },
    Governance {
        governs: Vec<String>,
    },
    /// An explicit alias beyond the profile limit. Reported, not admitted.
    AliasRefused {
        identity: IdentityRef,
        alias: String,
        limit: usize,
    },
    /// A surface the qualified admission refused, with its reason.
    SurfaceRefused {
        identity: IdentityRef,
        surface: String,
        refusal: Refusal,
    },
}

/// Report of one consumed change set.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ChangeReport {
    pub authority: String,
    pub from_revision: u64,
    pub to_revision: u64,
    pub outcomes: Vec<ChangeOutcome>,
}

/// Report of registering an authority's full snapshot.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LoadReport {
    pub authority: String,
    pub revision: u64,
    pub identities: usize,
    /// Refusals raised while loading: aliases, surfaces and assertions.
    pub refusals: Vec<ChangeOutcome>,
}

/// The lifecycle-and-claims view of one identity, computed from the mirror.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ResolutionStatus {
    /// Live, with no claim against it.
    Live,
    /// Exactly one target is claimed, and the subject's own authority does not say Live.
    Folded { into: IdentityRef },
    /// The one claimed target is not present in its authority. Reported, never treated as live.
    DanglingTarget { into: IdentityRef },
    /// Authorities disagree. Pharos reports every claimed target and does not choose.
    Conflicted {
        targets: Vec<IdentityRef>,
        own_live: bool,
    },
    /// The subject is not in its authority (withdrawn or never admitted).
    Absent,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ClaimRecord {
    /// The authority that holds the claim. The subject's own authority for a registry fold.
    pub asserter: String,
    pub target: IdentityRef,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ResolutionView {
    pub subject: IdentityRef,
    pub status: ResolutionStatus,
    pub claims: Vec<ClaimRecord>,
}

/// One surface match, with every in-scope identity it carries, as the exact path reports it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AcquiredMatch {
    pub source_span: (usize, usize),
    pub surface_id: u64,
    pub source: SurfaceSource,
    pub identities: Vec<IdentityRef>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct IntegrityCheck {
    pub name: &'static str,
    pub passed: bool,
    pub detail: String,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct IntegrityReport {
    pub checks: Vec<IntegrityCheck>,
}

impl IntegrityReport {
    pub fn ok(&self) -> bool {
        self.checks.iter().all(|c| c.passed)
    }
}

/// Why an authority's mirror is quarantined: a change set failed after applying a prefix.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Quarantine {
    /// The revision the failed change set started from.
    pub from_revision: u64,
    /// Index of the change that failed. Changes before it are applied.
    pub failed_position: usize,
    pub cause: String,
}

/// Cached planned surfaces for one authority entry (used on the general non-bucket path).
#[derive(Clone, Debug)]
struct CachedEntryPlan {
    identity: IdentityRef,
    encoded_id: String,
    surfaces: Vec<(Vec<u8>, SurfaceSource)>,
}

#[inline]
fn kind_tag(kind: Option<EntityKind>) -> u8 {
    match kind {
        None => 0,
        Some(EntityKind::Character) => 1,
        Some(EntityKind::Location) => 2,
        Some(EntityKind::Npc) => 3,
        Some(EntityKind::Item) => 4,
        Some(EntityKind::Faction) => 5,
        Some(EntityKind::Organization) => 6,
        Some(EntityKind::Event) => 7,
        Some(EntityKind::Concept) => 8,
        Some(EntityKind::Other) => 9,
    }
}

#[inline]
fn is_complex_entry(entry: &AuthorityEntry) -> bool {
    !entry.aliases.is_empty() || recognition::kind_generates_auto_aliases(entry.kind)
}

#[inline]
fn entry_digest(entry: &AuthorityEntry, scratch: &mut Vec<u8>) -> [u64; 4] {
    scratch.clear();
    scratch.extend_from_slice(b"pharos.authority-entry/v2\0");
    scratch.extend_from_slice(&entry.local_id.to_le_bytes());
    put_vec(scratch, entry.label.as_bytes());
    scratch.extend_from_slice(&(entry.aliases.len() as u64).to_le_bytes());
    for alias in &entry.aliases {
        put_vec(scratch, alias.as_bytes());
    }
    scratch.push(kind_tag(entry.kind));
    put_scope_bin(scratch, &entry.scope);
    match entry.lifecycle {
        Lifecycle::Live => scratch.push(0),
        Lifecycle::Folded { into } => {
            scratch.push(1);
            scratch.extend_from_slice(&into.to_le_bytes());
        }
    }
    hash_to_u64x4(blake3::hash(scratch))
}

#[inline]
fn assertion_digest(subject: &IdentityRef, claim: &Claim, scratch: &mut Vec<u8>) -> [u64; 4] {
    scratch.clear();
    scratch.extend_from_slice(b"pharos.authority-assertion/v2\0");
    identity_bytes_vec(subject, scratch);
    claim_bytes_vec(claim, scratch);
    hash_to_u64x4(blake3::hash(scratch))
}

#[inline]
fn make_id_prefix(instance: &AuthorityInstance) -> String {
    let mut s = String::with_capacity(instance.id.len() + instance.namespace.len() + 2);
    s.push_str(&instance.id);
    s.push(FIELD_SEPARATOR);
    s.push_str(&instance.namespace);
    s.push(FIELD_SEPARATOR);
    s
}

#[inline]
fn encode_with_prefix(prefix: &str, local_id: u64) -> String {
    let mut s = String::with_capacity(prefix.len() + 20);
    s.push_str(prefix);
    let _ = write!(&mut s, "{local_id}");
    s
}

/// Pharos's mirror of one authority.
#[derive(Clone, Debug)]
struct AuthorityState {
    quarantine: Option<Quarantine>,
    instance: AuthorityInstance,
    id_prefix: String,
    revision: u64,
    governs: BTreeSet<String>,
    entries: BTreeMap<u64, AuthorityEntry>,
    /// O(1) lifecycle lookup table for `resolution_status` during `select()`.
    lifecycles: FnvMap<u64, Lifecycle>,
    /// Number of entries with aliases or auto-alias-generating `kind`.
    complex_entry_count: usize,
    assertions: BTreeMap<IdentityRef, Claim>,
    /// Incremental order-independent 256-bit BLAKE3 XOR accumulator over `entries`.
    entries_xor: [u64; 4],
    /// Incremental order-independent 256-bit BLAKE3 XOR accumulator over `assertions`.
    assertions_xor: [u64; 4],
    cached_plans: BTreeMap<u64, CachedEntryPlan>,
    cached_digest: Option<[u8; 32]>,
}

impl AuthorityState {
    fn invalidate_meta(&mut self) {
        self.cached_digest = None;
    }

    fn insert_entry(&mut self, entry: AuthorityEntry) {
        let local_id = entry.local_id;
        let mut scratch = Vec::with_capacity(128);
        let new_h = entry_digest(&entry, &mut scratch);
        let new_complex = is_complex_entry(&entry);
        self.lifecycles.insert(local_id, entry.lifecycle);
        if let Some(old) = self.entries.insert(local_id, entry) {
            let old_h = entry_digest(&old, &mut scratch);
            xor_u64x4(&mut self.entries_xor, old_h);
            if is_complex_entry(&old) {
                self.complex_entry_count = self.complex_entry_count.saturating_sub(1);
            }
        }
        xor_u64x4(&mut self.entries_xor, new_h);
        if new_complex {
            self.complex_entry_count += 1;
        }
        self.cached_plans.remove(&local_id);
        self.cached_digest = None;
    }

    fn remove_entry(&mut self, local_id: u64) {
        if let Some(old) = self.entries.remove(&local_id) {
            let mut scratch = Vec::with_capacity(128);
            let old_h = entry_digest(&old, &mut scratch);
            xor_u64x4(&mut self.entries_xor, old_h);
            if is_complex_entry(&old) {
                self.complex_entry_count = self.complex_entry_count.saturating_sub(1);
            }
            self.lifecycles.remove(&local_id);
            self.cached_plans.remove(&local_id);
            self.cached_digest = None;
        }
    }

    fn insert_assertion(&mut self, subject: IdentityRef, claim: Claim) {
        let mut scratch = Vec::with_capacity(128);
        let new_h = assertion_digest(&subject, &claim, &mut scratch);
        if let Some(old_claim) = self.assertions.insert(subject.clone(), claim) {
            let old_h = assertion_digest(&subject, &old_claim, &mut scratch);
            xor_u64x4(&mut self.assertions_xor, old_h);
        }
        xor_u64x4(&mut self.assertions_xor, new_h);
        self.cached_digest = None;
    }

    fn remove_assertion(&mut self, subject: &IdentityRef) -> bool {
        if let Some(old_claim) = self.assertions.remove(subject) {
            let mut scratch = Vec::with_capacity(128);
            let old_h = assertion_digest(subject, &old_claim, &mut scratch);
            xor_u64x4(&mut self.assertions_xor, old_h);
            self.cached_digest = None;
            true
        } else {
            false
        }
    }

    fn ensure_plans(&mut self, profile: &LexicalProfile) {
        if self.cached_plans.len() == self.entries.len() {
            return;
        }
        let instance = &self.instance;
        let id_prefix = &self.id_prefix;
        for (&local_id, entry) in &self.entries {
            self.cached_plans.entry(local_id).or_insert_with(|| {
                let identity = IdentityRef::of(instance, local_id);
                let encoded_id = encode_with_prefix(id_prefix, local_id);
                let surfaces = recognition::plan_surfaces_fast(
                    &entry.label,
                    &entry.aliases,
                    profile.alias_limit,
                    entry.kind,
                );
                CachedEntryPlan {
                    identity,
                    encoded_id,
                    surfaces,
                }
            });
        }
    }

    #[inline]
    fn compute_digest_o1(&self) -> [u8; 32] {
        let mut buf = Vec::with_capacity(192 + self.governs.len() * 24);
        buf.extend_from_slice(b"pharos.authority-state/v2\0");
        put_vec(&mut buf, self.instance.id.as_bytes());
        put_vec(&mut buf, self.instance.namespace.as_bytes());
        buf.extend_from_slice(&(self.governs.len() as u64).to_le_bytes());
        for g in &self.governs {
            put_vec(&mut buf, g.as_bytes());
        }
        buf.extend_from_slice(&(self.entries.len() as u64).to_le_bytes());
        put_u64x4(&mut buf, self.entries_xor);
        buf.extend_from_slice(&(self.assertions.len() as u64).to_le_bytes());
        put_u64x4(&mut buf, self.assertions_xor);
        *blake3::hash(&buf).as_bytes()
    }

    fn content_digest_mut(&mut self) -> [u8; 32] {
        if let Some(d) = self.cached_digest {
            return d;
        }
        let d = self.compute_digest_o1();
        self.cached_digest = Some(d);
        d
    }

    fn content_digest(&self) -> [u8; 32] {
        self.cached_digest
            .unwrap_or_else(|| self.compute_digest_o1())
    }

    /// Re-derives `entries_xor` and `assertions_xor` from scratch (for `verify()`).
    fn rederive_content_digest(&self) -> [u8; 32] {
        let mut scratch = Vec::with_capacity(128);
        let mut exor = [0u64; 4];
        for entry in self.entries.values() {
            xor_u64x4(&mut exor, entry_digest(entry, &mut scratch));
        }
        let mut axor = [0u64; 4];
        for (subject, claim) in &self.assertions {
            xor_u64x4(&mut axor, assertion_digest(subject, claim, &mut scratch));
        }
        let mut buf = Vec::with_capacity(192 + self.governs.len() * 24);
        buf.extend_from_slice(b"pharos.authority-state/v2\0");
        put_vec(&mut buf, self.instance.id.as_bytes());
        put_vec(&mut buf, self.instance.namespace.as_bytes());
        buf.extend_from_slice(&(self.governs.len() as u64).to_le_bytes());
        for g in &self.governs {
            put_vec(&mut buf, g.as_bytes());
        }
        buf.extend_from_slice(&(self.entries.len() as u64).to_le_bytes());
        put_u64x4(&mut buf, exor);
        buf.extend_from_slice(&(self.assertions.len() as u64).to_le_bytes());
        put_u64x4(&mut buf, axor);
        *blake3::hash(&buf).as_bytes()
    }
}

/// Converts an authority entry into the store's input, applying the alias limit. Returns the
/// aliases the limit refused.
fn input_for_prefixed(
    id_prefix: &str,
    entry: &AuthorityEntry,
    profile: &LexicalProfile,
) -> (LexiconInput, Vec<String>) {
    let (kept, refused) = if entry.aliases.is_empty() {
        (Vec::new(), Vec::new())
    } else if entry.aliases.len() <= profile.alias_limit {
        (entry.aliases.clone(), Vec::new())
    } else {
        (
            entry.aliases[..profile.alias_limit].to_vec(),
            entry.aliases[profile.alias_limit..].to_vec(),
        )
    };
    (
        LexiconInput {
            entity_id: encode_with_prefix(id_prefix, entry.local_id),
            label: entry.label.clone(),
            aliases: kept,
            kind: entry.kind,
            scope: entry.scope.clone(),
        },
        refused,
    )
}

/// Validates an assertion against the asserting authority's governance and known namespaces.
fn validate_assertion(
    asserter: &AuthorityState,
    namespaces: &BTreeMap<String, String>,
    subject: &IdentityRef,
) -> Option<AssertionRefusal> {
    if subject.authority == asserter.instance.id {
        return None;
    }
    if !asserter.governs.contains(&subject.authority) {
        return Some(AssertionRefusal::UngovernedAuthority {
            authority: subject.authority.clone(),
        });
    }
    match namespaces.get(&subject.authority) {
        None => Some(AssertionRefusal::UnregisteredAuthority {
            authority: subject.authority.clone(),
        }),
        Some(ns) if ns != &subject.namespace => Some(AssertionRefusal::NamespaceMismatch {
            expected: ns.clone(),
            got: subject.namespace.clone(),
        }),
        Some(_) => None,
    }
}

fn surface_refusals(
    refused: &[dragonfly_alex::Refused],
    outcomes: &mut Vec<ChangeOutcome>,
) -> Result<(), LexiconError> {
    for r in refused {
        outcomes.push(ChangeOutcome::SurfaceRefused {
            identity: IdentityRef::decode(&r.entity_id)?,
            surface: r.surface.clone(),
            refusal: r.refusal,
        });
    }
    Ok(())
}

fn surface_refusals_for_authority(
    refused: &[dragonfly_alex::Refused],
    authority_id: &str,
    outcomes: &mut Vec<ChangeOutcome>,
) -> Result<(), LexiconError> {
    for r in refused {
        let identity = IdentityRef::decode(&r.entity_id)?;
        if identity.authority == authority_id {
            outcomes.push(ChangeOutcome::SurfaceRefused {
                identity,
                surface: r.surface.clone(),
                refusal: r.refusal,
            });
        }
    }
    Ok(())
}

/// Builds a `LexiconStore` that strictly enforces `store_limits.max_live_keys` while permitting
/// single-pass bulk ingestion without intermediate O(N^2) catalog clones or FST rebuild pauses.
fn make_store(store_limits: StoreLimits) -> Result<LexiconStore, StoreError> {
    let internal_limits = StoreLimits {
        max_live_keys: store_limits.max_live_keys,
        max_bulk_keys: store_limits.max_live_keys.max(store_limits.max_bulk_keys),
    };
    let fst_opts = FstConfigOptions::new()
        .with_rebuild_adds_count(store_limits.max_live_keys.saturating_add(1).max(10_000));
    LexiconStore::with_limits(Some(fst_opts), internal_limits)
}

fn prepare_authority_state(
    profile: &LexicalProfile,
    namespaces: &mut BTreeMap<String, String>,
    snapshot: AuthoritySnapshot,
) -> Result<(AuthorityState, Vec<LexiconInput>, Vec<ChangeOutcome>), LexiconError> {
    let id = snapshot.instance.id.clone();
    validate_token(&snapshot.instance.namespace)?;
    let id_prefix = make_id_prefix(&snapshot.instance);
    let n_entries = snapshot.entries.len();

    let mut entries: BTreeMap<u64, AuthorityEntry> = BTreeMap::new();
    let mut lifecycles: FnvMap<u64, Lifecycle> =
        HashMap::with_capacity_and_hasher(n_entries, Default::default());
    let mut inputs: Vec<LexiconInput> = Vec::with_capacity(n_entries);
    let mut refusals: Vec<ChangeOutcome> = Vec::new();
    let mut entries_xor = [0u64; 4];
    let mut complex_entry_count = 0usize;
    let mut scratch = Vec::with_capacity(128);

    for entry in snapshot.entries {
        let local_id = entry.local_id;
        if lifecycles.insert(local_id, entry.lifecycle).is_some() {
            return Err(LexiconError::DuplicateLocalId {
                authority: id,
                local_id,
            });
        }
        xor_u64x4(&mut entries_xor, entry_digest(&entry, &mut scratch));
        if is_complex_entry(&entry) {
            complex_entry_count += 1;
        }
        let (input, refused_aliases) = input_for_prefixed(&id_prefix, &entry, profile);
        if !refused_aliases.is_empty() {
            let identity = IdentityRef::of(&snapshot.instance, local_id);
            for alias in refused_aliases {
                refusals.push(ChangeOutcome::AliasRefused {
                    identity: identity.clone(),
                    alias,
                    limit: profile.alias_limit,
                });
            }
        }
        inputs.push(input);
        entries.insert(local_id, entry);
    }

    let mut state = AuthorityState {
        instance: snapshot.instance,
        id_prefix,
        revision: snapshot.revision,
        governs: snapshot.governs.into_iter().collect(),
        entries,
        lifecycles,
        complex_entry_count,
        assertions: BTreeMap::new(),
        entries_xor,
        assertions_xor: [0u64; 4],
        quarantine: None,
        cached_plans: BTreeMap::new(),
        cached_digest: None,
    };

    // Assertions are validated against the namespaces known now, including this authority's.
    namespaces.insert(id, state.instance.namespace.clone());
    for assertion in snapshot.assertions {
        match validate_assertion(&state, namespaces, &assertion.subject) {
            Some(reason) => refusals.push(ChangeOutcome::AssertionRefused {
                subject: assertion.subject,
                reason,
            }),
            None => {
                state.insert_assertion(assertion.subject, assertion.claim);
            }
        }
    }

    Ok((state, inputs, refusals))
}

/// The living lexicon.
pub struct PharosLexicon {
    profile: LexicalProfile,
    store: LexiconStore,
    store_limits: StoreLimits,
    publisher: Publisher,
    authorities: BTreeMap<String, AuthorityState>,
    next_publication: u64,
    mirror_epoch: u64,
    entries_epoch: u64,
    quarantined_count: usize,
    current: Option<Arc<LexicalGeneration>>,
}

impl PharosLexicon {
    /// A lexicon with the consumer store limits (200,000 live keys, 4,096 per batch).
    pub fn new(profile: LexicalProfile) -> Result<Self, LexiconError> {
        Self::with_store_limits(profile, StoreLimits::CONSUMER)
    }

    /// A lexicon with explicit store limits. Tests use smaller limits to reach refusals.
    pub fn with_store_limits(
        profile: LexicalProfile,
        store_limits: StoreLimits,
    ) -> Result<Self, LexiconError> {
        profile.validate()?;
        let store = make_store(store_limits)?;
        Ok(Self {
            profile,
            store,
            store_limits,
            publisher: Publisher::new(),
            authorities: BTreeMap::new(),
            next_publication: 1,
            mirror_epoch: 1,
            entries_epoch: 1,
            quarantined_count: 0,
            current: None,
        })
    }

    pub fn profile(&self) -> &LexicalProfile {
        &self.profile
    }

    /// Audit access to the store, for tests that prove integrity checks catch a divergence.
    /// Writing through it bypasses the mirror, which is exactly what verification must detect.
    #[doc(hidden)]
    pub fn store_for_audit(&self) -> &LexiconStore {
        &self.store
    }

    /// The revision Pharos holds for each registered authority.
    pub fn revisions(&self) -> BTreeMap<String, u64> {
        self.authorities
            .iter()
            .map(|(id, state)| (id.clone(), state.revision))
            .collect()
    }

    /// Registers an authority by loading its complete snapshot.
    pub fn register(
        &mut self,
        authority: &dyn IdentityAuthority,
    ) -> Result<LoadReport, LexiconError> {
        let snapshot: AuthoritySnapshot = authority.snapshot()?;
        let id = snapshot.instance.id.clone();
        if self.authorities.contains_key(&id) {
            return Err(LexiconError::AlreadyRegistered(id));
        }
        let mut namespaces: BTreeMap<String, String> = self
            .authorities
            .iter()
            .map(|(k, v)| (k.clone(), v.instance.namespace.clone()))
            .collect();
        let (state, inputs, mut refusals) =
            prepare_authority_state(&self.profile, &mut namespaces, snapshot)?;
        if !inputs.is_empty() {
            let report = self.store.bulk_upsert(inputs)?;
            surface_refusals(&report.refused, &mut refusals)?;
        }
        let identities = state.entries.len();
        let revision = state.revision;
        self.authorities.insert(id.clone(), state);
        self.mirror_epoch += 1;
        self.entries_epoch += 1;
        Ok(LoadReport {
            authority: id,
            revision,
            identities,
            refusals,
        })
    }

    /// Reads the authority's change feed from Pharos's revision and consumes it.
    pub fn sync(
        &mut self,
        authority: &dyn IdentityAuthority,
    ) -> Result<ChangeReport, LexiconError> {
        let id = authority.instance().id.clone();
        let current = self
            .authorities
            .get(&id)
            .ok_or_else(|| LexiconError::UnknownAuthority(id.clone()))?
            .revision;
        let set = authority.changes_since(current)?;
        self.apply_change_set(set)
    }

    /// Consumes one change set. The set must start at the revision Pharos holds.
    pub fn apply_change_set(
        &mut self,
        set: AuthorityChangeSet,
    ) -> Result<ChangeReport, LexiconError> {
        let expected = self
            .authorities
            .get(&set.authority)
            .ok_or_else(|| LexiconError::UnknownAuthority(set.authority.clone()))?
            .revision;
        if self
            .authorities
            .get(&set.authority)
            .is_some_and(|s| s.quarantine.is_some())
        {
            return Err(LexiconError::Quarantined {
                authorities: vec![set.authority.clone()],
            });
        }
        if set.from_revision != expected {
            return Err(LexiconError::RevisionGap {
                authority: set.authority.clone(),
                expected,
                got: set.from_revision,
            });
        }
        if set.to_revision < set.from_revision {
            return Err(LexiconError::RevisionOrder {
                authority: set.authority.clone(),
                from: set.from_revision,
                to: set.to_revision,
            });
        }

        let namespaces: BTreeMap<String, String> = self
            .authorities
            .iter()
            .map(|(k, v)| (k.clone(), v.instance.namespace.clone()))
            .collect();
        let mut outcomes = Vec::new();
        let from_revision = set.from_revision;
        let to_revision = set.to_revision;
        let mut entries_mutated = false;

        for (index, change) in set.changes.into_iter().enumerate() {
            let state = self
                .authorities
                .get_mut(&set.authority)
                .ok_or_else(|| LexiconError::UnknownAuthority(set.authority.clone()))?;
            match apply_one(
                &self.store,
                &self.profile,
                &namespaces,
                state,
                change,
                &mut outcomes,
            ) {
                Ok(entry_changed) => {
                    entries_mutated |= entry_changed;
                }
                Err(cause) => {
                    if state.quarantine.is_none() {
                        self.quarantined_count += 1;
                    }
                    state.quarantine = Some(Quarantine {
                        from_revision,
                        failed_position: index,
                        cause: cause.to_string(),
                    });
                    self.mirror_epoch += 1;
                    if entries_mutated {
                        self.entries_epoch += 1;
                    }
                    return Err(LexiconError::PartialApplication {
                        applied: index,
                        cause: Box::new(cause),
                    });
                }
            }
        }
        if let Some(state) = self.authorities.get_mut(&set.authority) {
            state.revision = to_revision;
        }
        self.mirror_epoch += 1;
        if entries_mutated {
            self.entries_epoch += 1;
        }
        Ok(ChangeReport {
            authority: set.authority,
            from_revision,
            to_revision,
            outcomes,
        })
    }

    /// Builds and publishes the Pharos generation for the current mirror state. If nothing that a
    /// generation carries has changed, the current generation is returned unchanged.
    pub fn build_generation(&mut self) -> Result<Arc<LexicalGeneration>, LexiconError> {
        if self.quarantined_count > 0 {
            return Err(LexiconError::Quarantined {
                authorities: self.quarantined(),
            });
        }
        let snapshot = self.store.snapshot()?;
        let limits = BuildLimits {
            max_surfaces: self.store_limits.max_live_keys,
            ..BuildLimits::CONSUMER
        };
        let previous = self.publisher.current();
        let reuse_prior = previous
            .as_deref()
            .or_else(|| self.current.as_ref().map(|g| g.chrysalis.as_ref()));
        let candidate = match reuse_prior {
            Some(prior) => Generation::build_reusing(&snapshot, limits, prior),
            None => Generation::build(&snapshot, limits),
        }
        .map_err(LexiconError::Build)?;
        let expected = previous.as_ref().map(|g| g.publication_id());
        match self.publisher.publish(candidate, expected) {
            PublishDecision::Published { .. } | PublishDecision::Redundant { .. } => {}
            other => return Err(LexiconError::Publication(format!("{other:?}"))),
        }
        let chrysalis = self
            .publisher
            .current()
            .ok_or_else(|| LexiconError::Publication("nothing published".into()))?;

        let pins = self.current_pins_mut();
        let profile_digest = self.profile.digest();

        // Reuse lazy anchors and flat ref index whenever Chrysalis & entries are unchanged.
        let (anchors, ref_index) = match &self.current {
            Some(current)
                if Arc::ptr_eq(&chrysalis, &current.chrysalis)
                    && self.entries_epoch == current.entries_epoch =>
            {
                (Arc::clone(&current.anchors), Arc::clone(&current.ref_index))
            }
            maybe_current => {
                let anchors = match maybe_current {
                    Some(cur)
                        if cur.chrysalis.inventory_digest() == chrysalis.inventory_digest() =>
                    {
                        Arc::clone(&cur.anchors)
                    }
                    _ => Arc::new(OnceLock::new()),
                };

                let all_simple = self
                    .authorities
                    .values()
                    .all(|s| s.complex_entry_count == 0);
                let ref_index = if all_simple {
                    match recognition::try_build_ref_index_from_buckets(chrysalis.inventory()) {
                        Some(idx) => Arc::new(idx),
                        None => self.build_ref_index_general(chrysalis.inventory()),
                    }
                } else {
                    self.build_ref_index_general(chrysalis.inventory())
                };
                (anchors, ref_index)
            }
        };

        let digest = compute_digest_v2(&profile_digest, &chrysalis, &pins, &ref_index.refs_digest);
        if let Some(current) = &self.current {
            if current.digest == digest {
                return Ok(Arc::clone(current));
            }
        }
        let generation = Arc::new(LexicalGeneration {
            publication: self.next_publication,
            profile_digest,
            pins,
            chrysalis,
            anchor_min_bytes: self.profile.anchor_min_bytes,
            anchors,
            ref_index,
            mirror_epoch: self.mirror_epoch,
            entries_epoch: self.entries_epoch,
            digest,
        });
        self.next_publication += 1;
        self.current = Some(Arc::clone(&generation));
        Ok(generation)
    }

    fn build_ref_index_general(
        &mut self,
        inventory: &dragonfly_alex::Inventory,
    ) -> Arc<crate::generation::SurfaceRefIndex> {
        for state in self.authorities.values_mut() {
            state.ensure_plans(&self.profile);
        }
        let entry_iter = self.authorities.values().flat_map(|state| {
            state.entries.iter().map(|(local_id, entry)| {
                let plan = &state.cached_plans[local_id];
                (
                    &plan.identity,
                    plan.encoded_id.as_str(),
                    &entry.scope,
                    plan.surfaces.as_slice(),
                )
            })
        });
        Arc::new(recognition::build_ref_index_planned(inventory, entry_iter))
    }

    pub fn current_generation(&self) -> Option<Arc<LexicalGeneration>> {
        self.current.as_ref().map(Arc::clone)
    }

    fn current_pins_mut(&mut self) -> Vec<AuthorityPin> {
        self.authorities
            .iter_mut()
            .map(|(id, state)| AuthorityPin {
                authority: id.clone(),
                namespace: state.instance.namespace.clone(),
                revision: state.revision,
                content_digest: state.content_digest_mut(),
            })
            .collect()
    }

    fn current_pins(&self) -> Vec<AuthorityPin> {
        self.authorities
            .iter()
            .map(|(id, state)| AuthorityPin {
                authority: id.clone(),
                namespace: state.instance.namespace.clone(),
                revision: state.revision,
                content_digest: state.content_digest(),
            })
            .collect()
    }

    /// Fast O(1) resolution status lookup for `select()` — avoids `subject.clone()` and BTree
    /// traversal on the hot path.
    #[inline]
    fn resolution_status(&self, subject: &IdentityRef) -> ResolutionStatus {
        let own = self
            .authorities
            .get(&subject.authority)
            .filter(|s| s.instance.namespace == subject.namespace);
        let own_lifecycle = own.and_then(|s| s.lifecycles.get(&subject.local_id).copied());

        if self.authorities.len() == 1 && matches!(own_lifecycle, Some(Lifecycle::Live)) {
            return ResolutionStatus::Live;
        }
        self.resolution(subject).status
    }

    /// The resolution view of one identity. Pharos reports every claim; it never chooses.
    pub fn resolution(&self, subject: &IdentityRef) -> ResolutionView {
        let own = self
            .authorities
            .get(&subject.authority)
            .filter(|s| s.instance.namespace == subject.namespace);
        let own_lifecycle = own.and_then(|s| s.lifecycles.get(&subject.local_id).copied());

        if self.authorities.len() == 1 && matches!(own_lifecycle, Some(Lifecycle::Live)) {
            return ResolutionView {
                subject: subject.clone(),
                status: ResolutionStatus::Live,
                claims: Vec::new(),
            };
        }

        let mut claims = Vec::new();
        let mut own_live = false;
        match own_lifecycle {
            Some(Lifecycle::Live) => own_live = true,
            Some(Lifecycle::Folded { into }) => claims.push(ClaimRecord {
                asserter: subject.authority.clone(),
                target: IdentityRef {
                    authority: subject.authority.clone(),
                    namespace: subject.namespace.clone(),
                    local_id: into,
                },
            }),
            None => {}
        }
        for (asserter_id, state) in &self.authorities {
            if asserter_id == &subject.authority || state.assertions.is_empty() {
                continue;
            }
            if let Some(Claim::Fold { into }) = state.assertions.get(subject) {
                claims.push(ClaimRecord {
                    asserter: asserter_id.clone(),
                    target: into.clone(),
                });
            }
        }

        let status = if own_lifecycle.is_none() {
            ResolutionStatus::Absent
        } else if claims.is_empty() {
            ResolutionStatus::Live
        } else {
            let mut targets: Vec<IdentityRef> = claims.iter().map(|c| c.target.clone()).collect();
            targets.sort();
            targets.dedup();
            if targets.len() > 1 || own_live {
                ResolutionStatus::Conflicted { targets, own_live }
            } else {
                let into = targets.into_iter().next().expect("non-empty targets");
                if self.identity_present(&into) {
                    ResolutionStatus::Folded { into }
                } else {
                    ResolutionStatus::DanglingTarget { into }
                }
            }
        };
        ResolutionView {
            subject: subject.clone(),
            status,
            claims,
        }
    }

    fn identity_present(&self, identity: &IdentityRef) -> bool {
        self.authorities
            .get(&identity.authority)
            .filter(|s| s.instance.namespace == identity.namespace)
            .is_some_and(|s| s.lifecycles.contains_key(&identity.local_id))
    }

    /// Every identity whose authorities disagree, with its claims.
    pub fn conflicts(&self) -> Vec<ResolutionView> {
        let mut subjects: BTreeSet<IdentityRef> = BTreeSet::new();
        for state in self.authorities.values() {
            for entry in state.entries.values() {
                subjects.insert(IdentityRef::of(&state.instance, entry.local_id));
            }
            for subject in state.assertions.keys() {
                subjects.insert(subject.clone());
            }
        }
        subjects
            .iter()
            .map(|s| self.resolution(s))
            .filter(|v| matches!(v.status, ResolutionStatus::Conflicted { .. }))
            .collect()
    }

    /// Exact recognition over the current generation, reporting every in-scope identity of each
    /// match. This is the substrate check for PH-01; resolution policy belongs to PH-02.
    pub fn acquire_exact(
        &self,
        text: &str,
        request: &ScopeKey,
    ) -> Result<Vec<AcquiredMatch>, LexiconError> {
        let generation = self.current.as_ref().ok_or(LexiconError::NoGeneration)?;
        let chrysalis = generation.chrysalis();
        let matches = dragonfly_alex::scan(
            chrysalis.automaton(),
            chrysalis.inventory(),
            text,
            request,
            IdMode::Stable,
        )
        .map_err(LexiconError::Scan)?;
        matches
            .into_iter()
            .map(|m| {
                let identities = m
                    .entity_ids
                    .iter()
                    .map(|e| IdentityRef::decode(e))
                    .collect::<Result<Vec<_>, _>>()?;
                Ok(AcquiredMatch {
                    source_span: m.source_span,
                    surface_id: m.surface_id,
                    source: m.kind,
                    identities,
                })
            })
            .collect()
    }

    /// Checks the lexicon against its own rules. A failed check names what diverged.
    pub fn verify(&self) -> IntegrityReport {
        let mut checks = Vec::new();
        let mut push = |name: &'static str, passed: bool, detail: String| {
            checks.push(IntegrityCheck {
                name,
                passed,
                detail,
            });
        };

        let snapshot = match self.store.snapshot() {
            Ok(s) => {
                push("store-readable", true, String::new());
                Some(s)
            }
            Err(e) => {
                push("store-readable", false, format!("{e:?}"));
                None
            }
        };
        if let Some(snapshot) = &snapshot {
            match snapshot.check_coherence() {
                Ok(()) => push("store-coherent", true, String::new()),
                Err(e) => push("store-coherent", false, format!("{e:?}")),
            }
        }

        let generation = match &self.current {
            Some(g) => g.clone(),
            None => {
                push(
                    "generation-present",
                    false,
                    "no generation published".into(),
                );
                return IntegrityReport { checks };
            }
        };
        push("generation-present", true, String::new());

        let rederived_pins: Vec<AuthorityPin> = self
            .authorities
            .iter()
            .map(|(id, state)| AuthorityPin {
                authority: id.clone(),
                namespace: state.instance.namespace.clone(),
                revision: state.revision,
                content_digest: state.rederive_content_digest(),
            })
            .collect();
        push(
            "pins-current",
            generation.pins == rederived_pins,
            if generation.pins == rederived_pins {
                String::new()
            } else {
                "an authority advanced or changed since the generation was built".into()
            },
        );
        push(
            "profile-current",
            generation.profile_digest == self.profile.digest(),
            String::new(),
        );

        if let Some(snapshot) = &snapshot {
            let limits = BuildLimits {
                max_surfaces: self.store_limits.max_live_keys,
                ..BuildLimits::CONSUMER
            };
            match Generation::build(snapshot, limits) {
                Ok(rebuilt) => {
                    let same = rebuilt.bundle_digest() == generation.chrysalis.bundle_digest()
                        && rebuilt.inventory_digest() == generation.chrysalis.inventory_digest();
                    push(
                        "chrysalis-rebuild-equal",
                        same,
                        if same {
                            String::new()
                        } else {
                            "store and published bundle disagree".into()
                        },
                    );
                }
                Err(e) => push("chrysalis-rebuild-equal", false, format!("{e:?}")),
            }
            let mut expected = self.expected_inputs();
            let mut actual = snapshot.entries();
            expected.sort_by(|a, b| a.entity_id.cmp(&b.entity_id));
            actual.sort_by(|a, b| a.entity_id.cmp(&b.entity_id));
            let matches = expected == actual;
            push(
                "store-matches-mirror",
                matches,
                if matches {
                    String::new()
                } else {
                    format!(
                        "mirror holds {} entries, store holds {}",
                        expected.len(),
                        actual.len()
                    )
                },
            );
        }

        let anchors = derive_anchors(
            generation.chrysalis.inventory(),
            self.profile.anchor_min_bytes,
        );
        push(
            "anchors-rederived",
            anchors == *generation.anchors(),
            String::new(),
        );

        let refs =
            recognition::derive_refs(generation.chrysalis.inventory(), &self.expected_inputs());
        let refs_digest = compute_refs_digest_btree(&refs);
        let digest = compute_digest_v2(
            &generation.profile_digest,
            &generation.chrysalis,
            &generation.pins,
            &refs_digest,
        );
        push(
            "digest-rederived",
            digest == generation.digest,
            String::new(),
        );

        let quarantined = self.quarantined();
        push(
            "authorities-coherent",
            quarantined.is_empty(),
            quarantined.join(", "),
        );
        let stored_refs = generation
            .ref_index
            .to_btree_map(generation.chrysalis.inventory());
        push("refs-rederived", refs == stored_refs, String::new());
        let governed = self.assertions_governed();
        push(
            "assertions-governed",
            governed.is_ok(),
            governed.err().unwrap_or_default(),
        );
        IntegrityReport { checks }
    }

    /// Authorities whose last change set stopped part-way and that await resynchronisation.
    pub fn quarantined(&self) -> Vec<String> {
        self.authorities
            .iter()
            .filter(|(_, s)| s.quarantine.is_some())
            .map(|(id, _)| id.clone())
            .collect()
    }

    /// The quarantine record of an authority, if any.
    pub fn quarantine_of(&self, authority: &str) -> Option<Quarantine> {
        self.authorities
            .get(authority)
            .and_then(|s| s.quarantine.clone())
    }

    /// Full authoritative resynchronisation (amendment section 6). Rebuilds the store from the other
    /// authorities' mirrors and this authority's snapshot in one atomic bulk pass, replacing the
    /// store and mirror only on success.
    pub fn resynchronise(
        &mut self,
        authority: &dyn IdentityAuthority,
    ) -> Result<LoadReport, LexiconError> {
        let snapshot = authority.snapshot()?;
        let id = snapshot.instance.id.clone();
        let was_quarantined = match self.authorities.get(&id) {
            Some(state) => state.quarantine.is_some(),
            None => return Err(LexiconError::UnknownAuthority(id)),
        };

        let fresh = make_store(self.store_limits)?;
        let other_count: usize = self
            .authorities
            .iter()
            .filter(|(other_id, _)| *other_id != &id)
            .map(|(_, s)| s.entries.len())
            .sum();
        let mut all_inputs: Vec<LexiconInput> =
            Vec::with_capacity(other_count + snapshot.entries.len());
        let mut namespaces: BTreeMap<String, String> = BTreeMap::new();
        for (other_id, state) in &self.authorities {
            if other_id == &id {
                continue;
            }
            namespaces.insert(other_id.clone(), state.instance.namespace.clone());
            for entry in state.entries.values() {
                all_inputs.push(input_for_prefixed(&state.id_prefix, entry, &self.profile).0);
            }
        }

        let (state, target_inputs, mut refusals) =
            prepare_authority_state(&self.profile, &mut namespaces, snapshot)?;
        let identities = state.entries.len();
        let revision = state.revision;
        all_inputs.extend(target_inputs);
        if !all_inputs.is_empty() {
            let report = fresh.bulk_upsert(all_inputs)?;
            if other_count == 0 {
                surface_refusals(&report.refused, &mut refusals)?;
            } else {
                surface_refusals_for_authority(&report.refused, &id, &mut refusals)?;
            }
        }

        self.store = fresh;
        self.publisher = Publisher::new();
        self.authorities.insert(id.clone(), state);
        if was_quarantined {
            self.quarantined_count = self.quarantined_count.saturating_sub(1);
        }
        self.mirror_epoch += 1;
        self.entries_epoch += 1;
        Ok(LoadReport {
            authority: id,
            revision,
            identities,
            refusals,
        })
    }

    fn ensure_coherent(&self, generation: &LexicalGeneration) -> Result<(), LexiconError> {
        if self.quarantined_count > 0 {
            return Err(LexiconError::Quarantined {
                authorities: self.quarantined(),
            });
        }
        if generation.mirror_epoch == self.mirror_epoch {
            return Ok(());
        }
        if generation.pins != self.current_pins() {
            return Err(LexiconError::StaleGeneration);
        }
        Ok(())
    }

    /// Stages 1 to 4 over an explicit generation. Reads only that generation, so results from an
    /// older publication stay valid and reproducible after the mirror has moved on.
    pub fn recognise_in(
        &self,
        generation: &LexicalGeneration,
        text: &str,
        request: &ScopeKey,
        binding: &SourceBinding,
        budget: AcquisitionBudget,
    ) -> Result<Evidence, LexiconError> {
        recognition::recognise(
            generation,
            text,
            request,
            binding,
            self.profile.boundary,
            budget,
        )
        .map_err(LexiconError::Recognition)
    }

    /// Acquisition over the current generation. Refused while any authority is quarantined or the
    /// mirror has moved past the generation.
    pub fn acquire(
        &self,
        text: &str,
        request: &ScopeKey,
        binding: &SourceBinding,
        budget: AcquisitionBudget,
    ) -> Result<Evidence, LexiconError> {
        let generation = self.current.clone().ok_or(LexiconError::NoGeneration)?;
        self.ensure_coherent(&generation)?;
        self.recognise_in(&generation, text, request, binding, budget)
    }

    /// Stage 5 over evidence from the current generation. Resolution is read from the mirror,
    /// which must be coherent with that generation.
    pub fn select(&self, evidence: &Evidence) -> Result<Selection, LexiconError> {
        let generation = self.current.as_ref().ok_or(LexiconError::NoGeneration)?;
        self.ensure_coherent(generation)?;
        if evidence.generation_digest != generation.digest() {
            return Err(LexiconError::StaleGeneration);
        }
        Ok(recognition::select(evidence, |id| {
            self.resolution_status(id)
        }))
    }

    /// The inputs the store should hold, computed from the mirror.
    fn expected_inputs(&self) -> Vec<LexiconInput> {
        let total: usize = self.authorities.values().map(|s| s.entries.len()).sum();
        let mut out = Vec::with_capacity(total);
        for state in self.authorities.values() {
            for entry in state.entries.values() {
                out.push(input_for_prefixed(&state.id_prefix, entry, &self.profile).0);
            }
        }
        out
    }

    fn assertions_governed(&self) -> Result<(), String> {
        for (id, state) in &self.authorities {
            for subject in state.assertions.keys() {
                if subject.authority != *id && !state.governs.contains(&subject.authority) {
                    return Err(format!(
                        "{id} holds an assertion about ungoverned {subject}"
                    ));
                }
            }
        }
        Ok(())
    }
}

/// Applies one change and returns whether the authority's store-facing entry set changed.
fn apply_one(
    store: &LexiconStore,
    profile: &LexicalProfile,
    namespaces: &BTreeMap<String, String>,
    state: &mut AuthorityState,
    change: Change,
    outcomes: &mut Vec<ChangeOutcome>,
) -> Result<bool, LexiconError> {
    match change {
        Change::Upsert(entry) => {
            let local_id = entry.local_id;
            let identity = IdentityRef::of(&state.instance, local_id);
            let (new_input, refused_aliases) =
                input_for_prefixed(&state.id_prefix, &entry, profile);
            for alias in refused_aliases {
                outcomes.push(ChangeOutcome::AliasRefused {
                    identity: identity.clone(),
                    alias,
                    limit: profile.alias_limit,
                });
            }
            let previous = state.entries.get(&local_id).cloned();
            let mut store_changed = false;
            match previous {
                None => {
                    let report = store.upsert(new_input)?;
                    outcomes.push(ChangeOutcome::Recognition {
                        identity: identity.clone(),
                        inserted: report.inserted,
                        removed: report.removed,
                    });
                    surface_refusals(&report.refused, outcomes)?;
                    store_changed = true;
                }
                Some(prev) => {
                    let (prev_input, _) = input_for_prefixed(&state.id_prefix, &prev, profile);
                    if prev_input == new_input {
                        if prev.lifecycle == entry.lifecycle {
                            outcomes.push(ChangeOutcome::Redundant {
                                identity: identity.clone(),
                            });
                        }
                    } else {
                        let old_key = EntryKey {
                            entity_id: encode_with_prefix(&state.id_prefix, local_id),
                            scope: prev_input.scope.clone(),
                        };
                        let same_recognition = prev_input.label == new_input.label
                            && prev_input.aliases == new_input.aliases
                            && prev_input.kind == new_input.kind;
                        let report = store.replace(&old_key, new_input)?;
                        if same_recognition {
                            outcomes.push(ChangeOutcome::Eligibility {
                                identity: identity.clone(),
                            });
                        } else {
                            outcomes.push(ChangeOutcome::Recognition {
                                identity: identity.clone(),
                                inserted: report.inserted,
                                removed: report.removed,
                            });
                        }
                        surface_refusals(&report.refused, outcomes)?;
                        store_changed = true;
                    }
                    if prev.lifecycle != entry.lifecycle {
                        outcomes.push(ChangeOutcome::Lifecycle {
                            identity: identity.clone(),
                            lifecycle: entry.lifecycle,
                        });
                    }
                }
            }
            state.insert_entry(entry);
            Ok(store_changed)
        }
        Change::Withdraw(local_id) => {
            let identity = IdentityRef::of(&state.instance, local_id);
            // The store is changed first, so a failed removal leaves the mirror unchanged (F-A7).
            match state.entries.get(&local_id).cloned() {
                None => {
                    outcomes.push(ChangeOutcome::Redundant { identity });
                    Ok(false)
                }
                Some(prev) => {
                    let (input, _) = input_for_prefixed(&state.id_prefix, &prev, profile);
                    let key = EntryKey {
                        entity_id: encode_with_prefix(&state.id_prefix, local_id),
                        scope: input.scope,
                    };
                    let report = store.remove(&key)?;
                    state.remove_entry(local_id);
                    outcomes.push(ChangeOutcome::Withdrawn {
                        identity,
                        removed: report.removed,
                    });
                    Ok(true)
                }
            }
        }
        Change::Assert(Assertion { subject, claim }) => {
            match validate_assertion(state, namespaces, &subject) {
                Some(reason) => outcomes.push(ChangeOutcome::AssertionRefused { subject, reason }),
                None => {
                    state.insert_assertion(subject.clone(), claim.clone());
                    outcomes.push(ChangeOutcome::Asserted { subject, claim });
                }
            }
            Ok(false)
        }
        Change::Unassert(subject) => {
            if state.remove_assertion(&subject) {
                outcomes.push(ChangeOutcome::Unasserted { subject });
            } else {
                outcomes.push(ChangeOutcome::Redundant { identity: subject });
            }
            Ok(false)
        }
        Change::Govern(list) => {
            let mut governs = BTreeSet::new();
            for token in list {
                validate_token(&token)?;
                governs.insert(token);
            }
            state.governs = governs.clone();
            state.invalidate_meta();
            outcomes.push(ChangeOutcome::Governance {
                governs: governs.into_iter().collect(),
            });
            Ok(false)
        }
    }
}
