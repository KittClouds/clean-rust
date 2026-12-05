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
//! Removal from the persisted component is a tombstone rather than an erasure, which is
//! why deletions have their own rebuild threshold.
//!
//! # Persistence
//!
//! The crate performs no file I/O on its own behalf. A container's full state is two
//! pieces, and writing them is the caller's job:
//!
//! - the FST bytes, from [`IncrementalFstSet::persisted_fst_as_bytes`] or
//!   [`IncrementalFstMap::persisted_fst_as_bytes`];
//! - the pending mutations, from [`IncrementalFstSet::buffers_snapshot`] or
//!   [`IncrementalFstMap::buffers_snapshot`].
//!
//! Every mutating call returns an [`FstMutationResult`] saying whether the FST was
//! rebuilt or only the buffer moved, so a caller can skip rewriting the FST when it did
//! not change.
//!
//! ```
//! use incremental_fst::{FstChangeType, IncrementalFstSet};
//!
//! let set = IncrementalFstSet::new(None)?;
//! set.insert(b"apple".to_vec())?;
//! set.insert(b"apricot".to_vec())?;
//! assert!(set.contains(b"apple")?);
//!
//! set.remove(b"apple")?;
//! assert!(!set.contains(b"apple")?);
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
//! - `serde` (default): derives `Serialize`/`Deserialize` for the two arena types and
//!   their snapshots, so pending mutations can be stored in a format of your choosing.
//! - `mmap` (default): enables [`IncrementalFstSet::from_persisted_mmap`] and
//!   [`IncrementalFstMap::from_persisted_mmap`].

pub use fst;

mod core;
mod error;
mod map;
mod metrics;
mod set;
mod types;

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
