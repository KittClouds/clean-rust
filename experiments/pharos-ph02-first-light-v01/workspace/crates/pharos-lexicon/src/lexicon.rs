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
use crate::generation::{compute_digest, derive_anchors, AuthorityPin, LexicalGeneration};
use crate::identity::{validate_token, AuthorityInstance, IdentityError, IdentityRef};
use crate::profile::{LexicalProfile, ProfileError};
use crate::recognition::{
    self, AcquisitionBudget, Evidence, RecognitionError, Selection, SourceBinding,
};
use dragonfly_alex::{IdMode, LexiconInput, Refusal, ScopeKey, SurfaceSource};
use dragonfly_chrysalis::generation::{
    BuildFailure, BuildLimits, Generation, PublishDecision, Publisher,
};
use dragonfly_chrysalis::{EntryKey, LexiconStore, StoreError, StoreLimits};
use std::collections::{BTreeMap, BTreeSet};
use std::fmt;
use std::sync::Arc;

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
            LexiconError::DuplicateLocalId { authority, local_id } => {
                write!(f, "authority {authority:?} reported local id {local_id} twice")
            }
            LexiconError::RevisionGap { authority, expected, got } => write!(
                f,
                "authority {authority:?} change set starts at {got}; Pharos is at {expected}"
            ),
            LexiconError::RevisionOrder { authority, from, to } => {
                write!(f, "authority {authority:?} change set runs backwards: {from} to {to}")
            }
            LexiconError::Store(e) => write!(f, "store: {e:?}"),
            LexiconError::Build(e) => write!(f, "generation build: {e:?}"),
            LexiconError::Publication(reason) => write!(f, "publication: {reason}"),
            LexiconError::Scan(e) => write!(f, "scan: {e:?}"),
            LexiconError::NoGeneration => write!(f, "no generation is published"),
            LexiconError::Quarantined { authorities } => write!(
                f,
                "authorities {authorities:?} are quarantined after a partial change set; resynchronise them"
            ),
            LexiconError::StaleGeneration => write!(f, "the generation does not describe the current mirror"),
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

/// Pharos's mirror of one authority.
#[derive(Clone, Debug)]
struct AuthorityState {
    quarantine: Option<Quarantine>,
    instance: AuthorityInstance,
    revision: u64,
    governs: BTreeSet<String>,
    entries: BTreeMap<u64, AuthorityEntry>,
    assertions: BTreeMap<IdentityRef, Claim>,
}

impl AuthorityState {
    fn content_digest(&self) -> [u8; 32] {
        let mut h = blake3::Hasher::new();
        h.update(b"pharos.authority-state/v1\0");
        crate::profile::put(&mut h, self.instance.id.as_bytes());
        crate::profile::put(&mut h, self.instance.namespace.as_bytes());
        h.update(&(self.governs.len() as u64).to_le_bytes());
        for g in &self.governs {
            crate::profile::put(&mut h, g.as_bytes());
        }
        h.update(&(self.entries.len() as u64).to_le_bytes());
        for entry in self.entries.values() {
            h.update(&entry.local_id.to_le_bytes());
            crate::profile::put(&mut h, entry.label.as_bytes());
            h.update(&(entry.aliases.len() as u64).to_le_bytes());
            for alias in &entry.aliases {
                crate::profile::put(&mut h, alias.as_bytes());
            }
            crate::profile::put(&mut h, format!("{:?}", entry.kind).as_bytes());
            for field in [
                &entry.scope.world_id,
                &entry.scope.narrative_id,
                &entry.scope.folder_id,
                &entry.scope.folder_path,
            ] {
                crate::profile::put(&mut h, format!("{field:?}").as_bytes());
            }
            match entry.lifecycle {
                Lifecycle::Live => h.update(&[0]),
                Lifecycle::Folded { into } => {
                    h.update(&[1]);
                    h.update(&into.to_le_bytes())
                }
            };
        }
        h.update(&(self.assertions.len() as u64).to_le_bytes());
        for (subject, claim) in &self.assertions {
            crate::generation::identity_bytes(subject, &mut h);
            crate::generation::claim_bytes(claim, &mut h);
        }
        *h.finalize().as_bytes()
    }
}

/// Converts an authority entry into the store's input, applying the alias limit. Returns the
/// aliases the limit refused.
fn input_for(
    instance: &AuthorityInstance,
    entry: &AuthorityEntry,
    profile: &LexicalProfile,
) -> (LexiconInput, Vec<String>) {
    let identity = IdentityRef::of(instance, entry.local_id);
    let kept: Vec<String> = entry
        .aliases
        .iter()
        .take(profile.alias_limit)
        .cloned()
        .collect();
    let refused: Vec<String> = entry
        .aliases
        .iter()
        .skip(profile.alias_limit)
        .cloned()
        .collect();
    (
        LexiconInput {
            entity_id: identity.encode(),
            label: entry.label.clone(),
            aliases: kept,
            kind: entry.kind,
            scope: entry.scope.clone(),
        },
        refused,
    )
}

/// Validates that `asserter` may hold an assertion about `subject`.
fn validate_assertion(
    asserter: &AuthorityState,
    namespaces: &BTreeMap<String, String>,
    subject: &IdentityRef,
) -> Option<AssertionRefusal> {
    if subject.authority == asserter.instance.id {
        return if subject.namespace == asserter.instance.namespace {
            None
        } else {
            Some(AssertionRefusal::NamespaceMismatch {
                expected: asserter.instance.namespace.clone(),
                got: subject.namespace.clone(),
            })
        };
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

fn load_snapshot_into(
    store: &LexiconStore,
    profile: &LexicalProfile,
    store_limits: StoreLimits,
    namespaces: &mut BTreeMap<String, String>,
    snapshot: AuthoritySnapshot,
) -> Result<(AuthorityState, LoadReport), LexiconError> {
    let id = snapshot.instance.id.clone();
    validate_token(&snapshot.instance.namespace)?;

    let mut state = AuthorityState {
        instance: snapshot.instance.clone(),
        revision: snapshot.revision,
        governs: snapshot.governs.iter().cloned().collect(),
        entries: BTreeMap::new(),
        assertions: BTreeMap::new(),
        quarantine: None,
    };
    for entry in snapshot.entries {
        if state
            .entries
            .insert(entry.local_id, entry.clone())
            .is_some()
        {
            return Err(LexiconError::DuplicateLocalId {
                authority: id,
                local_id: entry.local_id,
            });
        }
    }

    let mut refusals = Vec::new();
    let mut inputs = Vec::with_capacity(state.entries.len());
    for entry in state.entries.values() {
        let (input, refused_aliases) = input_for(&state.instance, entry, profile);
        let identity = IdentityRef::of(&state.instance, entry.local_id);
        for alias in refused_aliases {
            refusals.push(ChangeOutcome::AliasRefused {
                identity: identity.clone(),
                alias,
                limit: profile.alias_limit,
            });
        }
        inputs.push(input);
    }
    let chunk = store_limits.max_bulk_keys.max(1);
    for batch in inputs.chunks(chunk) {
        let report = store.bulk_upsert(batch.to_vec())?;
        surface_refusals(&report.refused, &mut refusals)?;
    }

    // Assertions are validated against the namespaces known now, including this authority's.
    namespaces.insert(id.clone(), state.instance.namespace.clone());
    for assertion in snapshot.assertions {
        match validate_assertion(&state, namespaces, &assertion.subject) {
            Some(reason) => refusals.push(ChangeOutcome::AssertionRefused {
                subject: assertion.subject,
                reason,
            }),
            None => {
                state.assertions.insert(assertion.subject, assertion.claim);
            }
        }
    }

    let identities = state.entries.len();
    let revision = state.revision;
    Ok((
        state,
        LoadReport {
            authority: id,
            revision,
            identities,
            refusals,
        },
    ))
}

/// The living lexicon.
pub struct PharosLexicon {
    profile: LexicalProfile,
    store: LexiconStore,
    store_limits: StoreLimits,
    publisher: Publisher,
    authorities: BTreeMap<String, AuthorityState>,
    next_publication: u64,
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
        let store = LexiconStore::with_limits(None, store_limits)?;
        Ok(Self {
            profile,
            store,
            store_limits,
            publisher: Publisher::new(),
            authorities: BTreeMap::new(),
            next_publication: 1,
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
        let (state, report) = load_snapshot_into(
            &self.store,
            &self.profile,
            self.store_limits,
            &mut namespaces,
            snapshot,
        )?;
        self.authorities.insert(id, state);
        Ok(report)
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
        for (index, change) in set.changes.into_iter().enumerate() {
            let state = self
                .authorities
                .get_mut(&set.authority)
                .ok_or_else(|| LexiconError::UnknownAuthority(set.authority.clone()))?;
            if let Err(cause) = apply_one(
                &self.store,
                &self.profile,
                &namespaces,
                state,
                change,
                &mut outcomes,
            ) {
                state.quarantine = Some(Quarantine {
                    from_revision,
                    failed_position: index,
                    cause: cause.to_string(),
                });
                return Err(LexiconError::PartialApplication {
                    applied: index,
                    cause: Box::new(cause),
                });
            }
        }
        if let Some(state) = self.authorities.get_mut(&set.authority) {
            state.revision = to_revision;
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
        let quarantined = self.quarantined();
        if !quarantined.is_empty() {
            return Err(LexiconError::Quarantined {
                authorities: quarantined,
            });
        }
        let snapshot = self.store.snapshot()?;
        let limits = BuildLimits {
            max_surfaces: self.store_limits.max_live_keys,
            ..BuildLimits::CONSUMER
        };
        let previous = self.publisher.current();
        let candidate = match previous.as_deref() {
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

        let pins = self.current_pins();
        let anchors = derive_anchors(chrysalis.inventory(), self.profile.anchor_min_bytes);
        let profile_digest = self.profile.digest();
        let refs = recognition::derive_refs(chrysalis.inventory(), &self.expected_inputs());
        let digest = compute_digest(&profile_digest, &chrysalis, &pins, &anchors, &refs);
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
            anchors,
            refs,
            digest,
        });
        self.next_publication += 1;
        self.current = Some(Arc::clone(&generation));
        Ok(generation)
    }

    pub fn current_generation(&self) -> Option<Arc<LexicalGeneration>> {
        self.current.as_ref().map(Arc::clone)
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

    /// The resolution view of one identity. Pharos reports every claim; it never chooses.
    pub fn resolution(&self, subject: &IdentityRef) -> ResolutionView {
        let mut claims = Vec::new();
        let own = self
            .authorities
            .get(&subject.authority)
            .filter(|s| s.instance.namespace == subject.namespace);
        let own_lifecycle = own
            .and_then(|s| s.entries.get(&subject.local_id))
            .map(|e| e.lifecycle);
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
            if asserter_id == &subject.authority {
                continue;
            }
            if let Some(Claim::Fold { into }) = state.assertions.get(subject) {
                claims.push(ClaimRecord {
                    asserter: asserter_id.clone(),
                    target: into.clone(),
                });
            }
        }

        let mut targets: Vec<IdentityRef> = claims.iter().map(|c| c.target.clone()).collect();
        targets.sort();
        targets.dedup();
        let status = if own_lifecycle.is_none() {
            ResolutionStatus::Absent
        } else if targets.is_empty() {
            ResolutionStatus::Live
        } else if targets.len() > 1 || own_live {
            ResolutionStatus::Conflicted { targets, own_live }
        } else {
            let into = targets[0].clone();
            if self.identity_present(&into) {
                ResolutionStatus::Folded { into }
            } else {
                ResolutionStatus::DanglingTarget { into }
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
            .is_some_and(|s| s.entries.contains_key(&identity.local_id))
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

        let pins = self.current_pins();
        push(
            "pins-current",
            generation.pins == pins,
            if generation.pins == pins {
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
            anchors == generation.anchors,
            String::new(),
        );
        let digest = compute_digest(
            &generation.profile_digest,
            &generation.chrysalis,
            &generation.pins,
            &generation.anchors,
            &generation.refs,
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
        let refs =
            recognition::derive_refs(generation.chrysalis.inventory(), &self.expected_inputs());
        push("refs-rederived", refs == generation.refs, String::new());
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
    /// authorities' mirrors, drops this authority's mirror, and reloads its complete snapshot. This is the only
    /// recovery route from quarantine: replay is not offered because not every operation is
    /// guaranteed idempotent.
    pub fn resynchronise(
        &mut self,
        authority: &dyn IdentityAuthority,
    ) -> Result<LoadReport, LexiconError> {
        let snapshot = authority.snapshot()?;
        let id = snapshot.instance.id.clone();
        if !self.authorities.contains_key(&id) {
            return Err(LexiconError::UnknownAuthority(id));
        }
        // Per-key removal costs O(live keys) per call, because the store clones its catalog for
        // every mutation (measured: 550 s to remove 25,000 keys one at a time). Instead, a fresh
        // store is filled from the mirrors of the other authorities and the new snapshot in bulk
        // batches, and replaces the old store and authority state only after the entire rebuild
        // succeeds, so a failure leaves the lexicon unchanged.
        // Surface identifiers are not durable (S-10), so the new store may assign different ids.
        let fresh = LexiconStore::with_limits(None, self.store_limits)?;
        let chunk = self.store_limits.max_bulk_keys.max(1);
        let mut batch: Vec<LexiconInput> = Vec::with_capacity(chunk);
        let mut namespaces: BTreeMap<String, String> = BTreeMap::new();
        for (other_id, state) in &self.authorities {
            if other_id == &id {
                continue;
            }
            namespaces.insert(other_id.clone(), state.instance.namespace.clone());
            for entry in state.entries.values() {
                batch.push(input_for(&state.instance, entry, &self.profile).0);
                if batch.len() == chunk {
                    fresh.bulk_upsert(std::mem::take(&mut batch))?;
                }
            }
        }
        if !batch.is_empty() {
            fresh.bulk_upsert(batch)?;
        }
        let (state, report) = load_snapshot_into(
            &fresh,
            &self.profile,
            self.store_limits,
            &mut namespaces,
            snapshot,
        )?;
        self.store = fresh;
        self.authorities.insert(id, state);
        Ok(report)
    }

    fn ensure_coherent(&self, generation: &LexicalGeneration) -> Result<(), LexiconError> {
        let quarantined = self.quarantined();
        if !quarantined.is_empty() {
            return Err(LexiconError::Quarantined {
                authorities: quarantined,
            });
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
        let generation = self.current.clone().ok_or(LexiconError::NoGeneration)?;
        self.ensure_coherent(&generation)?;
        if evidence.generation_digest != generation.digest() {
            return Err(LexiconError::StaleGeneration);
        }
        Ok(recognition::select(evidence, |id| {
            self.resolution(id).status
        }))
    }

    /// The inputs the store should hold, computed from the mirror.
    fn expected_inputs(&self) -> Vec<LexiconInput> {
        let mut out = Vec::new();
        for state in self.authorities.values() {
            for entry in state.entries.values() {
                out.push(input_for(&state.instance, entry, &self.profile).0);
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
    store: &LexiconStore,
    profile: &LexicalProfile,
    namespaces: &BTreeMap<String, String>,
    state: &mut AuthorityState,
    change: Change,
    outcomes: &mut Vec<ChangeOutcome>,
) -> Result<(), LexiconError> {
    match change {
        Change::Upsert(entry) => {
            let identity = IdentityRef::of(&state.instance, entry.local_id);
            let (new_input, refused_aliases) = input_for(&state.instance, &entry, profile);
            for alias in refused_aliases {
                outcomes.push(ChangeOutcome::AliasRefused {
                    identity: identity.clone(),
                    alias,
                    limit: profile.alias_limit,
                });
            }
            let previous = state.entries.get(&entry.local_id).cloned();
            match previous {
                None => {
                    let report = store.upsert(new_input)?;
                    outcomes.push(ChangeOutcome::Recognition {
                        identity: identity.clone(),
                        inserted: report.inserted,
                        removed: report.removed,
                    });
                    surface_refusals(&report.refused, outcomes)?;
                }
                Some(prev) => {
                    let (prev_input, _) = input_for(&state.instance, &prev, profile);
                    if prev_input == new_input {
                        if prev.lifecycle == entry.lifecycle {
                            outcomes.push(ChangeOutcome::Redundant {
                                identity: identity.clone(),
                            });
                        }
                    } else {
                        let old_key = EntryKey {
                            entity_id: identity.encode(),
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
                    }
                    if prev.lifecycle != entry.lifecycle {
                        outcomes.push(ChangeOutcome::Lifecycle {
                            identity: identity.clone(),
                            lifecycle: entry.lifecycle,
                        });
                    }
                }
            }
            state.entries.insert(entry.local_id, entry);
        }
        Change::Withdraw(local_id) => {
            let identity = IdentityRef::of(&state.instance, local_id);
            // The store is changed first, so a failed removal leaves the mirror unchanged (F-A7).
            match state.entries.get(&local_id).cloned() {
                None => outcomes.push(ChangeOutcome::Redundant { identity }),
                Some(prev) => {
                    let (input, _) = input_for(&state.instance, &prev, profile);
                    let key = EntryKey {
                        entity_id: identity.encode(),
                        scope: input.scope,
                    };
                    let report = store.remove(&key)?;
                    state.entries.remove(&local_id);
                    outcomes.push(ChangeOutcome::Withdrawn {
                        identity,
                        removed: report.removed,
                    });
                }
            }
        }
        Change::Assert(Assertion { subject, claim }) => {
            match validate_assertion(state, namespaces, &subject) {
                Some(reason) => outcomes.push(ChangeOutcome::AssertionRefused { subject, reason }),
                None => {
                    state.assertions.insert(subject.clone(), claim.clone());
                    outcomes.push(ChangeOutcome::Asserted { subject, claim });
                }
            }
        }
        Change::Unassert(subject) => {
            if state.assertions.remove(&subject).is_some() {
                outcomes.push(ChangeOutcome::Unasserted { subject });
            } else {
                outcomes.push(ChangeOutcome::Redundant { identity: subject });
            }
        }
        Change::Govern(list) => {
            let mut governs = BTreeSet::new();
            for token in list {
                validate_token(&token)?;
                governs.insert(token);
            }
            state.governs = governs.clone();
            outcomes.push(ChangeOutcome::Governance {
                governs: governs.into_iter().collect(),
            });
        }
    }
    Ok(())
}
