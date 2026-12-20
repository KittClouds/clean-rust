#![forbid(unsafe_code)]
//! GRIMOIRE GR-01 construction bridge. Contracts are in the campaign directory.
//!
//! The transducer reads a K0 `Snapshot` only. It never holds a mutable registry or evidence store.

pub mod envelope;
pub mod registry;
pub mod semantic;
pub mod transduce;
