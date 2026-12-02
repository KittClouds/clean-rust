//! Phoenix Forge core: content-addressed, revision-aware incremental
//! compilation beneath the Phoenix producer contract.
//!
//! Layering (FIC-01 scope):
//! - `structure`: edit-tolerant region segmentation (no fixed chapter count).
//! - `keys`: versioned dependency contracts and content-addressed compute keys.
//! - `revision`: one source revision as ordered region *instances*; an
//!   instance's computation key is separate from its occurrence identity.
//! - `cache`: transient computation cache keyed only by compute key.
//! - `pool`: resident CPU model sessions with bounded, byte-aware scheduling.
//! - `ner`: incremental and independent clean NER execution paths.
//! - `assemble`: region-local payloads rebased to absolute coordinates.
//!
//! Nothing here persists source text, mentions, or payloads.

pub mod assemble;
pub mod cache;
pub mod downstream;
pub mod edits;
pub mod identity;
pub mod keys;
pub mod ner;
pub mod pins;
pub mod pool;
pub mod producer;
pub mod revision;
pub mod structure;
pub mod util;

pub use anyhow::{Error, Result};

#[cfg(test)]
mod identity_tests;
