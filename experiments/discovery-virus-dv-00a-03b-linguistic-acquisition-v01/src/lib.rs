//! Discovery Virus V — Camp III-B.2 (`DV-00A.3b-L · The Rendezvous`).
//!
//! Stage L0 Admission Gate (`LA-01R`), Interface & Authority Verification (`dv-acquisition-v1`),
//! L0.4 Narrow Mechanism Parent Reconciliation, and Full Grounded Natural-Language Stages L1–L11.

pub mod ac;
pub mod admission_l0;
pub mod alex;
pub mod alloc;
pub mod atlas_iface_m8;
pub mod audit;
pub mod boundary_field;
pub mod calibration;
pub mod candidates;
pub mod consumer_l0;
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
pub mod reconcile_l0;
pub mod registry;
pub mod rendezvous_l_prep;
pub mod scorer;
pub mod sha256;
pub mod stage_a;
pub mod stage_l10_l11;
pub mod stage_l1_access;
pub mod stage_l2_l9;
pub mod stage_m0;
pub mod supervision_m5;
pub mod token;

#[global_allocator]
static GLOBAL_ALLOCATOR: alloc::CountingAllocator = alloc::CountingAllocator;

pub const CAMPAIGN: &str = "discovery-virus-dv-00a-03b-linguistic-acquisition-v01";
pub const CONTRACT_ID: &str = "DV00A3BL-EXECUTION-CONTRACT-V01";
pub const CANONICAL_ATLAS_ROOT: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas";
