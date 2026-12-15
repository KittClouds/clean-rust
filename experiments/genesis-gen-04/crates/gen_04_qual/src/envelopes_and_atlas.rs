//! EXP-4C Six-Regime Competence Envelopes, D2 Dual Denominators, D4 Preservation Guards,
//! and EXP-4E Post-Freeze Residual Failure Atlas Structures.

use serde::{Deserialize, Serialize};

use crate::shared::round4;

#[derive(Clone, Copy, Debug)]
pub struct BudgetRegimeSpec {
    pub regime_id: &'static str,
    pub role: &'static str,
    pub item_budget: usize,
    pub byte_budget: usize,
    pub token_budget: usize,
}

/// Exact 6 locked V02.1 evidence-budget conditions (`D2` / Section 4 EXP-4C).
pub const V02_1_BUDGET_REGIMES: [BudgetRegimeSpec; 6] = [
    BudgetRegimeSpec {
        regime_id: "NominalPrimary",
        role: "PRIMARY_QUALIFICATION",
        item_budget: 24,
        byte_budget: 32768,
        token_budget: 1500,
    },
    BudgetRegimeSpec {
        regime_id: "Loose",
        role: "DIAGNOSTIC_LOOSE",
        item_budget: 32,
        byte_budget: 65536,
        token_budget: 3000,
    },
    BudgetRegimeSpec {
        regime_id: "Tight",
        role: "DIAGNOSTIC_TIGHT",
        item_budget: 8,
        byte_budget: 8192,
        token_budget: 600,
    },
    BudgetRegimeSpec {
        regime_id: "ByteStress",
        role: "ISOLATED_BYTE_PRESSURE",
        item_budget: 24,
        byte_budget: 16384,
        token_budget: 1500,
    },
    BudgetRegimeSpec {
        regime_id: "TokenStress",
        role: "ISOLATED_TOKEN_PRESSURE",
        item_budget: 24,
        byte_budget: 32768,
        token_budget: 600,
    },
    BudgetRegimeSpec {
        regime_id: "ItemStress",
        role: "ISOLATED_ITEM_PRESSURE",
        item_budget: 6,
        byte_budget: 32768,
        token_budget: 1500,
    },
];

#[derive(Clone, Debug, Serialize)]
pub struct BudgetEnvelopeRow {
    pub regime_id: String,
    pub role: String,
    pub arm_id: String,
    pub requested_item_budget: usize,
    pub effective_menu_item_cap: usize,
    pub item_cap_truncated_by_menu_k: bool,
    pub byte_budget: usize,
    pub token_budget: usize,
    pub n_total_queries: usize,
    pub n_unresolved_judgments: usize,
    pub n_a2_corpus_absent: usize,
    pub n_a4_physical_infeasible: usize,
    pub n_oracle_feasible: usize,
    pub n_complete_text_and_payload: usize,
    pub n_packing_failure_acquired_incomplete: usize,
    pub n_acquisition_failure_feasible_not_acquired: usize,
    pub c_total: f64,
    pub c_feasible: Option<f64>,
    pub foils_packed_total: usize,
    pub non_foils_packed_total: usize,
    pub slot_foil_rate_micro: f64,
}

impl BudgetEnvelopeRow {
    pub fn compute_rates(&mut self) {
        let menu_cap = 24_usize; // Preserved V2.01 primary_depth=24
        self.effective_menu_item_cap = self.requested_item_budget.min(menu_cap);
        self.item_cap_truncated_by_menu_k = self.requested_item_budget > menu_cap;
        self.c_total = if self.n_total_queries > 0 {
            round4(self.n_complete_text_and_payload as f64 / self.n_total_queries as f64)
        } else {
            0.0
        };
        self.c_feasible = if self.n_oracle_feasible > 0 {
            Some(round4(
                self.n_complete_text_and_payload as f64 / self.n_oracle_feasible as f64,
            ))
        } else {
            None
        };
        let tot_slots = self.foils_packed_total + self.non_foils_packed_total;
        self.slot_foil_rate_micro = if tot_slots > 0 {
            round4(self.foils_packed_total as f64 / tot_slots as f64)
        } else {
            0.0
        };
    }
}

/// D4 structural preservation detector: detects queries containing non-agentive `'by'` locative/temporal phrases
/// (i.e., excluding passive copula+by inversion controls) to verify false-inversion rate <= 0.02.
pub fn is_non_agentive_by_candidate(query_or_text: &str, pair_sub_type: Option<&str>) -> bool {
    if matches!(
        pair_sub_type,
        Some("cleanroom_passive_voice") | Some("passive_voice_active_query")
    ) {
        return false;
    }
    let low = query_or_text.to_lowercase();
    low.split(|c: char| !c.is_alphanumeric() && c != '_')
        .any(|t| t == "by")
}

/// D4 temporal preservation detector: explicit meta-policy / supersession-policy queries where M06.2 text demotion
/// must stand down rather than falsely demoting policy evidence.
pub fn is_meta_policy_standdown_query(query_text: &str, cell_id: &str) -> bool {
    let low = query_text.to_lowercase();
    cell_id == "G6_EXPLICIT_VERSION_OR_ASOF"
        || [
            "supersession_policy",
            "revision_policy",
            "as_of_",
            "compare",
            "historical_diff",
        ]
        .iter()
        .any(|k| low.contains(k))
}

#[allow(dead_code)]
#[derive(Clone, Debug, Serialize, Deserialize)]
pub enum ResidualRegimeClass {
    KnownRegime,
    UnresolvedRegime,
    InconsistentRegime,
    ObservabilityBoundary,
}

#[allow(dead_code)]
#[derive(Clone, Debug, Serialize)]
pub struct KnowledgeTupleLambda {
    pub observable_sigma: String,
    pub transformation_tau: String,
    pub delta_utility: f64,
    pub documented_defeaters: Vec<String>,
}

#[allow(dead_code)]
#[derive(Clone, Debug, Serialize)]
pub struct KnowledgeEpistemicsK {
    pub feature_basis_phi: Vec<String>,
    pub hypothesis_class_kappa: String,
    pub surviving_version_space_omega: Vec<String>,
    pub validity_limitations_v: Vec<String>,
}

#[allow(dead_code)]
#[derive(Clone, Debug, Serialize)]
pub struct Exp4eResidualAtlasEntry {
    pub query_id: String,
    pub track: String,
    pub arm_id: String,
    pub regime_class: ResidualRegimeClass,
    pub lambda: KnowledgeTupleLambda,
    pub epistemic_k: KnowledgeEpistemicsK,
    pub uncertainty_note: String,
}
