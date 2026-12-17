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

/// The read-only interface. Deliberately no `&mut self` method.
pub trait IdentityAuthority {
    fn instance(&self) -> &AuthorityInstance;

    /// The complete state at the authority's current revision.
    fn snapshot(&self) -> Result<AuthoritySnapshot, AuthorityError>;

    /// The changes from `revision` to the current revision, in order, as one change set.
    fn changes_since(&self, revision: u64) -> Result<AuthorityChangeSet, AuthorityError>;
}

/// An in-memory authority for tests and demonstrations. Its mutator is an inherent method, not
/// part of [`IdentityAuthority`], so it is reachable only by whoever owns the authority.
pub mod fixture {
    use super::*;

    #[derive(Clone, Debug)]
    pub struct FixtureAuthority {
        instance: AuthorityInstance,
        revision: u64,
        governs: Vec<String>,
        entries: Vec<AuthorityEntry>,
        assertions: Vec<Assertion>,
        log: Vec<AuthorityChangeSet>,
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
            }
        }

        /// The owning side applies changes and advances the revision by one.
        pub fn commit(&mut self, changes: Vec<Change>) -> u64 {
            let from = self.revision;
            for change in &changes {
                match change {
                    Change::Upsert(entry) => {
                        self.entries.retain(|e| e.local_id != entry.local_id);
                        self.entries.push(entry.clone());
                    }
                    Change::Withdraw(local_id) => {
                        self.entries.retain(|e| e.local_id != *local_id);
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

        fn snapshot(&self) -> Result<AuthoritySnapshot, AuthorityError> {
            Ok(AuthoritySnapshot {
                instance: self.instance.clone(),
                revision: self.revision,
                governs: self.governs.clone(),
                entries: self.entries.clone(),
                assertions: self.assertions.clone(),
            })
        }

        fn changes_since(&self, revision: u64) -> Result<AuthorityChangeSet, AuthorityError> {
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
