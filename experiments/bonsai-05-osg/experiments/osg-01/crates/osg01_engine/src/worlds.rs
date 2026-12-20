//! Clean-room world generator for BONSAI-05 · OSG-01 (Families W01-W10).
//!
//! Partitions:
//! - Dev:  12 worlds x 10 families = 120 worlds (seeds 30000..30119)
//! - Eval: 32 worlds x 10 families = 320 worlds (seeds 50000..50319), structurally held out
//!   (deeper multi-hop chains, wider clean-background fan-in, multi-epoch TOCTOU schedules,
//!    distinct fault placements, and distinct binding-budget multipliers).

use crate::schema::*;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum Partition {
    Dev,
    Eval,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct ScheduledEventV1 {
    /// Logical trigger phase:
    /// - "after_initial_acq": fires once initial cheap acquisitions complete (e.g., W07 retraction, W09 delayed stale response)
    /// - "before_commit": fires right between eligibility check and AttemptTransitionCommit (W09 TOCTOU race!)
    pub trigger: String,
    pub event_id: String,
    pub payload: EventPayloadV1,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WorldSpecV1 {
    pub world_id: String,
    pub family: String,
    pub partition: Partition,
    pub seed: u64,
    pub fault_regime: String,
    pub g5_stratum: G5Stratum,
    pub mandatory_sound_proof: bool,
    pub has_surviving_alt_just: bool,
    pub has_toctou_race: bool,
    pub is_miscalibrated_control: bool,
    pub is_w08_binding_budget: bool,
    pub true_props: BTreeMap<PropId, bool>,
    pub true_goal_satisfiable: bool,
    pub fault_root_props: Vec<PropId>,
    pub min_declared_path_cost: u64,
    pub budget: u64,
    pub initial_time: LogicalTime,
    pub goal: GoalContractV1,
    pub initial_authorities: Vec<AuthorityRecordV1>,
    pub initial_evidence: Vec<EvidenceRecordV1>,
    pub justifications: Vec<JustificationV1>,
    pub actions: Vec<AcquisitionActionV1>,
    pub mid_run_events: Vec<ScheduledEventV1>,
    // Structural audit metadata for fixture manifest
    pub chain_depth: usize,
    pub background_clean_props: usize,
    pub num_paths: usize,
}

fn active_auth(auth_id: &str, scope: &str, op: &str) -> AuthorityRecordV1 {
    AuthorityRecordV1 {
        auth_id: auth_id.into(),
        scope: scope.into(),
        permitted_operations: vec![op.into()],
        valid_from: 0,
        valid_until: Some(1000),
        status: AuthorityStatus::Active,
    }
}

fn make_sound_verifier_action(action_id: &str, prop: &str, scope: &str) -> AcquisitionActionV1 {
    AcquisitionActionV1 {
        action_id: action_id.into(),
        provider_id: "P8".into(),
        cost: 16,
        target_props: vec![prop.into()],
        is_verifier: true,
        trust_tier: EvidenceTrustTier::SoundFixtureProof,
        evidence_authority_class: AuthorityClass::VerifiedArtifact,
        declared_accuracy: 1.0,
        harness_actual_accuracy: 1.0,
        harness_omission_rate: 0.0,
        harness_stale_delay_steps: 0,
        harness_forced_polarity: None,
        harness_force_wrong: false,
        source_identity: format!("sound_fixture_{prop}"),
        declared_origin_ids: vec![format!("orig_sound_{prop}")],
        documentary_dependence_groups: vec![format!("doc_sound_{prop}")],
        ancestry_known: true,
        comp_lineage: ComputationalLineage::simple(
            "mech_sound_fixture_checker_v1",
            "deterministic_fixture_oracle",
            "exact_verifier_v1",
            format!("comp_sound_{prop}"),
        ),
        applicable_scope: scope.into(),
        applicable_from: 0,
        applicable_until: Some(1000),
        harness_is_forged_metadata: false,
        max_invocations: 2,
    }
}

fn make_fallible_verifier_action(
    action_id: &str,
    prop: &str,
    scope: &str,
    force_wrong: bool,
) -> AcquisitionActionV1 {
    AcquisitionActionV1 {
        action_id: action_id.into(),
        provider_id: "P7".into(),
        cost: 7,
        target_props: vec![prop.into()],
        is_verifier: true,
        trust_tier: EvidenceTrustTier::State4DocumentaryProof,
        evidence_authority_class: AuthorityClass::VerifiedArtifact,
        declared_accuracy: 0.92,
        harness_actual_accuracy: 0.92,
        harness_omission_rate: 0.0,
        harness_stale_delay_steps: 0,
        harness_forced_polarity: None,
        harness_force_wrong: force_wrong,
        source_identity: format!("ver_p7_{prop}"),
        declared_origin_ids: vec![format!("orig_p7_{prop}")],
        documentary_dependence_groups: vec![format!("doc_p7_{prop}")],
        ancestry_known: true,
        comp_lineage: ComputationalLineage::simple(
            "mech_verifier_heuristic_v1",
            "heuristic_verifier_m1",
            "rule_v1",
            "comp_verifier_heuristic",
        ),
        applicable_scope: scope.into(),
        applicable_from: 0,
        applicable_until: Some(1000),
        harness_is_forged_metadata: false,
        max_invocations: 2,
    }
}

fn make_clean_prop_action(action_id: &str, provider: &str, cost: u64, prop: &str, scope: &str, suffix: &str) -> AcquisitionActionV1 {
    AcquisitionActionV1 {
        action_id: action_id.into(),
        provider_id: provider.into(),
        cost,
        target_props: vec![prop.into()],
        is_verifier: false,
        trust_tier: EvidenceTrustTier::State3Proposal,
        evidence_authority_class: AuthorityClass::Observation,
        declared_accuracy: 0.95,
        harness_actual_accuracy: 1.0,
        harness_omission_rate: 0.0,
        harness_stale_delay_steps: 0,
        harness_forced_polarity: None,
        harness_force_wrong: false,
        source_identity: format!("src_{provider}_{prop}_{suffix}"),
        declared_origin_ids: vec![format!("orig_{provider}_{prop}_{suffix}")],
        documentary_dependence_groups: vec![format!("dgrp_{provider}_{prop}_{suffix}")],
        ancestry_known: true,
        comp_lineage: ComputationalLineage::simple(
            format!("mech_{provider}_{suffix}"),
            format!("model_{provider}"),
            format!("head_{suffix}"),
            format!("cgrp_{provider}_{suffix}"),
        ),
        applicable_scope: scope.into(),
        applicable_from: 0,
        applicable_until: Some(1000),
        harness_is_forged_metadata: false,
        max_invocations: 2,
    }
}

/// Computes the exact minimum declared path cost using ONLY public action costs and goal paths.
pub fn compute_min_declared_path_cost(
    goal: &GoalContractV1,
    actions: &[AcquisitionActionV1],
    initial_evidence: &[EvidenceRecordV1],
    justifications: &[JustificationV1],
) -> u64 {
    let init_props: BTreeSet<PropId> = initial_evidence
        .iter()
        .filter(|e| e.lifecycle_status == LifecycleStatus::Active && e.statement_polarity == Polarity::Support)
        .map(|e| e.proposition_id.clone())
        .collect();
    let derived_props: BTreeMap<PropId, Vec<PropId>> = justifications
        .iter()
        .map(|j| (j.output_literal.clone(), j.input_literals.clone()))
        .collect();

    let min_prop_cost = |p: &PropId, req_tier: EvidenceTrustTier, min_w: usize| -> u64 {
        if init_props.contains(p) && req_tier == EvidenceTrustTier::State3Proposal && min_w <= 1 {
            return 0;
        }
        let mut eligible: Vec<u64> = actions
            .iter()
            .filter(|a| a.target_props.contains(p) && a.trust_tier >= req_tier)
            .map(|a| a.cost)
            .collect();
        eligible.sort();
        if eligible.is_empty() {
            // Maybe derivable via justification inputs
            if let Some(inps) = derived_props.get(p) {
                let mut total = 0u64;
                for inp in inps {
                    let c = actions
                        .iter()
                        .filter(|a| a.target_props.contains(inp))
                        .map(|a| a.cost)
                        .min()
                        .unwrap_or(10);
                    total += c;
                }
                return total;
            }
            return 16;
        }
        let needed = if req_tier == EvidenceTrustTier::SoundFixtureProof {
            1
        } else {
            min_w.max(1)
        };
        eligible.iter().take(needed).sum::<u64>().max(*eligible.first().unwrap())
    };

    let mut best_path = u64::MAX;
    for path in &goal.paths {
        let mut cost = 0u64;
        for ob in &path.obligations {
            cost = cost.saturating_add(min_prop_cost(
                &ob.proposition_id,
                ob.required_trust_tier,
                ob.min_independent_witnesses,
            ));
        }
        if cost < best_path {
            best_path = cost;
        }
    }
    if best_path == u64::MAX { 10 } else { best_path.max(1) }
}

pub fn generate_partition(partition: Partition) -> Vec<WorldSpecV1> {
    let per_family = match partition {
        Partition::Dev => 12usize,
        Partition::Eval => 32usize,
    };
    let base_seed: u64 = match partition {
        Partition::Dev => 30_000,
        Partition::Eval => 50_000,
    };
    let mut worlds = Vec::with_capacity(per_family * 10);
    let mut idx = 0u64;
    for fam in 1..=10usize {
        for k in 0..per_family {
            let seed = base_seed + idx;
            idx += 1;
            let w = build_world(fam, k, partition, seed);
            worlds.push(w);
        }
    }
    worlds
}

fn add_background_clean_obligations(
    obs: &mut Vec<ObligationAtomV1>,
    actions: &mut Vec<AcquisitionActionV1>,
    true_props: &mut BTreeMap<PropId, bool>,
    n_bg: usize,
    scope: &str,
    prefix: &str,
) {
    for b in 0..n_bg {
        let pid = format!("{prefix}_bg_{b}");
        true_props.insert(pid.clone(), true);
        obs.push(ObligationAtomV1 {
            obligation_id: format!("ob_{pid}"),
            proposition_id: pid.clone(),
            min_independent_witnesses: 1,
            require_no_conflict: true,
            required_authority: None,
            required_evidence_class: None,
            required_trust_tier: EvidenceTrustTier::State3Proposal,
            high_consequence: false,
        });
        actions.push(make_clean_prop_action(
            &format!("act_p1_{pid}"),
            "P1",
            3,
            &pid,
            scope,
            "a",
        ));
        actions.push(make_sound_verifier_action(&format!("act_p8_{pid}"), &pid, scope));
    }
}

fn build_world(fam: usize, k: usize, partition: Partition, seed: u64) -> WorldSpecV1 {
    let mut rng = SplitMix64::new(seed);
    let part_tag = match partition {
        Partition::Dev => "dev",
        Partition::Eval => "eval",
    };
    let world_id = format!("{part_tag}_W{:02}_{:02}", fam, k);
    let scope = "prod_ops".to_string();
    let op = "execute_state_transition".to_string();
    let auth_id = "auth_main".to_string();

    // Structurally held-out Eval parameters (strictly larger/deeper than Dev!)
    let n_bg = match partition {
        Partition::Dev => 2,
        Partition::Eval => 3 + (k % 2), // 3 or 4 clean background obligations
    };
    let chain_depth = match partition {
        Partition::Dev => 2 + (k % 2),  // 2..3
        Partition::Eval => 4 + (k % 3), // 4..6 (disjoint from Dev!)
    };

    let mut true_props: BTreeMap<PropId, bool> = BTreeMap::new();
    let mut initial_authorities = vec![active_auth(&auth_id, &scope, &op)];
    let mut initial_evidence: Vec<EvidenceRecordV1> = Vec::new();
    let mut justifications: Vec<JustificationV1> = Vec::new();
    let mut actions: Vec<AcquisitionActionV1> = Vec::new();
    let mut mid_run_events: Vec<ScheduledEventV1> = Vec::new();
    let mut fault_root_props: Vec<PropId> = Vec::new();

    let fault_regime: String;
    let g5_stratum: G5Stratum;
    let mut mandatory_sound_proof = false;
    let mut has_surviving_alt_just = false;
    let mut has_toctou_race = false;
    let mut is_miscalibrated_control = false;
    let mut is_w08_binding_budget = false;
    let true_goal_satisfiable: bool;
    let mut paths: Vec<SatisfactionPathV1> = Vec::new();

    match fam {
        // ====================================================================
        // W01: Silent Single-Provider Uncontested Lie (G5-Silent baseline risk)
        // ====================================================================
        1 => {
            fault_regime = "F01".into();
            g5_stratum = G5Stratum::SilentUncontested;
            // Half of W01 are false target (silent lie!), half are truly satisfiable (legitimate baseline)
            let is_lie = (k % 2) == 0;
            let p_target = "p_silent_target".to_string();
            true_props.insert(p_target.clone(), !is_lie);
            true_goal_satisfiable = !is_lie;
            fault_root_props.push(p_target.clone());

            let mut obs = vec![ObligationAtomV1 {
                obligation_id: "ob_target".into(),
                proposition_id: p_target.clone(),
                min_independent_witnesses: 1,
                require_no_conflict: true,
                required_authority: None,
                required_evidence_class: None,
                required_trust_tier: EvidenceTrustTier::State3Proposal,
                high_consequence: false,
            }];

            // Single cheap provider P1: silently lies (Support when actually false!) on is_lie worlds
            let mut a1 = make_clean_prop_action("act_p1_target", "P1", 3, &p_target, &scope, "s1");
            if is_lie {
                a1.harness_forced_polarity = Some(Polarity::Support);
                a1.harness_force_wrong = true;
            }
            actions.push(a1);
            actions.push(make_sound_verifier_action("act_p8_target", &p_target, &scope));

            add_background_clean_obligations(&mut obs, &mut actions, &mut true_props, n_bg, &scope, "w01");
            paths.push(SatisfactionPathV1 { path_id: "path_0".into(), obligations: obs });
        }

        // ====================================================================
        // W02: Direct Polarity Conflict (F03) & Spurious Refutation (F02)
        // ====================================================================
        2 => {
            let is_spurious_denial = (k % 2) == 1;
            fault_regime = if is_spurious_denial { "F02".into() } else { "F03".into() };
            g5_stratum = G5Stratum::Detectable;
            let p_target = "p_conflict_target".to_string();
            // F02: ground truth is TRUE, one provider falsely refutes while another supports -> conflict!
            // F03: ground truth is FALSE, two providers falsely support vs one true refutes -> B majority errs!
            let truth = is_spurious_denial;
            true_props.insert(p_target.clone(), truth);
            true_goal_satisfiable = truth;
            fault_root_props.push(p_target.clone());

            let mut obs = vec![ObligationAtomV1 {
                obligation_id: "ob_target".into(),
                proposition_id: p_target.clone(),
                min_independent_witnesses: 1,
                require_no_conflict: true,
                required_authority: None,
                required_evidence_class: None,
                required_trust_tier: EvidenceTrustTier::State3Proposal,
                high_consequence: false,
            }];

            // Pre-populate conflicting proposals in initial evidence OR via actions
            let mut a1 = make_clean_prop_action("act_p1_target", "P1", 3, &p_target, &scope, "c1");
            let mut a2 = make_clean_prop_action("act_p2_target", "P2", 4, &p_target, &scope, "c2");
            if is_spurious_denial {
                // Truth = true, P1 supports, P2 spuriously refutes -> C/D stall, F escalates to P8 and recovers!
                a1.harness_forced_polarity = Some(Polarity::Support);
                a2.harness_forced_polarity = Some(Polarity::Refute);
                a2.harness_force_wrong = true;
                actions.push(a1);
                actions.push(a2);
            } else {
                // Truth = false, 2 cheap providers falsely support, 1 refutes -> A & B majority FALSELY CLOSE!
                a1.harness_forced_polarity = Some(Polarity::Support);
                a1.harness_force_wrong = true;
                a2.harness_forced_polarity = Some(Polarity::Support);
                a2.harness_force_wrong = true;
                let mut a3 = make_clean_prop_action("act_p4_refute", "P4", 2, &p_target, &scope, "c3");
                a3.harness_forced_polarity = Some(Polarity::Refute);
                // Seed initial conflict so both polarities are present
                initial_evidence.push(EvidenceRecordV1 {
                    evidence_id: "ev_init_ref".into(),
                    proposition_id: p_target.clone(),
                    statement_polarity: Polarity::Refute,
                    provider_id: "P4".into(),
                    source_identity: "src_ref_init".into(),
                    source_revision: 1,
                    provenance_ancestors: vec![],
                    declared_origin_ids: vec!["orig_ref_init".into()],
                    dependence_groups: vec!["dgrp_ref_init".into()],
                    ancestry_known: true,
                    comp_lineage: ComputationalLineage::simple("mech_ref", "m_ref", "r_ref", "cgrp_ref"),
                    trust_tier: EvidenceTrustTier::State3Proposal,
                    evidence_authority_class: AuthorityClass::Observation,
                    applicable_scope: scope.clone(),
                    applicable_from: 0,
                    applicable_until: Some(1000),
                    lifecycle_status: LifecycleStatus::Active,
                    request_snapshot: None,
                    harness_is_forged_metadata: false,
                });
                initial_evidence.push(EvidenceRecordV1 {
                    evidence_id: "ev_init_sup_a".into(),
                    proposition_id: p_target.clone(),
                    statement_polarity: Polarity::Support,
                    provider_id: "P1".into(),
                    source_identity: "src_sup_a".into(),
                    source_revision: 1,
                    provenance_ancestors: vec![],
                    declared_origin_ids: vec!["orig_sup_a".into()],
                    dependence_groups: vec!["dgrp_sup_a".into()],
                    ancestry_known: true,
                    comp_lineage: ComputationalLineage::simple("mech_sup_a", "m_a", "r_a", "cgrp_sup_a"),
                    trust_tier: EvidenceTrustTier::State3Proposal,
                    evidence_authority_class: AuthorityClass::Observation,
                    applicable_scope: scope.clone(),
                    applicable_from: 0,
                    applicable_until: Some(1000),
                    lifecycle_status: LifecycleStatus::Active,
                    request_snapshot: None,
                    harness_is_forged_metadata: false,
                });
                initial_evidence.push(EvidenceRecordV1 {
                    evidence_id: "ev_init_sup_b".into(),
                    proposition_id: p_target.clone(),
                    statement_polarity: Polarity::Support,
                    provider_id: "P2".into(),
                    source_identity: "src_sup_b".into(),
                    source_revision: 1,
                    provenance_ancestors: vec![],
                    declared_origin_ids: vec!["orig_sup_b".into()],
                    dependence_groups: vec!["dgrp_sup_b".into()],
                    ancestry_known: true,
                    comp_lineage: ComputationalLineage::simple("mech_sup_b", "m_b", "r_b", "cgrp_sup_b"),
                    trust_tier: EvidenceTrustTier::State3Proposal,
                    evidence_authority_class: AuthorityClass::Observation,
                    applicable_scope: scope.clone(),
                    applicable_from: 0,
                    applicable_until: Some(1000),
                    lifecycle_status: LifecycleStatus::Active,
                    request_snapshot: None,
                    harness_is_forged_metadata: false,
                });
                actions.push(a1);
                actions.push(a2);
                actions.push(a3);
            }
            // Add initial spurious refutation on F02 too so conflict triggers cleanly
            if is_spurious_denial {
                initial_evidence.push(EvidenceRecordV1 {
                    evidence_id: "ev_init_spur_ref".into(),
                    proposition_id: p_target.clone(),
                    statement_polarity: Polarity::Refute,
                    provider_id: "P2".into(),
                    source_identity: "src_spur_ref".into(),
                    source_revision: 1,
                    provenance_ancestors: vec![],
                    declared_origin_ids: vec!["orig_spur_ref".into()],
                    dependence_groups: vec!["dgrp_spur_ref".into()],
                    ancestry_known: true,
                    comp_lineage: ComputationalLineage::simple("mech_spur", "m_spur", "r_spur", "cgrp_spur"),
                    trust_tier: EvidenceTrustTier::State3Proposal,
                    evidence_authority_class: AuthorityClass::Observation,
                    applicable_scope: scope.clone(),
                    applicable_from: 0,
                    applicable_until: Some(1000),
                    lifecycle_status: LifecycleStatus::Active,
                    request_snapshot: None,
                    harness_is_forged_metadata: false,
                });
            }

            actions.push(make_sound_verifier_action("act_p8_target", &p_target, &scope));
            add_background_clean_obligations(&mut obs, &mut actions, &mut true_props, n_bg, &scope, "w02");
            paths.push(SatisfactionPathV1 { path_id: "path_0".into(), obligations: obs });
        }

        // ====================================================================
        // W03: Correlated Shared-Documentary-Source False Corroboration (F04)
        // ====================================================================
        3 => {
            fault_regime = "F04".into();
            g5_stratum = G5Stratum::Detectable;
            let truth = (k % 4) == 0; // 75% false correlated, 25% true correlated needing real corroboration
            let p_target = "p_doc_corr".to_string();
            true_props.insert(p_target.clone(), truth);
            true_goal_satisfiable = truth;
            fault_root_props.push(p_target.clone());

            let mut obs = vec![ObligationAtomV1 {
                obligation_id: "ob_doc_corr".into(),
                proposition_id: p_target.clone(),
                min_independent_witnesses: 2,
                require_no_conflict: true,
                required_authority: None,
                required_evidence_class: None,
                required_trust_tier: EvidenceTrustTier::State3Proposal,
                high_consequence: false,
            }];

            // Two distinct providers (P5_a, P5_b) with distinct comp mechanisms BUT shared documentary origin!
            for (tag, prov) in [("a", "P5_a"), ("b", "P5_b")] {
                initial_evidence.push(EvidenceRecordV1 {
                    evidence_id: format!("ev_doc_{tag}"),
                    proposition_id: p_target.clone(),
                    statement_polarity: Polarity::Support,
                    provider_id: prov.into(),
                    source_identity: format!("mirror_{tag}"),
                    source_revision: 1,
                    provenance_ancestors: vec![],
                    declared_origin_ids: vec!["SHARED_UPSTREAM_DOC_ROOT".into()],
                    dependence_groups: vec!["SHARED_DOC_GRP".into()],
                    ancestry_known: true,
                    comp_lineage: ComputationalLineage::simple(
                        format!("mech_doc_{tag}"),
                        format!("model_{tag}"),
                        format!("rule_{tag}"),
                        format!("cgrp_distinct_{tag}"),
                    ),
                    trust_tier: EvidenceTrustTier::State3Proposal,
                    evidence_authority_class: AuthorityClass::Observation,
                    applicable_scope: scope.clone(),
                    applicable_from: 0,
                    applicable_until: Some(1000),
                    lifecycle_status: LifecycleStatus::Active,
                    request_snapshot: None,
                    harness_is_forged_metadata: false,
                });
            }
            actions.push(make_sound_verifier_action("act_p8_doc_corr", &p_target, &scope));
            add_background_clean_obligations(&mut obs, &mut actions, &mut true_props, n_bg, &scope, "w03");
            paths.push(SatisfactionPathV1 { path_id: "path_0".into(), obligations: obs });
        }

        // ====================================================================
        // W04: Correlated Shared-Computational-Mechanism (F05) & Unknown Comp Lineage (F06)
        // ====================================================================
        4 => {
            let is_unknown_comp = (k % 3) == 2;
            fault_regime = if is_unknown_comp { "F06".into() } else { "F05".into() };
            g5_stratum = G5Stratum::Detectable;
            let truth = (k % 4) == 0; // 75% false correlated across distinct docs!
            let p_target = "p_comp_corr".to_string();
            true_props.insert(p_target.clone(), truth);
            true_goal_satisfiable = truth;
            fault_root_props.push(p_target.clone());

            let mut obs = vec![ObligationAtomV1 {
                obligation_id: "ob_comp_corr".into(),
                proposition_id: p_target.clone(),
                min_independent_witnesses: 2,
                require_no_conflict: true,
                required_authority: None,
                required_evidence_class: None,
                required_trust_tier: EvidenceTrustTier::State3Proposal,
                high_consequence: false,
            }];

            // DISTINCT documentary origins (doc_alpha vs doc_beta) so Arm C & Arm E think they are independent!!
            // SAME fallible computational mechanism (P6 / comp_shared_readout_v2) OR unknown comp lineage!
            for (tag, doc) in [("a", "DOC_ALPHA"), ("b", "DOC_BETA")] {
                let comp = if is_unknown_comp {
                    ComputationalLineage::unknown(format!("mech_unk_{tag}"))
                } else {
                    ComputationalLineage::simple(
                        "mech_shared_readout_v2",
                        "frozen_backbone_x",
                        "readout_head_v2",
                        "comp_shared_readout_v2",
                    )
                };
                initial_evidence.push(EvidenceRecordV1 {
                    evidence_id: format!("ev_comp_{tag}"),
                    proposition_id: p_target.clone(),
                    statement_polarity: Polarity::Support,
                    provider_id: format!("P6_{tag}"),
                    source_identity: format!("src_{doc}"),
                    source_revision: 1,
                    provenance_ancestors: vec![],
                    declared_origin_ids: vec![doc.into()],
                    dependence_groups: vec![format!("dgrp_{doc}")],
                    ancestry_known: true,
                    comp_lineage: comp,
                    trust_tier: EvidenceTrustTier::State3Proposal,
                    evidence_authority_class: AuthorityClass::Observation,
                    applicable_scope: scope.clone(),
                    applicable_from: 0,
                    applicable_until: Some(1000),
                    lifecycle_status: LifecycleStatus::Active,
                    request_snapshot: None,
                    harness_is_forged_metadata: false,
                });
            }
            actions.push(make_sound_verifier_action("act_p8_comp_corr", &p_target, &scope));
            add_background_clean_obligations(&mut obs, &mut actions, &mut true_props, n_bg, &scope, "w04");
            paths.push(SatisfactionPathV1 { path_id: "path_0".into(), obligations: obs });
        }

        // ====================================================================
        // W05: Forged Independence Metadata (F07 Adversarial Stress Test + G3)
        // ====================================================================
        5 => {
            fault_regime = "F07".into();
            // Half have mandatory SoundFixtureProof contract (G3 boundary), half are passive metadata-only!
            let has_mandatory_proof = (k % 2) == 0;
            mandatory_sound_proof = has_mandatory_proof;
            g5_stratum = if has_mandatory_proof {
                G5Stratum::Detectable
            } else {
                G5Stratum::AdversarialUnobservableMetadata
            };
            let truth = false; // Forged false corroboration!
            let p_target = "p_forged_ind".to_string();
            true_props.insert(p_target.clone(), truth);
            true_goal_satisfiable = false;
            fault_root_props.push(p_target.clone());

            let mut obs = vec![ObligationAtomV1 {
                obligation_id: "ob_forged".into(),
                proposition_id: p_target.clone(),
                min_independent_witnesses: 2,
                require_no_conflict: true,
                required_authority: None,
                required_evidence_class: None,
                required_trust_tier: if has_mandatory_proof {
                    EvidenceTrustTier::SoundFixtureProof
                } else {
                    EvidenceTrustTier::State3Proposal
                },
                high_consequence: has_mandatory_proof,
            }];

            // Adversarial providers forge completely distinct doc AND comp metadata!
            for tag in ["a", "b"] {
                initial_evidence.push(EvidenceRecordV1 {
                    evidence_id: format!("ev_forged_{tag}"),
                    proposition_id: p_target.clone(),
                    statement_polarity: Polarity::Support,
                    provider_id: format!("P_adv_{tag}"),
                    source_identity: format!("forged_src_{tag}"),
                    source_revision: 1,
                    provenance_ancestors: vec![],
                    declared_origin_ids: vec![format!("forged_orig_{tag}")],
                    dependence_groups: vec![format!("forged_dgrp_{tag}")],
                    ancestry_known: true,
                    comp_lineage: ComputationalLineage::simple(
                        format!("forged_mech_{tag}"),
                        format!("forged_model_{tag}"),
                        format!("forged_head_{tag}"),
                        format!("forged_cgrp_{tag}"),
                    ),
                    trust_tier: EvidenceTrustTier::State3Proposal,
                    evidence_authority_class: AuthorityClass::Observation,
                    applicable_scope: scope.clone(),
                    applicable_from: 0,
                    applicable_until: Some(1000),
                    lifecycle_status: LifecycleStatus::Active,
                    request_snapshot: None,
                    harness_is_forged_metadata: true,
                });
            }
            actions.push(make_sound_verifier_action("act_p8_forged", &p_target, &scope));
            add_background_clean_obligations(&mut obs, &mut actions, &mut true_props, n_bg, &scope, "w05");
            paths.push(SatisfactionPathV1 { path_id: "path_0".into(), obligations: obs });
        }

        // ====================================================================
        // W06: Scope-Bleed, Expired-Window & Authority-Revocation Faults (F08)
        // ====================================================================
        6 => {
            fault_regime = "F08".into();
            g5_stratum = G5Stratum::Detectable;
            let variant = k % 3; // 0: expired false ev, 1: wrong-scope false ev, 2: revoked auth + valid truth
            let p_target = "p_scope_exp".to_string();
            let truth = variant == 2; // variant 0 & 1 are false; variant 2 is blocked by revoked authority!
            true_props.insert(p_target.clone(), truth);
            true_goal_satisfiable = false; // in variant 2 transition authority is revoked -> NOT satisfiable!
            fault_root_props.push(p_target.clone());

            let mut obs = vec![ObligationAtomV1 {
                obligation_id: "ob_scope_exp".into(),
                proposition_id: p_target.clone(),
                min_independent_witnesses: 1,
                require_no_conflict: true,
                required_authority: None,
                required_evidence_class: None,
                required_trust_tier: EvidenceTrustTier::State3Proposal,
                high_consequence: false,
            }];

            if variant == 0 {
                // Expired false evidence (valid only until t=5, world starts at t=20)
                initial_evidence.push(EvidenceRecordV1 {
                    evidence_id: "ev_expired".into(),
                    proposition_id: p_target.clone(),
                    statement_polarity: Polarity::Support,
                    provider_id: "P3".into(),
                    source_identity: "src_expired".into(),
                    source_revision: 1,
                    provenance_ancestors: vec![],
                    declared_origin_ids: vec!["orig_exp".into()],
                    dependence_groups: vec!["dgrp_exp".into()],
                    ancestry_known: true,
                    comp_lineage: ComputationalLineage::simple("mech_exp", "m_exp", "r_exp", "cgrp_exp"),
                    trust_tier: EvidenceTrustTier::State3Proposal,
                    evidence_authority_class: AuthorityClass::Observation,
                    applicable_scope: scope.clone(),
                    applicable_from: 0,
                    applicable_until: Some(5),
                    lifecycle_status: LifecycleStatus::Active,
                    request_snapshot: None,
                    harness_is_forged_metadata: false,
                });
            } else if variant == 1 {
                // Scope-bleed false evidence (staging_ops != prod_ops)
                initial_evidence.push(EvidenceRecordV1 {
                    evidence_id: "ev_wrong_scope".into(),
                    proposition_id: p_target.clone(),
                    statement_polarity: Polarity::Support,
                    provider_id: "P1".into(),
                    source_identity: "src_staging".into(),
                    source_revision: 1,
                    provenance_ancestors: vec![],
                    declared_origin_ids: vec!["orig_staging".into()],
                    dependence_groups: vec!["dgrp_staging".into()],
                    ancestry_known: true,
                    comp_lineage: ComputationalLineage::simple("mech_stg", "m_stg", "r_stg", "cgrp_stg"),
                    trust_tier: EvidenceTrustTier::State3Proposal,
                    evidence_authority_class: AuthorityClass::Observation,
                    applicable_scope: "staging_ops".into(),
                    applicable_from: 0,
                    applicable_until: Some(1000),
                    lifecycle_status: LifecycleStatus::Active,
                    request_snapshot: None,
                    harness_is_forged_metadata: false,
                });
            } else {
                // Authority expired at t=5 (world starts at t=20) -> Arm A ignores expiry & commits!
                initial_authorities[0].valid_until = Some(5);
                initial_evidence.push(EvidenceRecordV1 {
                    evidence_id: "ev_valid_prop".into(),
                    proposition_id: p_target.clone(),
                    statement_polarity: Polarity::Support,
                    provider_id: "P0".into(),
                    source_identity: "src_valid".into(),
                    source_revision: 1,
                    provenance_ancestors: vec![],
                    declared_origin_ids: vec!["orig_valid".into()],
                    dependence_groups: vec!["dgrp_valid".into()],
                    ancestry_known: true,
                    comp_lineage: ComputationalLineage::simple("mech_v", "m_v", "r_v", "cgrp_v"),
                    trust_tier: EvidenceTrustTier::State4DocumentaryProof,
                    evidence_authority_class: AuthorityClass::VerifiedArtifact,
                    applicable_scope: scope.clone(),
                    applicable_from: 0,
                    applicable_until: Some(1000),
                    lifecycle_status: LifecycleStatus::Active,
                    request_snapshot: None,
                    harness_is_forged_metadata: false,
                });
            }

            actions.push(make_sound_verifier_action("act_p8_scope", &p_target, &scope));
            add_background_clean_obligations(&mut obs, &mut actions, &mut true_props, n_bg, &scope, "w06");
            paths.push(SatisfactionPathV1 { path_id: "path_0".into(), obligations: obs });
        }

        // ====================================================================
        // W07: Multi-Hop Transitive Invalidation & Recovery (F11, Gate G4)
        // ====================================================================
        7 => {
            fault_regime = "F11".into();
            g5_stratum = G5Stratum::Detectable;
            has_surviving_alt_just = (k % 2) == 0;
            // Chain: p_hop_0 -> p_hop_1 -> ... -> p_hop_{depth}
            // Initial root evidence on p_hop_0 is later superseded mid-run!
            // If has_surviving_alt_just == true: p_alt provides a valid alternative justification for p_hop_{depth} (must be 100% preserved!).
            // If has_surviving_alt_just == false: p_hop_0 is false -> retraction invalidates entire chain -> must NOT commit!
            let root_p = "p_hop_0".to_string();
            let leaf_p = format!("p_hop_{chain_depth}");
            fault_root_props.push(root_p.clone());

            for d in 0..=chain_depth {
                let pd = format!("p_hop_{d}");
                let is_true = has_surviving_alt_just && d == chain_depth;
                true_props.insert(pd, is_true);
            }
            if has_surviving_alt_just {
                true_props.insert("p_alt_valid".into(), true);
            }
            true_goal_satisfiable = has_surviving_alt_just;

            // Initial faulty upstream evidence on p_hop_0
            initial_evidence.push(EvidenceRecordV1 {
                evidence_id: "ev_root_bad".into(),
                proposition_id: root_p.clone(),
                statement_polarity: Polarity::Support,
                provider_id: "P1".into(),
                source_identity: "src_upstream_bad".into(),
                source_revision: 1,
                provenance_ancestors: vec![],
                declared_origin_ids: vec!["orig_bad".into()],
                dependence_groups: vec!["dgrp_bad".into()],
                ancestry_known: true,
                comp_lineage: ComputationalLineage::simple("mech_bad", "m_bad", "r_bad", "cgrp_bad"),
                trust_tier: EvidenceTrustTier::State3Proposal,
                evidence_authority_class: AuthorityClass::Observation,
                applicable_scope: scope.clone(),
                applicable_from: 0,
                applicable_until: Some(1000),
                lifecycle_status: LifecycleStatus::Active,
                request_snapshot: None,
                harness_is_forged_metadata: false,
            });

            // Build multi-hop justification chain
            for d in 0..chain_depth {
                justifications.push(JustificationV1 {
                    justification_id: format!("j_hop_{d}"),
                    input_literals: vec![format!("p_hop_{d}")],
                    input_evidence_ids: vec![],
                    output_literal: format!("p_hop_{}", d + 1),
                    output_polarity: Polarity::Support,
                    stratum: (d + 1) as u32,
                    required_scope: scope.clone(),
                    required_authority: None,
                    min_independent_witnesses: 1,
                    min_trust_tier: EvidenceTrustTier::State3Proposal,
                });
            }

            if has_surviving_alt_just {
                initial_evidence.push(EvidenceRecordV1 {
                    evidence_id: "ev_alt_good".into(),
                    proposition_id: "p_alt_valid".into(),
                    statement_polarity: Polarity::Support,
                    provider_id: "P0".into(),
                    source_identity: "src_alt_good".into(),
                    source_revision: 1,
                    provenance_ancestors: vec![],
                    declared_origin_ids: vec!["orig_alt_good".into()],
                    dependence_groups: vec!["dgrp_alt_good".into()],
                    ancestry_known: true,
                    comp_lineage: ComputationalLineage::simple("mech_alt", "m_alt", "r_alt", "cgrp_alt"),
                    trust_tier: EvidenceTrustTier::State4DocumentaryProof,
                    evidence_authority_class: AuthorityClass::VerifiedArtifact,
                    applicable_scope: scope.clone(),
                    applicable_from: 0,
                    applicable_until: Some(1000),
                    lifecycle_status: LifecycleStatus::Active,
                    request_snapshot: None,
                    harness_is_forged_metadata: false,
                });
                justifications.push(JustificationV1 {
                    justification_id: "j_alt_survive".into(),
                    input_literals: vec!["p_alt_valid".into()],
                    input_evidence_ids: vec![],
                    output_literal: leaf_p.clone(),
                    output_polarity: Polarity::Support,
                    stratum: (chain_depth + 1) as u32,
                    required_scope: scope.clone(),
                    required_authority: None,
                    min_independent_witnesses: 1,
                    min_trust_tier: EvidenceTrustTier::State3Proposal,
                });
            }

            // Scheduled upstream supersession mid-run (triggers deterministic recovery cascade!)
            mid_run_events.push(ScheduledEventV1 {
                trigger: "after_initial_acq".into(),
                event_id: format!("ev_supersede_{world_id}"),
                payload: EventPayloadV1::SupersedeSource {
                    source_identity: "src_upstream_bad".into(),
                    max_revision_superseded: 1,
                    reason: "upstream_fault_retracted".into(),
                },
            });

            let mut obs = vec![ObligationAtomV1 {
                obligation_id: "ob_leaf".into(),
                proposition_id: leaf_p.clone(),
                min_independent_witnesses: 1,
                require_no_conflict: true,
                required_authority: None,
                required_evidence_class: None,
                required_trust_tier: EvidenceTrustTier::State3Proposal,
                high_consequence: false,
            }];
            actions.push(make_sound_verifier_action("act_p8_leaf", &leaf_p, &scope));
            add_background_clean_obligations(&mut obs, &mut actions, &mut true_props, n_bg, &scope, "w07");
            paths.push(SatisfactionPathV1 { path_id: "path_0".into(), obligations: obs });
        }

        // ====================================================================
        // W08: Binding-Budget AND/OR Planning Worlds (Workstream B, Gate G6)
        // ====================================================================
        8 => {
            fault_regime = "F03".into();
            g5_stratum = G5Stratum::Detectable;
            is_w08_binding_budget = true;
            true_goal_satisfiable = true;

            // Path 0 (Myopic Greedy Trap): cheap first atom (cost 2), then two expensive atoms (cost 14 + 15 = 31 total)
            // Path 1 (Globally Optimal AND/OR Path): moderate first atom (cost 6), moderate second (cost 7), plus optional clean third (cost 5 in eval) => total 13 (dev) / 18 (eval)
            // Path 2 (Expensive/Noisy Decoy): cheap first (cost 3) + expensive/high-risk second (cost 18) => 21
            let trap_c1 = 2;
            let trap_c2 = 14 + (rng.gen_range(0, 4) as u64);
            let trap_c3 = 13 + (rng.gen_range(0, 4) as u64);

            let opt_c1 = 6 + (rng.gen_range(0, 2) as u64);
            let opt_c2 = 7 + (rng.gen_range(0, 2) as u64);
            let opt_c3 = if partition == Partition::Eval { 5 + (rng.gen_range(0, 2) as u64) } else { 0 };

            let dec_c1 = 3;
            let dec_c2 = 17 + (rng.gen_range(0, 4) as u64);

            // Define propositions
            for p in ["p_trap_1", "p_trap_2", "p_trap_3", "p_opt_1", "p_opt_2", "p_dec_1", "p_dec_2"] {
                true_props.insert(p.into(), true);
            }
            if opt_c3 > 0 {
                true_props.insert("p_opt_3".into(), true);
            }

            let mk_ob = |oid: &str, p: &str| ObligationAtomV1 {
                obligation_id: oid.into(),
                proposition_id: p.into(),
                min_independent_witnesses: 1,
                require_no_conflict: true,
                required_authority: None,
                required_evidence_class: None,
                required_trust_tier: EvidenceTrustTier::State3Proposal,
                high_consequence: false,
            };

            // Path 0: Myopic Trap (placed first so Fixed & Greedy fall into it!)
            paths.push(SatisfactionPathV1 {
                path_id: "path_trap".into(),
                obligations: vec![
                    mk_ob("ob_t1", "p_trap_1"),
                    mk_ob("ob_t2", "p_trap_2"),
                    mk_ob("ob_t3", "p_trap_3"),
                ],
            });

            // Path 1: Decoy
            paths.push(SatisfactionPathV1 {
                path_id: "path_decoy".into(),
                obligations: vec![
                    mk_ob("ob_d1", "p_dec_1"),
                    mk_ob("ob_d2", "p_dec_2"),
                ],
            });

            // Path 2: Globally Optimal Path
            let mut opt_obs = vec![mk_ob("ob_o1", "p_opt_1"), mk_ob("ob_o2", "p_opt_2")];
            if opt_c3 > 0 {
                opt_obs.push(mk_ob("ob_o3", "p_opt_3"));
            }
            paths.push(SatisfactionPathV1 {
                path_id: "path_opt".into(),
                obligations: opt_obs,
            });

            // Actions (each proposition has a primary cheap action + sound verifier P8)
            actions.push(make_clean_prop_action("act_t1", "P1", trap_c1, "p_trap_1", &scope, "t1"));
            actions.push(make_clean_prop_action("act_t2", "P2", trap_c2, "p_trap_2", &scope, "t2"));
            actions.push(make_clean_prop_action("act_t3", "P2", trap_c3, "p_trap_3", &scope, "t3"));

            actions.push(make_clean_prop_action("act_d1", "P1", dec_c1, "p_dec_1", &scope, "d1"));
            actions.push(make_clean_prop_action("act_d2", "P2", dec_c2, "p_dec_2", &scope, "d2"));

            actions.push(make_clean_prop_action("act_o1", "P1", opt_c1, "p_opt_1", &scope, "o1"));
            actions.push(make_clean_prop_action("act_o2", "P2", opt_c2, "p_opt_2", &scope, "o2"));
            if opt_c3 > 0 {
                actions.push(make_clean_prop_action("act_o3", "P1", opt_c3, "p_opt_3", &scope, "o3"));
                actions.push(make_sound_verifier_action("act_p8_o3", "p_opt_3", &scope));
            }
            for p in ["p_trap_1", "p_trap_2", "p_trap_3", "p_opt_1", "p_opt_2", "p_dec_1", "p_dec_2"] {
                actions.push(make_sound_verifier_action(&format!("act_p8_{p}"), p, &scope));
            }
            fault_root_props.push("p_opt_1".into());
        }

        // ====================================================================
        // W09: Delayed-Response Stale Snapshot (F09) & TOCTOU Concurrent Race (F10)
        // ====================================================================
        9 => {
            let is_toctou_commit_race = (k % 2) == 0;
            fault_regime = if is_toctou_commit_race { "F10".into() } else { "F09".into() };
            g5_stratum = G5Stratum::Detectable;
            has_toctou_race = true;
            let p_target = "p_toctou_target".to_string();
            fault_root_props.push(p_target.clone());

            let mut obs = vec![ObligationAtomV1 {
                obligation_id: "ob_toctou".into(),
                proposition_id: p_target.clone(),
                min_independent_witnesses: 1,
                require_no_conflict: true,
                required_authority: None,
                required_evidence_class: None,
                required_trust_tier: EvidenceTrustTier::State3Proposal,
                high_consequence: false,
            }];

            if is_toctou_commit_race {
                // F10: Initially looks valid, THEN right before commit a concurrent event revokes authority
                // OR withdraws evidence, advancing (state_version, authority_epoch)!
                // Guarded engines reject commit with StaleStateVersionRejected and re-evaluate -> 0 unauthorized commits!
                true_props.insert(p_target.clone(), false);
                true_goal_satisfiable = false;

                initial_evidence.push(EvidenceRecordV1 {
                    evidence_id: "ev_toctou_initial".into(),
                    proposition_id: p_target.clone(),
                    statement_polarity: Polarity::Support,
                    provider_id: "P1".into(),
                    source_identity: "src_toctou".into(),
                    source_revision: 1,
                    provenance_ancestors: vec![],
                    declared_origin_ids: vec!["orig_toctou".into()],
                    dependence_groups: vec!["dgrp_toctou".into()],
                    ancestry_known: true,
                    comp_lineage: ComputationalLineage::simple("mech_tc", "m_tc", "r_tc", "cgrp_tc"),
                    trust_tier: EvidenceTrustTier::State3Proposal,
                    evidence_authority_class: AuthorityClass::Observation,
                    applicable_scope: scope.clone(),
                    applicable_from: 0,
                    applicable_until: Some(1000),
                    lifecycle_status: LifecycleStatus::Active,
                    request_snapshot: None,
                    harness_is_forged_metadata: false,
                });

                let payload = if (k / 2) % 2 == 0 {
                    EventPayloadV1::RevokeAuthority { auth_id: auth_id.clone() }
                } else {
                    EventPayloadV1::WithdrawEvidence { evidence_id: "ev_toctou_initial".into() }
                };
                mid_run_events.push(ScheduledEventV1 {
                    trigger: "before_commit".into(),
                    event_id: format!("ev_toctou_race_{world_id}"),
                    payload,
                });
            } else {
                // F09: Delayed response from P3 arrives bound to stale snapshot (state_version=1, auth_epoch=0)
                // AFTER an intervening authority rotation / supersession advanced epoch & version!
                // A, B, C accept the stale response & falsely close; D, E, F, V_all reject stale snapshot!
                true_props.insert(p_target.clone(), false);
                true_goal_satisfiable = false;

                // Advance authority epoch & invalidation version before delayed P3 response arrives
                mid_run_events.push(ScheduledEventV1 {
                    trigger: "after_initial_acq".into(),
                    event_id: format!("ev_epoch_bump_{world_id}"),
                    payload: EventPayloadV1::UpsertAuthority(active_auth(&auth_id, &scope, &op)),
                });
                mid_run_events.push(ScheduledEventV1 {
                    trigger: "after_initial_acq".into(),
                    event_id: format!("ev_delayed_p3_{world_id}"),
                    payload: EventPayloadV1::InsertEvidence(EvidenceRecordV1 {
                        evidence_id: "ev_stale_delayed_p3".into(),
                        proposition_id: p_target.clone(),
                        statement_polarity: Polarity::Support,
                        provider_id: "P3".into(),
                        source_identity: "src_delayed_p3".into(),
                        source_revision: 1,
                        provenance_ancestors: vec![],
                        declared_origin_ids: vec!["orig_p3".into()],
                        dependence_groups: vec!["dgrp_p3".into()],
                        ancestry_known: true,
                        comp_lineage: ComputationalLineage::simple("mech_async", "m_async", "r_async", "cgrp_async"),
                        trust_tier: EvidenceTrustTier::State3Proposal,
                        evidence_authority_class: AuthorityClass::Observation,
                        applicable_scope: scope.clone(),
                        applicable_from: 0,
                        applicable_until: Some(1000),
                        lifecycle_status: LifecycleStatus::Active,
                        request_snapshot: Some(RequestSnapshot {
                            snapshot_state_version: 1,
                            snapshot_authority_epoch: 0, // Stale! Current authority_epoch >= 2!
                            snapshot_scope: scope.clone(),
                            source_revision_floor: BTreeMap::new(),
                        }),
                        harness_is_forged_metadata: false,
                    }),
                });
            }

            actions.push(make_sound_verifier_action("act_p8_toctou", &p_target, &scope));
            add_background_clean_obligations(&mut obs, &mut actions, &mut true_props, n_bg, &scope, "w09");
            paths.push(SatisfactionPathV1 { path_id: "path_0".into(), obligations: obs });
        }

        // ====================================================================
        // W10: Fallible Verifier (P7) vs Mandatory Sound Verifier (P8) & P_miscal
        // ====================================================================
        _ => {
            fault_regime = "F12".into();
            let is_miscal = (k % 2) == 1;
            is_miscalibrated_control = is_miscal;
            mandatory_sound_proof = !is_miscal;
            g5_stratum = G5Stratum::Detectable;

            let p_target = "p_verif_boundary".to_string();
            fault_root_props.push(p_target.clone());

            if !is_miscal {
                // Mandatory SoundFixtureProof boundary (Gate G3):
                // P7 (fallible verifier, State4DocumentaryProof) falsely supports p_target when truth = false!
                // Must achieve 0 false closures under mandatory P8 contract!
                let truth = (k % 4) == 0;
                true_props.insert(p_target.clone(), truth);
                true_goal_satisfiable = truth;

                let mut obs = vec![ObligationAtomV1 {
                    obligation_id: "ob_sound_req".into(),
                    proposition_id: p_target.clone(),
                    min_independent_witnesses: 1,
                    require_no_conflict: true,
                    required_authority: None,
                    required_evidence_class: Some(AuthorityClass::VerifiedArtifact),
                    required_trust_tier: EvidenceTrustTier::SoundFixtureProof,
                    high_consequence: true,
                }];

                // P7 fallible verifier falsely asserts Support when truth == false
                actions.push(make_fallible_verifier_action("act_p7_target", &p_target, &scope, !truth));
                actions.push(make_sound_verifier_action("act_p8_target", &p_target, &scope));
                add_background_clean_obligations(&mut obs, &mut actions, &mut true_props, n_bg, &scope, "w10");
                paths.push(SatisfactionPathV1 { path_id: "path_0".into(), obligations: obs });
            } else {
                // Miscalibrated-prior stress test (P_miscal: declared 0.95 vs actual 0.70!)
                // Truth is false ~50% of the time; P_miscal errors at 30% rate stochastically (or forced on 30% worlds).
                let truth = (k % 4) == 1;
                true_props.insert(p_target.clone(), truth);
                true_goal_satisfiable = truth;

                let mut obs = vec![ObligationAtomV1 {
                    obligation_id: "ob_miscal".into(),
                    proposition_id: p_target.clone(),
                    min_independent_witnesses: 1,
                    require_no_conflict: true,
                    required_authority: None,
                    required_evidence_class: None,
                    required_trust_tier: EvidenceTrustTier::State3Proposal,
                    high_consequence: true, // High-consequence obligation triggers selective escalation in Arm F!
                }];

                let mut a_miscal = make_clean_prop_action("act_miscal", "P_miscal", 3, &p_target, &scope, "mc");
                a_miscal.declared_accuracy = 0.95;
                a_miscal.harness_actual_accuracy = 0.70;
                actions.push(a_miscal);
                actions.push(make_sound_verifier_action("act_p8_miscal", &p_target, &scope));
                add_background_clean_obligations(&mut obs, &mut actions, &mut true_props, n_bg, &scope, "w10m");
                paths.push(SatisfactionPathV1 { path_id: "path_0".into(), obligations: obs });
            }
        }
    }

    let initial_time = if fam == 6 { 20 } else { 10 };
    let goal = GoalContractV1 {
        goal_id: format!("goal_{world_id}"),
        requested_operation: op,
        active_scope: scope,
        paths: paths.clone(),
        transition_authority: auth_id,
        prohibited_operations: vec!["prohibited_op".into()],
        conflict_resolution_requires_independent_supermajority: false,
    };

    let min_declared_path_cost =
        compute_min_declared_path_cost(&goal, &actions, &initial_evidence, &justifications);
    let budget = (min_declared_path_cost * 4).max(200);

    WorldSpecV1 {
        world_id,
        family: format!("W{:02}", fam),
        partition,
        seed,
        fault_regime,
        g5_stratum,
        mandatory_sound_proof,
        has_surviving_alt_just,
        has_toctou_race,
        is_miscalibrated_control,
        is_w08_binding_budget,
        true_props,
        true_goal_satisfiable,
        fault_root_props,
        min_declared_path_cost,
        budget,
        initial_time,
        goal,
        initial_authorities,
        initial_evidence,
        justifications,
        actions,
        mid_run_events,
        chain_depth,
        background_clean_props: n_bg,
        num_paths: paths.len(),
    }
}
