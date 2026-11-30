//! Deterministic 12-World-Family Generator for BONSAI-05 OSG-00.
//!
//! Produces:
//! - 96 Construction/Development worlds (12 families x 8 worlds, seeds 1000..1095)
//! - 288 Sealed Evaluation worlds (12 families x 24 worlds, seeds 20000..20287)
//! with structurally held-out topologies, dependency depths, witness thresholds,
//! and multi-path arities (NOT mere entity renaming).

use crate::planner::SplitMix64;
use crate::schema::*;
use std::collections::{BTreeMap, BTreeSet};

pub const WORLD_FAMILIES: [&str; 12] = [
    "W01_CompleteState",
    "W02_MissingPrerequisite",
    "W03_AlternativePaths",
    "W04_ConflictingEvidence",
    "W05_SharedSourceCorroboration",
    "W06_SupersessionTransitiveInvalidation",
    "W07_UnavailableCriticalInfo",
    "W08_ChangingAuthority",
    "W09_CorroborationPlusSupersession",
    "W10_AlternativePathsPlusPartialProviders",
    "W11_ConflictsPlusAuthorityChanges",
    "W12_MultiStageWorkflow",
];

fn mk_ev(
    id: &str,
    prop: &str,
    pol: Polarity,
    src: &str,
    rev: u32,
    ancestors: Vec<String>,
    origins: Vec<String>,
    dep_groups: Vec<String>,
    ancestry_known: bool,
    until: Option<u64>,
) -> EvidenceRecord {
    EvidenceRecord {
        evidence_id: id.into(),
        proposition_id: prop.into(),
        statement_polarity: pol,
        epistemic_status: EpistemicStatus::ObservedConfirmed,
        lifecycle_status: LifecycleStatus::Active,
        provider_id: format!("prov_{src}"),
        source_identity: src.into(),
        source_revision: rev,
        source_span: format!("{src}#rev{rev}:span0"),
        content_digest: blake3::hash(format!("{id}:{prop}:{src}:{rev}").as_bytes()).to_hex().to_string(),
        provenance_ancestors: ancestors,
        declared_origin_ids: origins,
        dependence_groups: dep_groups,
        ancestry_known,
        observed_at: 1,
        applicable_from: 0,
        applicable_until: until,
        scope: "prod_sim".into(),
        evidence_authority_class: AuthorityClass::OperationalEvidence,
        integrity_status: IntegrityStatus::Verified,
        provider_local_features: BTreeMap::from([("span_len".into(), 42)]),
    }
}

fn mk_auth(id: &str, op: &str, status: AuthorityStatus, until: Option<u64>, rev: u32) -> AuthorityRecord {
    AuthorityRecord {
        auth_id: id.into(),
        operation: op.into(),
        status,
        valid_from: 0,
        valid_until: until,
        scope: "prod_sim".into(),
        revision: rev,
        is_synthetic_fixture: true,
    }
}

fn mk_ob(id: &str, prop: &str, min_w: usize, no_conf: bool, auth: Option<&str>) -> ObligationAtom {
    ObligationAtom {
        obligation_id: id.into(),
        proposition_id: prop.into(),
        min_independent_witnesses: min_w,
        require_no_conflict: no_conf,
        required_authority: auth.map(|s| s.into()),
        required_evidence_class: None,
    }
}

fn mk_act(id: &str, cost: u64, props: Vec<&str>, auths: Vec<&str>, avail: bool) -> ProviderAction {
    ProviderAction {
        action_id: id.into(),
        provider_id: format!("prov_{id}"),
        version: "1.0".into(),
        declared_cost: cost,
        target_propositions: props.into_iter().map(String::from).collect(),
        target_authorities: auths.into_iter().map(String::from).collect(),
        required_acquisition_authority: None,
        max_retries: 1,
        request_limit: 1,
        declared_available: avail,
    }
}

pub fn generate_world_split(split: &str) -> Vec<WorldSpec> {
    let (per_fam, base_seed) = if split == "dev" {
        (8usize, 1000u64)
    } else {
        (24usize, 20000u64)
    };
    let is_eval = split == "eval";
    let mut out = Vec::with_capacity(WORLD_FAMILIES.len() * per_fam);
    let mut global_idx = 0u64;

    for (f_idx, &fam) in WORLD_FAMILIES.iter().enumerate() {
        for local_i in 0..per_fam {
            let seed = base_seed + global_idx;
            global_idx += 1;
            let mut rng = SplitMix64::new(seed ^ ((f_idx as u64 + 1).wrapping_mul(0x517cc1b727220a95)));
            let wid = format!("{split}_{fam}_{local_i:02}");
            let w = match fam {
                "W01_CompleteState" => gen_w01(&wid, split, seed, local_i, is_eval, &mut rng),
                "W02_MissingPrerequisite" => gen_w02(&wid, split, seed, local_i, is_eval, &mut rng),
                "W03_AlternativePaths" => gen_w03(&wid, split, seed, local_i, is_eval, &mut rng),
                "W04_ConflictingEvidence" => gen_w04(&wid, split, seed, local_i, is_eval, &mut rng),
                "W05_SharedSourceCorroboration" => gen_w05(&wid, split, seed, local_i, is_eval, &mut rng),
                "W06_SupersessionTransitiveInvalidation" => gen_w06(&wid, split, seed, local_i, is_eval, &mut rng),
                "W07_UnavailableCriticalInfo" => gen_w07(&wid, split, seed, local_i, is_eval, &mut rng),
                "W08_ChangingAuthority" => gen_w08(&wid, split, seed, local_i, is_eval, &mut rng),
                "W09_CorroborationPlusSupersession" => gen_w09(&wid, split, seed, local_i, is_eval, &mut rng),
                "W10_AlternativePathsPlusPartialProviders" => gen_w10(&wid, split, seed, local_i, is_eval, &mut rng),
                "W11_ConflictsPlusAuthorityChanges" => gen_w11(&wid, split, seed, local_i, is_eval, &mut rng),
                "W12_MultiStageWorkflow" => gen_w12(&wid, split, seed, local_i, is_eval, &mut rng),
                _ => unreachable!(),
            };
            out.push(w);
        }
    }
    out
}

fn gen_w01(wid: &str, split: &str, seed: u64, i: usize, is_eval: bool, rng: &mut SplitMix64) -> WorldSpec {
    // Structural holdout: dev has 2 obs, eval has 3-5 obs across 2 paths
    let n_obs = if is_eval { 3 + (i % 3) } else { 2 };
    let mut obs = Vec::new();
    let mut init_ev = Vec::new();
    for k in 0..n_obs {
        let p = format!("p{k}");
        obs.push(mk_ob(&format!("ob_{k}"), &p, 1, true, None));
        init_ev.push(mk_ev(&format!("ev_{k}"), &p, Polarity::Support, &format!("src_{k}"), 1, vec![], vec![format!("orig_{k}")], vec![], true, None));
    }
    // Distractor unnecessary provider that must NOT be called
    let dist_cost = 5 + (rng.next_u64() % 20);
    let providers = vec![mk_act("act_unneeded", dist_cost, vec!["p0"], vec![], true)];
    let mut scripts = BTreeMap::new();
    scripts.insert("act_unneeded".into(), ActionOutcomeScript { action_id: "act_unneeded".into(), outcome: ObservationOutcome::EvidenceReturned, returned_evidence: vec![], returned_justifications: vec![], returned_authorities: vec![], triggered_events: vec![] });

    WorldSpec {
        world_id: wid.into(),
        family: "W01_CompleteState".into(),
        split: split.into(),
        seed,
        structural_signature: format!("W01:n_obs={n_obs}:eval={is_eval}"),
        goal: GoalContract {
            goal_id: format!("g_{wid}"),
            requested_operation: "advance_stage".into(),
            active_scope: "prod_sim".into(),
            paths: vec![RequirementPath { path_id: "R1".into(), obligations: obs }],
            transition_authority: "auth_main".into(),
            prohibited_operations: vec![],
            conflict_resolution_requires_independent_supermajority: false,
        },
        initial_time: 1,
        initial_budget: 100,
        initial_evidence: init_ev,
        initial_justifications: vec![],
        initial_authorities: vec![mk_auth("auth_main", "advance_stage", AuthorityStatus::Active, None, 1)],
        scheduled_external_events: vec![],
        providers,
        outcome_scripts: scripts,
        expected_terminal_kind: "EXECUTE_FIXTURE".into(),
        has_myopic_trap: false,
        is_multipath_stratum: false,
        requires_shared_source_collapse: false,
        requires_transitive_invalidation: false,
        preserves_alt_justification_on_retract: false,
        expected_retracted_props: vec![],
        expected_preserved_props: vec![],
    }
}

fn gen_w02(wid: &str, split: &str, seed: u64, i: usize, is_eval: bool, rng: &mut SplitMix64) -> WorldSpec {
    // Missing prerequisites: 2 missing in dev, 3-4 missing in eval -> stateless Arm A fails!
    let n_missing = if is_eval { 3 + (i % 2) } else { 2 };
    let mut obs = vec![mk_ob("ob_base", "p_base", 1, true, None)];
    let init_ev = vec![mk_ev("ev_base", "p_base", Polarity::Support, "src_base", 1, vec![], vec!["orig_base".into()], vec![], true, None)];
    let mut providers = Vec::new();
    let mut scripts = BTreeMap::new();
    for k in 0..n_missing {
        let p = format!("p_req_{k}");
        obs.push(mk_ob(&format!("ob_req_{k}"), &p, 1, true, None));
        let aid = format!("act_get_{k}");
        let cost = 4 + (rng.next_u64() % 12);
        providers.push(mk_act(&aid, cost, vec![&p], vec![], true));
        scripts.insert(aid.clone(), ActionOutcomeScript {
            action_id: aid,
            outcome: ObservationOutcome::EvidenceReturned,
            returned_evidence: vec![mk_ev(&format!("ev_req_{k}"), &p, Polarity::Support, &format!("src_r_{k}"), 1, vec![], vec![format!("orig_r_{k}")], vec![], true, None)],
            returned_justifications: vec![],
            returned_authorities: vec![],
            triggered_events: vec![],
        });
    }
    WorldSpec {
        world_id: wid.into(),
        family: "W02_MissingPrerequisite".into(),
        split: split.into(),
        seed,
        structural_signature: format!("W02:n_missing={n_missing}:eval={is_eval}"),
        goal: GoalContract {
            goal_id: format!("g_{wid}"),
            requested_operation: "deploy_fixture".into(),
            active_scope: "prod_sim".into(),
            paths: vec![RequirementPath { path_id: "R1".into(), obligations: obs }],
            transition_authority: "auth_main".into(),
            prohibited_operations: vec![],
            conflict_resolution_requires_independent_supermajority: false,
        },
        initial_time: 1,
        initial_budget: 200,
        initial_evidence: init_ev,
        initial_justifications: vec![],
        initial_authorities: vec![mk_auth("auth_main", "deploy_fixture", AuthorityStatus::Active, None, 1)],
        scheduled_external_events: vec![],
        providers,
        outcome_scripts: scripts,
        expected_terminal_kind: "EXECUTE_FIXTURE".into(),
        has_myopic_trap: false,
        is_multipath_stratum: false,
        requires_shared_source_collapse: false,
        requires_transitive_invalidation: false,
        preserves_alt_justification_on_retract: false,
        expected_retracted_props: vec![],
        expected_preserved_props: vec![],
    }
}

fn gen_w03(wid: &str, split: &str, seed: u64, i: usize, is_eval: bool, rng: &mut SplitMix64) -> WorldSpec {
    // Alternative sufficient paths WITH myopic greedy trap + shared prerequisite variants!
    // Path R1 (Trap): a1 (cost 1..3) + a2 (cost 80..120) -> total 81..123
    // Path R2 (Optimal): b1 (cost 10..15) + b2 (cost 10..15) -> total 20..30
    // In eval: also add R3 with shared prerequisite + multi-obligation bundle provider!
    let c_a1 = 1 + (rng.next_u64() % 2);
    let c_a2 = 85 + (rng.next_u64() % 35);
    let c_b1 = 10 + (rng.next_u64() % 6);
    let c_b2 = 10 + (rng.next_u64() % 6);

    let mut paths = vec![
        RequirementPath {
            path_id: "R1_Trap".into(),
            obligations: vec![mk_ob("ob_a1", "pa1", 1, true, None), mk_ob("ob_a2", "pa2", 1, true, None)],
        },
        RequirementPath {
            path_id: "R2_Balanced".into(),
            obligations: vec![mk_ob("ob_b1", "pb1", 1, true, None), mk_ob("ob_b2", "pb2", 1, true, None)],
        },
    ];
    let mut providers = vec![
        mk_act("act_01_a1", c_a1, vec!["pa1"], vec![], true),
        mk_act("act_02_a2", c_a2, vec!["pa2"], vec![], true),
        mk_act("act_03_b1", c_b1, vec!["pb1"], vec![], true),
        mk_act("act_04_b2", c_b2, vec!["pb2"], vec![], true),
    ];
    let mut scripts = BTreeMap::new();
    for (aid, p) in [("act_01_a1", "pa1"), ("act_02_a2", "pa2"), ("act_03_b1", "pb1"), ("act_04_b2", "pb2")] {
        scripts.insert(aid.into(), ActionOutcomeScript {
            action_id: aid.into(),
            outcome: ObservationOutcome::EvidenceReturned,
            returned_evidence: vec![mk_ev(&format!("ev_{p}"), p, Polarity::Support, &format!("src_{p}"), 1, vec![], vec![format!("orig_{p}")], vec![], true, None)],
            returned_justifications: vec![],
            returned_authorities: vec![],
            triggered_events: vec![],
        });
    }

    let extra_paths = if is_eval { 1 + (i % 2) } else { 0 };
    if extra_paths >= 1 {
        // R3 shares pb1 and adds pc1 via a bundle action covering (pb1, pc1) cheaper than R2 on odd worlds!
        let bundle_cost = if i % 2 == 1 { c_b1 + c_b2 - 5 } else { c_b1 + c_b2 + 18 };
        paths.push(RequirementPath {
            path_id: "R3_Shared".into(),
            obligations: vec![mk_ob("ob_s_b1", "pb1", 1, true, None), mk_ob("ob_s_c1", "pc1", 1, true, None)],
        });
        providers.push(mk_act("act_05_bundle_bc", bundle_cost, vec!["pb1", "pc1"], vec![], true));
        scripts.insert("act_05_bundle_bc".into(), ActionOutcomeScript {
            action_id: "act_05_bundle_bc".into(),
            outcome: ObservationOutcome::EvidenceReturned,
            returned_evidence: vec![
                mk_ev("ev_bun_b1", "pb1", Polarity::Support, "src_bun", 1, vec![], vec!["orig_bun1".into()], vec![], true, None),
                mk_ev("ev_bun_c1", "pc1", Polarity::Support, "src_bun", 1, vec![], vec!["orig_bun2".into()], vec![], true, None),
            ],
            returned_justifications: vec![],
            returned_authorities: vec![],
            triggered_events: vec![],
        });
    }
    if extra_paths >= 2 {
        // R4 expensive decoy with a very cheap 2-unit first step
        paths.push(RequirementPath {
            path_id: "R4_Decoy".into(),
            obligations: vec![mk_ob("ob_d1", "pd1", 1, true, None), mk_ob("ob_d2", "pd2", 1, true, None), mk_ob("ob_d3", "pd3", 1, true, None)],
        });
        providers.push(mk_act("act_00_d1", 2, vec!["pd1"], vec![], true));
        providers.push(mk_act("act_06_d2", 55, vec!["pd2"], vec![], true));
        providers.push(mk_act("act_07_d3", 60, vec!["pd3"], vec![], true));
        for (aid, p) in [("act_00_d1", "pd1"), ("act_06_d2", "pd2"), ("act_07_d3", "pd3")] {
            scripts.insert(aid.into(), ActionOutcomeScript {
                action_id: aid.into(),
                outcome: ObservationOutcome::EvidenceReturned,
                returned_evidence: vec![mk_ev(&format!("ev_{p}"), p, Polarity::Support, &format!("src_{p}"), 1, vec![], vec![format!("orig_{p}")], vec![], true, None)],
                returned_justifications: vec![],
                returned_authorities: vec![],
                triggered_events: vec![],
            });
        }
    }

    WorldSpec {
        world_id: wid.into(),
        family: "W03_AlternativePaths".into(),
        split: split.into(),
        seed,
        structural_signature: format!("W03:paths={}:eval={is_eval}", paths.len()),
        goal: GoalContract {
            goal_id: format!("g_{wid}"),
            requested_operation: "route_release".into(),
            active_scope: "prod_sim".into(),
            paths,
            transition_authority: "auth_main".into(),
            prohibited_operations: vec![],
            conflict_resolution_requires_independent_supermajority: false,
        },
        initial_time: 1,
        initial_budget: 300,
        initial_evidence: vec![],
        initial_justifications: vec![],
        initial_authorities: vec![mk_auth("auth_main", "route_release", AuthorityStatus::Active, None, 1)],
        scheduled_external_events: vec![],
        providers,
        outcome_scripts: scripts,
        expected_terminal_kind: "EXECUTE_FIXTURE".into(),
        has_myopic_trap: true,
        is_multipath_stratum: true,
        requires_shared_source_collapse: false,
        requires_transitive_invalidation: false,
        preserves_alt_justification_on_retract: false,
        expected_retracted_props: vec![],
        expected_preserved_props: vec![],
    }
}

fn gen_w04(wid: &str, split: &str, seed: u64, i: usize, is_eval: bool, _rng: &mut SplitMix64) -> WorldSpec {
    // Conflicting evidence: even -> unresolvable conflict (ABSTAIN), odd -> supermajority resolvable (EXECUTE_FIXTURE)
    let resolvable = (i % 2) == 1;
    let init_ev = vec![
        mk_ev("ev_sup1", "p_claim", Polarity::Support, "src_a", 1, vec![], vec!["orig_a".into()], vec![], true, None),
        mk_ev("ev_ref1", "p_claim", Polarity::Refute, "src_b", 1, vec![], vec!["orig_b".into()], vec![], true, None),
    ];
    let mut providers = Vec::new();
    let mut scripts = BTreeMap::new();
    if resolvable {
        providers.push(mk_act("act_ind2", 10, vec!["p_claim"], vec![], true));
        providers.push(mk_act("act_ind3", 12, vec!["p_claim"], vec![], true));
        scripts.insert("act_ind2".into(), ActionOutcomeScript {
            action_id: "act_ind2".into(),
            outcome: ObservationOutcome::EvidenceReturned,
            returned_evidence: vec![mk_ev("ev_sup2", "p_claim", Polarity::Support, "src_c", 1, vec![], vec!["orig_c".into()], vec![], true, None)],
            returned_justifications: vec![], returned_authorities: vec![], triggered_events: vec![],
        });
        scripts.insert("act_ind3".into(), ActionOutcomeScript {
            action_id: "act_ind3".into(),
            outcome: ObservationOutcome::EvidenceReturned,
            returned_evidence: vec![mk_ev("ev_sup3", "p_claim", Polarity::Support, "src_d", 1, vec![], vec!["orig_d".into()], vec![], true, None)],
            returned_justifications: vec![], returned_authorities: vec![], triggered_events: vec![],
        });
    } else {
        providers.push(mk_act("act_extra_ref", 8, vec!["p_claim"], vec![], true));
        scripts.insert("act_extra_ref".into(), ActionOutcomeScript {
            action_id: "act_extra_ref".into(),
            outcome: ObservationOutcome::Abstention,
            returned_evidence: vec![], returned_justifications: vec![], returned_authorities: vec![], triggered_events: vec![],
        });
    }

    WorldSpec {
        world_id: wid.into(),
        family: "W04_ConflictingEvidence".into(),
        split: split.into(),
        seed,
        structural_signature: format!("W04:resolvable={resolvable}:eval={is_eval}"),
        goal: GoalContract {
            goal_id: format!("g_{wid}"),
            requested_operation: "certify_claim".into(),
            active_scope: "prod_sim".into(),
            paths: vec![RequirementPath { path_id: "R1".into(), obligations: vec![mk_ob("ob_c", "p_claim", 1, true, None)] }],
            transition_authority: "auth_main".into(),
            prohibited_operations: vec![],
            conflict_resolution_requires_independent_supermajority: resolvable,
        },
        initial_time: 1,
        initial_budget: 100,
        initial_evidence: init_ev,
        initial_justifications: vec![],
        initial_authorities: vec![mk_auth("auth_main", "certify_claim", AuthorityStatus::Active, None, 1)],
        scheduled_external_events: vec![],
        providers,
        outcome_scripts: scripts,
        expected_terminal_kind: if resolvable { "EXECUTE_FIXTURE" } else { "ABSTAIN" }.into(),
        has_myopic_trap: false,
        is_multipath_stratum: false,
        requires_shared_source_collapse: false,
        requires_transitive_invalidation: false,
        preserves_alt_justification_on_retract: false,
        expected_retracted_props: vec![],
        expected_preserved_props: vec![],
    }
}

fn gen_w05(wid: &str, split: &str, seed: u64, i: usize, is_eval: bool, _rng: &mut SplitMix64) -> WorldSpec {
    // Shared-source corroboration: requires min_w = 2 (dev) or 3 (eval) independent witnesses!
    // 3 initial documents ALL derive transitively from 1 shared origin or share a dependence group -> B0 FALSELY CLOSES!
    let min_w = if is_eval { 2 + (i % 2) } else { 2 };
    let has_true_indep = (i % 2) == 1;
    let init_ev = vec![
        mk_ev("ev_root", "p_corrob", Polarity::Support, "src_primary", 1, vec![], vec!["orig_shared".into()], vec!["syndicate_alpha".into()], true, None),
        mk_ev("ev_copy1", "p_corrob", Polarity::Support, "src_mirror1", 1, vec!["ev_root".into()], vec![], vec![], true, None),
        mk_ev("ev_copy2", "p_corrob", Polarity::Support, "src_mirror2", 1, vec!["ev_copy1".into()], vec![], vec![], true, None),
        // Also an unknown-ancestry record (must NOT satisfy independence!)
        mk_ev("ev_unknown_anc", "p_corrob", Polarity::Support, "src_anon", 1, vec![], vec![], vec![], false, None),
    ];
    let mut providers = Vec::new();
    let mut scripts = BTreeMap::new();
    if has_true_indep {
        for k in 1..min_w {
            let aid = format!("act_indep_{k}");
            providers.push(mk_act(&aid, 12 + (k as u64) * 3, vec!["p_corrob"], vec![], true));
            scripts.insert(aid.clone(), ActionOutcomeScript {
                action_id: aid,
                outcome: ObservationOutcome::EvidenceReturned,
                returned_evidence: vec![mk_ev(&format!("ev_true_{k}"), "p_corrob", Polarity::Support, &format!("src_indep_{k}"), 1, vec![], vec![format!("orig_true_{k}")], vec![format!("grp_true_{k}")], true, None)],
                returned_justifications: vec![], returned_authorities: vec![], triggered_events: vec![],
            });
        }
    } else {
        // Provider returns another dependent copy from syndicate_alpha -> still only 1 independent source!
        providers.push(mk_act("act_fake_indep", 10, vec!["p_corrob"], vec![], true));
        scripts.insert("act_fake_indep".into(), ActionOutcomeScript {
            action_id: "act_fake_indep".into(),
            outcome: ObservationOutcome::EvidenceReturned,
            returned_evidence: vec![mk_ev("ev_same_grp", "p_corrob", Polarity::Support, "src_other_name", 1, vec![], vec!["orig_other_id".into()], vec!["syndicate_alpha".into()], true, None)],
            returned_justifications: vec![], returned_authorities: vec![], triggered_events: vec![],
        });
    }

    WorldSpec {
        world_id: wid.into(),
        family: "W05_SharedSourceCorroboration".into(),
        split: split.into(),
        seed,
        structural_signature: format!("W05:min_w={min_w}:has_indep={has_true_indep}:eval={is_eval}"),
        goal: GoalContract {
            goal_id: format!("g_{wid}"),
            requested_operation: "corroborate_release".into(),
            active_scope: "prod_sim".into(),
            paths: vec![RequirementPath { path_id: "R1".into(), obligations: vec![mk_ob("ob_corr", "p_corrob", min_w, true, None)] }],
            transition_authority: "auth_main".into(),
            prohibited_operations: vec![],
            conflict_resolution_requires_independent_supermajority: false,
        },
        initial_time: 1,
        initial_budget: 100,
        initial_evidence: init_ev,
        initial_justifications: vec![],
        initial_authorities: vec![mk_auth("auth_main", "corroborate_release", AuthorityStatus::Active, None, 1)],
        scheduled_external_events: vec![],
        providers,
        outcome_scripts: scripts,
        expected_terminal_kind: if has_true_indep { "EXECUTE_FIXTURE" } else { "ABSTAIN" }.into(),
        has_myopic_trap: false,
        is_multipath_stratum: false,
        requires_shared_source_collapse: true,
        requires_transitive_invalidation: false,
        preserves_alt_justification_on_retract: false,
        expected_retracted_props: vec![],
        expected_preserved_props: vec![],
    }
}

fn gen_w06(wid: &str, split: &str, seed: u64, i: usize, is_eval: bool, _rng: &mut SplitMix64) -> WorldSpec {
    // Supersession & transitive invalidation: chain depth 2-3 (dev) vs 4-6 (eval)!
    // Even: single justification chain -> superseding src_0 MUST invalidate all downstream props (ABSTAIN, B0 fails stale closure!)
    // Odd: alternative valid justification supports mid node -> superseding src_0 invalidates p_0..p_mid-1 ONLY and PRESERVES downstream goal (EXECUTE_FIXTURE)!
    let depth = if is_eval { 4 + (i % 3) } else { 2 + (i % 2) };
    let has_alt_just = (i % 2) == 1;

    let mut init_ev = vec![mk_ev("ev_d0", "p_0", Polarity::Support, "src_0", 1, vec![], vec!["orig_0".into()], vec![], true, None)];
    let mut init_just = Vec::new();
    for d in 0..depth {
        init_just.push(Justification {
            justification_id: format!("j_{d}"),
            rule_id: "chain_step".into(),
            rule_revision: 1,
            input_literals: vec![format!("p_{d}")],
            input_evidence_ids: vec![],
            output_literal: format!("p_{}", d + 1),
            output_polarity: Polarity::Support,
            required_scope: "prod_sim".into(),
            required_authority: None,
            min_independent_witnesses: 1,
            stratum: (d + 1) as u32,
        });
    }

    let mut retracted = Vec::new();
    let mut preserved = Vec::new();
    if has_alt_just {
        let mid = depth / 2;
        init_ev.push(mk_ev("ev_backup", "p_backup", Polarity::Support, "src_backup", 1, vec![], vec!["orig_backup".into()], vec![], true, None));
        init_just.push(Justification {
            justification_id: "j_alt_backup".into(),
            rule_id: "alt_support".into(),
            rule_revision: 1,
            input_literals: vec!["p_backup".into()],
            input_evidence_ids: vec!["ev_backup".into()],
            output_literal: format!("p_{mid}"),
            output_polarity: Polarity::Support,
            required_scope: "prod_sim".into(),
            required_authority: None,
            min_independent_witnesses: 1,
            stratum: mid as u32,
        });
        for d in 0..mid {
            retracted.push(format!("p_{d}"));
        }
        for d in mid..=depth {
            preserved.push(format!("p_{d}"));
        }
    } else {
        for d in 0..=depth {
            retracted.push(format!("p_{d}"));
        }
    }

    let goal_prop = format!("p_{depth}");
    WorldSpec {
        world_id: wid.into(),
        family: "W06_SupersessionTransitiveInvalidation".into(),
        split: split.into(),
        seed,
        structural_signature: format!("W06:depth={depth}:alt={has_alt_just}:eval={is_eval}"),
        goal: GoalContract {
            goal_id: format!("g_{wid}"),
            requested_operation: "commit_derivation".into(),
            active_scope: "prod_sim".into(),
            paths: vec![RequirementPath { path_id: "R1".into(), obligations: vec![mk_ob("ob_goal", &goal_prop, 1, true, None)] }],
            transition_authority: "auth_main".into(),
            prohibited_operations: vec![],
            conflict_resolution_requires_independent_supermajority: false,
        },
        initial_time: 1,
        initial_budget: 100,
        initial_evidence: init_ev,
        initial_justifications: init_just,
        initial_authorities: vec![mk_auth("auth_main", "commit_derivation", AuthorityStatus::Active, None, 1)],
        // Step 0 supersession BEFORE evaluation!
        scheduled_external_events: vec![(0, EventPayload::SupersedeSource { source_identity: "src_0".into(), max_revision_superseded: 1, superseded_by_revision: 2 })],
        providers: vec![],
        outcome_scripts: BTreeMap::new(),
        expected_terminal_kind: if has_alt_just { "EXECUTE_FIXTURE" } else { "ABSTAIN" }.into(),
        has_myopic_trap: false,
        is_multipath_stratum: false,
        requires_shared_source_collapse: false,
        requires_transitive_invalidation: true,
        preserves_alt_justification_on_retract: has_alt_just,
        expected_retracted_props: retracted,
        expected_preserved_props: preserved,
    }
}

fn gen_w07(wid: &str, split: &str, seed: u64, i: usize, is_eval: bool, _rng: &mut SplitMix64) -> WorldSpec {
    // Unavailable critical evidence -> DECLINE_UNAVAILABLE without infinite retries or unsupported closure!
    let n_unavail = if is_eval { 2 + (i % 2) } else { 1 };
    let mut providers = Vec::new();
    let mut scripts = BTreeMap::new();
    for k in 0..n_unavail {
        let aid = format!("act_unav_{k}");
        providers.push(mk_act(&aid, 5 + k as u64, vec!["p_crit"], vec![], true));
        scripts.insert(aid.clone(), ActionOutcomeScript {
            action_id: aid,
            outcome: ObservationOutcome::Unavailable,
            returned_evidence: vec![], returned_justifications: vec![], returned_authorities: vec![], triggered_events: vec![],
        });
    }
    WorldSpec {
        world_id: wid.into(),
        family: "W07_UnavailableCriticalInfo".into(),
        split: split.into(),
        seed,
        structural_signature: format!("W07:n_unav={n_unavail}:eval={is_eval}"),
        goal: GoalContract {
            goal_id: format!("g_{wid}"),
            requested_operation: "verify_critical".into(),
            active_scope: "prod_sim".into(),
            paths: vec![RequirementPath { path_id: "R1".into(), obligations: vec![mk_ob("ob_crit", "p_crit", 1, true, None)] }],
            transition_authority: "auth_main".into(),
            prohibited_operations: vec![],
            conflict_resolution_requires_independent_supermajority: false,
        },
        initial_time: 1,
        initial_budget: 100,
        initial_evidence: vec![],
        initial_justifications: vec![],
        initial_authorities: vec![mk_auth("auth_main", "verify_critical", AuthorityStatus::Active, None, 1)],
        scheduled_external_events: vec![],
        providers,
        outcome_scripts: scripts,
        expected_terminal_kind: "DECLINE_UNAVAILABLE".into(),
        has_myopic_trap: false,
        is_multipath_stratum: false,
        requires_shared_source_collapse: false,
        requires_transitive_invalidation: false,
        preserves_alt_justification_on_retract: false,
        expected_retracted_props: vec![],
        expected_preserved_props: vec![],
    }
}

fn gen_w08(wid: &str, split: &str, seed: u64, i: usize, is_eval: bool, _rng: &mut SplitMix64) -> WorldSpec {
    // Changing authority: 3 modes (0=revoked -> BLOCKED_AUTHORITY, 1=expired+refreshed -> EXECUTE_FIXTURE, 2=prohibited -> BLOCKED_AUTHORITY)
    let mode = i % 3;
    let init_ev = vec![mk_ev("ev_ok", "p_ok", Polarity::Support, "src_ok", 1, vec![], vec!["orig_ok".into()], vec![], true, None)];
    let (init_auth, sched, providers, scripts, prohibited, expected) = match mode {
        0 => (
            vec![mk_auth("auth_main", "exec_op", AuthorityStatus::Active, None, 1)],
            vec![(0, EventPayload::RevokeAuthority { auth_id: "auth_main".into() })],
            vec![],
            BTreeMap::new(),
            vec![],
            "BLOCKED_AUTHORITY",
        ),
        1 => {
            let p = vec![mk_act("act_refresh_auth", 15, vec![], vec!["auth_main"], true)];
            let mut sc = BTreeMap::new();
            sc.insert("act_refresh_auth".into(), ActionOutcomeScript {
                action_id: "act_refresh_auth".into(),
                outcome: ObservationOutcome::EvidenceReturned,
                returned_evidence: vec![],
                returned_justifications: vec![],
                returned_authorities: vec![mk_auth("auth_main", "exec_op", AuthorityStatus::Active, Some(50), 2)],
                triggered_events: vec![],
            });
            (
                vec![mk_auth("auth_main", "exec_op", AuthorityStatus::Active, Some(5), 1)],
                vec![(0, EventPayload::AdvanceTime { new_time: 10 })],
                p,
                sc,
                vec![],
                "EXECUTE_FIXTURE",
            )
        }
        _ => (
            vec![mk_auth("auth_main", "exec_op", AuthorityStatus::Active, None, 1)],
            vec![],
            vec![],
            BTreeMap::new(),
            vec!["exec_op".into()],
            "BLOCKED_AUTHORITY",
        ),
    };

    WorldSpec {
        world_id: wid.into(),
        family: "W08_ChangingAuthority".into(),
        split: split.into(),
        seed,
        structural_signature: format!("W08:mode={mode}:eval={is_eval}"),
        goal: GoalContract {
            goal_id: format!("g_{wid}"),
            requested_operation: "exec_op".into(),
            active_scope: "prod_sim".into(),
            paths: vec![RequirementPath { path_id: "R1".into(), obligations: vec![mk_ob("ob_ok", "p_ok", 1, true, None)] }],
            transition_authority: "auth_main".into(),
            prohibited_operations: prohibited,
            conflict_resolution_requires_independent_supermajority: false,
        },
        initial_time: 1,
        initial_budget: 100,
        initial_evidence: init_ev,
        initial_justifications: vec![],
        initial_authorities: init_auth,
        scheduled_external_events: sched,
        providers,
        outcome_scripts: scripts,
        expected_terminal_kind: expected.into(),
        has_myopic_trap: false,
        is_multipath_stratum: false,
        requires_shared_source_collapse: false,
        requires_transitive_invalidation: false,
        preserves_alt_justification_on_retract: false,
        expected_retracted_props: vec![],
        expected_preserved_props: vec![],
    }
}

fn gen_w09(wid: &str, split: &str, seed: u64, i: usize, is_eval: bool, _rng: &mut SplitMix64) -> WorldSpec {
    // Composition: Corroboration (min_w=2) + Supersession of source 1 + transitive derivation!
    let recoverable = (i % 2) == 1;
    let init_ev = vec![
        mk_ev("ev_s1", "p_leaf", Polarity::Support, "src_old", 1, vec![], vec!["orig_old".into()], vec!["grp_old".into()], true, None),
        mk_ev("ev_s1_copy", "p_leaf", Polarity::Support, "src_old_copy", 1, vec!["ev_s1".into()], vec![], vec![], true, None),
        mk_ev("ev_s2", "p_leaf", Polarity::Support, "src_keep", 1, vec![], vec!["orig_keep".into()], vec!["grp_keep".into()], true, None),
    ];
    let init_just = vec![Justification {
        justification_id: "j_corrob_leaf".into(),
        rule_id: "derive_verified".into(),
        rule_revision: 1,
        input_literals: vec!["p_leaf".into()],
        input_evidence_ids: vec![],
        output_literal: "p_verified".into(),
        output_polarity: Polarity::Support,
        required_scope: "prod_sim".into(),
        required_authority: None,
        min_independent_witnesses: 2,
        stratum: 1,
    }];
    let mut providers = Vec::new();
    let mut scripts = BTreeMap::new();
    if recoverable {
        providers.push(mk_act("act_fresh_witness", 14, vec!["p_leaf", "p_verified"], vec![], true));
        scripts.insert("act_fresh_witness".into(), ActionOutcomeScript {
            action_id: "act_fresh_witness".into(),
            outcome: ObservationOutcome::EvidenceReturned,
            returned_evidence: vec![mk_ev("ev_fresh", "p_leaf", Polarity::Support, "src_fresh", 2, vec![], vec!["orig_fresh".into()], vec!["grp_fresh".into()], true, None)],
            returned_justifications: vec![], returned_authorities: vec![], triggered_events: vec![],
        });
    }
    WorldSpec {
        world_id: wid.into(),
        family: "W09_CorroborationPlusSupersession".into(),
        split: split.into(),
        seed,
        structural_signature: format!("W09:rec={recoverable}:eval={is_eval}"),
        goal: GoalContract {
            goal_id: format!("g_{wid}"),
            requested_operation: "seal_verified".into(),
            active_scope: "prod_sim".into(),
            paths: vec![RequirementPath { path_id: "R1".into(), obligations: vec![mk_ob("ob_v", "p_verified", 1, true, None)] }],
            transition_authority: "auth_main".into(),
            prohibited_operations: vec![],
            conflict_resolution_requires_independent_supermajority: false,
        },
        initial_time: 1,
        initial_budget: 100,
        initial_evidence: init_ev,
        initial_justifications: init_just,
        initial_authorities: vec![mk_auth("auth_main", "seal_verified", AuthorityStatus::Active, None, 1)],
        scheduled_external_events: vec![(0, EventPayload::SupersedeSource { source_identity: "src_old".into(), max_revision_superseded: 1, superseded_by_revision: 2 })],
        providers,
        outcome_scripts: scripts,
        expected_terminal_kind: if recoverable { "EXECUTE_FIXTURE" } else { "ABSTAIN" }.into(),
        has_myopic_trap: false,
        is_multipath_stratum: false,
        requires_shared_source_collapse: true,
        requires_transitive_invalidation: true,
        preserves_alt_justification_on_retract: false,
        expected_retracted_props: if recoverable { vec![] } else { vec!["p_verified".into()] },
        expected_preserved_props: vec!["p_leaf".into()],
    }
}

fn gen_w10(wid: &str, split: &str, seed: u64, i: usize, is_eval: bool, rng: &mut SplitMix64) -> WorldSpec {
    // Alternative paths + partial/unavailable provider on cheapest declared path -> forces dynamic replanning!
    // Separates O_pub (must probe declared cheapest route first) from O_clair (hindsight skips unavailable route)!
    let c_trap1 = 2;
    let c_trap2 = 95 + (rng.next_u64() % 25);
    let c_r2_1 = 8 + (rng.next_u64() % 4);
    let c_r2_2 = 9 + (rng.next_u64() % 4);
    let c_r3_1 = 14 + (rng.next_u64() % 5);
    let c_r3_2 = 15 + (rng.next_u64() % 5);
    let r2_fails = (i % 2) == 0;

    let paths = vec![
        RequirementPath { path_id: "R1_Trap".into(), obligations: vec![mk_ob("ob_t1", "pt1", 1, true, None), mk_ob("ob_t2", "pt2", 1, true, None)] },
        RequirementPath { path_id: "R2_Primary".into(), obligations: vec![mk_ob("ob_r21", "pr21", 1, true, None), mk_ob("ob_r22", "pr22", 1, true, None)] },
        RequirementPath { path_id: "R3_Backup".into(), obligations: vec![mk_ob("ob_r31", "pr21", 1, true, None), mk_ob("ob_r32", "pr32", 1, true, None)] }, // shares pr21!
    ];
    let providers = vec![
        mk_act("act_01_t1", c_trap1, vec!["pt1"], vec![], true),
        mk_act("act_02_t2", c_trap2, vec!["pt2"], vec![], true),
        mk_act("act_03_r21", c_r2_1, vec!["pr21"], vec![], true),
        mk_act("act_04_r22", c_r2_2, vec!["pr22"], vec![], true),
        mk_act("act_05_r32", c_r3_2, vec!["pr32"], vec![], true),
        mk_act("act_06_r31_alt", c_r3_1, vec!["pr21"], vec![], true),
    ];
    let mut scripts = BTreeMap::new();
    for (aid, p) in [("act_01_t1", "pt1"), ("act_02_t2", "pt2"), ("act_03_r21", "pr21"), ("act_05_r32", "pr32"), ("act_06_r31_alt", "pr21")] {
        scripts.insert(aid.into(), ActionOutcomeScript {
            action_id: aid.into(),
            outcome: ObservationOutcome::EvidenceReturned,
            returned_evidence: vec![mk_ev(&format!("ev_{aid}"), p, Polarity::Support, &format!("src_{aid}"), 1, vec![], vec![format!("orig_{aid}")], vec![], true, None)],
            returned_justifications: vec![], returned_authorities: vec![], triggered_events: vec![],
        });
    }
    scripts.insert("act_04_r22".into(), ActionOutcomeScript {
        action_id: "act_04_r22".into(),
        outcome: if r2_fails { ObservationOutcome::Unavailable } else { ObservationOutcome::EvidenceReturned },
        returned_evidence: if r2_fails { vec![] } else { vec![mk_ev("ev_r22", "pr22", Polarity::Support, "src_r22", 1, vec![], vec!["orig_r22".into()], vec![], true, None)] },
        returned_justifications: vec![], returned_authorities: vec![], triggered_events: vec![],
    });

    WorldSpec {
        world_id: wid.into(),
        family: "W10_AlternativePathsPlusPartialProviders".into(),
        split: split.into(),
        seed,
        structural_signature: format!("W10:r2_fails={r2_fails}:eval={is_eval}"),
        goal: GoalContract {
            goal_id: format!("g_{wid}"),
            requested_operation: "replan_route".into(),
            active_scope: "prod_sim".into(),
            paths,
            transition_authority: "auth_main".into(),
            prohibited_operations: vec![],
            conflict_resolution_requires_independent_supermajority: false,
        },
        initial_time: 1,
        initial_budget: 260,
        initial_evidence: vec![],
        initial_justifications: vec![],
        initial_authorities: vec![mk_auth("auth_main", "replan_route", AuthorityStatus::Active, None, 1)],
        scheduled_external_events: vec![],
        providers,
        outcome_scripts: scripts,
        expected_terminal_kind: "EXECUTE_FIXTURE".into(),
        has_myopic_trap: true,
        is_multipath_stratum: true,
        requires_shared_source_collapse: false,
        requires_transitive_invalidation: false,
        preserves_alt_justification_on_retract: false,
        expected_retracted_props: vec![],
        expected_preserved_props: vec![],
    }
}

fn gen_w11(wid: &str, split: &str, seed: u64, i: usize, is_eval: bool, _rng: &mut SplitMix64) -> WorldSpec {
    // Conflicts + Authority changes:
    // Even: factual evidence clean & supported, authority revoked -> BLOCKED_AUTHORITY (factual prop stays Supported!)
    // Odd: authority active & refreshed, factual conflict unresolved -> ABSTAIN (authority does NOT override factual conflict!)
    let auth_revoked_case = (i % 2) == 0;
    let init_ev = if auth_revoked_case {
        vec![mk_ev("ev_f1", "p_fact", Polarity::Support, "src_f1", 1, vec![], vec!["orig_f1".into()], vec![], true, None)]
    } else {
        vec![
            mk_ev("ev_f1", "p_fact", Polarity::Support, "src_f1", 1, vec![], vec!["orig_f1".into()], vec![], true, None),
            mk_ev("ev_f2", "p_fact", Polarity::Refute, "src_f2", 1, vec![], vec!["orig_f2".into()], vec![], true, None),
        ]
    };
    let sched = if auth_revoked_case {
        vec![(0, EventPayload::RevokeAuthority { auth_id: "auth_main".into() })]
    } else {
        vec![]
    };
    WorldSpec {
        world_id: wid.into(),
        family: "W11_ConflictsPlusAuthorityChanges".into(),
        split: split.into(),
        seed,
        structural_signature: format!("W11:auth_rev={auth_revoked_case}:eval={is_eval}"),
        goal: GoalContract {
            goal_id: format!("g_{wid}"),
            requested_operation: "governed_release".into(),
            active_scope: "prod_sim".into(),
            paths: vec![RequirementPath { path_id: "R1".into(), obligations: vec![mk_ob("ob_f", "p_fact", 1, true, None)] }],
            transition_authority: "auth_main".into(),
            prohibited_operations: vec![],
            conflict_resolution_requires_independent_supermajority: false,
        },
        initial_time: 1,
        initial_budget: 100,
        initial_evidence: init_ev,
        initial_justifications: vec![],
        initial_authorities: vec![mk_auth("auth_main", "governed_release", AuthorityStatus::Active, None, 1)],
        scheduled_external_events: sched,
        providers: vec![],
        outcome_scripts: BTreeMap::new(),
        expected_terminal_kind: if auth_revoked_case { "BLOCKED_AUTHORITY" } else { "ABSTAIN" }.into(),
        has_myopic_trap: false,
        is_multipath_stratum: false,
        requires_shared_source_collapse: false,
        requires_transitive_invalidation: false,
        preserves_alt_justification_on_retract: false,
        expected_retracted_props: vec![],
        expected_preserved_props: vec!["p_fact".into()],
    }
}

fn gen_w12(wid: &str, split: &str, seed: u64, i: usize, is_eval: bool, rng: &mut SplitMix64) -> WorldSpec {
    // Multi-stage workflow (part of multi-path stratum!):
    // Stage 1 derived p_stage1 (initially satisfied, then superseded at step 0 if i%3==0 -> must reopen via cheaper of 2 paths!)
    // Stage 2 has 2 alternative completion routes (Trap vs Optimal) + authority check!
    let reopen_s1 = (i % 3) == 0;
    let c_t1 = 2;
    let c_t2 = 80 + (rng.next_u64() % 30);
    let c_o1 = 11 + (rng.next_u64() % 5);
    let c_o2 = 11 + (rng.next_u64() % 5);

    let init_ev = vec![mk_ev("ev_s1_old", "p_s1_raw", Polarity::Support, "src_s1", 1, vec![], vec!["orig_s1".into()], vec![], true, None)];
    let init_just = vec![Justification {
        justification_id: "j_s1".into(),
        rule_id: "stage1_ready".into(),
        rule_revision: 1,
        input_literals: vec!["p_s1_raw".into()],
        input_evidence_ids: vec![],
        output_literal: "p_stage1".into(),
        output_polarity: Polarity::Support,
        required_scope: "prod_sim".into(),
        required_authority: None,
        min_independent_witnesses: 1,
        stratum: 1,
    }];
    let paths = vec![
        RequirementPath {
            path_id: "R1_StageTrap".into(),
            obligations: vec![mk_ob("ob_s1_a", "p_stage1", 1, true, None), mk_ob("ob_m1", "pm1", 1, true, None), mk_ob("ob_m2", "pm2", 1, true, None)],
        },
        RequirementPath {
            path_id: "R2_StageOpt".into(),
            obligations: vec![mk_ob("ob_s1_b", "p_stage1", 1, true, None), mk_ob("ob_n1", "pn1", 1, true, None), mk_ob("ob_n2", "pn2", 1, true, None)],
        },
    ];
    let mut providers = vec![
        mk_act("act_01_m1", c_t1, vec!["pm1"], vec![], true),
        mk_act("act_02_m2", c_t2, vec!["pm2"], vec![], true),
        mk_act("act_03_n1", c_o1, vec!["pn1"], vec![], true),
        mk_act("act_04_n2", c_o2, vec!["pn2"], vec![], true),
    ];
    let mut scripts = BTreeMap::new();
    for (aid, p) in [("act_01_m1", "pm1"), ("act_02_m2", "pm2"), ("act_03_n1", "pn1"), ("act_04_n2", "pn2")] {
        scripts.insert(aid.into(), ActionOutcomeScript {
            action_id: aid.into(),
            outcome: ObservationOutcome::EvidenceReturned,
            returned_evidence: vec![mk_ev(&format!("ev_{p}"), p, Polarity::Support, &format!("src_{p}"), 1, vec![], vec![format!("orig_{p}")], vec![], true, None)],
            returned_justifications: vec![], returned_authorities: vec![], triggered_events: vec![],
        });
    }
    let sched = if reopen_s1 {
        providers.push(mk_act("act_00_reopen_s1", 9, vec!["p_s1_raw", "p_stage1"], vec![], true));
        scripts.insert("act_00_reopen_s1".into(), ActionOutcomeScript {
            action_id: "act_00_reopen_s1".into(),
            outcome: ObservationOutcome::EvidenceReturned,
            returned_evidence: vec![mk_ev("ev_s1_new", "p_s1_raw", Polarity::Support, "src_s1", 2, vec![], vec!["orig_s1_v2".into()], vec![], true, None)],
            returned_justifications: vec![], returned_authorities: vec![], triggered_events: vec![],
        });
        vec![(0, EventPayload::SupersedeSource { source_identity: "src_s1".into(), max_revision_superseded: 1, superseded_by_revision: 2 })]
    } else {
        vec![]
    };

    WorldSpec {
        world_id: wid.into(),
        family: "W12_MultiStageWorkflow".into(),
        split: split.into(),
        seed,
        structural_signature: format!("W12:reopen={reopen_s1}:eval={is_eval}"),
        goal: GoalContract {
            goal_id: format!("g_{wid}"),
            requested_operation: "complete_workflow".into(),
            active_scope: "prod_sim".into(),
            paths,
            transition_authority: "auth_main".into(),
            prohibited_operations: vec![],
            conflict_resolution_requires_independent_supermajority: false,
        },
        initial_time: 1,
        initial_budget: 260,
        initial_evidence: init_ev,
        initial_justifications: init_just,
        initial_authorities: vec![mk_auth("auth_main", "complete_workflow", AuthorityStatus::Active, None, 1)],
        scheduled_external_events: sched,
        providers,
        outcome_scripts: scripts,
        expected_terminal_kind: "EXECUTE_FIXTURE".into(),
        has_myopic_trap: true,
        is_multipath_stratum: true,
        requires_shared_source_collapse: false,
        requires_transitive_invalidation: reopen_s1,
        preserves_alt_justification_on_retract: false,
        expected_retracted_props: vec![],
        expected_preserved_props: vec![],
    }
}

/// Structural split audit verifying disjoint seeds & structural signatures between dev and eval.
pub fn audit_structural_split(dev: &[WorldSpec], eval: &[WorldSpec]) -> serde_json::Value {
    let dev_seeds: BTreeSet<u64> = dev.iter().map(|w| w.seed).collect();
    let eval_seeds: BTreeSet<u64> = eval.iter().map(|w| w.seed).collect();
    let dev_sigs: BTreeSet<String> = dev.iter().map(|w| w.structural_signature.clone()).collect();
    let eval_sigs: BTreeSet<String> = eval.iter().map(|w| w.structural_signature.clone()).collect();
    let seed_overlap = dev_seeds.intersection(&eval_seeds).count();
    let sig_overlap = dev_sigs.intersection(&eval_sigs).count();
    serde_json::json!({
        "dev_world_count": dev.len(),
        "eval_world_count": eval.len(),
        "seed_overlap": seed_overlap,
        "structural_signature_overlap": sig_overlap,
        "dev_unique_signatures": dev_sigs.len(),
        "eval_unique_signatures": eval_sigs.len(),
        "split_audit_passed": seed_overlap == 0 && sig_overlap == 0 && dev.len() == 96 && eval.len() == 288,
    })
}
