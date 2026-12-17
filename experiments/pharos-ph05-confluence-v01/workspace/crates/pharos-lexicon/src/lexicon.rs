//! The living lexicon (PH-01, PH-02, PH-03): single authoritative mirror backed by either
//! legacy Chrysalis (`v1`/`v2`) or Pharos-owned generalized literal admission (`v3`), publishing
//! unified immutable generations for exact, structural, and approximate recognition.

use crate::authority::{
    Assertion, AuthorityCapability, AuthorityChangeSet, AuthorityEntry, AuthorityError,
    AuthoritySnapshot, CanonicalHop, CanonicalResolution, Change, Claim, DanglingReason,
    IdentityAuthority, IdentityLifecycleState, Lifecycle, UnknownLifecycleReason,
};
use crate::eyes::{
    compose_exact_structural, redact_exact_evidence, run_approximate, run_structural_over_regions,
    AccessPolicy, AccessState, AcquisitionMode, ApproximateBuildMetrics, ApproximateEvidence,
    ApproximatePopulation, ApproximateQuerySpec, CompoundWitness, CompoundWitnessKind,
    CooperationPolicy, Currentness, ExactToStructuralPolicy, MechanismDecision, PermissiveAccess,
    RecruitmentReceipt, StructuralEvidence, StructuralProgramSet, StructuralRuleSpec,
    StructuralToApproxPolicy, StructuralVocabulary, ThreeEyesResult, WitnessProvenance,
};
use crate::generalized::{collect_expected_patterns, GeneralizedStore};
use crate::generation::{
    claim_bytes_vec, compute_digest_v2_from_parts, compute_refs_digest_btree, derive_anchors,
    hash_to_u64x4, identity_bytes_vec, put_scope_bin, put_u64x4, put_vec, xor_u64x4, AuthorityPin,
    FnvMap, GenerationBackend, LexicalGeneration, SurfaceRefIndex,
};
use crate::identity::{
    validate_token, AuthorityInstance, IdentityError, IdentityRef, FIELD_SEPARATOR,
};
use crate::profile::{AdmissionPolicy, LexicalProfile, ProfileError};
use crate::recognition::{
    self, AcquisitionBudget, Eligibility, Evidence, PreparedSource, RecognitionError, Selection,
    SourceBinding,
};
use dragonfly_alex::{EntityKind, IdMode, LexiconInput, Refusal, ScopeKey, SurfaceSource};
use dragonfly_chrysalis::generation::{
    BuildFailure, BuildLimits, Generation, PublishDecision, Publisher,
};
use dragonfly_chrysalis::{EntryKey, LexiconStore, MutationReport, StoreError, StoreLimits};
use dragonfly_nfa::{
    CompileError as NfaCompileError, CompileLimits, ScanError as NfaScanError, ScanLimits,
};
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
    StructuralCompile(NfaCompileError),
    StructuralScan(NfaScanError),
    Approximate(String),
    NoStructuralProgram,
    NoGeneration,
    Quarantined {
        authorities: Vec<String>,
    },
    StaleGeneration,
    Recognition(RecognitionError),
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
            LexiconError::AlreadyRegistered(id) => {
                write!(f, "authority {id:?} is already registered")
            }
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
            LexiconError::StructuralCompile(e) => write!(f, "structural compile: {e}"),
            LexiconError::StructuralScan(e) => write!(f, "structural scan: {e}"),
            LexiconError::Approximate(e) => write!(f, "approximate: {e}"),
            LexiconError::NoStructuralProgram => write!(f, "no structural rules registered"),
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

impl From<NfaCompileError> for LexiconError {
    fn from(e: NfaCompileError) -> Self {
        LexiconError::StructuralCompile(e)
    }
}

impl From<NfaScanError> for LexiconError {
    fn from(e: NfaScanError) -> Self {
        LexiconError::StructuralScan(e)
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AssertionRefusal {
    UngovernedAuthority { authority: String },
    UnregisteredAuthority { authority: String },
    NamespaceMismatch { expected: String, got: String },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ChangeOutcome {
    Recognition {
        identity: IdentityRef,
        inserted: usize,
        removed: usize,
    },
    Eligibility {
        identity: IdentityRef,
    },
    Lifecycle {
        identity: IdentityRef,
        lifecycle: Lifecycle,
    },
    Withdrawn {
        identity: IdentityRef,
        removed: usize,
    },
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
    AliasRefused {
        identity: IdentityRef,
        alias: String,
        limit: usize,
    },
    SurfaceRefused {
        identity: IdentityRef,
        surface: String,
        refusal: Refusal,
    },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ChangeReport {
    pub authority: String,
    pub from_revision: u64,
    pub to_revision: u64,
    pub outcomes: Vec<ChangeOutcome>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LoadReport {
    pub authority: String,
    pub revision: u64,
    pub identities: usize,
    pub refusals: Vec<ChangeOutcome>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ResolutionStatus {
    Live,
    Folded {
        into: IdentityRef,
    },
    DanglingTarget {
        into: IdentityRef,
    },
    Conflicted {
        targets: Vec<IdentityRef>,
        own_live: bool,
    },
    Absent,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ClaimRecord {
    pub asserter: String,
    pub target: IdentityRef,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ResolutionView {
    pub subject: IdentityRef,
    pub status: ResolutionStatus,
    pub claims: Vec<ClaimRecord>,
}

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

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Quarantine {
    pub from_revision: u64,
    pub failed_position: usize,
    pub cause: String,
}

/// Observable reuse metrics across generations and mutations (`PH-03D` sec 15).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct ReuseMetrics {
    pub publications_built: u64,
    pub aho_compilations: u64,
    pub aho_reuses: u64,
    pub structural_compilations: u64,
    pub structural_reuses: u64,
    pub resynchronisations: u64,
}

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

#[derive(Clone, Debug)]
struct AuthorityState {
    quarantine: Option<Quarantine>,
    instance: AuthorityInstance,
    id_prefix: String,
    revision: u64,
    governs: BTreeSet<String>,
    entries: BTreeMap<u64, AuthorityEntry>,
    lifecycles: FnvMap<u64, Lifecycle>,
    complex_entry_count: usize,
    assertions: BTreeMap<IdentityRef, Claim>,
    entries_xor: [u64; 4],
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
                    profile,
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

fn make_legacy_store(store_limits: StoreLimits) -> Result<LexiconStore, StoreError> {
    let internal_limits = StoreLimits {
        max_live_keys: store_limits.max_live_keys,
        max_bulk_keys: store_limits.max_live_keys.max(store_limits.max_bulk_keys),
    };
    let fst_opts = FstConfigOptions::new()
        .with_rebuild_adds_count(store_limits.max_live_keys.saturating_add(1).max(10_000));
    LexiconStore::with_limits(Some(fst_opts), internal_limits)
}

enum LexiconBackend {
    Legacy {
        store: LexiconStore,
        publisher: Publisher,
    },
    Generalized {
        store: GeneralizedStore,
    },
}

impl LexiconBackend {
    fn new(profile: &LexicalProfile, store_limits: StoreLimits) -> Result<Self, StoreError> {
        match profile.admission {
            AdmissionPolicy::LegacyAlex4 => Ok(Self::Legacy {
                store: make_legacy_store(store_limits)?,
                publisher: Publisher::new(),
            }),
            AdmissionPolicy::Generalized => Ok(Self::Generalized {
                store: GeneralizedStore::new(store_limits)?,
            }),
        }
    }

    fn bulk_upsert(
        &mut self,
        inputs: Vec<LexiconInput>,
        profile: &LexicalProfile,
    ) -> Result<MutationReport, StoreError> {
        match self {
            LexiconBackend::Legacy { store, .. } => store.bulk_upsert(inputs),
            LexiconBackend::Generalized { store } => store.bulk_upsert(inputs, profile),
        }
    }

    fn upsert(
        &mut self,
        input: LexiconInput,
        profile: &LexicalProfile,
    ) -> Result<MutationReport, StoreError> {
        match self {
            LexiconBackend::Legacy { store, .. } => store.upsert(input),
            LexiconBackend::Generalized { store } => store.upsert(input, profile),
        }
    }

    fn replace(
        &mut self,
        old_key: &EntryKey,
        input: LexiconInput,
        profile: &LexicalProfile,
    ) -> Result<MutationReport, StoreError> {
        match self {
            LexiconBackend::Legacy { store, .. } => store.replace(old_key, input),
            LexiconBackend::Generalized { store } => store.replace(old_key, input, profile),
        }
    }

    fn remove(&mut self, key: &EntryKey) -> Result<MutationReport, StoreError> {
        match self {
            LexiconBackend::Legacy { store, .. } => store.remove(key),
            LexiconBackend::Generalized { store } => store.remove(key),
        }
    }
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

/// The living lexicon & Three Eyes coordinator.
pub struct PharosLexicon {
    profile: LexicalProfile,
    backend: LexiconBackend,
    store_limits: StoreLimits,
    authorities: BTreeMap<String, AuthorityState>,
    structural: Option<Arc<StructuralProgramSet>>,
    next_publication: u64,
    store_incarnation: u64,
    mirror_epoch: u64,
    entries_epoch: u64,
    quarantined_count: usize,
    reuse_metrics: ReuseMetrics,
    current: Option<Arc<LexicalGeneration>>,
}

impl PharosLexicon {
    /// A lexicon with consumer store limits (200,000 live keys, 4,096 public batch contract).
    pub fn new(profile: LexicalProfile) -> Result<Self, LexiconError> {
        Self::with_store_limits(profile, StoreLimits::CONSUMER)
    }

    /// A lexicon with explicit store limits.
    pub fn with_store_limits(
        profile: LexicalProfile,
        store_limits: StoreLimits,
    ) -> Result<Self, LexiconError> {
        profile.validate()?;
        let backend = LexiconBackend::new(&profile, store_limits)?;
        Ok(Self {
            profile,
            backend,
            store_limits,
            authorities: BTreeMap::new(),
            structural: None,
            next_publication: 1,
            store_incarnation: 1,
            mirror_epoch: 1,
            entries_epoch: 1,
            quarantined_count: 0,
            reuse_metrics: ReuseMetrics::default(),
            current: None,
        })
    }

    pub fn profile(&self) -> &LexicalProfile {
        &self.profile
    }

    pub fn store_limits(&self) -> StoreLimits {
        self.store_limits
    }

    pub fn store_incarnation(&self) -> u64 {
        self.store_incarnation
    }

    pub fn reuse_metrics(&self) -> ReuseMetrics {
        self.reuse_metrics
    }

    /// Legacy store audit accessor (returns `Some` on `v1`/`v2` Chrysalis backend).
    #[doc(hidden)]
    pub fn store_for_audit(&self) -> &LexiconStore {
        match &self.backend {
            LexiconBackend::Legacy { store, .. } => store,
            LexiconBackend::Generalized { .. } => {
                panic!("store_for_audit() applies to LegacyAlex4 backend; use store_live_keys() on Generalized")
            }
        }
    }

    pub fn store_live_keys(&self) -> usize {
        match &self.backend {
            LexiconBackend::Legacy { store, .. } => {
                store.snapshot().map(|s| s.entries().len()).unwrap_or(0)
            }
            LexiconBackend::Generalized { store } => store.live_surface_count(),
        }
    }

    /// Compiles and attaches bounded Thompson structural rules (`Eye II`) independently of the
    /// lexical surface store (`PH-03D` sec 15: unchanged digests reuse the existing program).
    pub fn set_structural_rules(
        &mut self,
        vocabulary: Arc<StructuralVocabulary>,
        specs: Vec<StructuralRuleSpec>,
        limits: CompileLimits,
    ) -> Result<&Arc<StructuralProgramSet>, LexiconError> {
        let compiled = StructuralProgramSet::compile(vocabulary, specs, &limits)?;
        if let Some(existing) = &self.structural {
            if existing.digest() == compiled.digest() {
                self.reuse_metrics.structural_reuses += 1;
                return Ok(self.structural.as_ref().expect("set"));
            }
        }
        self.reuse_metrics.structural_compilations += 1;
        let arc = Arc::new(compiled);
        self.structural = Some(Arc::clone(&arc));
        self.mirror_epoch += 1;
        Ok(self.structural.as_ref().expect("set"))
    }

    pub fn structural_programs(&self) -> Option<&Arc<StructuralProgramSet>> {
        self.structural.as_ref()
    }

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
            let report = self.backend.bulk_upsert(inputs, &self.profile)?;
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
                &mut self.backend,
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

    /// Publishes a coherent immutable [`LexicalGeneration`], reusing unchanged recognition
    /// automata, structural programs, anchors, and lazy approximate indices where dependencies agree.
    pub fn build_generation(&mut self) -> Result<Arc<LexicalGeneration>, LexiconError> {
        if self.quarantined_count > 0 {
            return Err(LexiconError::Quarantined {
                authorities: self.quarantined(),
            });
        }

        let limits = BuildLimits {
            max_surfaces: self.store_limits.max_live_keys,
            ..BuildLimits::CONSUMER
        };
        let profile = &self.profile;
        let (backend, inv_digest, bundle_digest, surface_count, automaton_reused, backend_same_ptr) =
            match &mut self.backend {
                LexiconBackend::Legacy { store, publisher } => {
                    let snapshot = store.snapshot()?;
                    let previous = publisher.current();
                    let reuse_prior = previous.as_deref().or_else(|| {
                        self.current
                            .as_ref()
                            .and_then(|g| g.try_chrysalis().map(|c| c.as_ref()))
                    });
                    let candidate = match reuse_prior {
                        Some(prior) => Generation::build_reusing(&snapshot, limits, prior),
                        None => Generation::build(&snapshot, limits),
                    }
                    .map_err(LexiconError::Build)?;
                    let expected = previous.as_ref().map(|g| g.publication_id());
                    match publisher.publish(candidate, expected) {
                        PublishDecision::Published { .. } | PublishDecision::Redundant { .. } => {}
                        other => return Err(LexiconError::Publication(format!("{other:?}"))),
                    }
                    let chrysalis = publisher
                        .current()
                        .ok_or_else(|| LexiconError::Publication("nothing published".into()))?;
                    let inv_d = chrysalis.inventory_digest();
                    let bun_d = chrysalis.bundle_digest();
                    let sc = chrysalis.surface_count();
                    let reused = chrysalis.automaton_reused();
                    let same_ptr = self
                        .current
                        .as_ref()
                        .and_then(|g| g.try_chrysalis())
                        .is_some_and(|prev| Arc::ptr_eq(&chrysalis, prev));
                    (
                        GenerationBackend::LegacyChrysalis(chrysalis),
                        inv_d,
                        bun_d,
                        sc,
                        reused,
                        same_ptr,
                    )
                }
                LexiconBackend::Generalized { store } => {
                    let bundle = match self.current.as_ref().and_then(|cur| {
                        if self.entries_epoch == cur.entries_epoch && cur.profile == *profile {
                            cur.try_generalized()
                        } else {
                            None
                        }
                    }) {
                        Some(prior) => Arc::new(crate::generalized::GeneralizedBundle {
                            profile: prior.profile.clone(),
                            kernel_limits: prior.kernel_limits,
                            surface_count: prior.surface_count,
                            inventory_digest: prior.inventory_digest,
                            bundle_digest: prior.bundle_digest,
                            automaton_reused: true,
                            automaton: Arc::clone(&prior.automaton),
                            inventory: Arc::clone(&prior.inventory),
                            phrase_excluded: Arc::clone(&prior.phrase_excluded),
                        }),
                        None => {
                            let prior = self
                                .current
                                .as_ref()
                                .and_then(|g| g.try_generalized().map(|b| b.as_ref()));
                            Arc::new(
                                store
                                    .build_bundle(profile, limits, prior)
                                    .map_err(LexiconError::Build)?,
                            )
                        }
                    };
                    let inv_d = bundle.inventory_digest;
                    let bun_d = bundle.bundle_digest;
                    let sc = bundle.surface_count;
                    let reused = bundle.automaton_reused;
                    let same_ptr = self
                        .current
                        .as_ref()
                        .and_then(|g| g.try_generalized())
                        .is_some_and(|prev| prev.bundle_digest == bun_d);
                    (
                        GenerationBackend::Generalized(bundle),
                        inv_d,
                        bun_d,
                        sc,
                        reused,
                        same_ptr,
                    )
                }
            };

        if automaton_reused {
            self.reuse_metrics.aho_reuses += 1;
        } else {
            self.reuse_metrics.aho_compilations += 1;
        }

        let pins = self.current_pins_mut();
        let profile_digest = self.profile.digest();

        let (anchors, ref_index, approximate) = match &self.current {
            Some(current) if backend_same_ptr && self.entries_epoch == current.entries_epoch => (
                Arc::clone(&current.anchors),
                Arc::clone(&current.ref_index),
                Arc::clone(&current.approximate),
            ),
            maybe_current => {
                let anchors = match maybe_current {
                    Some(cur) if cur.inventory_digest() == inv_digest => Arc::clone(&cur.anchors),
                    _ => Arc::new(OnceLock::new()),
                };
                let approximate = match maybe_current {
                    Some(cur)
                        if cur.inventory_digest() == inv_digest
                            && self.entries_epoch == cur.entries_epoch =>
                    {
                        Arc::clone(&cur.approximate)
                    }
                    _ => Arc::new(OnceLock::new()),
                };

                let inv = match &backend {
                    GenerationBackend::LegacyChrysalis(c) => c.inventory().as_ref(),
                    GenerationBackend::Generalized(b) => b.inventory.as_ref(),
                };
                let all_simple = self
                    .authorities
                    .values()
                    .all(|s| s.complex_entry_count == 0);
                let ref_index = if all_simple {
                    match recognition::try_build_ref_index_from_buckets(inv) {
                        Some(idx) => Arc::new(idx),
                        None => self.build_ref_index_general(inv),
                    }
                } else {
                    self.build_ref_index_general(inv)
                };
                (anchors, ref_index, approximate)
            }
        };

        let structural_digest = self.structural.as_ref().map(|s| s.digest());
        if self.structural.is_some() {
            if let Some(cur) = &self.current {
                if cur.structural.as_ref().map(|s| s.digest()) == structural_digest {
                    self.reuse_metrics.structural_reuses += 1;
                }
            }
        }

        let digest = compute_digest_v2_from_parts(
            &profile_digest,
            &bundle_digest,
            &inv_digest,
            surface_count,
            &pins,
            &ref_index.refs_digest,
            structural_digest,
        );

        if let Some(current) = &self.current {
            if current.digest == digest && current.store_incarnation == self.store_incarnation {
                return Ok(Arc::clone(current));
            }
        }

        let generation = Arc::new(LexicalGeneration {
            publication: self.next_publication,
            store_incarnation: self.store_incarnation,
            profile: self.profile.clone(),
            profile_digest,
            pins,
            backend,
            anchor_min_bytes: self.profile.anchor_min_bytes,
            anchors,
            ref_index,
            structural: self.structural.clone(),
            approximate,
            canonical_seal: Arc::new(OnceLock::new()),
            mirror_epoch: self.mirror_epoch,
            entries_epoch: self.entries_epoch,
            digest,
        });
        self.next_publication += 1;
        self.reuse_metrics.publications_built += 1;
        self.current = Some(Arc::clone(&generation));
        Ok(generation)
    }

    fn build_ref_index_general(
        &mut self,
        inventory: &dragonfly_alex::Inventory,
    ) -> Arc<SurfaceRefIndex> {
        let profile = &self.profile;
        for state in self.authorities.values_mut() {
            state.ensure_plans(profile);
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

    #[inline]
    pub(crate) fn resolution_status(&self, subject: &IdentityRef) -> ResolutionStatus {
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

    pub fn authority_revision(&self, authority_id: &str) -> Option<u64> {
        self.authorities.get(authority_id).map(|s| s.revision)
    }

    /// Inspects the single-hop lifecycle state of `subject`, distinguishing `Live`, `Folded`,
    /// `Withdrawn`, `Conflicted`, `Dangling`, `Missing`, and `Unknown` (`PH-04B` sec 8).
    ///
    /// Never manufactures synthetic tombstones for `OmissionOnly` authorities: if an omission-only
    /// authority omits `subject`, Pharos reports `Unknown(OmissionCannotDistinguishWithdrawal)`
    /// rather than guessing `Withdrawn`.
    pub fn inspect_identity_lifecycle(
        &self,
        subject: &IdentityRef,
        external_subject: Option<&dyn IdentityAuthority>,
        external_target: Option<&dyn IdentityAuthority>,
    ) -> IdentityLifecycleState {
        let own = self
            .authorities
            .get(&subject.authority)
            .filter(|s| s.instance.namespace == subject.namespace);
        let Some(state) = own else {
            if let Some(ext) = external_subject {
                if ext.instance().id == subject.authority
                    && ext.instance().namespace == subject.namespace
                {
                    return match ext.is_explicitly_withdrawn(subject.local_id) {
                        Ok(true) => IdentityLifecycleState::Withdrawn {
                            by_authority: subject.authority.clone(),
                            authority_revision: 0,
                        },
                        Ok(false) => match ext.capability() {
                            AuthorityCapability::ExplicitWithdrawals => {
                                IdentityLifecycleState::Missing
                            }
                            AuthorityCapability::OmissionOnly => IdentityLifecycleState::Unknown(
                                UnknownLifecycleReason::OmissionCannotDistinguishWithdrawal,
                            ),
                        },
                        Err(e) => IdentityLifecycleState::Unknown(
                            UnknownLifecycleReason::AuthorityUnavailable(e.to_string()),
                        ),
                    };
                }
            }
            return IdentityLifecycleState::Unknown(UnknownLifecycleReason::AuthorityUnregistered);
        };

        let own_lifecycle = state.lifecycles.get(&subject.local_id).copied();
        if own_lifecycle.is_none() {
            if let Some(ext) = external_subject {
                if ext.instance().id == subject.authority
                    && ext.instance().namespace == subject.namespace
                {
                    return match ext.is_explicitly_withdrawn(subject.local_id) {
                        Ok(true) => IdentityLifecycleState::Withdrawn {
                            by_authority: subject.authority.clone(),
                            authority_revision: state.revision,
                        },
                        Ok(false) => match ext.capability() {
                            AuthorityCapability::ExplicitWithdrawals => {
                                IdentityLifecycleState::Missing
                            }
                            AuthorityCapability::OmissionOnly => IdentityLifecycleState::Unknown(
                                UnknownLifecycleReason::OmissionCannotDistinguishWithdrawal,
                            ),
                        },
                        Err(e) => IdentityLifecycleState::Unknown(
                            UnknownLifecycleReason::AuthorityUnavailable(e.to_string()),
                        ),
                    };
                }
            }
            return IdentityLifecycleState::Unknown(
                UnknownLifecycleReason::OmissionCannotDistinguishWithdrawal,
            );
        }

        let view = self.resolution(subject);
        match view.status {
            ResolutionStatus::Live => IdentityLifecycleState::Live,
            ResolutionStatus::Folded { into } => {
                if into == *subject {
                    IdentityLifecycleState::Dangling {
                        into,
                        reason: DanglingReason::CycleDetected,
                    }
                } else {
                    IdentityLifecycleState::Folded { into }
                }
            }
            ResolutionStatus::Conflicted { targets, own_live } => {
                IdentityLifecycleState::Conflicted { targets, own_live }
            }
            ResolutionStatus::DanglingTarget { into } => {
                let reason = if into == *subject {
                    DanglingReason::CycleDetected
                } else if let Some(ext_t) = external_target {
                    if ext_t.instance().id == into.authority
                        && ext_t.instance().namespace == into.namespace
                    {
                        match ext_t.is_explicitly_withdrawn(into.local_id) {
                            Ok(true) => DanglingReason::TargetWithdrawn,
                            Ok(false) | Err(_) => DanglingReason::TargetMissing,
                        }
                    } else {
                        DanglingReason::TargetMissing
                    }
                } else {
                    DanglingReason::TargetMissing
                };
                IdentityLifecycleState::Dangling { into, reason }
            }
            ResolutionStatus::Absent => IdentityLifecycleState::Missing,
        }
    }

    /// Bounded canonical resolution across multi-step fold chains (`PH-04B` sec 10-11).
    ///
    /// Enforces `max_hops`, detects cycles explicitly, refuses insertion-order tie-breaking on
    /// conflicts, and never resurrects an absorbed identity when a merge target disappears or is
    /// withdrawn.
    pub fn resolve_canonical_identity(
        &self,
        subject: &IdentityRef,
        max_hops: usize,
        external_authorities: &BTreeMap<String, &dyn IdentityAuthority>,
    ) -> CanonicalResolution {
        let mut current = subject.clone();
        let mut visited = BTreeSet::new();
        let mut hops = Vec::new();

        loop {
            let ext_subj = external_authorities.get(&current.authority).copied();
            let pre_view = self.resolution(&current);
            let ext_tgt = match &pre_view.status {
                ResolutionStatus::Folded { into } | ResolutionStatus::DanglingTarget { into } => {
                    external_authorities.get(&into.authority).copied()
                }
                _ => None,
            };
            let state = self.inspect_identity_lifecycle(&current, ext_subj, ext_tgt);
            match state {
                IdentityLifecycleState::Live => {
                    return CanonicalResolution::Resolved {
                        original: subject.clone(),
                        canonical: current,
                        hops,
                    };
                }
                IdentityLifecycleState::Conflicted { targets, own_live } => {
                    return CanonicalResolution::Ambiguous {
                        original: subject.clone(),
                        targets,
                        own_live,
                    };
                }
                IdentityLifecycleState::Folded { into } => {
                    if !visited.insert(current.clone())
                        || visited.contains(&into)
                        || into == current
                    {
                        return CanonicalResolution::Blocked {
                            original: subject.clone(),
                            failing_identity: into.clone(),
                            state: IdentityLifecycleState::Dangling {
                                into,
                                reason: DanglingReason::CycleDetected,
                            },
                            hops,
                        };
                    }
                    if hops.len() >= max_hops {
                        return CanonicalResolution::Blocked {
                            original: subject.clone(),
                            failing_identity: current.clone(),
                            state: IdentityLifecycleState::Dangling {
                                into,
                                reason: DanglingReason::HopLimitExceeded { max_hops },
                            },
                            hops,
                        };
                    }
                    let via_authority = current.authority.clone();
                    let rev = self.authority_revision(&via_authority).unwrap_or(0);
                    hops.push(CanonicalHop {
                        identity: into.clone(),
                        via_authority,
                        authority_revision: rev,
                    });
                    current = into;
                }
                other => {
                    return CanonicalResolution::Blocked {
                        original: subject.clone(),
                        failing_identity: current,
                        state: other,
                        hops,
                    };
                }
            }
        }
    }

    pub fn acquire_exact(
        &self,
        text: &str,
        request: &ScopeKey,
    ) -> Result<Vec<AcquiredMatch>, LexiconError> {
        let generation = self.current.as_ref().ok_or(LexiconError::NoGeneration)?;
        let matches = dragonfly_alex::scan(
            generation.automaton(),
            generation.inventory(),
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

    /// Checks whether external `IdentityAuthority` instances have advanced beyond Pharos's pinned
    /// mirror revisions (`PH-03B` sec 6.1).
    pub fn verify_currency(
        &self,
        authorities: &[&dyn IdentityAuthority],
    ) -> Result<Currentness, LexiconError> {
        if self.quarantined_count > 0 {
            return Err(LexiconError::Quarantined {
                authorities: self.quarantined(),
            });
        }
        for ext in authorities {
            let id = ext.instance().id.clone();
            let pinned = self
                .authorities
                .get(&id)
                .ok_or_else(|| LexiconError::UnknownAuthority(id.clone()))?
                .revision;
            let changes = ext.changes_since(pinned)?;
            if changes.to_revision > pinned {
                return Ok(Currentness::ExternallySuperseded {
                    authority: id,
                    pinned_revision: pinned,
                    actual_revision: changes.to_revision,
                });
            }
        }
        Ok(Currentness::Current)
    }

    /// Computes a full ordered cryptographic seal over the complete mirror + current generation at
    /// a durable export/verification boundary (`PH-03B` sec 6.3).
    pub fn canonical_export_seal(&self) -> Result<[u8; 32], LexiconError> {
        let generation = self.current.as_ref().ok_or(LexiconError::NoGeneration)?;
        self.ensure_coherent(generation)?;
        let mut h = blake3::Hasher::new();
        h.update(b"pharos.mirror-export-canonical-seal/v3\0");
        h.update(&generation.canonical_seal());
        h.update(&(self.authorities.len() as u64).to_le_bytes());
        let mut scratch = Vec::with_capacity(128);
        for (id, state) in &self.authorities {
            h.update(&(id.len() as u64).to_le_bytes());
            h.update(id.as_bytes());
            h.update(&state.revision.to_le_bytes());
            h.update(&(state.entries.len() as u64).to_le_bytes());
            for e in state.entries.values() {
                let d = entry_digest(e, &mut scratch);
                for w in d {
                    h.update(&w.to_le_bytes());
                }
            }
        }
        Ok(*h.finalize().as_bytes())
    }

    /// Checks the lexicon against all integrity rules (supporting both `LegacyChrysalis` and
    /// `Generalized` backends).
    pub fn verify(&self) -> IntegrityReport {
        let mut checks = Vec::new();
        let mut push = |name: &'static str, passed: bool, detail: String| {
            checks.push(IntegrityCheck {
                name,
                passed,
                detail,
            });
        };

        let generation = match &self.current {
            Some(g) => g.clone(),
            None => {
                match &self.backend {
                    LexiconBackend::Legacy { store, .. } => match store.snapshot() {
                        Ok(s) => {
                            push("store-readable", true, String::new());
                            match s.check_coherence() {
                                Ok(()) => push("store-coherent", true, String::new()),
                                Err(e) => push("store-coherent", false, format!("{e:?}")),
                            }
                        }
                        Err(e) => push("store-readable", false, format!("{e:?}")),
                    },
                    LexiconBackend::Generalized { store } => {
                        let ok = store
                            .fst_len()
                            .is_ok_and(|n| n == store.live_surface_count());
                        push("store-readable", true, String::new());
                        push("store-coherent", ok, String::new());
                    }
                }
                push(
                    "generation-present",
                    false,
                    "no generation published".into(),
                );
                return IntegrityReport { checks };
            }
        };

        let expected_inputs = self.expected_inputs();
        match &self.backend {
            LexiconBackend::Legacy { store, .. } => {
                let snapshot = match store.snapshot() {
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
                push("generation-present", true, String::new());
                if let Some(snapshot) = &snapshot {
                    let limits = BuildLimits {
                        max_surfaces: self.store_limits.max_live_keys,
                        ..BuildLimits::CONSUMER
                    };
                    match Generation::build(snapshot, limits) {
                        Ok(rebuilt) => {
                            let same = rebuilt.bundle_digest() == generation.bundle_digest()
                                && rebuilt.inventory_digest() == generation.inventory_digest();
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
                    let mut exp = expected_inputs.clone();
                    let mut act = snapshot.entries();
                    exp.sort_by(|a, b| a.entity_id.cmp(&b.entity_id));
                    act.sort_by(|a, b| a.entity_id.cmp(&b.entity_id));
                    let matches = exp == act;
                    push(
                        "store-matches-mirror",
                        matches,
                        if matches {
                            String::new()
                        } else {
                            format!(
                                "mirror holds {} entries, store holds {}",
                                exp.len(),
                                act.len()
                            )
                        },
                    );
                }
            }
            LexiconBackend::Generalized { store } => {
                let expected_patterns = collect_expected_patterns(&expected_inputs, &self.profile);
                let fst_len = store.fst_len();
                let readable = fst_len.is_ok();
                push("store-readable", readable, String::new());
                let coherent = fst_len.is_ok_and(|n| {
                    n == store.live_surface_count()
                        && n == expected_patterns.len()
                        && expected_patterns
                            .iter()
                            .all(|p| store.fst_contains(p).unwrap_or(false))
                });
                push("store-coherent", coherent, String::new());
                push("generation-present", true, String::new());
                let matches = generation.inventory().surfaces.len() == expected_patterns.len();
                push("store-matches-mirror", matches, String::new());
            }
        }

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

        let anchors = derive_anchors(generation.inventory(), self.profile.anchor_min_bytes);
        push(
            "anchors-rederived",
            anchors == *generation.anchors(),
            String::new(),
        );

        let refs =
            recognition::derive_refs(generation.inventory(), &expected_inputs, &self.profile);
        let refs_digest = compute_refs_digest_btree(&refs);
        let digest = compute_digest_v2_from_parts(
            &generation.profile_digest,
            &generation.bundle_digest(),
            &generation.inventory_digest(),
            generation.surface_count(),
            &generation.pins,
            &refs_digest,
            generation.structural.as_ref().map(|s| s.digest()),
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
        let stored_refs = generation.ref_index.to_btree_map(generation.inventory());
        push("refs-rederived", refs == stored_refs, String::new());
        let governed = self.assertions_governed();
        push(
            "assertions-governed",
            governed.is_ok(),
            governed.err().unwrap_or_default(),
        );
        IntegrityReport { checks }
    }

    pub fn quarantined(&self) -> Vec<String> {
        self.authorities
            .iter()
            .filter(|(_, s)| s.quarantine.is_some())
            .map(|(id, _)| id.clone())
            .collect()
    }

    pub fn quarantine_of(&self, authority: &str) -> Option<Quarantine> {
        self.authorities
            .get(authority)
            .and_then(|s| s.quarantine.clone())
    }

    /// Atomic resynchronisation preserving previous store/publisher/mirror on any failure (`S-20`).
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

        let mut fresh_backend = LexiconBackend::new(&self.profile, self.store_limits)?;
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
            let report = fresh_backend.bulk_upsert(all_inputs, &self.profile)?;
            if other_count == 0 {
                surface_refusals(&report.refused, &mut refusals)?;
            } else {
                surface_refusals_for_authority(&report.refused, &id, &mut refusals)?;
            }
        }

        self.backend = fresh_backend;
        self.store_incarnation += 1;
        self.reuse_metrics.resynchronisations += 1;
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
        if generation.store_incarnation != self.store_incarnation {
            return Err(LexiconError::StaleGeneration);
        }
        if generation.mirror_epoch == self.mirror_epoch {
            return Ok(());
        }
        if generation.pins != self.current_pins() {
            return Err(LexiconError::StaleGeneration);
        }
        Ok(())
    }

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
            generation.boundary_policy(),
            budget,
        )
        .map_err(LexiconError::Recognition)
    }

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

    /// Access-controlled Stage 5 selection (`PH-03H` sec 34).
    pub fn select_with_access(
        &self,
        evidence: &Evidence,
        request: &ScopeKey,
        access: &dyn AccessPolicy,
    ) -> Result<(Selection, bool), LexiconError> {
        let generation = self.current.as_ref().ok_or(LexiconError::NoGeneration)?;
        self.ensure_coherent(generation)?;
        if evidence.generation_digest != generation.digest() {
            return Err(LexiconError::StaleGeneration);
        }
        let (redacted, did_redact) = redact_exact_evidence(evidence.clone(), access, request);
        let sel = recognition::select(&redacted, |id| self.resolution_status(id));
        Ok((sel, did_redact))
    }

    /// Prepares a reusable shared source once under the lexicon's current profile.
    pub fn prepare_source(
        &self,
        text: &str,
        binding: SourceBinding,
        budget: AcquisitionBudget,
    ) -> Result<PreparedSource, LexiconError> {
        PreparedSource::prepare_checked(text, &self.profile, binding, budget)
            .map_err(LexiconError::Recognition)
    }

    /// Runs Eye II (Thompson structural recognition) independently over a prepared source.
    pub fn acquire_structural(
        &self,
        prepared: &PreparedSource,
        binding: &SourceBinding,
        limits: &ScanLimits,
    ) -> Result<StructuralEvidence, LexiconError> {
        let generation = self.current.as_ref().ok_or(LexiconError::NoGeneration)?;
        self.ensure_coherent(generation)?;
        let programs = generation
            .structural_programs()
            .ok_or(LexiconError::NoStructuralProgram)?;
        Ok(crate::eyes::run_structural(
            generation, programs, prepared, binding, None, limits,
        )?)
    }

    /// Runs Eye III (Levenshtein / OSA approximate recognition) for one explicit query without
    /// modifying any authority or inventing aliases.
    pub fn acquire_approximate(
        &self,
        spec: &ApproximateQuerySpec,
        population: ApproximatePopulation,
    ) -> Result<ApproximateEvidence, LexiconError> {
        let generation = self.current.as_ref().ok_or(LexiconError::NoGeneration)?;
        self.ensure_coherent(generation)?;
        let (ev, _, _) = run_approximate(generation, spec, population, &PermissiveAccess)
            .map_err(LexiconError::Approximate)?;
        Ok(ev)
    }

    /// Unified Three Eyes entrypoint over the current coherent generation.
    pub fn acquire_with_mode(
        &self,
        prepared: &PreparedSource,
        request: &ScopeKey,
        binding: &SourceBinding,
        mode: AcquisitionMode,
    ) -> Result<ThreeEyesResult, LexiconError> {
        self.acquire_with_access(prepared, request, binding, mode, &PermissiveAccess)
    }

    /// Access-enforced Three Eyes entrypoint over the current coherent generation.
    pub fn acquire_with_access(
        &self,
        prepared: &PreparedSource,
        request: &ScopeKey,
        binding: &SourceBinding,
        mode: AcquisitionMode,
        access: &dyn AccessPolicy,
    ) -> Result<ThreeEyesResult, LexiconError> {
        let generation = self.current.clone().ok_or(LexiconError::NoGeneration)?;
        self.ensure_coherent(&generation)?;
        self.acquire_in_with_mode(&generation, prepared, request, binding, mode, access)
    }

    /// Unified Three Eyes acquisition against an explicit generation (`Current` or `Historical`),
    /// enforcing source/identity access permissions at the return boundary (`PH-03G`, `PH-03H`).
    pub fn acquire_in_with_mode(
        &self,
        generation: &LexicalGeneration,
        prepared: &PreparedSource,
        request: &ScopeKey,
        binding: &SourceBinding,
        mode: AcquisitionMode,
        access: &dyn AccessPolicy,
    ) -> Result<ThreeEyesResult, LexiconError> {
        let currentness = if self.ensure_coherent(generation).is_ok()
            && self
                .current
                .as_ref()
                .is_some_and(|c| c.digest() == generation.digest())
        {
            Currentness::Current
        } else {
            Currentness::Historical
        };

        // Access boundary check BEFORE exposing any evidence, counts, or traces.
        if !access.allow_source(binding) {
            return Ok(ThreeEyesResult {
                generation_digest: generation.digest(),
                profile_digest: generation.profile_digest(),
                access_state: AccessState::SourceDenied,
                currentness,
                exact: None,
                exact_selection: None,
                structural: None,
                approximate: Vec::new(),
                compound: Vec::new(),
                receipt: None,
            });
        }

        let mut any_redacted = false;

        match mode {
            AcquisitionMode::Exact => {
                let raw = recognition::recognise_prepared(
                    generation,
                    prepared,
                    request,
                    binding,
                    generation.boundary_policy(),
                    AcquisitionBudget::FROZEN,
                )?;
                let (ev, red) = redact_exact_evidence(raw, access, request);
                any_redacted |= red;
                let sel = if currentness == Currentness::Current {
                    Some(recognition::select(&ev, |id| self.resolution_status(id)))
                } else {
                    None
                };
                Ok(ThreeEyesResult {
                    generation_digest: generation.digest(),
                    profile_digest: generation.profile_digest(),
                    access_state: if any_redacted {
                        AccessState::Filtered
                    } else {
                        AccessState::Authorized
                    },
                    currentness,
                    exact: Some(ev),
                    exact_selection: sel,
                    structural: None,
                    approximate: Vec::new(),
                    compound: Vec::new(),
                    receipt: None,
                })
            }
            AcquisitionMode::Structural => {
                let programs = generation
                    .structural_programs()
                    .ok_or(LexiconError::NoStructuralProgram)?;
                let pt = prepared.get_or_init_tokens(&programs.vocabulary, None);
                let st = run_structural_over_regions(
                    generation,
                    programs,
                    pt,
                    None,
                    binding,
                    &ScanLimits::default(),
                    currentness.clone(),
                )?;
                Ok(ThreeEyesResult {
                    generation_digest: generation.digest(),
                    profile_digest: generation.profile_digest(),
                    access_state: AccessState::Authorized,
                    currentness,
                    exact: None,
                    exact_selection: None,
                    structural: Some(st),
                    approximate: Vec::new(),
                    compound: Vec::new(),
                    receipt: None,
                })
            }
            AcquisitionMode::Approximate(queries) => {
                let mut approx_list = Vec::with_capacity(queries.len());
                for q in &queries {
                    let (mut ev, _, _) = run_approximate(
                        generation,
                        q,
                        ApproximatePopulation::AdmittedSurfaces,
                        access,
                    )
                    .map_err(LexiconError::Approximate)?;
                    ev.currentness = currentness.clone();
                    approx_list.push(ev);
                }
                Ok(ThreeEyesResult {
                    generation_digest: generation.digest(),
                    profile_digest: generation.profile_digest(),
                    access_state: AccessState::Authorized,
                    currentness,
                    exact: None,
                    exact_selection: None,
                    structural: None,
                    approximate: approx_list,
                    compound: Vec::new(),
                    receipt: None,
                })
            }
            AcquisitionMode::Composed(ref policy) | AcquisitionMode::Diagnostic(ref policy) => {
                let is_diagnostic = matches!(mode, AcquisitionMode::Diagnostic(_));
                self.run_cooperative(
                    generation,
                    prepared,
                    request,
                    binding,
                    policy,
                    is_diagnostic,
                    currentness,
                    access,
                )
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn run_cooperative(
        &self,
        generation: &LexicalGeneration,
        prepared: &PreparedSource,
        request: &ScopeKey,
        binding: &SourceBinding,
        policy: &CooperationPolicy,
        diagnostic_unfiltered: bool,
        currentness: Currentness,
        access: &dyn AccessPolicy,
    ) -> Result<ThreeEyesResult, LexiconError> {
        let mut any_redacted = false;
        let mut exact_decision = MechanismDecision::NotRequested;
        let mut structural_decision = MechanismDecision::NotRequested;
        let mut approx_decision = MechanismDecision::NotRequested;
        let mut tokenized_freshly = false;
        let mut regions_considered = 0usize;
        let mut approx_queries_issued = 0usize;
        let mut approx_first_use: Option<ApproximateBuildMetrics> = None;
        let mut complete_semantics = true;

        // Eye I: Exact recognition
        let (exact_ev, exact_sel) = if policy.enable_exact {
            let raw = recognition::recognise_prepared(
                generation,
                prepared,
                request,
                binding,
                generation.boundary_policy(),
                policy.exact_budget,
            )?;
            let (ev, red) = redact_exact_evidence(raw, access, request);
            any_redacted |= red;
            if !ev.is_complete() {
                complete_semantics = false;
            }
            let sel = if currentness == Currentness::Current {
                Some(recognition::select(&ev, |id| self.resolution_status(id)))
            } else {
                None
            };
            exact_decision = MechanismDecision::Activated {
                reason: "exact_requested".into(),
            };
            (Some(ev), sel)
        } else {
            (None, None)
        };

        // Eye II: Structural recognition (selectively recruited or full diagnostic)
        let structural_ev = if policy.enable_structural {
            if let Some(programs) = generation.structural_programs() {
                // Fast conservation check: skip BOTH tokenization AND NFA scan when mandatory
                // literal words are proven absent from canonical text!
                if !diagnostic_unfiltered
                    && policy.exact_to_structural
                        == ExactToStructuralPolicy::MandatoryAnchorProofOrFallback
                    && programs.can_skip_canonical(prepared.canonical()).is_some()
                {
                    structural_decision = MechanismDecision::SkippedByPolicy {
                        reason: "mandatory_literal_anchor_absent_canonical_skip".into(),
                    };
                    None
                } else {
                    let (pt, fresh) = prepared
                        .get_or_init_tokens_tracked(&programs.vocabulary, exact_ev.as_ref());
                    tokenized_freshly |= fresh;

                    if diagnostic_unfiltered
                        || policy.exact_to_structural == ExactToStructuralPolicy::Disabled
                    {
                        regions_considered = pt.regions.len();
                        let ev = run_structural_over_regions(
                            generation,
                            programs,
                            pt,
                            None,
                            binding,
                            &policy.structural_limits,
                            currentness.clone(),
                        )?;
                        structural_decision = MechanismDecision::Activated {
                            reason: if diagnostic_unfiltered {
                                "diagnostic_all_regions".into()
                            } else {
                                "full_structural_requested".into()
                            },
                        };
                        Some(ev)
                    } else {
                        match policy.exact_to_structural {
                            ExactToStructuralPolicy::MandatoryAnchorProofOrFallback => {
                                if let Some(_absent) = programs.can_skip_safely(&pt.tokens) {
                                    structural_decision = MechanismDecision::SkippedByPolicy {
                                        reason: "mandatory_literal_anchor_absent_proven_complete"
                                            .into(),
                                    };
                                    None
                                } else {
                                    regions_considered = pt.regions.len();
                                    let ev = run_structural_over_regions(
                                        generation,
                                        programs,
                                        pt,
                                        None,
                                        binding,
                                        &policy.structural_limits,
                                        currentness.clone(),
                                    )?;
                                    structural_decision = MechanismDecision::Activated {
                                        reason:
                                            "mandatory_anchor_present_or_unconstrained_fallback"
                                                .into(),
                                    };
                                    Some(ev)
                                }
                            }
                            ExactToStructuralPolicy::HeuristicExactRegionsOnly => {
                                let mut selected_regions = Vec::new();
                                if let Some(ex) = &exact_ev {
                                    for (r_idx, reg) in pt.regions.iter().enumerate() {
                                        let reg_start =
                                            pt.tokens[reg.first as usize].start as usize;
                                        let reg_end = pt.tokens[reg.end as usize - 1].end as usize;
                                        if ex.candidates.iter().any(|c| {
                                            c.source_span.0 < reg_end && reg_start < c.source_span.1
                                        }) {
                                            selected_regions.push(r_idx);
                                        }
                                    }
                                }
                                complete_semantics = false;
                                regions_considered = selected_regions.len();
                                if selected_regions.is_empty() {
                                    structural_decision = MechanismDecision::HeuristicNarrowed {
                                        reason: "no_exact_hits_in_regions_heuristic".into(),
                                        regions_visited: 0,
                                        regions_total: pt.regions.len(),
                                    };
                                    None
                                } else {
                                    let ev = run_structural_over_regions(
                                        generation,
                                        programs,
                                        pt,
                                        Some(&selected_regions),
                                        binding,
                                        &policy.structural_limits,
                                        currentness.clone(),
                                    )?;
                                    structural_decision = MechanismDecision::HeuristicNarrowed {
                                        reason: "exact_hit_regions_only".into(),
                                        regions_visited: selected_regions.len(),
                                        regions_total: pt.regions.len(),
                                    };
                                    Some(ev)
                                }
                            }
                            ExactToStructuralPolicy::Disabled => unreachable!(),
                        }
                    }
                }
            } else {
                structural_decision = MechanismDecision::SkippedByPolicy {
                    reason: "no_structural_program_registered".into(),
                };
                None
            }
        } else {
            None
        };

        // Compose exact + structural witnesses externally
        let mut compound = match (&exact_ev, &structural_ev) {
            (Some(ex), Some(st)) => compose_exact_structural(ex, st),
            _ => Vec::new(),
        };

        // Eye III: Approximate recognition recruited by structural expectations on unmatched captures
        let mut approx_results = Vec::new();
        if policy.enable_approximate {
            match policy.structural_to_approx {
                StructuralToApproxPolicy::Disabled => {
                    approx_decision = MechanismDecision::SkippedByPolicy {
                        reason: "structural_to_approx_disabled".into(),
                    };
                }
                StructuralToApproxPolicy::UnmatchedCaptures {
                    policy: lev_policy,
                    radius,
                    limits: approx_limits,
                } => {
                    if let (Some(programs), Some(st)) =
                        (generation.structural_programs(), &structural_ev)
                    {
                        let mut seen_spans = BTreeSet::new();
                        let original = prepared.original();
                        for w in &st.witnesses {
                            let Some(&sidx) = programs.by_id.get(&w.rule_id) else {
                                continue;
                            };
                            let spec = &programs.specs[sidx];
                            for &slot_id in &spec.approx_capture_slots {
                                let Some(Some(cap)) = w.captures.get(usize::from(slot_id)) else {
                                    continue;
                                };
                                let span = cap.source_span;
                                if span.0 >= span.1 || !seen_spans.insert(span) {
                                    continue;
                                }
                                let covered_by_exact = exact_ev.as_ref().is_some_and(|ex| {
                                    ex.candidates.iter().any(|c| {
                                        c.eligibility == Eligibility::Eligible
                                            && c.source_span == span
                                    })
                                });
                                if covered_by_exact && !diagnostic_unfiltered {
                                    continue;
                                }
                                let snippet = &original[span.0..span.1];
                                if snippet.chars().count() > dragonfly_lev::MAX_QUERY_SCALARS {
                                    continue;
                                }
                                let q = ApproximateQuerySpec {
                                    query_text: snippet.to_owned(),
                                    source_span: Some(span),
                                    policy: lev_policy,
                                    radius,
                                    limits: approx_limits,
                                    scope: request.clone(),
                                };
                                let (mut aev, metrics, built_now) = run_approximate(
                                    generation,
                                    &q,
                                    policy.approx_population,
                                    access,
                                )
                                .map_err(LexiconError::Approximate)?;
                                aev.currentness = currentness.clone();
                                approx_queries_issued += 1;
                                if built_now {
                                    approx_first_use = Some(metrics);
                                }
                                for cand in &aev.candidates {
                                    compound.push(CompoundWitness {
                                        kind: CompoundWitnessKind::StructureGuidedApproximate,
                                        primary_span: span,
                                        provenance: vec![
                                            WitnessProvenance::Structural {
                                                rule_id: w.rule_id,
                                                rule_version: w.rule_version,
                                                rule_name: w.rule_name.clone(),
                                                token_span: w.token_span,
                                                source_span: w.source_span,
                                                captures: w.captures.clone(),
                                            },
                                            WitnessProvenance::Approximate {
                                                query_span: span,
                                                candidate_key: cand.key.clone(),
                                                distance: cand.distance,
                                                policy: q.policy,
                                                radius: q.radius,
                                                identities: cand.identities.clone(),
                                            },
                                        ],
                                        completion_complete: w.completion
                                            == dragonfly_nfa::Status::Complete
                                            && aev.status
                                                == dragonfly_lev_chrysalis::Status::Complete,
                                    });
                                }
                                approx_results.push(aev);
                            }
                        }
                        approx_decision = if approx_queries_issued > 0 {
                            MechanismDecision::Activated {
                                reason: "unmatched_structural_captures_investigated".into(),
                            }
                        } else {
                            MechanismDecision::SkippedByPolicy {
                                reason: "no_unmatched_structural_captures".into(),
                            }
                        };
                    } else {
                        approx_decision = MechanismDecision::SkippedByPolicy {
                            reason: "structural_witnesses_unavailable".into(),
                        };
                    }
                }
            }
        }

        let receipt = if policy.record_receipt || diagnostic_unfiltered {
            Some(RecruitmentReceipt {
                exact: exact_decision,
                structural: structural_decision,
                approximate: approx_decision,
                structural_regions_considered: regions_considered,
                approximate_queries_issued: approx_queries_issued,
                approximate_first_use_build: approx_first_use,
                tokenized_freshly,
                generation_digest: generation.digest(),
                complete_semantics,
            })
        } else {
            None
        };

        Ok(ThreeEyesResult {
            generation_digest: generation.digest(),
            profile_digest: generation.profile_digest(),
            access_state: if any_redacted {
                AccessState::Filtered
            } else {
                AccessState::Authorized
            },
            currentness,
            exact: exact_ev,
            exact_selection: exact_sel,
            structural: structural_ev,
            approximate: approx_results,
            compound,
            receipt,
        })
    }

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

fn apply_one(
    backend: &mut LexiconBackend,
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
                    let report = backend.upsert(new_input, profile)?;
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
                        let report = backend.replace(&old_key, new_input, profile)?;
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
                    let report = backend.remove(&key)?;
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
