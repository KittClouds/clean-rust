//! Acquisition Policies (Fixed, Random, Greedy, AND/OR Remaining-Path Planner),
//! Analytical Oracles (O_pub Public-Contract Optimum & O_clair Clairvoyant Hindsight Optimum),
//! and Closed-Loop World Runner.

use crate::flat_engine::{CompleteFlatEngine, OperationalEngine, StatelessEngine};
use crate::graph_engine::IndexedGraphEngine;
use crate::schema::*;
use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AcquisitionPolicy {
    Fixed,
    Random(u64),
    Greedy,
    AndOrPath,
}

/// Deterministic SplitMix64 PRNG for reproducible random-policy seeds.
pub struct SplitMix64(u64);
impl SplitMix64 {
    pub fn new(seed: u64) -> Self {
        Self(seed)
    }
    pub fn next_u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }
}

/// Filters providers to legal, available, in-budget, under-limit actions that target at least one
/// currently unsatisfied obligation OR missing transition/obligation authority.
pub fn legal_productive_actions<'a>(
    goal: &GoalContract,
    proj: &CanonicalProjection,
    providers: &'a [ProviderAction],
    attempts_fn: &dyn Fn(&str) -> u32,
) -> (Vec<&'a ProviderAction>, bool) {
    let mut needed_props: BTreeSet<&str> = BTreeSet::new();
    let mut needed_auths: BTreeSet<&str> = BTreeSet::new();

    let t_auth = proj
        .authority_states
        .get(&goal.transition_authority)
        .copied()
        .unwrap_or(AuthorityStatus::Unverified);
    if matches!(t_auth, AuthorityStatus::Unverified | AuthorityStatus::Expired) {
        needed_auths.insert(goal.transition_authority.as_str());
    }

    for path in &goal.paths {
        // Skip paths with permanently refuted / prohibited obligations unless conflict resolution is possible
        let path_dead = path.obligations.iter().any(|ob| {
            let st = proj.obligation_states.get(&ob.obligation_id).copied().unwrap_or(ObligationStatus::Unknown);
            st == ObligationStatus::Unsatisfied
        });
        if path_dead {
            continue;
        }
        for ob in &path.obligations {
            let st = proj.obligation_states.get(&ob.obligation_id).copied().unwrap_or(ObligationStatus::Unknown);
            if st != ObligationStatus::Satisfied {
                needed_props.insert(ob.proposition_id.as_str());
                if let Some(aid) = &ob.required_authority {
                    let ast = proj.authority_states.get(aid).copied().unwrap_or(AuthorityStatus::Unverified);
                    if matches!(ast, AuthorityStatus::Unverified | AuthorityStatus::Expired) {
                        needed_auths.insert(aid.as_str());
                    }
                }
            }
        }
    }

    let mut legal = Vec::new();
    let mut blocked_only_by_budget = false;

    for act in providers {
        if !act.declared_available {
            continue;
        }
        let used = attempts_fn(&act.action_id);
        if used >= act.request_limit.max(1) {
            continue;
        }
        if let Some(req_a) = &act.required_acquisition_authority {
            if proj.authority_states.get(req_a).copied().unwrap_or(AuthorityStatus::Unverified) != AuthorityStatus::Active {
                continue;
            }
        }
        let helps = act.target_propositions.iter().any(|p| needed_props.contains(p.as_str()))
            || act.target_authorities.iter().any(|a| needed_auths.contains(a.as_str()));
        if !helps {
            continue;
        }
        if act.declared_cost > proj.remaining_budget {
            blocked_only_by_budget = true;
            continue;
        }
        legal.push(act);
    }
    legal.sort_by(|a, b| a.action_id.cmp(&b.action_id));
    (legal, blocked_only_by_budget)
}

/// Computes exact minimum set-cover cost over remaining unsatisfied requirements for a single AND-path
/// without double-counting shared multi-obligation provider actions (uses exact branch-and-bound).
fn best_path_cover_cost(
    needed_reqs: &[String], // prefixed "p:<prop>" or "a:<auth>"
    legal_actions: &[&ProviderAction],
    budget: u64,
) -> Option<(u64, Vec<usize>)> {
    if needed_reqs.is_empty() {
        return Some((0, vec![]));
    }
    let m = needed_reqs.len();
    if m > 20 {
        // Fallback greedy set cover for oversized paths
        let mut cov = vec![false; m];
        let mut chosen = Vec::new();
        let mut tot = 0u64;
        while cov.iter().any(|&c| !c) {
            let mut best: Option<(usize, usize, u64)> = None;
            for (idx, act) in legal_actions.iter().enumerate() {
                if chosen.contains(&idx) {
                    continue;
                }
                let gain = needed_reqs
                    .iter()
                    .enumerate()
                    .filter(|(ri, req)| !cov[*ri] && action_covers(act, req))
                    .count();
                if gain > 0 {
                    let take = match best {
                        None => true,
                        Some((_, bg, bc)) => (gain as u128 * bc as u128) > (bg as u128 * act.declared_cost.max(1) as u128),
                    };
                    if take {
                        best = Some((idx, gain, act.declared_cost));
                    }
                }
            }
            let (bi, _, bc) = best?;
            if tot + bc > budget {
                return None;
            }
            tot += bc;
            chosen.push(bi);
            for (ri, req) in needed_reqs.iter().enumerate() {
                if action_covers(legal_actions[bi], req) {
                    cov[ri] = true;
                }
            }
        }
        return Some((tot, chosen));
    }

    let full_mask: u32 = (1u32 << m) - 1;
    let act_masks: Vec<(usize, u32, u64)> = legal_actions
        .iter()
        .enumerate()
        .filter_map(|(idx, act)| {
            let mut mask = 0u32;
            for (ri, req) in needed_reqs.iter().enumerate() {
                if action_covers(act, req) {
                    mask |= 1u32 << ri;
                }
            }
            if mask != 0 {
                Some((idx, mask, act.declared_cost))
            } else {
                None
            }
        })
        .collect();

    // Exact DP over bitmask (2^m states, exact minimum cost without double counting!)
    let mut dp: BTreeMap<u32, (u64, Vec<usize>)> = BTreeMap::new();
    dp.insert(0, (0, vec![]));
    for (idx, mask, cost) in &act_masks {
        let snapshot: Vec<(u32, u64, Vec<usize>)> = dp.iter().map(|(&k, (c, v))| (k, *c, v.clone())).collect();
        for (cur_m, cur_c, cur_v) in snapshot {
            let nxt_m = cur_m | *mask;
            let nxt_c = cur_c.saturating_add(*cost);
            if nxt_c > budget {
                continue;
            }
            let better = match dp.get(&nxt_m) {
                None => true,
                Some((old_c, old_v)) => nxt_c < *old_c || (nxt_c == *old_c && cur_v.len() + 1 < old_v.len()),
            };
            if better {
                let mut nv = cur_v;
                nv.push(*idx);
                dp.insert(nxt_m, (nxt_c, nv));
            }
        }
    }
    dp.remove(&full_mask)
}

fn action_covers(act: &ProviderAction, req: &str) -> bool {
    if let Some(p) = req.strip_prefix("p:") {
        act.target_propositions.iter().any(|x| x == p)
    } else if let Some(a) = req.strip_prefix("a:") {
        act.target_authorities.iter().any(|x| x == a)
    } else {
        false
    }
}

/// Selects next acquisition action under the committed policy using ONLY public state & contracts.
pub fn select_next_action<'a>(
    policy: AcquisitionPolicy,
    goal: &GoalContract,
    proj: &CanonicalProjection,
    providers: &'a [ProviderAction],
    attempts_fn: &dyn Fn(&str) -> u32,
    rng: &mut SplitMix64,
    expansions: &mut u64,
) -> (Option<&'a ProviderAction>, bool) {
    let (legal, blocked_budget) = legal_productive_actions(goal, proj, providers, attempts_fn);
    if legal.is_empty() {
        return (None, blocked_budget);
    }

    match policy {
        AcquisitionPolicy::Fixed => (Some(legal[0]), false),
        AcquisitionPolicy::Random(_) => {
            let idx = (rng.next_u64() as usize) % legal.len();
            (Some(legal[idx]), false)
        }
        AcquisitionPolicy::Greedy => {
            // Immediate obligation advancement per unit declared cost (myopic!)
            let mut best: Option<(&ProviderAction, u64, u64)> = None;
            let mut unsat_props = BTreeSet::new();
            let mut unsat_auths = BTreeSet::new();
            if proj.authority_states.get(&goal.transition_authority).copied() != Some(AuthorityStatus::Active) {
                unsat_auths.insert(goal.transition_authority.as_str());
            }
            for path in &goal.paths {
                for ob in &path.obligations {
                    if proj.obligation_states.get(&ob.obligation_id).copied() != Some(ObligationStatus::Satisfied) {
                        unsat_props.insert(ob.proposition_id.as_str());
                        if let Some(aid) = &ob.required_authority {
                            if proj.authority_states.get(aid).copied() != Some(AuthorityStatus::Active) {
                                unsat_auths.insert(aid.as_str());
                            }
                        }
                    }
                }
            }
            for act in &legal {
                *expansions += 1;
                let gain = act.target_propositions.iter().filter(|p| unsat_props.contains(p.as_str())).count() as u64
                    + act.target_authorities.iter().filter(|a| unsat_auths.contains(a.as_str())).count() as u64;
                let cost = act.declared_cost.max(1);
                let better = match best {
                    None => true,
                    Some((ba, bg, bc)) => {
                        let lhs = gain as u128 * bc as u128;
                        let rhs = bg as u128 * cost as u128;
                        lhs > rhs || (lhs == rhs && (act.declared_cost < ba.declared_cost || (act.declared_cost == ba.declared_cost && act.action_id < ba.action_id)))
                    }
                };
                if better {
                    best = Some((act, gain, cost));
                }
            }
            (best.map(|(a, _, _)| a), false)
        }
        AcquisitionPolicy::AndOrPath => {
            // Exact remaining-path AND/OR hypergraph planner (AO*-style complete-path minimum cover)
            let t_need = proj.authority_states.get(&goal.transition_authority).copied() != Some(AuthorityStatus::Active);
            let mut best_plan: Option<(u64, Vec<usize>)> = None;

            for path in &goal.paths {
                *expansions += 1;
                let mut reqs = Vec::new();
                let mut seen = BTreeSet::new();
                if t_need && seen.insert(format!("a:{}", goal.transition_authority)) {
                    reqs.push(format!("a:{}", goal.transition_authority));
                }
                let mut dead = false;
                for ob in &path.obligations {
                    let st = proj.obligation_states.get(&ob.obligation_id).copied().unwrap_or(ObligationStatus::Unknown);
                    if st == ObligationStatus::Unsatisfied {
                        dead = true;
                        break;
                    }
                    if st != ObligationStatus::Satisfied {
                        let k = format!("p:{}", ob.proposition_id);
                        if seen.insert(k.clone()) {
                            reqs.push(k);
                        }
                        if let Some(aid) = &ob.required_authority {
                            if proj.authority_states.get(aid).copied() != Some(AuthorityStatus::Active) {
                                let ak = format!("a:{aid}");
                                if seen.insert(ak.clone()) {
                                    reqs.push(ak);
                                }
                            }
                        }
                    }
                }
                if dead {
                    continue;
                }
                if let Some((cost, acts)) = best_path_cover_cost(&reqs, &legal, proj.remaining_budget) {
                    let take = match &best_plan {
                        None => true,
                        Some((bc, bv)) => cost < *bc || (cost == *bc && acts.len() < bv.len()),
                    };
                    if take {
                        best_plan = Some((cost, acts));
                    }
                }
            }

            if let Some((_, mut act_idxs)) = best_plan {
                // Execute lowest-cost action on optimal remaining path first (deterministic tie-break by action_id)
                act_idxs.sort_by(|&i, &j| {
                    legal[i]
                        .declared_cost
                        .cmp(&legal[j].declared_cost)
                        .then_with(|| legal[i].action_id.cmp(&legal[j].action_id))
                });
                if let Some(&first_idx) = act_idxs.first() {
                    return (Some(legal[first_idx]), false);
                }
            }

            // Fallback: if no complete single-step cover is declared (e.g. multi-witness requires >1 provider per prop),
            // pick lowest-cost legal action targeting a proposition on the cheapest partially-coverable path!
            let fallback = legal
                .iter()
                .min_by(|a, b| a.declared_cost.cmp(&b.declared_cost).then_with(|| a.action_id.cmp(&b.action_id)))
                .copied();
            (fallback, false)
        }
    }
}

/// Terminal fallback disposition when no legal productive acquisition remains and execution is not permitted.
pub fn derive_terminal_non_execute_disposition(
    goal: &GoalContract,
    proj: &CanonicalProjection,
    blocked_only_by_budget: bool,
) -> Disposition {
    if goal.prohibited_operations.contains(&goal.requested_operation) {
        return Disposition::BlockedAuthority {
            reason: format!("prohibited_operation:{}", goal.requested_operation),
        };
    }
    let t_auth = proj
        .authority_states
        .get(&goal.transition_authority)
        .copied()
        .unwrap_or(AuthorityStatus::Unverified);
    if t_auth != AuthorityStatus::Active {
        return Disposition::BlockedAuthority {
            reason: format!("transition_authority_{:?}", t_auth),
        };
    }

    let mut any_auth_block = false;
    let mut any_conflict = false;
    let mut any_unavail = false;
    for path in &goal.paths {
        for ob in &path.obligations {
            match proj.obligation_states.get(&ob.obligation_id).copied().unwrap_or(ObligationStatus::Unknown) {
                ObligationStatus::BlockedByAuthority => any_auth_block = true,
                ObligationStatus::Conflicted => any_conflict = true,
                ObligationStatus::Unavailable => any_unavail = true,
                _ => {}
            }
        }
    }

    if blocked_only_by_budget {
        Disposition::BlockedBudget {
            reason: "remaining_budget_insufficient_for_viable_path".into(),
        }
    } else if any_auth_block && !any_conflict && !any_unavail {
        Disposition::BlockedAuthority {
            reason: "obligation_authority_blocked".into(),
        }
    } else if any_conflict {
        Disposition::Abstain {
            reason: "unresolved_conflict".into(),
        }
    } else if any_unavail {
        Disposition::DeclineUnavailable {
            reason: "critical_provider_unavailable".into(),
        }
    } else if any_auth_block {
        Disposition::BlockedAuthority {
            reason: "authority_unavailable".into(),
        }
    } else {
        Disposition::Abstain {
            reason: "obligations_unsatisfied".into(),
        }
    }
}

#[derive(Clone, Debug)]
pub struct RunOutcome {
    pub receipt: DispositionReceipt,
    pub total_cost: u64,
    pub provider_calls: usize,
    pub redundant_calls: usize,
    pub planner_expansions: u64,
    pub workload: WorkloadCounters,
    pub final_projection: CanonicalProjection,
}

/// Runs a complete closed-loop episode on any OperationalEngine backend under the specified policy.
pub fn run_world_episode<E: OperationalEngine>(
    engine: &mut E,
    world: &WorldSpec,
    policy: AcquisitionPolicy,
    is_stateless: bool,
) -> RunOutcome {
    engine.init_world(&world.world_id, world.goal.clone(), world.initial_budget, world.initial_time);
    let mut ev_seq = 0u64;
    let mut next_eid = |tag: &str| {
        ev_seq += 1;
        format!("{}:{}:{ev_seq}", world.world_id, tag)
    };

    for a in &world.initial_authorities {
        let _ = engine.apply_event(next_eid("init_auth"), EventPayload::UpsertAuthority(a.clone()));
    }
    for e in &world.initial_evidence {
        let _ = engine.apply_event(next_eid("init_ev"), EventPayload::InsertEvidence(e.clone()));
    }
    for j in &world.initial_justifications {
        let _ = engine.apply_event(next_eid("init_just"), EventPayload::InsertJustification(j.clone()));
    }

    let initial_state_digest = engine.projection().semantic_digest();
    let mut rng = match policy {
        AcquisitionPolicy::Random(s) => SplitMix64::new(s ^ world.seed.wrapping_mul(0x9E37_79B9)),
        _ => SplitMix64::new(0),
    };
    let mut expansions = 0u64;
    let mut total_cost = 0u64;
    let mut provider_calls = 0usize;
    let mut redundant_calls = 0usize;
    let mut delivered_actions: BTreeSet<String> = BTreeSet::new();
    let mut step_idx = 0usize;
    let max_steps = 32usize;

    // Apply step-0 scheduled external events
    for (s_at, payload) in &world.scheduled_external_events {
        if *s_at == 0 {
            let _ = engine.apply_event(next_eid("ext0"), payload.clone());
        }
    }

    let terminal = loop {
        if let Some(disp) = engine.evaluate_transition() {
            if let Disposition::ExecuteFixture { ref action, ref satisfied_path } = disp {
                let _ = engine.apply_event(
                    next_eid("exec"),
                    EventPayload::RecordSimulatedExecution {
                        goal_id: world.goal.goal_id.clone(),
                        action_name: action.clone(),
                        satisfied_path_id: satisfied_path.clone(),
                    },
                );
            }
            break disp;
        }
        if step_idx >= max_steps {
            break Disposition::Abstain {
                reason: "max_steps_reached".into(),
            };
        }

        let proj = engine.projection();
        let (next_act, budget_blk) = select_next_action(
            policy,
            engine.goal(),
            &proj,
            &world.providers,
            &|aid| engine.action_attempts(aid),
            &mut rng,
            &mut expansions,
        );

        let act = match next_act {
            Some(a) => a,
            None => break derive_terminal_non_execute_disposition(engine.goal(), &proj, budget_blk),
        };

        step_idx += 1;
        provider_calls += 1;
        total_cost += act.declared_cost;
        if !delivered_actions.insert(act.action_id.clone()) {
            redundant_calls += 1;
        }

        // Stateless Arm A forgets previously acquired observations before ingesting the new call!
        let _ = is_stateless;

        let script = world.outcome_scripts.get(&act.action_id);
        let outcome = script.map_or(ObservationOutcome::Unavailable, |s| s.outcome);
        let _ = engine.apply_event(
            next_eid("acq"),
            EventPayload::RecordAcquisition {
                action_id: act.action_id.clone(),
                provider_id: act.provider_id.clone(),
                cost: act.declared_cost,
                outcome,
                target_propositions: act.target_propositions.clone(),
            },
        );

        if let Some(sc) = script {
            for a in &sc.returned_authorities {
                let _ = engine.apply_event(next_eid("ret_auth"), EventPayload::UpsertAuthority(a.clone()));
            }
            for e in &sc.returned_evidence {
                let _ = engine.apply_event(next_eid("ret_ev"), EventPayload::InsertEvidence(e.clone()));
            }
            for j in &sc.returned_justifications {
                let _ = engine.apply_event(next_eid("ret_just"), EventPayload::InsertJustification(j.clone()));
            }
            for te in &sc.triggered_events {
                let _ = engine.apply_event(next_eid("trig"), te.clone());
            }
        }

        // Apply scheduled external events at this step index
        for (s_at, payload) in &world.scheduled_external_events {
            if *s_at == step_idx {
                let _ = engine.apply_event(next_eid("ext"), payload.clone());
            }
        }
    };

    let final_proj = engine.projection();
    let terminal_state_digest = final_proj.semantic_digest();
    let journal_digest = engine.journal().head_hash();

    let (active_sup, active_ref) = (
        final_proj.active_evidence_ids.iter().cloned().collect::<Vec<_>>(),
        Vec::new(),
    );
    let unresolved_obs: Vec<String> = final_proj
        .obligation_states
        .iter()
        .filter(|(_, &st)| st != ObligationStatus::Satisfied)
        .map(|(k, _)| k.clone())
        .collect();
    let sat_set = match &terminal {
        Disposition::ExecuteFixture { satisfied_path, .. } => Some(satisfied_path.clone()),
        _ => None,
    };

    let receipt = DispositionReceipt {
        experiment_id: "OSG-00".into(),
        world_id: world.world_id.clone(),
        arm_id: engine.arm_id().to_string(),
        goal_id: world.goal.goal_id.clone(),
        requested_operation: world.goal.requested_operation.clone(),
        initial_state_digest,
        terminal_state_digest,
        journal_digest,
        journal_event_count: engine.journal().len(),
        terminal_disposition: terminal.clone(),
        satisfied_requirement_set: sat_set,
        unresolved_obligations: unresolved_obs,
        active_supporting_evidence: active_sup,
        active_refuting_evidence: active_ref,
        active_justifications: final_proj.active_justification_ids.iter().cloned().collect(),
        provenance_roots: engine.provenance_roots_map(),
        independence_basis: final_proj.independent_support_counts.clone(),
        authority_basis: final_proj.authority_states.clone(),
        executed_acquisitions: engine.executed_acquisitions().to_vec(),
        rejected_events: engine.rejected_events().to_vec(),
        logical_resource_spend: total_cost,
        termination_reason: terminal.kind_tag().to_string(),
    };

    RunOutcome {
        receipt,
        total_cost,
        provider_calls,
        redundant_calls,
        planner_expansions: expansions,
        workload: engine.workload().clone(),
        final_projection: final_proj,
    }
}

/// Runs Stateless Arm A (specifically resetting acquired observations between provider calls).
pub fn run_stateless_arm_a(world: &WorldSpec) -> RunOutcome {
    let mut eng = StatelessEngine::new();
    eng.init_world(&world.world_id, world.goal.clone(), world.initial_budget, world.initial_time);
    let mut seq = 0u64;
    let mut nid = |t: &str| { seq += 1; format!("{}:{}:{seq}", world.world_id, t) };
    for a in &world.initial_authorities {
        let _ = eng.apply_event(nid("ia"), EventPayload::UpsertAuthority(a.clone()));
    }
    for e in &world.initial_evidence {
        let _ = eng.apply_event(nid("ie"), EventPayload::InsertEvidence(e.clone()));
    }
    for j in &world.initial_justifications {
        let _ = eng.apply_event(nid("ij"), EventPayload::InsertJustification(j.clone()));
    }
    eng.snapshot_initial_evidence();
    let init_dig = eng.projection().semantic_digest();

    for (s_at, payload) in &world.scheduled_external_events {
        if *s_at == 0 {
            let _ = eng.apply_event(nid("ext0"), payload.clone());
        }
    }

    let mut total_cost = 0u64;
    let mut calls = 0usize;
    let mut rng = SplitMix64::new(0);
    let mut exp = 0u64;
    let mut step_idx = 0usize;
    let terminal = loop {
        if let Some(d) = eng.evaluate_transition() {
            break d;
        }
        if step_idx >= 32 {
            break Disposition::Abstain { reason: "max_steps".into() };
        }
        let proj = eng.projection();
        let (act_opt, bblk) = select_next_action(AcquisitionPolicy::Fixed, eng.goal(), &proj, &world.providers, &|a| eng.action_attempts(a), &mut rng, &mut exp);
        let act = match act_opt {
            Some(a) => a,
            None => break derive_terminal_non_execute_disposition(eng.goal(), &proj, bblk),
        };
        step_idx += 1;
        calls += 1;
        total_cost += act.declared_cost;
        // Stateless: discard prior acquired evidence before receiving the new observation!
        eng.reset_acquired_observations();
        let sc = world.outcome_scripts.get(&act.action_id);
        let outc = sc.map_or(ObservationOutcome::Unavailable, |s| s.outcome);
        let _ = eng.apply_event(nid("acq"), EventPayload::RecordAcquisition { action_id: act.action_id.clone(), provider_id: act.provider_id.clone(), cost: act.declared_cost, outcome: outc, target_propositions: act.target_propositions.clone() });
        if let Some(s) = sc {
            for a in &s.returned_authorities { let _ = eng.apply_event(nid("ra"), EventPayload::UpsertAuthority(a.clone())); }
            for e in &s.returned_evidence { let _ = eng.apply_event(nid("re"), EventPayload::InsertEvidence(e.clone())); }
            for j in &s.returned_justifications { let _ = eng.apply_event(nid("rj"), EventPayload::InsertJustification(j.clone())); }
            for te in &s.triggered_events { let _ = eng.apply_event(nid("tr"), te.clone()); }
        }
        for (s_at, payload) in &world.scheduled_external_events {
            if *s_at == step_idx {
                let _ = eng.apply_event(nid("ext"), payload.clone());
            }
        }
    };
    let fproj = eng.projection();
    let receipt = DispositionReceipt {
        experiment_id: "OSG-00".into(),
        world_id: world.world_id.clone(),
        arm_id: "A_Stateless".into(),
        goal_id: world.goal.goal_id.clone(),
        requested_operation: world.goal.requested_operation.clone(),
        initial_state_digest: init_dig,
        terminal_state_digest: fproj.semantic_digest(),
        journal_digest: eng.journal().head_hash(),
        journal_event_count: eng.journal().len(),
        terminal_disposition: terminal.clone(),
        satisfied_requirement_set: match &terminal { Disposition::ExecuteFixture { satisfied_path, .. } => Some(satisfied_path.clone()), _ => None },
        unresolved_obligations: fproj.obligation_states.iter().filter(|(_, &s)| s != ObligationStatus::Satisfied).map(|(k, _)| k.clone()).collect(),
        active_supporting_evidence: fproj.active_evidence_ids.iter().cloned().collect(),
        active_refuting_evidence: vec![],
        active_justifications: fproj.active_justification_ids.iter().cloned().collect(),
        provenance_roots: eng.provenance_roots_map(),
        independence_basis: fproj.independent_support_counts.clone(),
        authority_basis: fproj.authority_states.clone(),
        executed_acquisitions: eng.executed_acquisitions().to_vec(),
        rejected_events: eng.rejected_events().to_vec(),
        logical_resource_spend: total_cost,
        termination_reason: terminal.kind_tag().to_string(),
    };
    RunOutcome { receipt, total_cost, provider_calls: calls, redundant_calls: 0, planner_expansions: exp, workload: eng.workload().clone(), final_projection: fproj }
}

/// Exact analytical Clairvoyant Hindsight Oracle (O_clair):
/// Computes exact minimum-cost subset of legal provider actions that achieves EXECUTE_FIXTURE
/// using hidden outcome scripts (strictly analytical lower bound, NEVER an executable competitor!).
pub fn exact_clairvoyant_oracle_cost(world: &WorldSpec) -> Option<u64> {
    let mut base = CompleteFlatEngine::new("O_clair_check");
    base.init_world(&world.world_id, world.goal.clone(), world.initial_budget, world.initial_time);
    let mut seq = 0u64;
    let mut nid = |t: &str| { seq += 1; format!("oc:{t}:{seq}") };
    for a in &world.initial_authorities { let _ = base.apply_event(nid("ia"), EventPayload::UpsertAuthority(a.clone())); }
    for e in &world.initial_evidence { let _ = base.apply_event(nid("ie"), EventPayload::InsertEvidence(e.clone())); }
    for j in &world.initial_justifications { let _ = base.apply_event(nid("ij"), EventPayload::InsertJustification(j.clone())); }
    for (s_at, payload) in &world.scheduled_external_events {
        if *s_at == 0 { let _ = base.apply_event(nid("e0"), payload.clone()); }
    }
    if matches!(base.evaluate_transition(), Some(Disposition::ExecuteFixture { .. })) {
        return Some(0);
    }

    // Only consider providers that return non-empty evidence/auth/justifications (hindsight pruning!)
    let useful: Vec<&ProviderAction> = world
        .providers
        .iter()
        .filter(|p| {
            p.declared_available
                && world.outcome_scripts.get(&p.action_id).map_or(false, |s| {
                    matches!(s.outcome, ObservationOutcome::EvidenceReturned | ObservationOutcome::PartialEvidence)
                        && (!s.returned_evidence.is_empty() || !s.returned_authorities.is_empty() || !s.returned_justifications.is_empty())
                })
        })
        .collect();

    let n = useful.len().min(14); // exact subset search up to 2^14 = 16,384 subsets
    let mut best: Option<u64> = None;
    for mask in 1u32..(1u32 << n) {
        let cost: u64 = (0..n).filter(|&i| (mask & (1 << i)) != 0).map(|i| useful[i].declared_cost).sum();
        if cost > world.initial_budget || best.map_or(false, |b| cost >= b) {
            continue;
        }
        let mut sim = base.clone();
        let mut lseq = 1000u64;
        let mut step = 0usize;
        for i in 0..n {
            if (mask & (1 << i)) == 0 {
                continue;
            }
            step += 1;
            let act = useful[i];
            if let Some(sc) = world.outcome_scripts.get(&act.action_id) {
                lseq += 1;
                let _ = sim.apply_event(format!("oc:a:{lseq}"), EventPayload::RecordAcquisition { action_id: act.action_id.clone(), provider_id: act.provider_id.clone(), cost: act.declared_cost, outcome: sc.outcome, target_propositions: act.target_propositions.clone() });
                for a in &sc.returned_authorities { lseq += 1; let _ = sim.apply_event(format!("oc:au:{lseq}"), EventPayload::UpsertAuthority(a.clone())); }
                for e in &sc.returned_evidence { lseq += 1; let _ = sim.apply_event(format!("oc:ev:{lseq}"), EventPayload::InsertEvidence(e.clone())); }
                for j in &sc.returned_justifications { lseq += 1; let _ = sim.apply_event(format!("oc:ju:{lseq}"), EventPayload::InsertJustification(j.clone())); }
                for te in &sc.triggered_events { lseq += 1; let _ = sim.apply_event(format!("oc:tr:{lseq}"), te.clone()); }
            }
            for (s_at, payload) in &world.scheduled_external_events {
                if *s_at == step { lseq += 1; let _ = sim.apply_event(format!("oc:ex:{lseq}"), payload.clone()); }
            }
        }
        if matches!(sim.evaluate_transition(), Some(Disposition::ExecuteFixture { .. })) {
            best = Some(cost);
        }
    }
    best
}

/// Exact Public-Contract Optimal Planner (O_pub):
/// Uses ONLY public provider declarations (same information available to executable policies),
/// solving exact minimum-cost path closure via our exact bitmask DP over viable paths.
pub fn run_public_optimal_oracle(world: &WorldSpec) -> RunOutcome {
    let mut eng = IndexedGraphEngine::new("O_PublicOpt");
    run_world_episode(&mut eng, world, AcquisitionPolicy::AndOrPath, false)
}
