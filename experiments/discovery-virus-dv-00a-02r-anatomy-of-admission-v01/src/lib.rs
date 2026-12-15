//! Discovery Virus II-B (`DV-00A.2R · The Anatomy of Admission`).
//!
//! Reconciles V01 contextual-field evidence, resolves the 1,016 vs 1,040 and 7.93 vs 8.12
//! accessibility discrepancy via append-only provenance, audits occurrence-level admission
//! residuals (R1), isolates minimal relational features & counterfactual controls (R2),
//! separates entity-existence and conditional-type calibration (R3), reconciles full-path
//! A0-preserving compute & 3-regime vocab costs (R4), and builds an independent fresh
//! evaluation panel (R5) while stopping strictly before A5/A6.

pub mod ac;
pub mod alex;
pub mod alloc;
pub mod audit;
pub mod cal_r3;
pub mod calibration;
pub mod candidates;
pub mod comp_r4;
pub mod corpus_synth;
pub mod discriminators;
pub mod features;
pub mod fresh_r5;
pub mod json;
pub mod matcher_a1;
pub mod mem;
pub mod normalize;
pub mod pattern;
pub mod reconcile_r0;
pub mod registry;
pub mod relational_r2;
pub mod residuals_r1;
pub mod scorer;
pub mod sha256;
pub mod token;

#[global_allocator]
static GLOBAL_ALLOCATOR: alloc::CountingAllocator = alloc::CountingAllocator;

pub const CAMPAIGN: &str = "discovery-virus-dv-00a-02r-anatomy-of-admission-v01";
pub const CONTRACT_ID: &str = "DV00A2R-EXECUTION-CONTRACT-V01";
pub const PARENT_V01_DIR: &str = "../discovery-virus-dv-00a-02-contextual-field-v01";
pub const SOURCE_SHA256: &str = "46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3";
pub const REGISTRY_SHA256: &str =
    "d8f8fde2f019a98d34646cd9954015091db2fdf4df4bf08e60d130735ef0c9b7";
