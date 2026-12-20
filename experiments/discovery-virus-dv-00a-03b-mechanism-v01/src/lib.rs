//! Discovery Virus IV — Camp III-B.2 (`DV-00A.3b-M · The Generalization of Admission`).
//!
//! Parallel mechanism expedition developing factorized exact-mention admission `q(x)`,
//! conditional semantic typing `r_k(x)` (`K = 4`), local boundary compatibility (`BC0..BC4`),
//! counterfactual & group-balanced invariance (`M3..M5`), supervision geometry (`SG0..SG5`),
//! shifted calibration transport (`CAL0..CAL4`), shared sparse physical execution (`K0..K4`),
//! and fail-closed Linguistic Atlas interface (`dv-acquisition-v1`).

pub mod ac;
pub mod alex;
pub mod alloc;
pub mod atlas_iface_m8;
pub mod audit;
pub mod bench_m10;
pub mod boundary_field;
pub mod calibration;
pub mod candidates;
pub mod controls_m;
pub mod corpus_synth;
pub mod discriminators;
pub mod eval_pipeline_m;
pub mod features;
pub mod features_m4;
pub mod fresh_r5;
pub mod frontier_and_eval;
pub mod json;
pub mod kernel_m2;
pub mod learners_m1;
pub mod matcher_a1;
pub mod mem;
pub mod normalize;
pub mod pattern;
pub mod pop_ar;
pub mod pop_ga;
pub mod proposers_ext;
pub mod registry;
pub mod scorer;
pub mod sha256;
pub mod stage_a;
pub mod stage_m0;
pub mod supervision_m5;
pub mod token;

#[global_allocator]
static GLOBAL_ALLOCATOR: alloc::CountingAllocator = alloc::CountingAllocator;

pub const CAMPAIGN: &str = "discovery-virus-dv-00a-03b-mechanism-v01";
pub const CONTRACT_ID: &str = "DV00A3B-M-EXECUTION-CONTRACT-V01";
pub const PARENT_V03A_DIR: &str = "../discovery-virus-dv-00a-03a-accessibility-ridge-v01";
pub const PARENT_V02R_DIR: &str = "../discovery-virus-dv-00a-02r-anatomy-of-admission-v01";
