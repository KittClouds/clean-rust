//! B4: Associative functional sufficiency comparators (`AM0-AM6`) & controlled math instruments.
//!
//! Pure `std` Rust implementation covering:
//! - `AM0..AM5` associative operators, scope-conditioned resets, norm bounds, and `WB-NC33..WB-NC39` safety guards
//! - `AM6` exact witness register + associative residual field combiner interface
//! - `AssociativeMemoryLedger` & quantized payloads (`AM-G` physical byte accounting)
//! - Controlled synthetic mathematical experiments `AM-A..AM-E`

pub mod am6;
pub mod experiments;
pub mod ledger;
pub mod operators;

pub use am6::{
    Am6CombinationPolicy, Am6CombinedLogits, Am6ExactPlusAssociativeCombiner,
    AssociativeResidualField, ExactRegisterSignal, ExactRegisterSource, ResidualChannelLayout,
};
pub use experiments::{
    run_all_b4_math_experiments, run_am_a_orthogonal_preservation,
    run_am_b_nonorthogonal_interference_sweep, run_am_c_competing_interpretations,
    run_am_d_long_gap_retention, run_am_e_cross_surface_transfer, AmAModeMetrics, AmAResult,
    AmBResult, AmBSweepRow, AmCResult, AmCRow, AmDResult, AmDRow, AmEModeRow, AmEResult,
    B4MathSuiteOutput, AM_B_COSINES, AM_D_GAPS,
};
pub use ledger::{
    AmGPhysicalBudgetHelper, AssociativeMemoryLedger, PayloadEncoding, QuantizedMatrixPayload,
    QuantizedPayloadData,
};
pub use operators::{
    check_finite_scalar, check_finite_slice, dot, l2_norm, l2_norm_sq, normalize_unit,
    Am3WriteGate, Am5ScopedBank, AmMode, AssociativeConfig, AssociativeError, AssociativeRegister,
    ScopeId, ScopeResetReport, WriteAuthorization, WriteReport, WriteStatus, ZeroNormPolicy,
    DEFAULT_ZERO_NORM_EPS,
};
