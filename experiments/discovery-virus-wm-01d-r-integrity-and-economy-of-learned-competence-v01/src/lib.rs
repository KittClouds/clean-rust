//! Discovery Virus VII (`DV-00A.3b-C` · The Composition of Competence) + DV-WM-01B/C/D Extensions.
//!
//! Standalone, CPU-only, single-threaded native Rust crate reusing frozen parent sensing
//! (`P6_UNION_B02`), tokenization, Boundary Field, Alex, A1 patterns, and Parent ABI (`RF0`).

pub mod abi;
pub mod ac;
pub mod acquisition;
pub mod admission_l0;
pub mod alex;
pub mod associative_register;
pub mod atlas_iface_m8;
pub mod attention;
pub mod boundary_field;
pub mod calibration;
pub mod candidates;
pub mod consumer_l0;
pub mod consumers;
pub mod corpus_synth;
pub mod demand_driven;
pub mod diagnostics;
pub mod discriminators;
pub mod eligibility;
pub mod eval_pipeline_m;
pub mod exact_register;
pub mod features;
pub mod features_m4;
pub mod fresh_r5;
pub mod frontier_and_eval;
pub mod generation;
pub mod head_abi;
pub mod integrity;
pub mod json;
pub mod kernel;
pub mod kernel_m2;
pub mod learners_m1;
pub mod lifecycle;
pub mod matcher_a1;
pub mod normalize;
pub mod pattern;
pub mod pop_ar;
pub mod pop_ga;
pub mod proposers_ext;
pub mod recognition;
pub mod regime;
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
pub mod wm01d_math;
pub mod wm01d_eval;
pub mod wm01d_features;
pub mod wm01d_generation;
pub mod wm01d_d2_d3;
pub mod wm01d_d4_d5;
pub mod wm01dr_r1_native;
pub mod wm01dr_r2_integrity;
pub mod wm01dr_r3_counterfactual;
pub mod wm01dr_generation;

pub const CANONICAL_ATLAS_ROOT: &str = r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas";
pub const CONSUMER_R_ROOT: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\consumers\dv-00a-03b-r-v01";
pub const CONSUMER_C_ROOT: &str =
    r"D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\consumers\dv-00a-03b-c-v01";
pub const DV_RV01_BANK_ROOT: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-RV-01";
pub const DV_WM01B_BANK_ROOT: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01B";
pub const DV7_FROZEN_CAP_PATH: &str = r"C:\code land\clean-rust\experiments\discovery-virus-dv-00a-03b-composition-v01\artifacts\DV7-FROZEN-GENERATION.dv7cap";
pub const EK01_FROZEN_BIN_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-EK-01\frozen_gen_k3_v1.bin";
pub const DVRVGEN2_FROZEN_BIN_PATH: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-RV-01\frozen_rendezvous_gen_v2.bin";

pub const DV_WM01C_BANK_ROOT: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01C";
pub const DV_WM01D_BANK_ROOT: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01D";
pub const DV_WM01DR_BANK_ROOT: &str = r"D:\Kinetic-Kammi\Research-Banks\DV-WM-01D-R";
