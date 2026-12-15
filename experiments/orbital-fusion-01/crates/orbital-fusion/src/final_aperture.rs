//! Stream IV: Final Aperture — Provider-aware 3D `(c, a, b)` anchored polytope upper bounds,
//! explicit operating modes, and conservative verification contracts.

use serde::{Deserialize, Serialize};

use orbital_kernels_v2::polygon_aperture::polygon_max_norm_on_unit_disk;

use crate::{FusionError, Result};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum AcquisitionProviderKind {
    PrecomputedOverlaps,
    ColdExhaustiveF32,
    ColdQuantizedTq4Empirical,
    IndexedExactCandidateSlot,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum AcquisitionMode {
    FastEmpirical,
    DeterministicCertified,
    ExhaustiveExact,
    BudgetLimitedAdaptive,
    EconomicFallback,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AnchoredPolytopeResult {
    pub upper_bound: f64,
    pub worst_c: f64,
    pub bins_evaluated: usize,
    pub any_feasible_bin: bool,
    pub status: String,
}

/// Deterministic conservative upper bound on `sup_{(c,a,b)} (c + sqrt(a^2 + b^2))`
/// over the 3D intersection:
/// - `c in [c_min, c_max]`
/// - `a^2 + b^2 <= min(active_norm^2, 1.0 - c^2)`
/// - `c + a cos(theta_j) + b sin(theta_j) <= thresholds[j]` for every directional scan `j`.
///
/// Method (provably sound): partitions `[c_min, c_max]` into `num_bins` contiguous sub-intervals `[c0, c1]`.
/// Across any bin `[c0, c1]`, any feasible point `(c, a, b)` satisfies `c <= c1` and
/// `a cos(th_j) + b sin(th_j) <= thresholds[j] - c0` with `sqrt(a^2 + b^2) <= R_max(c0, c1)`,
/// turning each bin directly into a relaxed 2D unit-disk polygon bound `c1 + R_max * U_P((t - c0)/R_max)`.
pub fn anchored_3d_polytope_upper_bound(
    thetas: &[f64],
    thresholds: &[f64],
    c_min: f64,
    c_max: f64,
    active_norm: f64,
    num_bins: usize,
) -> AnchoredPolytopeResult {
    let bins = num_bins.max(8);
    if c_min > c_max + 1e-12 || active_norm < 0.0 {
        return AnchoredPolytopeResult {
            upper_bound: f64::NEG_INFINITY,
            worst_c: 0.0,
            bins_evaluated: 0,
            any_feasible_bin: false,
            status: "empty_c_range".into(),
        };
    }
    let lo_c = c_min.clamp(-1.0, 1.0);
    let hi_c = c_max.clamp(lo_c, 1.0);
    if thetas.is_empty() || thetas.len() != thresholds.len() {
        // Without directional constraints, global max over c^2 + r^2 <= 1, r <= active_norm
        let r_max = active_norm.min((1.0 - lo_c.max(0.0).min(hi_c).powi(2)).max(0.0).sqrt());
        return AnchoredPolytopeResult {
            upper_bound: hi_c + r_max,
            worst_c: hi_c,
            bins_evaluated: 1,
            any_feasible_bin: true,
            status: "unconstrained_directions".into(),
        };
    }

    let step = (hi_c - lo_c) / (bins as f64);
    let mut best_ub = f64::NEG_INFINITY;
    let mut worst_c = hi_c;
    let mut any_feas = false;
    let mut scaled_th = vec![0.0_f64; thresholds.len()];

    for b in 0..bins {
        let c0 = lo_c + (b as f64) * step;
        let c1 = if b + 1 == bins { hi_c } else { lo_c + ((b + 1) as f64) * step };
        // Smallest |c| in [c0, c1] gives largest 1 - c^2 disk envelope
        let min_abs_c = if c0 <= 0.0 && c1 >= 0.0 {
            0.0
        } else {
            c0.abs().min(c1.abs())
        };
        let r_sphere = (1.0 - min_abs_c * min_abs_c).max(0.0).sqrt();
        let r_max = active_norm.min(r_sphere);
        if r_max <= 1e-12 {
            let feas_zero = thresholds.iter().all(|&tj| c0 <= tj + 1e-11);
            if feas_zero {
                any_feas = true;
                let ub = c1;
                if ub > best_ub {
                    best_ub = ub;
                    worst_c = c1;
                }
            }
            continue;
        }
        // Threshold on unit disk after scaling by r_max: (t_j - c0) / r_max
        // Relax slightly by +1e-11 for IEEE roundoff conservation.
        let r_inv = r_max.recip();
        for (dst, &tj) in scaled_th.iter_mut().zip(thresholds.iter()) {
            *dst = (tj - c0) * r_inv + 1e-11;
        }
        let poly = polygon_max_norm_on_unit_disk(thetas, &scaled_th);
        if poly.status.starts_with("empty") {
            continue;
        }
        any_feas = true;
        let bin_ub = c1 + r_max * poly.u_poly;
        if bin_ub > best_ub {
            best_ub = bin_ub;
            worst_c = 0.5 * (c0 + c1);
        }
    }

    AnchoredPolytopeResult {
        upper_bound: best_ub,
        worst_c,
        bins_evaluated: bins,
        any_feasible_bin: any_feas,
        status: if any_feas { "bounded".into() } else { "infeasible".into() },
    }
}

/// Validates provider + mode pairing cleanly without masking unsupported claims.
pub fn validate_provider_contract(
    provider: AcquisitionProviderKind,
    mode: AcquisitionMode,
) -> Result<&'static str> {
    match (provider, mode) {
        (AcquisitionProviderKind::IndexedExactCandidateSlot, _) => Err(FusionError::UnsupportedProvider(
            "IndexedExactCandidateSlot is a documented integration slot with no mounted exact directional index".into(),
        )),
        (AcquisitionProviderKind::ColdQuantizedTq4Empirical, AcquisitionMode::DeterministicCertified) => {
            Err(FusionError::UnsupportedProvider(
                "ColdQuantizedTq4Empirical shortlists cannot issue deterministic exact certificates without per-vector residual bounds".into(),
            ))
        }
        (AcquisitionProviderKind::ColdExhaustiveF32, _) => Ok("cold_f32_non_accelerated_exact"),
        (AcquisitionProviderKind::PrecomputedOverlaps, _) => Ok("precomputed_2d_or_3d_solver_only"),
        (AcquisitionProviderKind::ColdQuantizedTq4Empirical, _) => Ok("cold_tq4_empirical_sublinear_rerank"),
    }
}
