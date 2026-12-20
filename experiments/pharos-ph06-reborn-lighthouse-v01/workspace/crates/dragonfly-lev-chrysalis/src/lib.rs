//! Dragonfly III, Chrysalis integration: approximate dictionary acquisition (DL-00 sections 10 to 12).
//!
//! [`ApproximateDictionary`] stores keys in an `incremental-fst` map. A query is a
//! [`dragonfly_lev::ByteMatcher`] run as a `fst::Automaton` over the persisted FST and the
//! mutation buffer. Each search runs under an explicit work budget (counted in automaton
//! `accept` calls) and result cap, and returns an explicit [`Status`]:
//!
//! - [`Status::Complete`]: every admitted key was considered and returned.
//! - [`Status::Incomplete`]`(`[`Incompleteness::Work`]`)`: the budget refused transitions.
//!   Every returned match is still a genuine match, but the set may be partial.
//! - [`Status::Incomplete`]`(`[`Incompleteness::Results`]`)`: the result cap truncated
//!   the set, in key order.
//!
//! Disclosed limitations (DL-00 section 10): the Chrysalis search holds the map's read lock
//! for the whole call, and its mutation-buffer scan is not bounded by the automaton. The
//! budget bounds traversal transitions only.

#![forbid(unsafe_code)]

mod automaton;
mod dictionary;
mod error;

pub use dictionary::{
    Answer, ApproximateDictionary, Incompleteness, Limits, Match, Query, Snapshot, SnapshotId,
    Status,
};
pub use dragonfly_lev::{LevError, Policy, Radius};
pub use error::DictError;
pub use incremental_fst::{FstChangeType, MapCheckpoint};

/// Maximum key length in bytes (DL-00 section 11). Longer keys are refused at the adapter.
pub const MAX_KEY_BYTES: usize = 256;

/// Maximum queries per batch (DL-00 section 11). Larger batches are refused.
pub const MAX_BATCH_QUERIES: usize = 1024;
