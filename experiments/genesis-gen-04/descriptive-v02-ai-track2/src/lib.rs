//! Isolated descriptive GEN-04 runner, V02.
//! The frozen GEN-02/03/04 implementation modules are imported read-only by path.

#[path = "../../../genesis-gen-03/crates/gen_03_flight/src/alloc_audit.rs"]
pub mod alloc_audit;
#[path = "../../../genesis-gen-02/crates/gen_02_preflight/src/auditor.rs"]
pub mod auditor;
#[path = "../../../genesis-gen-02/crates/gen_02_phase2/src/containment.rs"]
pub mod containment;
#[path = "../../../genesis-gen-03/crates/gen_03_flight/src/direct_runtime.rs"]
pub mod direct_runtime;
#[path = "../../../genesis-gen-02/crates/gen_02_phase1/src/engine.rs"]
#[allow(dead_code)]
pub mod engine;
#[path = "../../crates/gen_04_qual/src/envelopes_and_atlas.rs"]
pub mod envelopes_and_atlas;
#[path = "../../crates/gen_04_qual/src/frozen_arms.rs"]
pub mod frozen_arms;
#[path = "../../../genesis-gen-02/crates/gen_02_phase1/src/pack_eval.rs"]
pub mod pack_eval;
#[path = "../../../genesis-gen-02/crates/gen_02_phase2/src/policy.rs"]
pub mod policy;
#[path = "../../../genesis-gen-03/crates/gen_03_flight/src/shared.rs"]
pub mod shared;

pub mod gates;
pub mod packet_validation;
pub mod reporting;
pub mod residual_atlas;
pub mod runner;
pub mod status;
pub mod synthetic;
pub mod timing;
pub mod track2;
mod track2_metrics;

pub use genesis_gen04_descriptive_v01 as estimands_v01;
