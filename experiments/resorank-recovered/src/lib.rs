//! Harness crate for the recovered kittcore::resorank module.
//!
//! The resorank sources under `src/resorank/` are byte-identical to the upstream branch.
//! UPSTREAM DEFECT (recorded in PROVENANCE.md): two `#[cfg(test)]` modules in
//! `resorank/entropy.rs` and `resorank/scorer.rs` import `crate::types::FieldOccurrence`, but
//! kittcore has no crate-root `types` module. This harness-only alias supplies the path the
//! upstream tests expect so the tests compile; it does not alter the module.
pub mod resorank;

#[doc(hidden)]
pub mod types {
    pub use crate::resorank::types::*;
}
