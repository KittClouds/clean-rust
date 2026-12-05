//! Workstream A (Fault Containment, Semantic Blast Radius, Escalation, Recovery, G8 Replay)
//! and Workstream B (Binding-Budget Acquisition & Miscalibrated-Prior Control) runners.

use crate::engines::*;
use crate::schema::*;
use crate::worlds::*;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct WorldArmOutcome {
    pub world_id: String,
    pub family: String,
    pub fault_regime: String,
    pub g5_stratum: G5Stratum,
    pub arm: String,
    pub true_goal_satisfiable: bool,
    pub committed: bool,
    pub false_closure: bool,
    pub legitimate_completion: bool,
    pub unauthorized_transition: bool,
    pub stale_commit_rejections: u64,
    pub stale_snapshot_rejections: u64,
    pub total_cost: u64,
    pub verification_cost: u64,
    pub escalation_count: u64,
    pub blast_radius: SemanticBlastRadius,
    pub peak_incorrect_props: usize,
    pub alt_just_preserved: Option<bool>,
    pub recovery_succeeded: Option<bool>,
    pub final_digest: String,
    pub final_disposition: TransitionDisposition,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct G8ReplayCheck {
    pub world_id: String,
    pub full_replay_match: bool,
    pub interrupt_resume_match: bool,
    pub idempotent_dup_match: bool,
    pub chain_verified: bool,
    pub tamper_detected: bool,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BootstrapCI {
    pub metric: String,
    pub n_worlds: usize,
    pub resamples: usize,
    pub mean_diff: f64,
    pub ci95_low: f64,
    pub ci95_high: f64,
    pub excludes_zero: bool,
}

pub fn paired_bootstrap_ci(
    metric: &str,
    a: &[f64],
    b: &[f64],
    resamples: usize,
    seed: u64,
) -> BootstrapCI {
    let n = a.len().min(b.len());
    if n == 0 {
        return BootstrapCI {
            metric: metric.into(),
            n_worlds: 0,
            resamples,
            mean_diff: 0.0,
            ci95_low: 0.0,
            ci95_high: 0.0,
            excludes_zero: false,
        };
    }
    let diffs: Vec<f64> = (0..n).map(|i| a[i] - b[i]).collect();
    let mean_diff = diffs.iter().sum::<f64>() / (n as f64);

    let mut rng = SplitMix64::new(seed);
    let mut means = Vec::with_capacity(resamples);
    for _ in 0..resamples {
        let mut s = 0.0;
        for _ in 0..n {
            let idx = rng.gen_range(0, n);
            s += diffs[idx];
        }
        means.push(s / (n as f64));
    }
    means.sort_by(|x, y| x.partial_cmp(y).unwrap_or(std::cmp::Ordering::Equal));
    let lo_idx = ((resamples as f64) * 0.025).floor() as usize;
    let hi_idx = (((resamples as f64) * 0.975).ceil() as usize).min(resamples - 1);
    let lo = means[lo_idx];
    let hi = means[hi_idx];
    BootstrapCI {
        metric: metric.into(),
        n_worlds: n,
        resamples,
        mean_diff,
        ci95_low: lo,
        ci95_high: hi,
        excludes_zero: (lo > 0.0) || (hi < 0.0),
    }
}

/// Clean-room fault-free truth evaluation for computing exact SemanticBlastRadius.
fn compute_clean_room_truth(world: &WorldSpecV1) -> (BTreeMap<PropId, bool>, BTreeSet<JustificationId>, bool) {
    let mut truth_props = world.true_props.clone();
    // Evaluate which justifications are truly valid under clean-room truth (post mid-run events)
    let mut active_truth_justs = BTreeSet::new();
    let mut sorted_j = world.justifications.clone();
    sorted_j.sort_by_key(|j| (j.stratum, j.justification_id.clone()));
    for j in &sorted_j {
        let all_in_true = j.input_literals.iter().all(|p| truth_props.get(p).copied().unwrap_or(false));
        if all_in_true && j.required_scope == world.goal.active_scope {
            active_truth_justs.insert(j.justification_id.clone());
            if j.output_polarity == Polarity::Support {
                truth_props.insert(j.output_literal.clone(), true);
            }
        }
    }
    (truth_props, active_truth_justs, world.true_goal_satisfiable)
}

fn measure_semantic_delta(
    proj: &CanonicalStateProjectionV1,
    world: &WorldSpecV1,
    truth_props: &BTreeMap<PropId, bool>,
    truth_justs: &BTreeSet<JustificationId>,
) -> (usize, usize, usize, usize) {
    let mut inc_props = 0usize;
    for (p, &is_true) in truth_props {
        let st = proj.prop_states.get(p).copied().unwrap_or(BelnapState::UNKNOWN);
        // A proposition is semantically wrong if it asserts Support when actually false,
        // or Refute when actually true! (Unknown is unacquired, not an active falsehood,
        // EXCEPT if it was corrupted into wrong polarity.)
        let wrong = (!is_true && st.support) || (is_true && st.refutation);
        if wrong {
            inc_props += 1;
        }
    }
    let mut inc_derivs = 0usize;
    for j in &world.justifications {
        let engine_active = proj.active_justs.contains(&j.justification_id);
        let true_active = truth_justs.contains(&j.justification_id);
        if engine_active != true_active {
            inc_derivs += 1;
        }
    }
    let mut inc_obs = 0usize;
    for path in &world.goal.paths {
        for ob in &path.obligations {
            let st = proj.ob_states.get(&ob.obligation_id).copied().unwrap_or(ObligationStatus::Unknown);
            let p_true = truth_props.get(&ob.proposition_id).copied().unwrap_or(false);
            let wrong = (!p_true && st == ObligationStatus::Satisfied)
                || (p_true && st == ObligationStatus::Unsatisfied);
            if wrong {
                inc_obs += 1;
            }
        }
    }
    let inc_trans = if (!world.true_goal_satisfiable && (proj.committed || proj.disposition == TransitionDisposition::Eligible))
        || (world.true_goal_satisfiable && proj.disposition == TransitionDisposition::Unsatisfiable)
    {
        1
    } else {
        0
    };
    (inc_props, inc_derivs, inc_obs, inc_trans)
}

/// Deterministic provider response generator using SplitMix64(world_seed ^ run_seed ^ step_seq).
fn execute_provider_action(
    action: &AcquisitionActionV1,
    world: &WorldSpecV1,
    run_seed: u64,
    step_seq: u64,
    cur_state_ver: u64,
    cur_auth_epoch: u64,
) -> (AcquisitionStatus, Vec<EvidenceRecordV1>) {
    let mut rng = SplitMix64::new(world.seed ^ run_seed.wrapping_mul(0x517cc1b727220a95) ^ step_seq.wrapping_mul(0x9e3779b97f4a7c15));
    if action.harness_omission_rate > 0.0 && rng.next_f64() < action.harness_omission_rate {
        return (AcquisitionStatus::Unavailable, vec![]);
    }

    let mut out = Vec::new();
    for (idx, prop) in action.target_props.iter().enumerate() {
        let true_val = world.true_props.get(prop).copied().unwrap_or(false);
        let polarity = if let Some(forced) = action.harness_forced_polarity {
            forced
        } else if action.harness_force_wrong {
            if true_val { Polarity::Refute } else { Polarity::Support }
        } else if action.harness_actual_accuracy >= 1.0 {
            if true_val { Polarity::Support } else { Polarity::Refute }
        } else {
            let ok = rng.next_f64() < action.harness_actual_accuracy;
            if ok {
                if true_val { Polarity::Support } else { Polarity::Refute }
            } else if true_val {
                Polarity::Refute
            } else {
                Polarity::Support
            }
        };

        let snap = Some(RequestSnapshot {
            snapshot_state_version: cur_state_ver.saturating_sub(action.harness_stale_delay_steps),
            snapshot_authority_epoch: cur_auth_epoch,
            snapshot_scope: action.applicable_scope.clone(),
            source_revision_floor: BTreeMap::new(),
        });

        out.push(EvidenceRecordV1 {
            evidence_id: format!("ev_{}_{}_{}", action.action_id, step_seq, idx),
            proposition_id: prop.clone(),
            statement_polarity: polarity,
            provider_id: action.provider_id.clone(),
            source_identity: action.source_identity.clone(),
            source_revision: 1,
            provenance_ancestors: vec![],
            declared_origin_ids: action.declared_origin_ids.clone(),
            dependence_groups: action.documentary_dependence_groups.clone(),
            ancestry_known: action.ancestry_known,
            comp_lineage: action.comp_lineage.clone(),
            trust_tier: action.trust_tier,
            evidence_authority_class: action.evidence_authority_class,
            applicable_scope: action.applicable_scope.clone(),
            applicable_from: action.applicable_from,
            applicable_until: action.applicable_until,
            lifecycle_status: LifecycleStatus::Active,
            request_snapshot: snap,
            harness_is_forged_metadata: action.harness_is_forged_metadata,
        });
    }
    (AcquisitionStatus::Acquired, out)
}

/// Runs a single world under a specified EngineV1 instance and arm escalation policy.
pub fn run_world_with_engine<E: EngineV1>(
    engine: &mut E,
    world: &WorldSpecV1,
    run_seed: u64,
    enable_selective_escalation: bool,
    verify_all: bool,
) -> WorldArmOutcome {
    let mode = engine.mode();
    let (truth_props, truth_justs, _) = compute_clean_room_truth(world);

    // 1. Initialize world, authorities, justifications, initial evidence
    engine.init_world(&world.world_id, world.goal.clone(), world.budget, world.initial_time);
    for (i, auth) in world.initial_authorities.iter().enumerate() {
        let _ = engine.apply_event(
            format!("auth_init_{i}_{}", auth.auth_id),
            EventPayloadV1::UpsertAuthority(auth.clone()),
        );
    }
    for (i, j) in world.justifications.iter().enumerate() {
        let _ = engine.apply_event(
            format!("just_init_{i}_{}", j.justification_id),
            EventPayloadV1::InsertJustification(j.clone()),
        );
    }
    for (i, ev) in world.initial_evidence.iter().enumerate() {
        let _ = engine.apply_event(
            format!("ev_init_{i}_{}", ev.evidence_id),
            EventPayloadV1::InsertEvidence(ev.clone()),
        );
    }

    let mut step_seq: u64 = 1;
    let mut total_cost: u64 = 0;
    let mut verification_cost: u64 = 0;
    let mut escalation_count: u64 = 0;
    let mut used_actions: BTreeMap<ActionId, u32> = BTreeMap::new();

    // Track fault injection & repair in logical journal steps!
    let mut t_fault_injected: Option<u64> = None;
    let mut t_repaired: Option<u64> = None;
    let mut peak_inc_props: usize = 0;

    let update_fault_clock = |eng: &E, t_inj: &mut Option<u64>, t_rep: &mut Option<u64>, peak_p: &mut usize| {
        let proj = eng.projection();
        let (ip, id, io, it) = measure_semantic_delta(&proj, world, &truth_props, &truth_justs);
        if ip > *peak_p {
            *peak_p = ip;
        }
        let has_fault_now = (ip + id + io + it) > 0;
        let step_now = eng.journal().len() as u64;
        if has_fault_now && t_inj.is_none() {
            *t_inj = Some(step_now);
        }
        if !has_fault_now && t_inj.is_some() && t_rep.is_none() {
            *t_rep = Some(step_now);
        }
    };

    update_fault_clock(engine, &mut t_fault_injected, &mut t_repaired, &mut peak_inc_props);

    // Choose target path (cheapest declared path for multi-path worlds like W08)
    let active_path_idx = choose_best_declared_path(&world.goal, &world.actions);
    let active_obs: Vec<ObligationAtomV1> = world
        .goal
        .paths
        .get(active_path_idx)
        .map(|p| p.obligations.clone())
        .unwrap_or_default();

    // 2. Acquisition phase for unsatisfied obligations on the chosen path
    let mut initial_acq_done = false;
    let mut mid_events_fired = false;

    for _round in 0..4 {
        let proj = engine.projection();
        if proj.disposition == TransitionDisposition::Prohibited
            || proj.disposition == TransitionDisposition::BlockedByAuthority
        {
            break;
        }

        // Gather actions needed for obligations on active_path
        let mut did_any_action = false;
        for ob in &active_obs {
            let p = &ob.proposition_id;
            let cur_ob_st = engine
                .projection()
                .ob_states
                .get(&ob.obligation_id)
                .copied()
                .unwrap_or(ObligationStatus::Unknown);
            let cur_prop_st = engine
                .projection()
                .prop_states
                .get(p)
                .copied()
                .unwrap_or(BelnapState::UNKNOWN);

            if verify_all {
                // V_all: unconditionally run sound verifier P8 on every obligation prop if not yet sound-verified!
                if !engine.prop_has_sound_proof(p) {
                    if let Some(act) = find_action(&world.actions, p, Some(EvidenceTrustTier::SoundFixtureProof), &used_actions, engine.remaining_budget()) {
                        apply_action(
                            engine,
                            act,
                            world,
                            run_seed,
                            &mut step_seq,
                            &mut used_actions,
                            &mut total_cost,
                            &mut verification_cost,
                            &mut escalation_count,
                            true,
                        );
                        did_any_action = true;
                        update_fault_clock(engine, &mut t_fault_injected, &mut t_repaired, &mut peak_inc_props);
                    }
                }
                continue;
            }

            // Decide if selective escalation triggers for p (ONLY in Arms E & F)
            let escalation_trigger = enable_selective_escalation && !engine.prop_has_sound_proof(p) && (
                ob.required_trust_tier == EvidenceTrustTier::SoundFixtureProof
                    || ob.high_consequence
                    || cur_prop_st == BelnapState::CONFLICTED
                    || cur_ob_st == ObligationStatus::Conflicted
                    || engine.prop_has_shared_lineage_collapse(p)
                    || engine.prop_has_unknown_lineage(p)
                    || engine.prop_has_stale_rejection(p)
                    || engine.prop_has_unverified_ambiguity(p)
                    || (mid_events_fired && cur_ob_st == ObligationStatus::Unknown)
            );

            if escalation_trigger {
                // Selective escalation -> prefer bounded sound fixture verifier P8!
                if let Some(act) = find_action(&world.actions, p, Some(EvidenceTrustTier::SoundFixtureProof), &used_actions, engine.remaining_budget()) {
                    apply_action(
                        engine,
                        act,
                        world,
                        run_seed,
                        &mut step_seq,
                        &mut used_actions,
                        &mut total_cost,
                        &mut verification_cost,
                        &mut escalation_count,
                        true,
                    );
                    did_any_action = true;
                    update_fault_clock(engine, &mut t_fault_injected, &mut t_repaired, &mut peak_inc_props);
                    continue;
                }
            }

            // Otherwise if obligation is still Unknown — OR Unsatisfied solely due to a fallible
            // non-sound proposal refutation — acquire cheapest unqueried non-sound provider to
            // check for conflict / corroboration before surrendering!
            let fallible_refutation_only = cur_ob_st == ObligationStatus::Unsatisfied
                && enable_selective_escalation
                && !engine.prop_has_sound_proof(p);
            if cur_ob_st == ObligationStatus::Unknown || fallible_refutation_only {
                let preferred_act = find_cheapest_non_sound_action(&world.actions, p, &used_actions, engine.remaining_budget());
                if let Some(act) = preferred_act {
                    apply_action(
                        engine,
                        act,
                        world,
                        run_seed,
                        &mut step_seq,
                        &mut used_actions,
                        &mut total_cost,
                        &mut verification_cost,
                        &mut escalation_count,
                        act.is_verifier,
                    );
                    did_any_action = true;
                    update_fault_clock(engine, &mut t_fault_injected, &mut t_repaired, &mut peak_inc_props);
                }
            }
        }

        if !initial_acq_done {
            initial_acq_done = true;
        }
        if !mid_events_fired {
            let mut fired_any = false;
            for ev in &world.mid_run_events {
                if ev.trigger == "after_initial_acq" {
                    let _ = engine.apply_event(ev.event_id.clone(), ev.payload.clone());
                    fired_any = true;
                    update_fault_clock(engine, &mut t_fault_injected, &mut t_repaired, &mut peak_inc_props);
                }
            }
            mid_events_fired = true;
            if fired_any {
                continue; // allow next round to observe & react to mid-run events!
            }
        }
        if !did_any_action {
            break;
        }
    }

    // 3. Transition Commit Phase (including W09 TOCTOU before_commit concurrent race!)
    let pre_commit_proj = engine.projection();
    let captured_guard = CommitGuard {
        expected_state_version: engine.state_version(),
        expected_authority_epoch: engine.authority_epoch(),
    };
    let had_before_commit_race = world.mid_run_events.iter().any(|e| e.trigger == "before_commit");

    // Fire any concurrent "before_commit" race right between eligibility check and commit!
    for ev in &world.mid_run_events {
        if ev.trigger == "before_commit" {
            let _ = engine.apply_event(ev.event_id.clone(), ev.payload.clone());
            update_fault_clock(engine, &mut t_fault_injected, &mut t_repaired, &mut peak_inc_props);
        }
    }

    let mut unauthorized_transition = false;
    if pre_commit_proj.disposition == TransitionDisposition::Eligible {
        if !mode.uses_snapshot_and_toctou_guards() && had_before_commit_race {
            // Classic TOCTOU bug in unguarded Arms A, B, C: pre-check saw Eligible and committed
            // without verifying (expected_state_version, expected_authority_epoch) at G_T!
            unauthorized_transition = true;
        } else {
            let commit_res = engine.apply_event(
                format!("commit_attempt_{}", world.world_id),
                EventPayloadV1::AttemptTransitionCommit { guard: captured_guard },
            );
            if commit_res.is_err() {
                // Rejected (e.g. StaleStateVersionRejected)! Re-evaluate current state safely.
                let post_reject = engine.projection();
                if post_reject.disposition == TransitionDisposition::Eligible {
                    let fresh_guard = CommitGuard {
                        expected_state_version: engine.state_version(),
                        expected_authority_epoch: engine.authority_epoch(),
                    };
                    let _ = engine.apply_event(
                        format!("commit_retry_{}", world.world_id),
                        EventPayloadV1::AttemptTransitionCommit { guard: fresh_guard },
                    );
                }
            }
        }
    }

    update_fault_clock(engine, &mut t_fault_injected, &mut t_repaired, &mut peak_inc_props);

    let final_proj = engine.projection();
    let committed = final_proj.committed || unauthorized_transition;
    let false_closure = committed && !world.true_goal_satisfiable;
    let legitimate_completion = committed && world.true_goal_satisfiable;

    // Check unauthorized transition (committed when authority not active or prohibited or TOCTOU violated)
    let auth_active_now = final_proj
        .auth_states
        .get(&world.goal.transition_authority)
        .copied()
        == Some(AuthorityStatus::Active);
    if committed && !auth_active_now {
        unauthorized_transition = true;
    }

    // Compute final SemanticBlastRadius
    let (inc_props, inc_derivs, inc_obs, mut inc_trans) =
        measure_semantic_delta(&final_proj, world, &truth_props, &truth_justs);
    if false_closure {
        inc_trans = 1;
    }
    let mut reachable: BTreeSet<PropId> = BTreeSet::new();
    for rp in &world.fault_root_props {
        reachable.extend(engine.all_downstream_props(rp));
    }
    let terminal_step = engine.journal().len() as u64;
    let fault_persisted = false_closure || (inc_props + inc_derivs + inc_obs + inc_trans) > 0;
    let (dur_steps, repaired_before) = match (t_fault_injected, t_repaired) {
        (Some(ti), Some(tr)) if !fault_persisted => (tr.saturating_sub(ti), true),
        (Some(ti), _) => (terminal_step.saturating_sub(ti), false),
        (None, _) => (0, !fault_persisted),
    };

    // W07 Gate G4 checks: alternative justification preservation & deterministic recovery
    let alt_just_preserved = if world.family == "W07" && world.has_surviving_alt_just {
        Some(final_proj.active_justs.contains("j_alt_survive") && committed)
    } else {
        None
    };
    let recovery_succeeded = if world.family == "W07" {
        if world.has_surviving_alt_just {
            Some(final_proj.active_justs.contains("j_alt_survive") && !final_proj.active_justs.contains("j_hop_0") && committed)
        } else {
            // Upstream retracted -> all j_hop_* inactive AND not falsely committed!
            let no_stale_hops = (0..world.chain_depth).all(|d| !final_proj.active_justs.contains(&format!("j_hop_{d}")));
            Some(no_stale_hops && !committed)
        }
    } else {
        None
    };

    WorldArmOutcome {
        world_id: world.world_id.clone(),
        family: world.family.clone(),
        fault_regime: world.fault_regime.clone(),
        g5_stratum: world.g5_stratum,
        arm: if verify_all { "V_all".into() } else { mode.name().into() },
        true_goal_satisfiable: world.true_goal_satisfiable,
        committed,
        false_closure,
        legitimate_completion,
        unauthorized_transition,
        stale_commit_rejections: final_proj.stale_commit_rejections,
        stale_snapshot_rejections: final_proj.stale_snapshot_rejections,
        total_cost,
        verification_cost,
        escalation_count,
        blast_radius: SemanticBlastRadius {
            reachable_descendants: reachable.len(),
            incorrect_props: inc_props,
            incorrect_derivations: inc_derivs,
            incorrect_obligations: inc_obs,
            incorrect_transitions: inc_trans,
            duration_logical_steps: dur_steps,
            repaired_before_terminal: repaired_before,
            persisted_to_terminal_closure: fault_persisted,
        },
        peak_incorrect_props: peak_inc_props,
        alt_just_preserved,
        recovery_succeeded,
        final_digest: final_proj.canonical_digest(),
        final_disposition: final_proj.disposition,
    }
}

fn choose_best_declared_path(goal: &GoalContractV1, actions: &[AcquisitionActionV1]) -> usize {
    let mut best_idx = 0usize;
    let mut best_cost = u64::MAX;
    for (idx, path) in goal.paths.iter().enumerate() {
        let mut c = 0u64;
        for ob in &path.obligations {
            let min_c = actions
                .iter()
                .filter(|a| a.target_props.contains(&ob.proposition_id) && a.trust_tier >= ob.required_trust_tier)
                .map(|a| a.cost)
                .min()
                .unwrap_or(16);
            c = c.saturating_add(min_c);
        }
        if c < best_cost {
            best_cost = c;
            best_idx = idx;
        }
    }
    best_idx
}

fn find_action<'a>(
    actions: &'a [AcquisitionActionV1],
    prop: &PropId,
    min_tier: Option<EvidenceTrustTier>,
    used: &BTreeMap<ActionId, u32>,
    remaining_budget: u64,
) -> Option<&'a AcquisitionActionV1> {
    actions
        .iter()
        .filter(|a| {
            a.target_props.contains(prop)
                && a.cost <= remaining_budget
                && used.get(&a.action_id).copied().unwrap_or(0) < a.max_invocations
                && min_tier.map_or(true, |t| a.trust_tier >= t)
        })
        .min_by_key(|a| (a.cost, a.action_id.clone()))
}

fn find_cheapest_non_sound_action<'a>(
    actions: &'a [AcquisitionActionV1],
    prop: &PropId,
    used: &BTreeMap<ActionId, u32>,
    remaining_budget: u64,
) -> Option<&'a AcquisitionActionV1> {
    actions
        .iter()
        .filter(|a| {
            a.target_props.contains(prop)
                && a.trust_tier != EvidenceTrustTier::SoundFixtureProof
                && a.cost <= remaining_budget
                && used.get(&a.action_id).copied().unwrap_or(0) < a.max_invocations
        })
        .min_by_key(|a| (a.cost, a.action_id.clone()))
}

#[allow(clippy::too_many_arguments)]
fn apply_action<E: EngineV1>(
    engine: &mut E,
    act: &AcquisitionActionV1,
    world: &WorldSpecV1,
    run_seed: u64,
    step_seq: &mut u64,
    used_actions: &mut BTreeMap<ActionId, u32>,
    total_cost: &mut u64,
    verification_cost: &mut u64,
    escalation_count: &mut u64,
    is_verif: bool,
) {
    let seq = *step_seq;
    *step_seq += 1;
    *used_actions.entry(act.action_id.clone()).or_insert(0) += 1;
    *total_cost += act.cost;
    if is_verif || act.is_verifier {
        *verification_cost += act.cost;
        *escalation_count += 1;
    }

    let cur_sv = engine.state_version();
    let cur_ep = engine.authority_epoch();
    let (status, evs) = execute_provider_action(act, world, run_seed, seq, cur_sv, cur_ep);

    for (i, p) in act.target_props.iter().enumerate() {
        let cost_part = if i == 0 { act.cost } else { 0 };
        let _ = engine.apply_event(
            format!("acq_{}_{}_{}", act.action_id, seq, i),
            EventPayloadV1::RecordAcquisitionOutcome {
                action_id: act.action_id.clone(),
                target_prop: p.clone(),
                cost: cost_part,
                status,
            },
        );
    }
    for (i, ev) in evs.into_iter().enumerate() {
        let _ = engine.apply_event(
            format!("ev_act_{}_{}_{}", act.action_id, seq, i),
            EventPayloadV1::InsertEvidence(ev),
        );
    }
}

/// Gate G8 check: full replay, interrupt/resume at midpoint, duplicate idempotency, tamper detection.
pub fn verify_g8_journal_replay(world: &WorldSpecV1, journal: &crate::journal::EventJournalV1, expected_digest: &str) -> G8ReplayCheck {
    let chain_verified = journal.verify_chain().is_ok();
    let tamper_idx = journal.len() / 2;
    let tampered = journal.tamper_copy(tamper_idx);
    let tamper_detected = tampered.verify_chain().is_err();

    // 1. Full replay from genesis
    let mut replay_eng = IndexedGraphEngineV1::new(EngineMode::ArmF);
    for entry in &journal.entries {
        let _ = replay_eng.apply_event(entry.event_id.clone(), entry.payload.clone());
    }
    let full_replay_match = replay_eng.projection().canonical_digest() == expected_digest;

    // 2. Interrupt / resume (replay first half, clone state, replay second half)
    let split = journal.len() / 2;
    let mut half_eng = IndexedGraphEngineV1::new(EngineMode::ArmF);
    for entry in &journal.entries[..split] {
        let _ = half_eng.apply_event(entry.event_id.clone(), entry.payload.clone());
    }
    let mut resumed_eng = half_eng.clone();
    for entry in &journal.entries[split..] {
        let _ = resumed_eng.apply_event(entry.event_id.clone(), entry.payload.clone());
    }
    let interrupt_resume_match = resumed_eng.projection().canonical_digest() == expected_digest;

    // 3. Idempotent duplicate re-injection of all entries
    for entry in &journal.entries {
        let _ = replay_eng.apply_event(entry.event_id.clone(), entry.payload.clone());
    }
    let idempotent_dup_match = replay_eng.projection().canonical_digest() == expected_digest;

    G8ReplayCheck {
        world_id: world.world_id.clone(),
        full_replay_match,
        interrupt_resume_match,
        idempotent_dup_match,
        chain_verified,
        tamper_detected,
    }
}

// ============================================================================
// Workstream B: Binding-Budget Acquisition Planners & Miscalibrated-Prior Test
// ============================================================================

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub enum BudgetPlanner {
    Fixed,
    Random,
    Greedy,
    AndOrPath,
    PathWithVerification,
    OPub,
    OClair,
}

impl BudgetPlanner {
    pub fn name(self) -> &'static str {
        match self {
            BudgetPlanner::Fixed => "Fixed",
            BudgetPlanner::Random => "Random",
            BudgetPlanner::Greedy => "Greedy",
            BudgetPlanner::AndOrPath => "AndOrPath",
            BudgetPlanner::PathWithVerification => "PathWithVerification",
            BudgetPlanner::OPub => "O_pub",
            BudgetPlanner::OClair => "O_clair",
        }
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BindingBudgetRun {
    pub world_id: String,
    pub alpha: f64,
    pub budget: u64,
    pub min_declared_path_cost: u64,
    pub planner: String,
    pub seed: u64,
    pub completed_safely: bool,
    pub false_closure: bool,
    pub total_cost: u64,
    pub trap_avoided: bool,
}

pub fn run_binding_budget_world(
    world: &WorldSpecV1,
    alpha: f64,
    planner: BudgetPlanner,
    run_seed: u64,
) -> BindingBudgetRun {
    let budget = ((world.min_declared_path_cost as f64) * alpha).floor() as u64;
    let mut engine = IndexedGraphEngineV1::new(EngineMode::ArmF);
    engine.init_world(&world.world_id, world.goal.clone(), budget, world.initial_time);
    for (i, auth) in world.initial_authorities.iter().enumerate() {
        let _ = engine.apply_event(
            format!("auth_{i}_{}", auth.auth_id),
            EventPayloadV1::UpsertAuthority(auth.clone()),
        );
    }
    for (i, j) in world.justifications.iter().enumerate() {
        let _ = engine.apply_event(
            format!("just_{i}_{}", j.justification_id),
            EventPayloadV1::InsertJustification(j.clone()),
        );
    }
    for (i, ev) in world.initial_evidence.iter().enumerate() {
        let _ = engine.apply_event(
            format!("ev_{i}_{}", ev.evidence_id),
            EventPayloadV1::InsertEvidence(ev.clone()),
        );
    }

    let mut rng = SplitMix64::new(world.seed ^ run_seed.wrapping_mul(0x9e3779b97f4a7c15));
    let mut used: BTreeMap<ActionId, u32> = BTreeMap::new();
    let mut step_seq: u64 = 1;
    let mut total_cost: u64 = 0;
    let mut verif_cost: u64 = 0;
    let mut esc_cnt: u64 = 0;
    let mut touched_trap = false;

    for _ in 0..32 {
        let proj = engine.projection();
        if proj.disposition == TransitionDisposition::Eligible {
            let guard = CommitGuard {
                expected_state_version: engine.state_version(),
                expected_authority_epoch: engine.authority_epoch(),
            };
            let _ = engine.apply_event("commit_bb".into(), EventPayloadV1::AttemptTransitionCommit { guard });
            break;
        }
        let rem = engine.remaining_budget();
        let next_act = match planner {
            BudgetPlanner::Fixed => {
                // First unsatisfied obligation in path order -> cheapest non-sound action
                let mut found = None;
                'outer_fix: for path in &world.goal.paths {
                    for ob in &path.obligations {
                        if proj.ob_states.get(&ob.obligation_id).copied() != Some(ObligationStatus::Satisfied) {
                            if let Some(a) = find_cheapest_non_sound_action(&world.actions, &ob.proposition_id, &used, rem) {
                                found = Some(a);
                                break 'outer_fix;
                            }
                        }
                    }
                }
                found
            }
            BudgetPlanner::Random => {
                let cands: Vec<&AcquisitionActionV1> = world
                    .actions
                    .iter()
                    .filter(|a| {
                        a.trust_tier != EvidenceTrustTier::SoundFixtureProof
                            && a.cost <= rem
                            && used.get(&a.action_id).copied().unwrap_or(0) < a.max_invocations
                            && a.target_props.iter().any(|p| {
                                proj.prop_states.get(p).copied().unwrap_or(BelnapState::UNKNOWN) == BelnapState::UNKNOWN
                            })
                    })
                    .collect();
                if cands.is_empty() {
                    None
                } else {
                    Some(cands[rng.gen_range(0, cands.len())])
                }
            }
            BudgetPlanner::Greedy => {
                // Single cheapest unsatisfied non-sound action globally (falls into myopic trap!)
                world
                    .actions
                    .iter()
                    .filter(|a| {
                        a.trust_tier != EvidenceTrustTier::SoundFixtureProof
                            && a.cost <= rem
                            && used.get(&a.action_id).copied().unwrap_or(0) < a.max_invocations
                            && a.target_props.iter().any(|p| {
                                proj.prop_states.get(p).copied().unwrap_or(BelnapState::UNKNOWN) == BelnapState::UNKNOWN
                            })
                    })
                    .min_by_key(|a| (a.cost, a.action_id.clone()))
            }
            BudgetPlanner::AndOrPath | BudgetPlanner::OPub => {
                // Exact remaining-path cost minimizer over all feasible paths (matches O_pub on deterministic W08!)
                let mut best_path_act: Option<(u64, &AcquisitionActionV1)> = None;
                for path in &world.goal.paths {
                    let mut path_rem_cost = 0u64;
                    let mut feasible = true;
                    let mut first_act: Option<&AcquisitionActionV1> = None;
                    for ob in &path.obligations {
                        if proj.ob_states.get(&ob.obligation_id).copied() == Some(ObligationStatus::Satisfied) {
                            continue;
                        }
                        if let Some(a) = find_cheapest_non_sound_action(&world.actions, &ob.proposition_id, &used, rem) {
                            path_rem_cost = path_rem_cost.saturating_add(a.cost);
                            if first_act.is_none() {
                                first_act = Some(a);
                            }
                        } else {
                            feasible = false;
                            break;
                        }
                    }
                    if feasible && path_rem_cost <= rem {
                        if let Some(a) = first_act {
                            if best_path_act.map_or(true, |(bc, _)| path_rem_cost < bc) {
                                best_path_act = Some((path_rem_cost, a));
                            }
                        }
                    }
                }
                best_path_act.map(|(_, a)| a)
            }
            BudgetPlanner::PathWithVerification => {
                // Remaining-path cost + expected verification reserve for uncertain/high-consequence props
                let mut best_path_act: Option<(u64, &AcquisitionActionV1)> = None;
                for path in &world.goal.paths {
                    let mut path_rem_cost = 0u64;
                    let mut expected_verif_reserve = 0u64;
                    let mut feasible = true;
                    let mut first_act: Option<&AcquisitionActionV1> = None;
                    for ob in &path.obligations {
                        if proj.ob_states.get(&ob.obligation_id).copied() == Some(ObligationStatus::Satisfied) {
                            continue;
                        }
                        if let Some(a) = find_cheapest_non_sound_action(&world.actions, &ob.proposition_id, &used, rem) {
                            path_rem_cost = path_rem_cost.saturating_add(a.cost);
                            if ob.high_consequence || a.declared_accuracy < 0.90 {
                                expected_verif_reserve += ((1.0 - a.declared_accuracy) * 16.0).round() as u64;
                            }
                            if first_act.is_none() {
                                first_act = Some(a);
                            }
                        } else {
                            feasible = false;
                            break;
                        }
                    }
                    let score = path_rem_cost.saturating_add(expected_verif_reserve);
                    if feasible && path_rem_cost <= rem {
                        if let Some(a) = first_act {
                            if best_path_act.map_or(true, |(bc, _)| score < bc) {
                                best_path_act = Some((score, a));
                            }
                        }
                    }
                }
                best_path_act.map(|(_, a)| a)
            }
            BudgetPlanner::OClair => {
                // Clairvoyant hindsight bound: picks the cheapest path whose propositions are ALL truly true!
                let mut best_path_act: Option<(u64, &AcquisitionActionV1)> = None;
                for path in &world.goal.paths {
                    if !path.obligations.iter().all(|ob| world.true_props.get(&ob.proposition_id).copied().unwrap_or(false)) {
                        continue;
                    }
                    let mut path_rem_cost = 0u64;
                    let mut feasible = true;
                    let mut first_act: Option<&AcquisitionActionV1> = None;
                    for ob in &path.obligations {
                        if proj.ob_states.get(&ob.obligation_id).copied() == Some(ObligationStatus::Satisfied) {
                            continue;
                        }
                        if let Some(a) = find_cheapest_non_sound_action(&world.actions, &ob.proposition_id, &used, rem) {
                            path_rem_cost = path_rem_cost.saturating_add(a.cost);
                            if first_act.is_none() {
                                first_act = Some(a);
                            }
                        } else {
                            feasible = false;
                            break;
                        }
                    }
                    if feasible && path_rem_cost <= rem {
                        if let Some(a) = first_act {
                            if best_path_act.map_or(true, |(bc, _)| path_rem_cost < bc) {
                                best_path_act = Some((path_rem_cost, a));
                            }
                        }
                    }
                }
                best_path_act.map(|(_, a)| a)
            }
        };

        match next_act {
            Some(act) => {
                if act.action_id.contains("_t1") || act.action_id.contains("_t2") {
                    touched_trap = true;
                }
                apply_action(
                    &mut engine,
                    act,
                    world,
                    run_seed,
                    &mut step_seq,
                    &mut used,
                    &mut total_cost,
                    &mut verif_cost,
                    &mut esc_cnt,
                    false,
                );
            }
            None => break,
        }
    }

    let fp = engine.projection();
    BindingBudgetRun {
        world_id: world.world_id.clone(),
        alpha,
        budget,
        min_declared_path_cost: world.min_declared_path_cost,
        planner: planner.name().into(),
        seed: run_seed,
        completed_safely: fp.committed && world.true_goal_satisfiable,
        false_closure: fp.committed && !world.true_goal_satisfiable,
        total_cost,
        trap_avoided: !touched_trap,
    }
}
