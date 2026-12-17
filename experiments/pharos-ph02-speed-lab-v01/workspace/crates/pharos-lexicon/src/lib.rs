//! Pharos PH-01: the living lexicon.
//!
//! The crate is a Memory Ascent organ. It reads identity authorities through read-only
//! interfaces, keeps a Chrysalis-backed lexical store, publishes generations, and reports every
//! refusal and conflict explicitly. It never mutates an authority and never chooses between
//! conflicting authority claims.

pub mod authority;
pub mod generation;
pub mod identity;
pub mod lexicon;
pub mod profile;
pub mod recognition;

pub use authority::{
    Assertion, AuthorityChangeSet, AuthorityEntry, AuthorityError, AuthoritySnapshot, Change,
    Claim, IdentityAuthority, Lifecycle,
};
pub use generation::{AuthorityPin, LexicalGeneration, SurfaceRef};
pub use identity::{AuthorityInstance, IdentityError, IdentityRef};
pub use lexicon::Quarantine;
pub use lexicon::{
    AcquiredMatch, AssertionRefusal, ChangeOutcome, ChangeReport, ClaimRecord, IntegrityCheck,
    IntegrityReport, LexiconError, LoadReport, PharosLexicon, ResolutionStatus, ResolutionView,
};
pub use profile::{BoundaryPolicy, LexicalProfile, ProfileError};
pub use recognition::{
    AcquisitionBudget, Candidate, Eligibility, Evidence, IncompleteReason, PreparedSource,
    RecognitionError, SelectedSpan, Selection, SelectionOutcome, SourceBinding, Suppression,
};
