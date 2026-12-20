//! Discovery Virus VII (`DV-00A.3b-C` · The Composition of Competence).
//!
//! Standalone, CPU-only, single-threaded native Rust crate reusing frozen parent sensing
//! (`P6_UNION_B02`), tokenization, Boundary Field, Alex, A1 patterns, and Parent ABI (`RF0`),
//! while evaluating:
//! - C0: Append-only parent DV VI evidence reconciliation
//! - C1: Head-specific feature ABI (`U_base`, `U_adm = RF0+RF3`, `U_typ = RF0+RF1`, `U_onto`)
//!       + exact open-addressed flat lookup & deferred post-admission evaluation
//! - C2: 2x2 Admission x Typing composition factorial (`C00`, `C01`, `C10`, `C11`)
//! - C3: 2x2 Negative-volume x weighting isolation (`NG00`, `NG01`, `NG10`, `NG11`)
//! - C4: Occurrence-identity boundary policy preservation (`BC0` vs `BC1` vs `BC3`)
//! - C5: 2x2 Ontology support vs ambiguity deferral (`OA00`, `OA01`, `OA10`, `OA11`)
//! - C6..C8: Prospective freeze, unseen non-WM fresh evaluation, CPU-only latency & V3 audit

pub mod abi;
pub mod ac;
pub mod admission_l0;
pub mod alex;
pub mod atlas_iface_m8;
pub mod boundary_field;
pub mod calibration;
pub mod candidates;
pub mod consumer_l0;
pub mod consumers;
pub mod corpus_synth;
pub mod diagnostics;
pub mod discriminators;
pub mod eval_pipeline_m;
pub mod features;
pub mod features_m4;
pub mod fresh_r5;
pub mod frontier_and_eval;
pub mod generation;
pub mod head_abi;
pub mod json;
pub mod kernel;
pub mod kernel_m2;
pub mod learners_m1;
pub mod matcher_a1;
pub mod normalize;
pub mod pattern;
pub mod pop_ar;
pub mod pop_ga;
pub mod proposers_ext;
pub mod recognition;
pub mod rendezvous_l_prep;
pub mod scorer;
pub mod sha256;
pub mod stage_a;
pub mod stage_c0_c5;
pub mod stage_c6_c8;
pub mod stage_l1_access;
pub mod stage_l2_l9;
pub mod stage_r0_r1;
pub mod stage_r2_geometry;
pub mod stage_r3_r4_r5;
pub mod stage_r6_r7;
pub mod token;
pub mod verification;

pub const CANONICAL_ATLAS_ROOT: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas";
pub const CONSUMER_R_ROOT: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\consumers\dv-00a-03b-r-v01";
pub const CONSUMER_C_ROOT: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\consumers\dv-00a-03b-c-v01";
pub const DV_RV01_BANK_ROOT: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-RV-01";
pub const DV7_FROZEN_CAP_PATH: &str = r"C:\code land\clean-rust\experiments\discovery-virus-dv-00a-03b-composition-v01\artifacts\DV7-FROZEN-GENERATION.dv7cap";
pub const EK01_FROZEN_BIN_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-EK-01\frozen_gen_k3_v1.bin";
