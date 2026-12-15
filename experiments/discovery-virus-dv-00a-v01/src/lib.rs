//! Discovery Virus DV-00A.0/.1 -- standalone native recognition-floor instrument.
//!
//! Scope is deliberately narrow: instrument foundation and the native
//! recognition floor (A0 lexical reference, A1 compiled variable-slot
//! recognition). No contextual learning, no generational propagation, no
//! identity resolution, no production dependency and no authority promotion.
//!
//! All performance numbers are produced by the binary and stored as raw
//! receipts; the markdown reports are generated from those receipts.

pub mod ac;
pub mod alex;
pub mod alloc;
pub mod atlas;
pub mod fixtures;
pub mod harness;
pub mod json;
pub mod matcher_a1;
pub mod mem;
pub mod negctl;
pub mod normalize;
pub mod offset_controls;
pub mod pattern;
pub mod population;
pub mod refmatch;
pub mod registry;
pub mod sha256;
pub mod token;

#[global_allocator]
static GLOBAL_ALLOCATOR: alloc::CountingAllocator = alloc::CountingAllocator;

pub const CAMPAIGN: &str = "discovery-virus-dv-00a-v01";
pub const CONTRACT_ID: &str = "DV00A-EXECUTION-CONTRACT-V02";
pub const SOURCE_SHA256: &str = "46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3";
pub const SOURCE_BYTES: usize = 159_398;
pub const SOURCE_WORDS: usize = 26_182;
pub const REGISTRY_SHA256: &str =
    "d8f8fde2f019a98d34646cd9954015091db2fdf4df4bf08e60d130735ef0c9b7";
pub const REGISTRY_BYTES: usize = 14_704;
