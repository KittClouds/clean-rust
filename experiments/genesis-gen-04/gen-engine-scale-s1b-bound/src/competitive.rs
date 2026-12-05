//! GEN-V4-01B competitive scalar top-k: certificate and bound-audit types.
//!
//! Scope is inventory-relative. A certificate states that the returned scalar prefix is the exact
//! top-k of the frozen post-acquisition inventory supplied to the query. It is not a corpus-wide
//! completeness claim, not a witness-delivery claim and not a sufficiency judgement.
//!
//! The candidate envelope is `U_i = K * cs_i`, where `cs_i` is the stored pre-structural key and
//! `K` is the multiplier from `DenseIndex::competitive_multiplier` (derivation in
//! `V4_01B_EXECUTABLE_BOUND_PROOF_V02.md`).

pub const CERT_VERSION: &str = "fob_v4_01b.certificate/v1";
pub const BOUND_CONTRACT: &str = "V4-01B-BC-02";
pub const SCOPE: &str = "inventory-relative: exact scalar top-k of the frozen post-acquisition inventory; not corpus-wide";
pub const COMPARATOR: &str = "final_score descending by f64::total_cmp, ties by internal document index ascending";

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Termination {
    #[default]
    NotRun,
    /// The scheduler scanned every admitted candidate; no bound exclusion was possible or needed.
    Exhaustive,
    /// The next candidate's upper bound was strictly below the k-th exact score.
    BoundExclusion,
    /// Fewer than k admitted candidates existed; the complete inventory was evaluated.
    InventoryBelowK,
    /// Unsupported configuration or numerical state: declared exhaustive fallback, no competitive claim.
    FallbackUnsupported(&'static str),
    /// A structural score exceeded its envelope: the remaining inventory was evaluated exhaustively.
    FallbackBoundViolation,
}

#[derive(Clone, Debug, Default)]
pub struct CompetitiveCertificate {
    pub version: &'static str,
    pub bound_contract: &'static str,
    pub scope: &'static str,
    pub comparator: &'static str,
    pub k_requested: usize,
    pub inventory_size: usize,
    /// Candidates structurally scored (includes hard-filter exclusions that were evaluated).
    pub evaluated: usize,
    /// Candidates skipped by the bound (never structurally scored).
    pub pruned: usize,
    /// Candidates removed by the metadata hard filter during evaluation.
    pub excluded: usize,
    pub k_multiplier: f64,
    pub kth_exact: Option<f64>,
    pub max_remaining_upper: Option<f64>,
    /// Evaluated candidates whose exact score equals the k-th exact score (tie boundary).
    pub tie_boundary_evaluated: usize,
    pub termination: Termination,
    pub bound_violations: u64,
    /// `CERTIFIED_INVENTORY_RELATIVE`, `NOT_CERTIFIED_FALLBACK_EXHAUSTIVE`, or `NOT_CERTIFIED_BOUND_VIOLATION`.
    pub exact_scalar_topk: &'static str,
}

/// Per-query audit of every structural score against its envelope `U_i = K * cs_i`.
#[derive(Clone, Debug, Default)]
pub struct BoundAudit {
    pub evaluated: u64,
    pub violations: u64,
    /// Candidates evaluated while the multiplier was unsupported (no envelope available).
    pub unsupported: u64,
    /// Candidates with a zero stored key (ratio undefined; bound requires exact zero).
    pub zero_key: u64,
    pub max_final_over_key: f64,
    pub max_final_over_bound: f64,
    pub min_slack: Option<f64>,
    /// Smallest strictly positive stored key observed by the audit (guard coverage evidence).
    pub min_positive_key: Option<f32>,
}

impl BoundAudit {
    pub fn record(&mut self, key: f32, final_sc: f64, bound: f64) {
        self.evaluated += 1;
        if !final_sc.is_finite() || final_sc > bound {
            self.violations += 1;
        }
        let slack = bound - final_sc;
        self.min_slack = Some(self.min_slack.map_or(slack, |m| m.min(slack)));
        if bound > 0.0 {
            self.max_final_over_bound = self.max_final_over_bound.max(final_sc / bound);
        }
        if key > 0.0 {
            self.min_positive_key = Some(self.min_positive_key.map_or(key, |m| m.min(key)));
            self.max_final_over_key = self.max_final_over_key.max(final_sc / f64::from(key));
        } else {
            self.zero_key += 1;
        }
    }
}
