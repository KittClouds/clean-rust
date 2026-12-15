//! Discovery Virus III — Camp III-B.1 (`DV-00A.3a · The Accessibility Ridge`).
//!
//! Bounded exploratory research instrument investigating generalized candidate accessibility
//! (`P0..P6`: Exhaustive enumeration/cheap scoring, sparse `DV-BF` Boundary Field `BF0..BF5`,
//! untyped `BILOU`, generalized observation geometries `G0..G_SHAM`, bounded boundary repair,
//! and complementary unions) with matched factorial discrimination attribution (`T00/T01/T10/T11`)
//! and full-path computational economics (`W0..W10`).

pub mod ac;
pub mod alex;
pub mod alloc;
pub mod audit;
pub mod bench_stage_g;
pub mod boundary_field;
pub mod calibration;
pub mod candidates;
pub mod controls_ar;
pub mod corpus_synth;
pub mod discriminators;
pub mod features;
pub mod fresh_r5;
pub mod frontier_and_eval;
pub mod json;
pub mod matcher_a1;
pub mod mem;
pub mod normalize;
pub mod pattern;
pub mod pop_ar;
pub mod proposers_ext;
pub mod registry;
pub mod scorer;
pub mod sha256;
pub mod stage_a;
pub mod token;

#[global_allocator]
static GLOBAL_ALLOCATOR: alloc::CountingAllocator = alloc::CountingAllocator;

pub const CAMPAIGN: &str = "discovery-virus-dv-00a-03a-accessibility-ridge-v01";
pub const CONTRACT_ID: &str = "DV00A3A-EXECUTION-CONTRACT-V01";
pub const PARENT_V02R_DIR: &str = "../discovery-virus-dv-00a-02r-anatomy-of-admission-v01";
pub const PARENT_V02_DIR: &str = "../discovery-virus-dv-00a-02-contextual-field-v01";
pub const PARENT_V01_DIR: &str = "../discovery-virus-dv-00a-v01";
pub const SOURCE_SHA256: &str = "46e0435a6946baa60b00ba15ea30d222e78c04078cab02095477695bdb3fa7e3";
pub const REGISTRY_SHA256: &str =
    "d8f8fde2f019a98d34646cd9954015091db2fdf4df4bf08e60d130735ef0c9b7";
