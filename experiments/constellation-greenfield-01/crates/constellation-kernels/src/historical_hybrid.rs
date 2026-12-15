use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct HybridParityResult {
    pub distance: f64,
    pub hybrid_blended_dist: f64,
    pub hybrid_rank_score: f64,
}

/// Stabilized scalarized factorization of the historical Phoenix Hybrid geometry:
/// `cosh(kappa * d_H) = cosh(kappa * (h_q - h_d)) + sinh(kappa * h_q) * sinh(kappa * h_d) * (1 - s)`
/// where `kappa = sqrt(c)` and `s = clamp(u_q . u_d, -1, 1)`.
///
/// Avoids duplicating the `dim`-dimensional semantic direction inside a separate
/// `Poincare` vector and eliminates `(1 - c r^2)` subtraction cancellation.
pub struct HistoricalHybridFactorization;

impl HistoricalHybridFactorization {
    #[inline]
    pub fn depth_to_hyperbolic_radius(
        depth: f64,
        depth_scale: f64,
        min_non_root: f64,
        max_h: f64,
    ) -> f64 {
        let safe_d = depth.max(0.0);
        let raw = depth_scale * safe_d.ln_1p();
        let with_floor = if safe_d > 0.0 {
            raw.max(min_non_root)
        } else {
            0.0
        };
        with_floor.min(max_h)
    }

    #[inline]
    pub fn factorized_hyperbolic_distance(
        cos_sim: f64,
        hq: f64,
        hd: f64,
        curvature_c: f64,
    ) -> f64 {
        let kap = curvature_c.abs().max(1e-12).sqrt();
        let s = cos_sim.clamp(-1.0, 1.0);
        let xq = kap * hq.max(0.0);
        let xd = kap * hd.max(0.0);
        let prod = xq + xd;
        // Stable asymptotic branch for extreme hyperbolic radii (avoids cosh/sinh overflow)
        if prod > 22.0 && (1.0 - s) > 1e-12 {
            // cosh(d) ~ exp(xq + xd) * (1 - s) / 4 -> acosh ~ xq + xd + ln((1-s)/2)
            let d = prod + ((1.0 - s) * 0.5).ln();
            return d.max((hq - hd).abs()) / kap;
        }
        let val = (xq - xd).cosh() + xq.sinh() * xd.sinh() * (1.0 - s);
        if val <= 1.0 {
            0.0
        } else {
            val.acosh() / kap
        }
    }

    #[inline]
    pub fn eval_blended(
        cos_sim: f64,
        hq: f64,
        hd: f64,
        w_semantic: f64,
        w_hierarchy: f64,
        curvature_c: f64,
    ) -> HybridParityResult {
        let s = cos_sim.clamp(-1.0, 1.0);
        let d_h = Self::factorized_hyperbolic_distance(s, hq, hd, curvature_c);
        let total = (w_semantic + w_hierarchy).max(1e-12);
        let ws = w_semantic / total;
        let wh = w_hierarchy / total;
        let blended = ws * (1.0 - s) + wh * d_h;
        HybridParityResult {
            distance: d_h,
            hybrid_blended_dist: blended,
            hybrid_rank_score: 1.0 / (1.0 + blended),
        }
    }
}
