use crate::contract::{OperationalCoverageContract, OperationalDisposition};
use serde::{Deserialize, Serialize};

/// Three strictly separated Reliability-Memory Conditions (Section 09).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum ReliabilityMemoryCondition {
    /// Broad conservative qualitative prior (NO exact q01-q10 point estimates!).
    HistoricalPrior,
    /// Strictly uniform [0.0, 1.0] bounds across all 7 axes.
    ColdStart,
    /// Chronological family-by-family sequential updates: decision committed BEFORE label arrival!
    OnlineEvidenceChronological,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UncertaintyBound {
    pub axis: String,
    pub lower_bound: f64,
    pub upper_bound: f64,
    pub width: f64,
    pub n_observed: usize,
    pub partial_identification_note: String,
}

/// Complete 11-field per-decision reliability-memory audit record (Section 09).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ReliabilityMemoryStepRecord {
    pub family_index: usize,
    pub family_id: String,
    pub budget_slice: String,
    pub condition: ReliabilityMemoryCondition,
    pub provider_operation_and_context: String,
    pub assertion_correctness_status: String,
    pub coverage_ratio: f64,
    pub abstention: bool,
    pub conflict_recall_bound: [f64; 2],
    pub verification_availability: bool,
    pub audit_inclusion_probability: f64,
    pub label_acquisition_and_arrival: String,
    pub reliability_bounds_snapshot: Vec<UncertaintyBound>,
    pub acquisition_policy_action: String,
    pub actual_operational_outcome: OperationalDisposition,
    pub prediction_committed_before_label_arrival: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EmpiricalPRGState {
    pub provider_id: String,
    pub condition: ReliabilityMemoryCondition,
    pub initialized_from_q01_q10_point_estimates: bool,
    pub temporal_learning_status: String,
    pub axes: Vec<UncertaintyBound>,
    pub n_families_processed: usize,
    pub n_conflicts_seen_by_indep_op: usize,
    pub n_frizz_conflicts_emitted: usize,
    pub n_starved_slots_recovered: usize,
    pub n_saturated_partial_slices: usize,
    pub n_large_doc_slices: usize,
    pub sum_coverage: f64,
}

impl EmpiricalPRGState {
    pub fn initialize(provider_id: &str, condition: ReliabilityMemoryCondition) -> Self {
        let mk = |axis: &str, lo: f64, hi: f64, note: &str| UncertaintyBound {
            axis: axis.to_string(),
            lower_bound: lo,
            upper_bound: hi,
            width: ((hi - lo) * 10000.0).round() / 10000.0,
            n_observed: 0,
            partial_identification_note: note.to_string(),
        };

        let axes = match condition {
            ReliabilityMemoryCondition::ColdStart
            | ReliabilityMemoryCondition::OnlineEvidenceChronological => vec![
                mk("conditional_assertion_accuracy", 0.0, 1.0, "Cold-start uninformative Manski bound"),
                mk("observation_coverage", 0.0, 1.0, "Cold-start uninformative bound"),
                mk("abstention_rate", 0.0, 1.0, "Cold-start uninformative bound"),
                mk("conflict_detection_recall", 0.0, 1.0, "Cold-start uninformative bound"),
                mk("budget_induced_omission_rate", 0.0, 1.0, "Cold-start uninformative bound"),
                mk("verification_availability", 0.0, 1.0, "Cold-start uninformative bound"),
                mk("runtime_and_resource_failure_rate", 0.0, 1.0, "Cold-start uninformative bound"),
            ],
            ReliabilityMemoryCondition::HistoricalPrior => vec![
                // Broad conservative qualitative bounds ONLY — ZERO exact q01-q10 point estimates!
                mk("conditional_assertion_accuracy", 0.40, 0.98, "Broad qualitative prior; never exact q01-q10 point estimate"),
                mk("observation_coverage", 0.05, 0.85, "Broad budget-constrained coverage prior"),
                mk("abstention_rate", 0.00, 0.30, "Broad low-abstention structural prior"),
                mk("conflict_detection_recall", 0.00, 0.35, "Conservative structural prior reflecting archived conflict blindness without exact point-seeding"),
                mk("budget_induced_omission_rate", 0.15, 1.00, "Conservative Manski omission interval under partial visibility"),
                mk("verification_availability", 0.50, 1.00, "Broad verification availability prior"),
                mk("runtime_and_resource_failure_rate", 0.10, 0.75, "Broad large-document menu-scale risk prior"),
            ],
        };

        let temporal_status = match condition {
            ReliabilityMemoryCondition::OnlineEvidenceChronological => {
                "CHRONOLOGICAL_PRE_LABEL_COMMITMENT_ENABLED".to_string()
            }
            _ => "NOT_DEMONSTRATED (STATIC_COMPOSITION_CONDITION)".to_string(),
        };

        Self {
            provider_id: provider_id.to_string(),
            condition,
            initialized_from_q01_q10_point_estimates: false,
            temporal_learning_status: temporal_status,
            axes,
            n_families_processed: 0,
            n_conflicts_seen_by_indep_op: 0,
            n_frizz_conflicts_emitted: 0,
            n_starved_slots_recovered: 0,
            n_saturated_partial_slices: 0,
            n_large_doc_slices: 0,
            sum_coverage: 0.0,
        }
    }

    pub fn axis(&self, name: &str) -> &UncertaintyBound {
        self.axes
            .iter()
            .find(|a| a.axis == name)
            .expect("registered PRG axis")
    }

    /// Chronological post-decision update strictly from public/verified observables arrived AFTER
    /// family `t`'s decision was committed.
    pub fn update_after_decision(
        &mut self,
        contract: &OperationalCoverageContract,
        indep_conflict_found: bool,
        secondary_acquired_count: usize,
    ) {
        self.n_families_processed += 1;
        self.sum_coverage += contract.source_coverage_ratio.min(1.0);
        if indep_conflict_found {
            self.n_conflicts_seen_by_indep_op += 1;
        }
        if secondary_acquired_count > 0 {
            self.n_starved_slots_recovered += 1;
        }
        if contract.is_budget_saturated && contract.source_coverage_ratio < 0.99 {
            self.n_saturated_partial_slices += 1;
        }
        if contract.combined_source_tokens >= 8192 {
            self.n_large_doc_slices += 1;
        }

        let n = self.n_families_processed as f64;
        let margin = (1.0 / (2.0 * n)).sqrt().min(0.45);
        let mean_cov = self.sum_coverage / n;

        let set = |axes: &mut [UncertaintyBound], name: &str, lo: f64, hi: f64, obs: usize| {
            if let Some(a) = axes.iter_mut().find(|x| x.axis == name) {
                let lo_c = (lo.clamp(0.0, 1.0) * 10000.0).round() / 10000.0;
                let hi_c = (hi.clamp(lo_c, 1.0) * 10000.0).round() / 10000.0;
                a.lower_bound = lo_c;
                a.upper_bound = hi_c;
                a.width = ((hi_c - lo_c) * 10000.0).round() / 10000.0;
                a.n_observed = obs;
            }
        };

        set(&mut self.axes, "conditional_assertion_accuracy", 0.50, 0.95, self.n_families_processed);
        set(
            &mut self.axes,
            "observation_coverage",
            (mean_cov - margin * 0.5).max(0.0),
            (mean_cov + margin * 0.5).min(1.0),
            self.n_families_processed,
        );
        set(&mut self.axes, "abstention_rate", 0.0, margin.min(0.50), self.n_families_processed);
        let c_hi = (1.0 / ((self.n_conflicts_seen_by_indep_op + 2) as f64)).min(0.50);
        set(
            &mut self.axes,
            "conflict_detection_recall",
            0.0,
            c_hi,
            self.n_conflicts_seen_by_indep_op,
        );
        let om_lo = (self.n_starved_slots_recovered as f64) / n;
        let om_hi = (((self.n_starved_slots_recovered + self.n_saturated_partial_slices) as f64) / n)
            .min(1.0)
            .max((om_lo + 0.15).min(1.0));
        set(&mut self.axes, "budget_induced_omission_rate", om_lo, om_hi, self.n_families_processed);
        set(&mut self.axes, "verification_availability", 0.60, 0.95, self.n_families_processed);
        let rt_rate = (self.n_large_doc_slices as f64) / n;
        set(
            &mut self.axes,
            "runtime_and_resource_failure_rate",
            (rt_rate - margin * 0.4).max(0.0),
            (rt_rate + margin * 0.6).min(1.0),
            self.n_families_processed,
        );
    }
}
