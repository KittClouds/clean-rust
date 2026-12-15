//! Discovery Virus II (`DV-00A.2 · The Contextual Field`) -- standalone experimental instrument.
//!
//! Investigates minimal contextual sufficiency (`C0..C4`), corpus-native recognition
//! competence (`A2` prototypes, `A3` averaged perceptron & L2 logistic comparator,
//! `A4` frozen reliability variants), calibration/abstention, feature collision ambiguity,
//! sentence-boundary geometry, and computational economics.
//!
//! Strictly stops before `A5` selective escalation, `A6` identity partitioning,
//! generational promotion, circular self-training, or production edits.

pub mod ac;
pub mod alex;
pub mod alloc;
pub mod audit;
pub mod bench;
pub mod calibration;
pub mod candidates;
pub mod collision;
pub mod corpus_synth;
pub mod discriminators;
pub mod features;
pub mod json;
pub mod matcher_a1;
pub mod mem;
pub mod negctl;
pub mod normalize;
pub mod pattern;
pub mod registry;
pub mod scorer;
pub mod sentence_audit;
pub mod sha256;
pub mod token;

#[global_allocator]
static GLOBAL_ALLOCATOR: alloc::CountingAllocator = alloc::CountingAllocator;

pub const CAMPAIGN: &str = "discovery-virus-dv-00a-02-contextual-field-v01";
pub const CONTRACT_ID: &str = "DV00A2-EXECUTION-CONTRACT-V01";
pub const SOURCE_SHA256: &str = "46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3";
pub const SOURCE_BYTES: usize = 159_398;
pub const REGISTRY_SHA256: &str =
    "d8f8fde2f019a98d34646cd9954015091db2fdf4df4bf08e60d130735ef0c9b7";
pub const REGISTRY_BYTES: usize = 14_704;
