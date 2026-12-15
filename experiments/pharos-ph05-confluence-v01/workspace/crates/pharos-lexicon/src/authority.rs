//! The read-only identity authority interface (PH-01 item 1, amendment A1).
//!
//! Pharos depends on this trait and nothing else about an authority. The trait has no mutating
//! method, so Pharos cannot create, merge, withdraw or supersede an identity through it. An
//! authority changes only through its own operations, and Pharos learns of the change by reading
//! its revisioned change feed.

use crate::identity::{AuthorityInstance, IdentityRef};
use dragonfly_alex::{EntityKind, ScopeKey};
use std::fmt;

/// The lifecycle an authority reports for one of its own identities.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Lifecycle {
    /// Live in its authority.
    Live,
    /// Folded into another identity of the same authority (a registry fold).
    Folded { into: u64 },
}

/// One identity as its authority reports it. Withdrawn identities are absent, not flagged.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AuthorityEntry {
    pub local_id: u64,
    pub label: String,
    /// Explicit aliases, in the authority's order. Pharos applies the alias policy; it never
    /// reorders or discards aliases silently.
    pub aliases: Vec<String>,
    pub kind: Option<EntityKind>,
    pub scope: ScopeKey,
    pub lifecycle: Lifecycle,
}

/// A claim an authority makes about an identity it governs.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Claim {
    /// The subject is folded into `into`.
    Fold { into: IdentityRef },
}

/// An assertion held by an authority about a subject identity.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Assertion {
    pub subject: IdentityRef,
    pub claim: Claim,
}

/// A pinned, complete view of one authority at one revision.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AuthoritySnapshot {
    pub instance: AuthorityInstance,
    pub revision: u64,
    /// Other authorities whose identities this authority may assert about. Governance is
    /// explicit: an assertion about an ungoverned authority is refused by Pharos.
    pub governs: Vec<String>,
    pub entries: Vec<AuthorityEntry>,
    pub assertions: Vec<Assertion>,
}

/// One change an authority made. Pharos applies these; it never originates them.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Change {
    Upsert(AuthorityEntry),
    Withdraw(u64),
    Assert(Assertion),
    Unassert(IdentityRef),
    Govern(Vec<String>),
}

/// The changes between two revisions of one authority.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct AuthorityChangeSet {
    pub authority: String,
    pub from_revision: u64,
    pub to_revision: u64,
    pub changes: Vec<Change>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AuthorityError {
    Unavailable(String),
    /// The requested revision is beyond the authority's current revision.
    AheadOfAuthority {
        requested: u64,
        current: u64,
    },
}

impl fmt::Display for AuthorityError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            AuthorityError::Unavailable(reason) => write!(f, "authority unavailable: {reason}"),
            AuthorityError::AheadOfAuthority { requested, current } => {
                write!(
                    f,
                    "requested revision {requested} is ahead of authority revision {current}"
                )
            }
        }
    }
}

impl std::error::Error for AuthorityError {}

/// Whether an identity authority explicitly retains/exposes withdrawal history or omits withdrawn
/// entries indistinguishably from never-present identities (`PH-04B` sec 8).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AuthorityCapability {
    /// Authority only omits absent/withdrawn entries; cannot prove withdrawal vs never-existed on a snapshot.
    OmissionOnly,
    /// Authority tracks explicit withdrawals independently of absent/missing identities.
    ExplicitWithdrawals,
}

/// Refined identity lifecycle reported when sufficient authority evidence exists (`PH-04B` sec 8).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum DanglingReason {
    TargetMissing,
    TargetWithdrawn,
    CycleDetected,
    HopLimitExceeded { max_hops: usize },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum UnknownLifecycleReason {
    AuthorityUnregistered,
    AuthorityUnavailable(String),
    OmissionCannotDistinguishWithdrawal,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum IdentityLifecycleState {
    Live,
    Folded {
        into: IdentityRef,
    },
    Withdrawn {
        by_authority: String,
        authority_revision: u64,
    },
    Conflicted {
        targets: Vec<IdentityRef>,
        own_live: bool,
    },
    Dangling {
        into: IdentityRef,
        reason: DanglingReason,
    },
    Missing,
    Unknown(UnknownLifecycleReason),
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CanonicalHop {
    pub identity: IdentityRef,
    pub via_authority: String,
    pub authority_revision: u64,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum CanonicalResolution {
    Resolved {
        original: IdentityRef,
        canonical: IdentityRef,
        hops: Vec<CanonicalHop>,
    },
    Ambiguous {
        original: IdentityRef,
        targets: Vec<IdentityRef>,
        own_live: bool,
    },
    Blocked {
        original: IdentityRef,
        failing_identity: IdentityRef,
        state: IdentityLifecycleState,
        hops: Vec<CanonicalHop>,
    },
}

/// The read-only interface. Deliberately no `&mut self` method.
pub trait IdentityAuthority {
    fn instance(&self) -> &AuthorityInstance;

    /// The complete state at the authority's current revision.
    fn snapshot(&self) -> Result<AuthoritySnapshot, AuthorityError>;

    /// The changes from `revision` to the current revision, in order, as one change set.
    fn changes_since(&self, revision: u64) -> Result<AuthorityChangeSet, AuthorityError>;

    /// Declares whether this authority explicitly tracks withdrawn identities (`PH-04B` sec 8).
    fn capability(&self) -> AuthorityCapability {
        AuthorityCapability::OmissionOnly
    }

    /// Returns `Ok(true)` if the authority explicitly confirms `local_id` was withdrawn, without
    /// Pharos manufacturing synthetic tombstones on omission-only authorities.
    fn is_explicitly_withdrawn(&self, _local_id: u64) -> Result<bool, AuthorityError> {
        Ok(false)
    }
}

/// An in-memory authority for tests and demonstrations. Its mutator is an inherent method, not
/// part of [`IdentityAuthority`], so it is reachable only by whoever owns the authority.
pub mod fixture {
    use super::*;
    use std::collections::BTreeSet;

    #[derive(Clone, Debug)]
    pub struct FixtureAuthority {
        instance: AuthorityInstance,
        revision: u64,
        governs: Vec<String>,
        entries: Vec<AuthorityEntry>,
        assertions: Vec<Assertion>,
        log: Vec<AuthorityChangeSet>,
        track_withdrawals: bool,
        withdrawn_ids: BTreeSet<u64>,
        unavailable_reason: Option<String>,
    }

    impl FixtureAuthority {
        pub fn new(instance: AuthorityInstance) -> Self {
            Self {
                instance,
                revision: 0,
                governs: Vec::new(),
                entries: Vec::new(),
                assertions: Vec::new(),
                log: Vec::new(),
                track_withdrawals: false,
                withdrawn_ids: BTreeSet::new(),
                unavailable_reason: None,
            }
        }

        /// Fixture mode where the owning authority maintains an explicit withdrawal ledger so
        /// consumers can distinguish `Withdrawn` from `Missing` (`PH-04B` sec 8).
        pub fn with_explicit_withdrawals(instance: AuthorityInstance) -> Self {
            let mut auth = Self::new(instance);
            auth.track_withdrawals = true;
            auth
        }

        /// Simulates temporary unavailability of the external authority (fails closed).
        pub fn set_unavailable(&mut self, reason: Option<&str>) {
            self.unavailable_reason = reason.map(str::to_owned);
        }

        /// The owning side applies changes and advances the revision by one.
        pub fn commit(&mut self, changes: Vec<Change>) -> u64 {
            let from = self.revision;
            for change in &changes {
                match change {
                    Change::Upsert(entry) => {
                        self.entries.retain(|e| e.local_id != entry.local_id);
                        self.entries.push(entry.clone());
                        if self.track_withdrawals {
                            self.withdrawn_ids.remove(&entry.local_id);
                        }
                    }
                    Change::Withdraw(local_id) => {
                        self.entries.retain(|e| e.local_id != *local_id);
                        if self.track_withdrawals {
                            self.withdrawn_ids.insert(*local_id);
                        }
                    }
                    Change::Assert(assertion) => {
                        self.assertions.retain(|a| a.subject != assertion.subject);
                        self.assertions.push(assertion.clone());
                    }
                    Change::Unassert(subject) => {
                        self.assertions.retain(|a| &a.subject != subject);
                    }
                    Change::Govern(list) => self.governs = list.clone(),
                }
            }
            self.entries.sort_by_key(|e| e.local_id);
            self.assertions.sort_by(|a, b| a.subject.cmp(&b.subject));
            self.revision += 1;
            self.log.push(AuthorityChangeSet {
                authority: self.instance.id.clone(),
                from_revision: from,
                to_revision: self.revision,
                changes,
            });
            self.revision
        }
    }

    impl IdentityAuthority for FixtureAuthority {
        fn instance(&self) -> &AuthorityInstance {
            &self.instance
        }

        fn capability(&self) -> AuthorityCapability {
            if self.track_withdrawals {
                AuthorityCapability::ExplicitWithdrawals
            } else {
                AuthorityCapability::OmissionOnly
            }
        }

        fn is_explicitly_withdrawn(&self, local_id: u64) -> Result<bool, AuthorityError> {
            if let Some(reason) = &self.unavailable_reason {
                return Err(AuthorityError::Unavailable(reason.clone()));
            }
            Ok(self.track_withdrawals && self.withdrawn_ids.contains(&local_id))
        }

        fn snapshot(&self) -> Result<AuthoritySnapshot, AuthorityError> {
            if let Some(reason) = &self.unavailable_reason {
                return Err(AuthorityError::Unavailable(reason.clone()));
            }
            Ok(AuthoritySnapshot {
                instance: self.instance.clone(),
                revision: self.revision,
                governs: self.governs.clone(),
                entries: self.entries.clone(),
                assertions: self.assertions.clone(),
            })
        }

        fn changes_since(&self, revision: u64) -> Result<AuthorityChangeSet, AuthorityError> {
            if let Some(reason) = &self.unavailable_reason {
                return Err(AuthorityError::Unavailable(reason.clone()));
            }
            if revision > self.revision {
                return Err(AuthorityError::AheadOfAuthority {
                    requested: revision,
                    current: self.revision,
                });
            }
            let changes = self
                .log
                .iter()
                .filter(|set| set.from_revision >= revision)
                .flat_map(|set| set.changes.clone())
                .collect();
            Ok(AuthorityChangeSet {
                authority: self.instance.id.clone(),
                from_revision: revision,
                to_revision: self.revision,
                changes,
            })
        }
    }
}
