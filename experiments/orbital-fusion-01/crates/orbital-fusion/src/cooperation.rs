//! Stream V: Computational Organ Cooperation, interpretable policy selection,
//! and bounded cross-producer rank/score fusion (`RRF`).

use std::collections::HashMap;

use serde::{Deserialize, Serialize};

use crate::final_aperture::AcquisitionMode;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum SelectedMechanism {
    OrdinaryCosineTq4,
    WarpedRelationalTq4WithNormSidecar,
    AnchoredProjectiveTq4Empirical,
    ExhaustiveExactFallback,
    AbstainPreserveSource,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ObservableQueryDiagnostics {
    pub producer_id: String,
    pub participation: f64,
    pub requested_exact_cert: bool,
    pub role_specified: bool,
    pub corpus_size: usize,
    pub top1_margin_est: Option<f64>,
    pub budget_us: Option<f64>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct PolicySelectionDecision {
    pub mechanism: SelectedMechanism,
    pub mode: AcquisitionMode,
    pub recommended_kappa: Option<f64>,
    pub reason: String,
}

/// Explicit, interpretable rule-based organ selector (no hidden learned router).
pub fn select_acquisition_policy(diag: &ObservableQueryDiagnostics) -> PolicySelectionDecision {
    if diag.requested_exact_cert {
        return PolicySelectionDecision {
            mechanism: SelectedMechanism::ExhaustiveExactFallback,
            mode: AcquisitionMode::DeterministicCertified,
            recommended_kappa: Some(2.0),
            reason: "exact_certificate_requested_no_indexed_exact_provider_mounted".into(),
        };
    }
    if !diag.role_specified {
        if diag.participation >= 0.04 {
            return PolicySelectionDecision {
                mechanism: SelectedMechanism::AnchoredProjectiveTq4Empirical,
                mode: AcquisitionMode::FastEmpirical,
                recommended_kappa: None,
                reason: "phase_invariant_multi_role_discovery_over_anchored_orbit".into(),
            };
        }
        return PolicySelectionDecision {
            mechanism: SelectedMechanism::OrdinaryCosineTq4,
            mode: AcquisitionMode::FastEmpirical,
            recommended_kappa: None,
            reason: "low_active_participation_ordinary_cosine".into(),
        };
    }

    // Directed relational query
    if diag.producer_id.contains("jina") {
        // Jina showed severe entity-role entanglement on natural/unseen factorial transfers; abstain on very low part
        if diag.participation < 0.03 {
            return PolicySelectionDecision {
                mechanism: SelectedMechanism::AbstainPreserveSource,
                mode: AcquisitionMode::EconomicFallback,
                recommended_kappa: None,
                reason: "jina_below_participation_floor_prevent_wrong_entity_drift".into(),
            };
        }
        return PolicySelectionDecision {
            mechanism: SelectedMechanism::WarpedRelationalTq4WithNormSidecar,
            mode: AcquisitionMode::FastEmpirical,
            recommended_kappa: Some(2.0),
            reason: "jina_moderate_kappa_warped_tq4_with_sidecar".into(),
        };
    }

    // Gemma or default normalized space
    if diag.participation < 0.025 {
        return PolicySelectionDecision {
            mechanism: SelectedMechanism::AbstainPreserveSource,
            mode: AcquisitionMode::EconomicFallback,
            recommended_kappa: None,
            reason: "low_subspace_participation_abstain".into(),
        };
    }
    if diag.corpus_size <= 512 && diag.budget_us.unwrap_or(5000.0) >= 1500.0 {
        return PolicySelectionDecision {
            mechanism: SelectedMechanism::ExhaustiveExactFallback,
            mode: AcquisitionMode::ExhaustiveExact,
            recommended_kappa: Some(2.25),
            reason: "small_corpus_exact_w_cosine_oracle_affordable".into(),
        };
    }
    let kappa = if diag.participation >= 0.14 { 2.0 } else { 2.5 };
    PolicySelectionDecision {
        mechanism: SelectedMechanism::WarpedRelationalTq4WithNormSidecar,
        mode: AcquisitionMode::FastEmpirical,
        recommended_kappa: Some(kappa),
        reason: "gemma_warped_query_tq4_shortlist_plus_w_norm_sidecar".into(),
    }
}

/// Bounded cross-producer Reciprocal Rank Fusion (`RRF`, constant `k_rrf = 60.0` or configurable).
pub fn reciprocal_rank_fusion(ranked_lists: &[&[usize]], weights: &[f64], k_rrf: f64, top_k: usize) -> Vec<(usize, f64)> {
    let mut scores: HashMap<usize, f64> = HashMap::new();
    for (list_idx, list) in ranked_lists.iter().enumerate() {
        let w = *weights.get(list_idx).unwrap_or(&1.0);
        for (rank, &doc_id) in list.iter().enumerate() {
            let contrib = w / (k_rrf + (rank as f64) + 1.0);
            *scores.entry(doc_id).or_insert(0.0) += contrib;
        }
    }
    let mut out: Vec<(usize, f64)> = scores.into_iter().collect();
    out.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));
    out.truncate(top_k);
    out
}
