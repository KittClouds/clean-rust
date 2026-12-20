// The qualified configuration (default features, no mmap) contains no unsafe code. The mmap
// constructors are the only unsafe sites, and they exist only when the opt-in feature is enabled.
#![cfg_attr(not(feature = "mmap"), forbid(unsafe_code))]

//! An updatable finite state set and map.
//!
//! [`fst::Set`] and [`fst::Map`] are compact and fast to query, but immutable once built.
//! This crate keeps one of those as its *persisted* component and puts a sorted in-memory
//! *mutation buffer* in front of it:
//!
//! - [`IncrementalFstSet`] stores byte-string keys.
//! - [`IncrementalFstMap`] stores a `u64` value on every key.
//!
//! Inserts and removes land in the buffer; reads consult the buffer and fall back to the
//! persisted FST, so a query always reflects the current logical state. When the buffer
//! grows past a configured threshold the two are merged into a fresh FST and the buffer is
//! cleared.
//!
//! The buffer is **base-relative**: it records only where the logical state differs from the
//! persisted FST. Redundant operations write nothing, and a change that restores the base
//! cancels its pending entry, so the buffer stays as small as the true difference.
//!
//! # Guarantees
//!
//! - **Atomic mutations.** A mutating call either takes full effect or returns an error with
//!   no change, including when a triggered rebuild fails. This covers returned errors. A panic
//!   inside a mutation is outside it: a damaged base can cause one, and then a buffer change can
//!   remain in place.
//! - **Coherent persistence.** [`IncrementalFstSet::checkpoint`] and
//!   [`IncrementalFstMap::checkpoint`] capture the base, buffer and revision together.
//! - **Checked restore.** A buffer restored from serialised form is validated before use. A
//!   malformed one is rejected rather than read.
//! - **Checked addressing.** Arena offsets never exceed `u32`. Exhaustion is an error.
//! - **Non-blocking streams.** A stream snapshots the state when created and holds no lock.
//!
//! # Persistence
//!
//! The crate performs no file I/O on its own behalf. A container's full state is one
//! [`Checkpoint`]: the FST bytes plus the pending mutations, captured together.
//!
//! ```
//! use incremental_fst::{FstChangeType, IncrementalFstSet};
//!
//! let set = IncrementalFstSet::new(None)?;
//! set.insert(b"apple".to_vec())?;
//! set.insert(b"apricot".to_vec())?;
//! assert!(set.contains(b"apple")?);
//!
//! // Fold both keys into the persisted FST, then remove one: a pending tombstone.
//! set.force_rebuild()?;
//! set.remove(b"apple")?;
//! assert!(!set.contains(b"apple")?);
//!
//! // The checkpoint carries the pending tombstone, so the restored set agrees.
//! let restored = IncrementalFstSet::from_checkpoint(set.checkpoint(), None)?;
//! assert!(!restored.contains(b"apple")?);
//! assert!(restored.contains(b"apricot")?);
//!
//! assert_eq!(set.force_rebuild()?.change_type, FstChangeType::FstRebuilt);
//! assert_eq!(set.len()?, 1);
//! # Ok::<(), incremental_fst::IncrementalFstError>(())
//! ```
//!
//! A map works the same way:
//!
//! ```
//! use incremental_fst::IncrementalFstMap;
//!
//! let map = IncrementalFstMap::new(None)?;
//! map.insert(b"apple".to_vec(), 1)?;
//! map.insert(b"apple".to_vec(), 2)?;
//! assert_eq!(map.get(b"apple")?, Some(2));
//! map.remove(b"apple")?;
//! assert_eq!(map.get(b"apple")?, None);
//! # Ok::<(), incremental_fst::IncrementalFstError>(())
//! ```
//!
//! # Features
//!
//! - `serde` (default): derives `Serialize` for the arena types, and `Deserialize` through
//!   validation, so pending mutations can be stored in a format of your choosing.
//! - `mmap` (opt-in, not a default feature): enables the `unsafe` constructors
//!   `from_persisted_mmap`. Prefer
//!   `from_persisted_file`, which copies the file and needs no such contract.

pub use fst;

mod checkpoint;
mod core;
mod error;
mod map;
mod metrics;
mod set;
mod types;

#[cfg(feature = "pulse")]
#[doc(hidden)]
pub mod pulse;

#[cfg(test)]
mod arena_failure_tests;
#[cfg(test)]
mod predicate_differential_tests;
#[cfg(test)]
mod rollback_tests;

pub use checkpoint::{Checkpoint, MapCheckpoint, SetCheckpoint};
pub use error::{IncrementalFstError, Result};
pub use map::{
    CompactArenaMap, IncrementalFstMap, LiveEntries as MapLiveEntries, MapBufferSnapshot,
    MergedMapStream, RawEntries as MapRawEntries,
};
pub use metrics::FstMetricsSnapshot;
pub use set::{
    CompactArenaSet, IncrementalFstSet, LiveKeys as SetLiveKeys, MergedSetStream,
    RawEntries as SetRawEntries, SetBufferSnapshot,
};
pub use types::{FstChangeType, FstConfigOptions, FstMutationResult};
