//! Constellation Greenfield I · Native Computational Organs
//!
//! Independent product-geometry factors, exact primal-dual simplex feasibility
//! & Caratheodory insufficiency witnesses, compact FP16 Lorentz structural
//! sidecars, bounded SPD coupling, and certified partial support bounds.
//!
//! Standalone DEV-ONLY research crate; zero canonical or production edits.

pub mod coupling_and_product;
pub mod feasibility;
pub mod historical_hybrid;
pub mod structural_sidecar;

pub use coupling_and_product::{
    ActivationDecision, BoundedFactorCoupling, FactorActivationPolicy, FactorCostSpec,
    ProductQueryCompiler,
};
pub use feasibility::{
    DualCompetitorWitness, FactorFeasibilityOracle, FactorSupportBound, MissingnessPolicy,
    PartialFactorQuery, RobustWeightPolytope,
};
pub use historical_hybrid::{HistoricalHybridFactorization, HybridParityResult};
pub use structural_sidecar::{
    LorentzQueryCompiler, StructuralSidecarF16, exact_tree_distance, f16_bits_to_f32, f32_to_f16_bits,
};

pub fn crate_version() -> &'static str {
    env!("CARGO_PKG_VERSION")
}
