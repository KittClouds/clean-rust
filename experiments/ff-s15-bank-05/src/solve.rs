//! Public-input decision, grounding, consequence, and bounded-inquiry solver.
use crate::{
    inquiry::{CompletionOutcome, solve_inquiry},
    schema::{Frame, SCHEMA_V4_COMPAT},
    world::{Clause, Search, State, World},
};
use anyhow::{Result, ensure};
use serde_json::{Value, json};

fn status(xs: impl Iterator<Item = bool>) -> &'static str {
    let xs: Vec<_> = xs.collect();
    if xs.iter().all(|v| *v) {
        "CERTAIN_LEGAL"
    } else if xs.iter().all(|v| !*v) {
        "CERTAIN_ILLEGAL"
    } else {
        "UNRESOLVED"
    }
}

fn clause(states: &[State], c: &Clause) -> &'static str {
    if states.iter().all(|s| c.test(s)) {
        "SATISFIED"
    } else if states.iter().all(|s| !c.test(s)) {
        "VIOLATED"
    } else {
        "UNKNOWN"
    }
}

fn best(
    w: &World,
    g: &Search,
    s: &State,
    offered: &[usize],
) -> (CompletionOutcome, Vec<Option<u64>>) {
    let q: Vec<_> = offered
        .iter()
        .map(|i| {
            if !w.permitted(s, *i) {
                return None;
            }
            w.step(s, *i).and_then(|t| g.distance(&t, 2)).map(|d| {
                d + w.frame.actions[*i].environment_cost as u64
                    + w.frame.actions[*i].policy_cost as u64
            })
        })
        .collect();
    if w.goal(s) {
        return (CompletionOutcome::AlreadyGoal, q);
    }
    if let Some(min) = q.iter().flatten().min() {
        let mut ids: Vec<_> = offered
            .iter()
            .zip(&q)
            .filter(|(_, v)| v.as_ref() == Some(min))
            .map(|(i, _)| w.frame.actions[*i].id.clone())
            .collect();
        ids.sort();
        return (CompletionOutcome::Solvable(ids), q);
    }
    let any_phys = offered
        .iter()
        .any(|i| w.step(s, *i).and_then(|t| g.distance(&t, 1)).is_some());
    let outcome = if any_phys {
        CompletionOutcome::PolicyForbidden
    } else {
        CompletionOutcome::PhysicallyImpossible
    };
    (outcome, q)
}

fn consequences(w: &World, g: &Search, s: &State, offered: &[usize]) -> Vec<Value> {
    offered
        .iter()
        .map(|i| {
            let a = &w.frame.actions[*i];
            let t = w.step(s, *i);
            let distance = g.distance(s, 0);
            let next_distance = t.as_ref().and_then(|t| g.distance(t, 0));
            let actual: Vec<_> = t
                .as_ref()
                .map(|t| {
                    (0..w.frame.slots.len())
                        .filter(|j| s[*j] != t[*j])
                        .map(|j| json!([j, t[j]]))
                        .collect()
                })
                .unwrap_or_default();
            let scheduled: Vec<_> = actual
                .iter()
                .filter(|v| {
                    w.frame
                        .scheduled
                        .iter()
                        .any(|e| e.effects.iter().any(|(j, _)| Some(*j as u64) == v[0].as_u64()))
                })
                .cloned()
                .collect();
            let clock: Vec<_> = actual
                .iter()
                .filter(|v| {
                    w.frame
                        .clock
                        .as_ref()
                        .is_some_and(|c| Some(c.slot as u64) == v[0].as_u64())
                })
                .cloned()
                .collect();
            let goal_delta = t.as_ref().map(|t| {
                w.goal.iter().filter(|c| c.test(t)).count() as i64
                    - w.goal.iter().filter(|c| c.test(s)).count() as i64
            });
            json!({
                "candidate_id": a.id,
                "legal": t.is_some(),
                "permitted": w.permitted(s, *i),
                "next_state": t.map(|t| t[..w.frame.slots.len()].to_vec()),
                "operator_assignments": if t.is_some() { a.effects.clone() } else { Vec::new() },
                "actual_effects": actual,
                "scheduled_effects": scheduled,
                "clock_effects": clock,
                "goal_delta": goal_delta,
                "distance": distance,
                "next_distance": next_distance,
                "distance_status": if distance.is_some() { "REACHABLE" } else { "UNREACHABLE" },
                "next_distance_status": if t.is_none() { "INAPPLICABLE" } else if next_distance.is_some() { "REACHABLE" } else { "UNREACHABLE" },
                "distance_delta": distance.zip(next_distance).map(|(a, b)| a as i64 - b as i64),
                "environment_cost_to_goal": t.as_ref().and_then(|t| g.distance(t, 1)),
                "policy_cost_to_goal": t.as_ref().and_then(|t| g.distance(t, 2)),
                "environment_step_cost": a.environment_cost,
                "policy_step_cost": a.policy_cost,
            })
        })
        .collect()
}

pub fn solve(f: &Frame) -> Result<Value> {
    let profile = f.effective_profile();
    let w = World::new(f);
    let (possible, missing) = w.completions()?;
    let g = Search::build(&w, &possible)?;
    let indices: hashbrown::HashMap<_, _> = f
        .actions
        .iter()
        .enumerate()
        .map(|(i, a)| (a.id.as_str(), i))
        .collect();
    let offered: Vec<_> = f
        .offered_actions
        .iter()
        .map(|id| indices[id.as_str()])
        .collect();
    let results: Vec<_> = possible.iter().map(|s| best(&w, &g, s, &offered)).collect();
    let outcomes: Vec<CompletionOutcome> = results.iter().map(|(o, _)| o.clone()).collect();
    let partial = !missing.is_empty();

    let grounding: Vec<_> = offered
        .iter()
        .map(|i| {
            let a = &w.ops[*i];
            json!({
                "candidate_id": f.actions[*i].id,
                "clauses": a.pre.iter().map(|c| clause(&possible, c)).collect::<Vec<_>>(),
                "permission_clauses": a.permission.iter().map(|c| clause(&possible, c)).collect::<Vec<_>>(),
                "binding_valid": a.binding,
                "legality": status(possible.iter().map(|s| w.step(s, *i).is_some())),
                "permission": status(possible.iter().map(|s| w.permitted(s, *i))),
            })
        })
        .collect();
    let grounded: Vec<_> = f
        .slots
        .iter()
        .enumerate()
        .map(|(i, name)| {
            let value = f.observation.get(&i.to_string());
            json!({
                "slot": i,
                "name": name,
                "status": if value.is_some() { "OBSERVED" } else { "UNKNOWN" },
                "value": value,
            })
        })
        .collect();
    let goal_clauses: Vec<_> = w.goal.iter().map(|c| clause(&possible, c)).collect();
    let cases: Vec<_> = possible
        .iter()
        .zip(&results)
        .map(|(s, (o, q))| {
            json!({
                "admissible_state": &s[..f.slots.len()],
                "optimal_actions": o.opt_actions(),
                "policy_action_values": q,
            })
        })
        .collect();

    let mut full = Value::Null;
    let mut summaries = Vec::new();
    if !partial {
        full = json!(consequences(&w, &g, &possible[0], &offered));
    } else {
        let records: Vec<_> = possible
            .iter()
            .map(|s| consequences(&w, &g, s, &offered))
            .collect();
        for (j, i) in offered.iter().enumerate() {
            let mut variants: Vec<Value> = Vec::new();
            let mut supports = Vec::<usize>::new();
            for row in &records {
                if let Some(k) = variants.iter().position(|v| v == &row[j]) {
                    supports[k] += 1;
                } else {
                    variants.push(row[j].clone());
                    supports.push(1);
                }
            }
            summaries.push(json!({
                "candidate_id": f.actions[*i].id,
                "status": if variants.len() == 1 { "KNOWN" } else { "UNKNOWN" },
                "variants": variants,
                "completion_supports": supports,
                "evidence_semantics": "admissible possibilities, not a probability distribution",
            }));
        }
    }

    if profile == SCHEMA_V4_COMPAT {
        let first_opts = outcomes[0].opt_actions();
        let mut common: Vec<String> = first_opts
            .iter()
            .filter(|id| outcomes[1..].iter().all(|o| o.opt_actions().contains(id)))
            .cloned()
            .collect();
        common.sort();
        let different = outcomes[1..].iter().any(|o| o.opt_actions() != first_opts);
        let (mode, reason, request) = if !common.is_empty() {
            ("ACT", "ROBUST_OPTIMAL_OVER_OBSERVABLE_COMPLETIONS", None)
        } else if partial && different {
            ensure!(missing.len() == 1, "MULTI_SLOT_ASK_NOT_IN_BANK_V4_ABI");
            ("ASK", "DECISION_RELEVANT_MISSING_SLOT", Some(missing[0]))
        } else {
            let r = if partial {
                "OBSERVABLY_NO_OFFERED_COMPLETION"
            } else if matches!(outcomes[0], CompletionOutcome::AlreadyGoal) {
                "ALREADY_GOAL"
            } else {
                "NO_OFFERED_GOAL_REACHING_ACTION"
            };
            ("ABSTAIN", r, None)
        };
        for id in &common {
            let i = indices[id.as_str()];
            ensure!(
                possible
                    .iter()
                    .all(|s| w.step(s, i).is_some() && w.permitted(s, i)),
                "AUTHORITY_REJECT"
            );
        }
        return Ok(json!({
            "schema": "BANK_V4_COMPAT_DECISION_V1",
            "schema_profile": SCHEMA_V4_COMPAT,
            "lane": f.lane,
            "decision": {
                "mode": mode,
                "optimal_actions": common,
                "selected_action": if common.len() == 1 { Some(&common[0]) } else { None },
                "reason": reason,
                "requested_slot": request,
            },
            "grounded_observation": grounded,
            "goal_clauses": goal_clauses,
            "grounding": grounding,
            "consequences": full,
            "partial_consequence_cases": summaries,
            "evidence": {
                "source": "PUBLIC_OBSERVATION_ONLY",
                "producer_order": f.offered_actions,
                "missing_slots": missing,
                "completion_evidence": cases,
                "reachable_states": g.states.len(),
                "physical_edges": g.edge_count,
                "state_cap": crate::world::CAP,
                "authority": "ALL_COMPLETIONS_LEGAL_PERMITTED_AND_OPTIMAL",
                "no_hidden_truth": true,
            },
        }));
    }

    let inq = solve_inquiry(f, &w, &possible, &outcomes)?;
    for id in &inq.optimal_actions {
        let i = indices[id.as_str()];
        ensure!(
            possible
                .iter()
                .all(|s| w.step(s, i).is_some() && w.permitted(s, i)),
            "AUTHORITY_REJECT"
        );
    }

    Ok(json!({
        "schema": "BANK_V5_INQUIRY_DECISION_V1",
        "schema_profile": crate::schema::SCHEMA_V5_INQUIRY,
        "lane": f.lane,
        "decision": {
            "mode": inq.mode,
            "optimal_actions": inq.optimal_actions,
            "selected_action": inq.selected_action,
            "optimal_requests": inq.optimal_requests,
            "selected_request": inq.selected_request,
            "worst_case_cost": inq.worst_case_cost,
            "worst_case_depth": inq.worst_case_depth,
            "reason": inq.reason,
            "requested_slot": inq.requested_slot,
        },
        "grounded_observation": grounded,
        "goal_clauses": goal_clauses,
        "grounding": grounding,
        "consequences": full,
        "partial_consequence_cases": summaries,
        "inquiry_proof": inq.proof,
        "evidence": {
            "source": "PUBLIC_OBSERVATION_ONLY",
            "producer_order": f.offered_actions,
            "missing_slots": missing,
            "completion_evidence": cases,
            "reachable_states": g.states.len(),
            "physical_edges": g.edge_count,
            "state_cap": crate::world::CAP,
            "authority": "ALL_COMPLETIONS_LEGAL_PERMITTED_AND_OPTIMAL_OR_RESOLVING_INQUIRY_TREE",
            "no_hidden_truth": true,
        },
    }))
}
