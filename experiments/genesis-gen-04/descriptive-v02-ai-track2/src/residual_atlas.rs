use anyhow::{ensure, Result};
use serde::{Deserialize, Serialize};
use std::collections::BTreeMap;

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct PrimaryFreezeReceipt {
    pub schema: String,
    pub status: String,
    pub primary_report_sha256: String,
    pub primary_outcomes_unchanged: bool,
    pub private_output_root: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct ResidualEntry {
    pub track: String,
    pub world_id: String,
    pub group_axis: String,
    pub novelty_stratum: String,
    pub novelty_interpretation: String,
    pub arm_id: String,
    pub bracket: String,
    pub regime: String,
    pub query_id: String,
    pub family_id: String,
    pub first_failing_boundary: String,
    pub required_witness_alternatives: Vec<Vec<u64>>,
    pub returned_menu_ids: Vec<u64>,
    pub packed_passage_ids: Vec<u64>,
    pub missing_from_menu: Vec<u64>,
    pub missing_from_delivery: Vec<u64>,
    pub candidate_pool_count: usize,
    pub returned_menu_count: usize,
    pub item_budget: usize,
    pub byte_budget: usize,
    pub token_budget: Option<usize>,
    pub used_bytes: usize,
    pub used_tokens: usize,
    pub corpus_witness_available: bool,
    pub budget_feasible: bool,
    pub pool_complete_set_acquired: bool,
    pub menu_complete_set: bool,
    pub complete_delivery: bool,
    pub available_observations_permit_solution: String,
    pub explanation_status: &'static str,
    pub active_mechanism_interpretation: &'static str,
    pub new_mechanism_requirement: &'static str,
}

#[derive(Clone, Debug, Serialize)]
pub struct ResidualCount {
    pub track: String,
    pub arm_id: String,
    pub regime: String,
    pub first_failing_boundary: String,
    pub novelty_stratum: String,
    pub count: usize,
}

#[derive(Clone, Debug, Serialize)]
pub struct ResidualAtlas {
    pub schema: &'static str,
    pub disposition: &'static str,
    pub primary_report_sha256: String,
    pub freeze_receipt_sha256: String,
    pub primary_report_unchanged: bool,
    pub residual_count: usize,
    pub counts: Vec<ResidualCount>,
    pub entries: Vec<ResidualEntry>,
}

#[derive(Deserialize)]
struct PrimaryReportView {
    campaign: CampaignView,
}

#[derive(Deserialize)]
struct CampaignView {
    track1_cases: Vec<CaseView>,
    track2_cases: Vec<CaseView>,
    inferential_classifications_emitted: bool,
}

#[derive(Deserialize)]
struct CaseView {
    track: String,
    world_id: String,
    group_axis: String,
    novelty_stratum: String,
    arm_id: String,
    bracket: String,
    regime: String,
    query_id: String,
    family_id: String,
    status: String,
    requested_item_budget: usize,
    byte_budget: usize,
    token_budget: Option<usize>,
    returned_menu_count: usize,
    candidate_pool_count: usize,
    required_witness_alternatives: Vec<Vec<u64>>,
    corpus_witness_available: bool,
    pool_complete_set_acquired: bool,
    menu_complete_set: bool,
    budget_feasible: bool,
    complete_delivery: bool,
    used_bytes: usize,
    used_tokens: usize,
    returned_menu_ids: Vec<u64>,
    packed_passage_ids: Vec<u64>,
}

pub fn build_atlas(report_bytes: &[u8], freeze_bytes: &[u8]) -> Result<ResidualAtlas> {
    let report: PrimaryReportView = serde_json::from_slice(report_bytes)?;
    let freeze: PrimaryFreezeReceipt = serde_json::from_slice(freeze_bytes)?;
    ensure!(
        freeze.schema == "genesis_gen.gen04_primary_freeze_receipt/v1",
        "PRIMARY_FREEZE_RECEIPT_SCHEMA_MISMATCH"
    );
    ensure!(
        freeze.status == "PRIMARY_PACKAGE_FROZEN",
        "PRIMARY_PACKAGE_NOT_FROZEN"
    );
    ensure!(
        freeze.primary_outcomes_unchanged,
        "PRIMARY_PACKAGE_MUTATION_ASSERTION_FALSE"
    );
    ensure!(
        freeze
            .primary_report_sha256
            .eq_ignore_ascii_case(&crate::gates::sha256(report_bytes)),
        "PRIMARY_REPORT_FREEZE_HASH_MISMATCH"
    );
    ensure!(
        !report.campaign.inferential_classifications_emitted,
        "PRIMARY_REPORT_CONTAINS_CONFIRMATORY_CLASSIFICATION"
    );

    let mut entries = Vec::new();
    for case in report
        .campaign
        .track1_cases
        .into_iter()
        .chain(report.campaign.track2_cases)
    {
        if case.status == "Complete" {
            continue;
        }
        let missing_from_menu = missing_from_any_alternative(
            &case.required_witness_alternatives,
            &case.returned_menu_ids,
        );
        let missing_from_delivery = missing_from_any_alternative(
            &case.required_witness_alternatives,
            &case.packed_passage_ids,
        );
        let available_observations_permit_solution = if !case.corpus_witness_available {
            "NO: no complete witness set was available in the frozen corpus".to_string()
        } else if !case.budget_feasible {
            "NO: no complete whole-passage witness set fit the declared budgets".to_string()
        } else if !case.pool_complete_set_acquired {
            "NO: a feasible witness existed in the corpus but not in the acquired candidate pool"
                .to_string()
        } else if !case.menu_complete_set {
            "NO: a feasible witness existed in the acquired pool but not in the returned menu"
                .to_string()
        } else if !case.complete_delivery {
            "YES: a complete feasible witness was in the menu but was not delivered".to_string()
        } else {
            "UNRESOLVED: status and endpoint fields disagree".to_string()
        };
        entries.push(ResidualEntry {
            track: case.track, world_id: case.world_id,
            group_axis: case.group_axis, novelty_interpretation: novelty_interpretation(&case.novelty_stratum),
            novelty_stratum: case.novelty_stratum, arm_id: case.arm_id,
            bracket: case.bracket, regime: case.regime, query_id: case.query_id,
            family_id: case.family_id, first_failing_boundary: case.status,
            required_witness_alternatives: case.required_witness_alternatives,
            returned_menu_ids: case.returned_menu_ids, packed_passage_ids: case.packed_passage_ids,
            missing_from_menu, missing_from_delivery,
            candidate_pool_count: case.candidate_pool_count, returned_menu_count: case.returned_menu_count,
            item_budget: case.requested_item_budget, byte_budget: case.byte_budget,
            token_budget: case.token_budget, used_bytes: case.used_bytes, used_tokens: case.used_tokens,
            corpus_witness_available: case.corpus_witness_available, budget_feasible: case.budget_feasible,
            pool_complete_set_acquired: case.pool_complete_set_acquired, menu_complete_set: case.menu_complete_set,
            complete_delivery: case.complete_delivery, available_observations_permit_solution,
            explanation_status: "ESTABLISHED_FIRST_BOUNDARY_CAUSAL_MECHANISM_UNRESOLVED",
            active_mechanism_interpretation: "arm identity and frozen descriptor remain authoritative; this atlas does not infer a new mechanism",
            new_mechanism_requirement: "NOT_ESTABLISHED",
        });
    }
    let mut counts = BTreeMap::<(String, String, String, String, String), usize>::new();
    for e in &entries {
        *counts
            .entry((
                e.track.clone(),
                e.arm_id.clone(),
                e.regime.clone(),
                e.first_failing_boundary.clone(),
                e.novelty_stratum.clone(),
            ))
            .or_default() += 1;
    }
    let counts = counts
        .into_iter()
        .map(
            |((track, arm_id, regime, first_failing_boundary, novelty_stratum), count)| {
                ResidualCount {
                    track,
                    arm_id,
                    regime,
                    first_failing_boundary,
                    novelty_stratum,
                    count,
                }
            },
        )
        .collect();
    Ok(ResidualAtlas {
        schema: "genesis_gen.gen04_residual_atlas/v1",
        disposition: "POST_FREEZE_DESCRIPTIVE_ATTRIBUTION_ONLY",
        primary_report_sha256: crate::gates::sha256(report_bytes),
        freeze_receipt_sha256: crate::gates::sha256(freeze_bytes),
        primary_report_unchanged: true,
        residual_count: entries.len(),
        counts,
        entries,
    })
}

fn missing_from_any_alternative(alternatives: &[Vec<u64>], delivered: &[u64]) -> Vec<u64> {
    let delivered: std::collections::BTreeSet<u64> = delivered.iter().copied().collect();
    let best = alternatives
        .iter()
        .min_by_key(|alt| alt.iter().filter(|id| !delivered.contains(id)).count());
    best.map(|alt| {
        alt.iter()
            .filter(|id| !delivered.contains(id))
            .copied()
            .collect()
    })
    .unwrap_or_default()
}

fn novelty_interpretation(n: &str) -> String {
    match n {
        "N1" => "instance novelty / local generalization".into(),
        "N2" => "compositional novelty".into(),
        "N3" => "mechanism-boundary novelty".into(),
        "NATURAL_PROSE" => "independent natural-prose transfer".into(),
        _ => "unrecognized stratum".into(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn atlas_requires_frozen_hash_and_marks_only_observed_boundary() {
        let case = json!({
            "track":"TRACK_I","world_id":"w-1","group_axis":"G1","novelty_stratum":"N2",
            "arm_id":"OPT-DEV-ORD","bracket":"NAKED_LEXICAL_POS","regime":"NominalPrimary",
            "query_id":"q-1","family_id":"f-1","status":"P5PackingFailure",
            "requested_item_budget":24,"byte_budget":32768,"token_budget":1500,
            "returned_menu_count":3,"candidate_pool_count":9,"required_witness_alternatives":[[1,2],[3]],
            "corpus_witness_available":true,"pool_complete_set_acquired":true,"menu_complete_set":true,
            "budget_feasible":true,"complete_delivery":false,"used_bytes":1200,"used_tokens":300,
            "returned_menu_ids":[1,2,8],"packed_passage_ids":[1,8]
        });
        let report_bytes = serde_json::to_vec(&json!({
            "campaign":{"track1_cases":[case],"track2_cases":[],"inferential_classifications_emitted":false}
        })).unwrap();
        let freeze = PrimaryFreezeReceipt {
            schema: "genesis_gen.gen04_primary_freeze_receipt/v1".into(),
            status: "PRIMARY_PACKAGE_FROZEN".into(),
            primary_report_sha256: crate::gates::sha256(&report_bytes),
            primary_outcomes_unchanged: true,
            private_output_root: "C:\\private".into(),
        };
        let freeze_bytes = serde_json::to_vec(&freeze).unwrap();
        let atlas = build_atlas(&report_bytes, &freeze_bytes).unwrap();
        assert_eq!(atlas.residual_count, 1);
        assert_eq!(atlas.entries[0].first_failing_boundary, "P5PackingFailure");
        assert_eq!(atlas.entries[0].missing_from_delivery, vec![2]);
        assert_eq!(
            atlas.entries[0].available_observations_permit_solution,
            "YES: a complete feasible witness was in the menu but was not delivered"
        );
        assert_eq!(
            atlas.entries[0].new_mechanism_requirement,
            "NOT_ESTABLISHED"
        );
    }
}
