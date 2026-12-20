//! Stream II: Analytical feasible weighting ratio (`kappa = lambda_par / lambda_perp`)
//! intervals, competitor taxonomy, and non-oracle adaptive policies.

use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum BlockerCategory {
    None,
    SourceRetention,
    WrongEntity,
    WrongRole,
    OtherTemplate,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct RatioIntervalReport {
    pub feasible: bool,
    pub kappa_min: f64,
    pub kappa_max: f64,
    pub interval_width: f64,
    pub empty_reason: String,
    pub lower_blocker: BlockerCategory,
    pub upper_blocker: BlockerCategory,
    pub num_unbounded_upper: bool,
}

/// Computes the exact open-to-open interval `(kappa_min, kappa_max)` for `kappa = lambda_par / lambda_perp > 0`
/// where target index `target_idx` achieves `kappa * a_t + b_t > kappa * a_j + b_j` for all `j != target_idx`
/// (excluding any explicit indices such as same-entity paraphrase ties if requested).
pub fn solve_feasible_kappa_interval(
    target_idx: usize,
    a_scores: &[f64],
    b_scores: &[f64],
    skip_mask: &[bool],
    source_idx: Option<usize>,
    entity_ids: &[u32],
    roles: &[u8],
) -> RatioIntervalReport {
    let at = a_scores[target_idx];
    let bt = b_scores[target_idx];
    let tgt_ent = entity_ids[target_idx];
    let tgt_role = roles[target_idx];

    let mut lo = 0.0_f64;
    let mut hi = f64::INFINITY;
    let mut lo_cat = BlockerCategory::None;
    let mut hi_cat = BlockerCategory::None;

    let classify = |j: usize| -> BlockerCategory {
        if source_idx == Some(j) {
            return BlockerCategory::SourceRetention;
        }
        if entity_ids[j] != tgt_ent {
            return BlockerCategory::WrongEntity;
        }
        if roles[j] != tgt_role {
            return BlockerCategory::WrongRole;
        }
        BlockerCategory::OtherTemplate
    };

    for j in 0..a_scores.len() {
        if j == target_idx || (!skip_mask.is_empty() && skip_mask[j]) {
            continue;
        }
        let da = at - a_scores[j];
        let rhs = b_scores[j] - bt; // Need kappa * da > rhs
        if da.abs() <= 1e-12 {
            if rhs >= -1e-12 {
                return RatioIntervalReport {
                    feasible: false,
                    kappa_min: f64::NAN,
                    kappa_max: f64::NAN,
                    interval_width: 0.0,
                    empty_reason: format!("always_dominated_by_{:?}", classify(j)),
                    lower_blocker: classify(j),
                    upper_blocker: classify(j),
                    num_unbounded_upper: false,
                };
            }
        } else if da > 0.0 {
            let bound = rhs / da;
            if bound > lo {
                lo = bound;
                lo_cat = classify(j);
            }
        } else {
            let bound = rhs / da; // since da < 0, kappa < rhs / da
            if bound < hi {
                hi = bound;
                hi_cat = classify(j);
            }
        }
    }

    if lo >= hi || hi <= 0.0 {
        let reason = if hi <= 0.0 {
            format!("negative_upper_bound_{:?}", hi_cat)
        } else {
            format!("conflict_{:?}_vs_{:?}", lo_cat, hi_cat)
        };
        return RatioIntervalReport {
            feasible: false,
            kappa_min: lo,
            kappa_max: hi,
            interval_width: 0.0,
            empty_reason: reason,
            lower_blocker: lo_cat,
            upper_blocker: hi_cat,
            num_unbounded_upper: false,
        };
    }

    RatioIntervalReport {
        feasible: true,
        kappa_min: lo,
        kappa_max: hi,
        interval_width: if hi.is_finite() { hi - lo } else { f64::INFINITY },
        empty_reason: "feasible".into(),
        lower_blocker: lo_cat,
        upper_blocker: hi_cat,
        num_unbounded_upper: !hi.is_finite(),
    }
}

/// Non-oracle inference-time weighting policies fitted strictly on DEV statistics.
#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AdaptiveKappaPolicySpec {
    pub fixed_global_kappa: f64,
    pub per_relation_kappa: Vec<(String, f64)>,
    /// Linear slope+intercept `clamp(slope * participation + intercept, kappa_floor, kappa_cap)` fitted on DEV.
    pub part_slope: f64,
    pub part_intercept: f64,
    pub kappa_floor: f64,
    pub kappa_cap: f64,
    /// Minimum participation below which query should abstain / fall back.
    pub min_participation_abstain: f64,
}

impl AdaptiveKappaPolicySpec {
    pub fn choose_participation_conditioned(&self, participation: f64) -> Option<f64> {
        if participation < self.min_participation_abstain {
            return None;
        }
        let raw = self.part_slope * participation + self.part_intercept;
        Some(raw.clamp(self.kappa_floor, self.kappa_cap))
    }
}
