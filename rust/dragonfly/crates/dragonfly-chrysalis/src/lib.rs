//! Chrysalis-backed lexicon store, generation compiler and publisher (DA-04).
//!
//! Authority is split deliberately. The Chrysalis map is authoritative for which normalized
//! surfaces exist and for their stable surface identifiers. The in-memory catalog is
//! authoritative for references (which entries carry a surface, with which source) and for the
//! entries themselves. Every mutation changes both under one writer lock, rolls back the map on
//! failure, and never commits a catalog that the map does not agree with. Snapshots check that
//! agreement before they are used.
//!
//! A generation is a compiled recognition bundle derived from one coherent snapshot: a kernel
//! automaton plus the Alex inventory it was compiled from. Publication is compare-and-publish:
//! a candidate is installed only if its digests verify, its expectation still holds, and it is
//! not older than the current generation. Readers keep the generation they hold, so a publication
//! never changes what an in-flight scan sees.

#![forbid(unsafe_code)]

pub mod generation;
pub mod store;

pub use generation::{
    BuildFailure, BuildLimits, Currency, Generation, GenerationStatus, PublishDecision, Publisher,
};
pub use store::{
    EntryKey, LexiconStore, MutationReport, Outcome, Snapshot, StoreError, StoreLimits,
};

/// Consumer obligation: at most 200,000 base and logical keys (directive section 8).
pub const MAX_LIVE_KEYS: usize = 200_000;

/// Consumer obligation: at most 4,096 keys per bulk batch (directive section 8).
pub const MAX_BULK_KEYS: usize = 4_096;
