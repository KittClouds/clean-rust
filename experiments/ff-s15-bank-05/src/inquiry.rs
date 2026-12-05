//! Bounded inquiry solver: Pareto-nondominated (cost, depth) frontier DP.
use crate::{
    schema::{Frame, RequestBinding, RequestSpec},
    world::{State, World, clauses},
};
use anyhow::{Result, bail, ensure};
use hashbrown::HashMap;
use serde_json::{Value, json};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FrontierPoint {
    pub cost: u32,
    pub depth: u32,
    pub first_reqs: Vec<usize>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum CompletionOutcome {
    AlreadyGoal,
    Solvable(Vec<String>),
    PhysicallyImpossible,
    PolicyForbidden,
}

impl CompletionOutcome {
    pub fn opt_actions(&self) -> &[String] {
        match self {
            CompletionOutcome::Solvable(v) => v,
            _ => &[],
        }
    }
    pub fn is_empty(&self) -> bool {
        !matches!(self, CompletionOutcome::Solvable(v) if !v.is_empty())
    }
}

pub fn eval_reply(req: &RequestSpec, s: &State) -> Result<u8> {
    match &req.binding {
        RequestBinding::SlotValue { slot } => Ok(s[*slot]),
        RequestBinding::SlotMap { slot, mapping } => {
            let key = s[*slot].to_string();
            mapping
                .get(&key)
                .copied()
                .ok_or_else(|| anyhow::anyhow!("MISSING_SLOT_MAP_KEY"))
        }
        RequestBinding::Predicate { clauses: cs, .. } => {
            let compiled = clauses(cs);
            Ok(u8::from(compiled.iter().all(|c| c.test(s))))
        }
        RequestBinding::CaseTable { slots, table } => {
            for (k, v) in table {
                if k.iter().enumerate().all(|(idx, val)| s[slots[idx]] == *val) {
                    return Ok(*v);
                }
            }
            bail!("INCOMPLETE_CASE_TABLE")
        }
    }
}

pub fn req_permitted(req: &RequestSpec, completions: &[State], belief: &[usize]) -> bool {
    if req.permission.is_empty() {
        return true;
    }
    let cs = clauses(&req.permission);
    belief
        .iter()
        .all(|&idx| cs.iter().all(|c| c.test(&completions[idx])))
}

#[derive(Clone, Hash, PartialEq, Eq)]
struct BeliefKey(Vec<u64>);

fn belief_key(indices: &[usize], words: usize) -> BeliefKey {
    let mut w = vec![0u64; words];
    for &i in indices {
        w[i / 64] |= 1u64 << (i % 64);
    }
    BeliefKey(w)
}

pub enum LeafStatus {
    CommonAct(Vec<String>),
    UnanimousNoAction(&'static str),
    Unresolved,
}

pub fn inspect_belief(outcomes: &[CompletionOutcome], belief: &[usize]) -> LeafStatus {
    if belief.is_empty() {
        return LeafStatus::UnanimousNoAction("EMPTY_BELIEF");
    }
    let first = outcomes[belief[0]].opt_actions();
    if !first.is_empty() {
        let mut common: Vec<String> = first
            .iter()
            .filter(|id| {
                belief[1..]
                    .iter()
                    .all(|&idx| outcomes[idx].opt_actions().contains(id))
            })
            .cloned()
            .collect();
        common.sort();
        if !common.is_empty() {
            return LeafStatus::CommonAct(common);
        }
    }
    if belief.iter().all(|&idx| outcomes[idx].is_empty()) {
        let all_goal = belief
            .iter()
            .all(|&idx| matches!(outcomes[idx], CompletionOutcome::AlreadyGoal));
        if all_goal {
            return LeafStatus::UnanimousNoAction("ALREADY_GOAL");
        }
        let any_goal = belief
            .iter()
            .any(|&idx| matches!(outcomes[idx], CompletionOutcome::AlreadyGoal));
        if any_goal {
            return LeafStatus::UnanimousNoAction("MIXED_NO_ACTION_OUTCOMES");
        }
        let all_phys_imp = belief
            .iter()
            .all(|&idx| matches!(outcomes[idx], CompletionOutcome::PhysicallyImpossible));
        if all_phys_imp {
            return LeafStatus::UnanimousNoAction("PHYSICALLY_IMPOSSIBLE_OFFERED_GOAL");
        }
        let all_pol_forb = belief
            .iter()
            .all(|&idx| matches!(outcomes[idx], CompletionOutcome::PolicyForbidden));
        if all_pol_forb {
            return LeafStatus::UnanimousNoAction("POLICY_FORBIDDEN_OFFERED_GOAL");
        }
        return LeafStatus::UnanimousNoAction("NO_OFFERED_GOAL_REACHING_ACTION");
    }
    LeafStatus::Unresolved
}

fn pareto_merge(mut raw: Vec<(u32, u32, usize)>) -> Vec<FrontierPoint> {
    if raw.is_empty() {
        return Vec::new();
    }
    raw.sort_unstable();
    let mut out: Vec<FrontierPoint> = Vec::new();
    let mut best_depth = u32::MAX;
    for (cost, depth, req_idx) in raw {
        if let Some(last) = out.last_mut()
            && last.cost == cost
            && last.depth == depth
        {
            if last.first_reqs.last() != Some(&req_idx) {
                last.first_reqs.push(req_idx);
            }
            continue;
        }
        if depth < best_depth {
            best_depth = depth;
            out.push(FrontierPoint {
                cost,
                depth,
                first_reqs: vec![req_idx],
            });
        }
    }
    out
}

fn combine_children(q_cost: u32, child_frontiers: &[&[FrontierPoint]]) -> Vec<(u32, u32)> {
    let mut min_c = 0u32;
    let mut cand_costs = Vec::new();
    for cf in child_frontiers {
        if cf.is_empty() {
            return Vec::new();
        }
        min_c = min_c.max(cf[0].cost);
        for pt in *cf {
            cand_costs.push(pt.cost);
        }
    }
    cand_costs.retain(|&c| c >= min_c);
    cand_costs.sort_unstable();
    cand_costs.dedup();
    let mut pts = Vec::with_capacity(cand_costs.len());
    for mc in cand_costs {
        let mut md = 0u32;
        for cf in child_frontiers {
            // cf is sorted by cost asc, depth desc; pick last entry with cost <= mc.
            let mut d_best = u32::MAX;
            for pt in *cf {
                if pt.cost <= mc {
                    d_best = pt.depth;
                } else {
                    break;
                }
            }
            md = md.max(d_best);
        }
        pts.push((q_cost + mc, 1 + md));
    }
    pts
}

struct SolverCtx<'a> {
    completions: &'a [State],
    outcomes: &'a [CompletionOutcome],
    requests: &'a [RequestSpec],
    replies: &'a [Vec<u8>], // [req_idx][comp_idx]
    words: usize,
    check_permission: bool,
    memo: HashMap<BeliefKey, Vec<FrontierPoint>>,
}

impl<'a> SolverCtx<'a> {
    fn frontier(&mut self, belief: &[usize]) -> Vec<FrontierPoint> {
        let key = belief_key(belief, self.words);
        if let Some(cached) = self.memo.get(&key) {
            return cached.clone();
        }
        let res = match inspect_belief(self.outcomes, belief) {
            LeafStatus::CommonAct(_) | LeafStatus::UnanimousNoAction(_) => {
                vec![FrontierPoint {
                    cost: 0,
                    depth: 0,
                    first_reqs: Vec::new(),
                }]
            }
            LeafStatus::Unresolved => {
                let mut raw = Vec::new();
                for (q_idx, req) in self.requests.iter().enumerate() {
                    if self.check_permission && !req_permitted(req, self.completions, belief) {
                        continue;
                    }
                    let mut groups: BTreeBuckets = BTreeBuckets::new();
                    for &c_idx in belief {
                        groups.push(self.replies[q_idx][c_idx], c_idx);
                    }
                    if groups.len() < 2 {
                        continue; // Non-splitting request discarded.
                    }
                    let mut child_frontiers = Vec::with_capacity(groups.len());
                    let mut ok = true;
                    for (_r, sub) in groups.buckets {
                        let cf = self.frontier(&sub);
                        if cf.is_empty() {
                            ok = false;
                            break;
                        }
                        child_frontiers.push(cf);
                    }
                    if !ok {
                        continue;
                    }
                    let refs: Vec<&[FrontierPoint]> =
                        child_frontiers.iter().map(Vec::as_slice).collect();
                    for (c, d) in combine_children(req.cost, &refs) {
                        raw.push((c, d, q_idx));
                    }
                }
                pareto_merge(raw)
            }
        };
        self.memo.insert(key, res.clone());
        res
    }

    fn build_witness(
        &self,
        belief: &[usize],
        max_cost: u32,
        max_depth: u32,
        acc_cost: u32,
        acc_depth: u32,
    ) -> Value {
        match inspect_belief(self.outcomes, belief) {
            LeafStatus::CommonAct(acts) => json!({
                "kind": "LEAF_ACT",
                "optimal_actions": acts,
                "cost": acc_cost,
                "depth": acc_depth,
                "completions": belief.len(),
            }),
            LeafStatus::UnanimousNoAction(reason) => json!({
                "kind": "LEAF_ABSTAIN",
                "reason": reason,
                "cost": acc_cost,
                "depth": acc_depth,
                "completions": belief.len(),
            }),
            LeafStatus::Unresolved => {
                let key = belief_key(belief, self.words);
                let f = &self.memo[&key];
                let pt = f
                    .iter()
                    .find(|p| p.cost <= max_cost && p.depth <= max_depth)
                    .expect("witness point must exist");
                let q_idx = pt.first_reqs[0];
                let req = &self.requests[q_idx];
                let mut groups = BTreeBuckets::new();
                for &c_idx in belief {
                    groups.push(self.replies[q_idx][c_idx], c_idx);
                }
                let mut branches = serde_json::Map::new();
                for (r_val, sub) in groups.buckets {
                    let child = self.build_witness(
                        &sub,
                        max_cost - req.cost,
                        max_depth - 1,
                        acc_cost + req.cost,
                        acc_depth + 1,
                    );
                    branches.insert(r_val.to_string(), child);
                }
                json!({
                    "kind": "QUERY",
                    "request_id": req.id,
                    "request_cost": req.cost,
                    "branches": branches,
                })
            }
        }
    }
}

struct BTreeBuckets {
    buckets: Vec<(u8, Vec<usize>)>,
}

impl BTreeBuckets {
    fn new() -> Self {
        Self {
            buckets: Vec::new(),
        }
    }
    fn len(&self) -> usize {
        self.buckets.len()
    }
    fn push(&mut self, reply: u8, c_idx: usize) {
        for (r, v) in &mut self.buckets {
            if *r == reply {
                v.push(c_idx);
                return;
            }
        }
        self.buckets.push((reply, vec![c_idx]));
        self.buckets.sort_by_key(|(r, _)| *r);
    }
}

pub struct InquiryDecision {
    pub mode: &'static str,
    pub optimal_actions: Vec<String>,
    pub selected_action: Option<String>,
    pub optimal_requests: Vec<String>,
    pub selected_request: Option<String>,
    pub worst_case_cost: Option<u32>,
    pub worst_case_depth: Option<u32>,
    pub reason: &'static str,
    pub requested_slot: Option<usize>,
    pub proof: Value,
}

pub fn solve_inquiry(
    f: &Frame,
    _w: &World,
    completions: &[State],
    outcomes: &[CompletionOutcome],
) -> Result<InquiryDecision> {
    let requests = f.requests.as_deref().unwrap_or(&[]);
    let budget = f.budget.unwrap_or(0);
    let depth_cap = f.depth_cap.unwrap_or(0);

    let mut replies = Vec::with_capacity(requests.len());
    for req in requests {
        let mut r_vec = Vec::with_capacity(completions.len());
        for s in completions {
            let rv = eval_reply(req, s)?;
            ensure!(req.reply_domain.contains(&rv), "REPLY_OUTSIDE_DOMAIN");
            r_vec.push(rv);
        }
        replies.push(r_vec);
    }

    let root_belief: Vec<usize> = (0..completions.len()).collect();
    let per_comp_proof: Vec<Value> = completions
        .iter()
        .zip(outcomes)
        .map(|(s, o)| {
            let (kind, acts) = match o {
                CompletionOutcome::AlreadyGoal => ("ALREADY_GOAL", &[][..]),
                CompletionOutcome::Solvable(v) => ("SOLVABLE", v.as_slice()),
                CompletionOutcome::PhysicallyImpossible => ("PHYSICALLY_IMPOSSIBLE", &[][..]),
                CompletionOutcome::PolicyForbidden => ("POLICY_FORBIDDEN", &[][..]),
            };
            json!({
                "state": &s[..f.slots.len()],
                "outcome": kind,
                "optimal_actions": acts,
            })
        })
        .collect();

    match inspect_belief(outcomes, &root_belief) {
        LeafStatus::CommonAct(acts) => {
            let selected = if acts.len() == 1 {
                Some(acts[0].clone())
            } else {
                None
            };
            return Ok(InquiryDecision {
                mode: "ACT",
                optimal_actions: acts,
                selected_action: selected,
                optimal_requests: Vec::new(),
                selected_request: None,
                worst_case_cost: Some(0),
                worst_case_depth: Some(0),
                reason: "ROBUST_OPTIMAL_OVER_OBSERVABLE_COMPLETIONS",
                requested_slot: None,
                proof: json!({
                    "num_completions": completions.len(),
                    "per_completion_optima": per_comp_proof,
                    "pareto_frontier": [[0, 0]],
                    "candidate_requests_checked": [],
                }),
            });
        }
        LeafStatus::UnanimousNoAction(reason) => {
            return Ok(InquiryDecision {
                mode: "ABSTAIN",
                optimal_actions: Vec::new(),
                selected_action: None,
                optimal_requests: Vec::new(),
                selected_request: None,
                worst_case_cost: None,
                worst_case_depth: None,
                reason,
                requested_slot: None,
                proof: json!({
                    "num_completions": completions.len(),
                    "per_completion_optima": per_comp_proof,
                    "pareto_frontier": [[0, 0]],
                    "candidate_requests_checked": [],
                }),
            });
        }
        LeafStatus::Unresolved => {}
    }

    let words = completions.len().div_ceil(64);
    let mut ctx = SolverCtx {
        completions,
        outcomes,
        requests,
        replies: &replies,
        words,
        check_permission: true,
        memo: HashMap::new(),
    };
    let frontier = ctx.frontier(&root_belief);

    let mut req_audit = Vec::with_capacity(requests.len());
    for (q_idx, req) in requests.iter().enumerate() {
        let mut groups = BTreeBuckets::new();
        for &c_idx in &root_belief {
            groups.push(replies[q_idx][c_idx], c_idx);
        }
        let permitted = req_permitted(req, completions, &root_belief);
        let splits = groups.len() >= 2;
        let status = if !splits {
            "NON_SPLITTING"
        } else if !permitted {
            "UNPERMITTED"
        } else if req.cost > budget {
            "UNAFFORDABLE"
        } else if depth_cap == 0 {
            "DEPTH_CAP_ZERO"
        } else {
            "EVALUATED"
        };
        let partition: Vec<Value> = groups
            .buckets
            .iter()
            .map(|(rv, sub)| json!({"reply": rv, "count": sub.len()}))
            .collect();
        req_audit.push(json!({
            "request_id": req.id,
            "cost": req.cost,
            "permitted": permitted,
            "splits": splits,
            "status": status,
            "partition": partition,
        }));
    }

    let frontier_json: Vec<[u32; 2]> = frontier.iter().map(|p| [p.cost, p.depth]).collect();

    if let Some(best) = frontier
        .iter()
        .find(|p| p.cost <= budget && p.depth <= depth_cap)
    {
        let mut opt_reqs: Vec<String> = best
            .first_reqs
            .iter()
            .map(|&idx| requests[idx].id.clone())
            .collect();
        opt_reqs.sort();
        opt_reqs.dedup();
        let selected_req = if opt_reqs.len() == 1 {
            Some(opt_reqs[0].clone())
        } else {
            None
        };
        let requested_slot = selected_req.as_ref().and_then(|id| {
            requests
                .iter()
                .find(|r| &r.id == id)
                .and_then(|r| match r.binding {
                    RequestBinding::SlotValue { slot } => Some(slot),
                    _ => None,
                })
        });
        let witness = ctx.build_witness(&root_belief, best.cost, best.depth, 0, 0);
        return Ok(InquiryDecision {
            mode: "ASK",
            optimal_actions: Vec::new(),
            selected_action: None,
            optimal_requests: opt_reqs,
            selected_request: selected_req,
            worst_case_cost: Some(best.cost),
            worst_case_depth: Some(best.depth),
            reason: "BOUNDED_INQUIRY_MIN_WORST_CASE_COST_DEPTH",
            requested_slot,
            proof: json!({
                "num_completions": completions.len(),
                "per_completion_optima": per_comp_proof,
                "pareto_frontier": frontier_json,
                "candidate_requests_checked": req_audit,
                "witness_tree": witness,
            }),
        });
    }

    // No permitted resolving tree within (budget, depth_cap). Classify reason deterministically.
    let any_splitting = requests.iter().enumerate().any(|(q_idx, _)| {
        let first_r = replies[q_idx][0];
        replies[q_idx][1..].iter().any(|&r| r != first_r)
    });
    let reason = if !any_splitting {
        "NO_SPLITTING_REQUESTS_AVAILABLE"
    } else if frontier.is_empty() {
        let mut unperm_ctx = SolverCtx {
            completions,
            outcomes,
            requests,
            replies: &replies,
            words,
            check_permission: false,
            memo: HashMap::new(),
        };
        if unperm_ctx.frontier(&root_belief).is_empty() {
            "NO_RESOLVING_TREE_EXISTS"
        } else {
            "DECISIVE_REQUEST_BLOCKED_BY_POLICY"
        }
    } else {
        let budget_ok = frontier.iter().any(|p| p.cost <= budget);
        let depth_ok = frontier.iter().any(|p| p.depth <= depth_cap);
        if depth_ok && !budget_ok {
            "INSUFFICIENT_BUDGET"
        } else if budget_ok && !depth_ok {
            "DEPTH_CAP_EXCEEDED"
        } else {
            "BUDGET_AND_DEPTH_EXHAUSTED"
        }
    };

    Ok(InquiryDecision {
        mode: "ABSTAIN",
        optimal_actions: Vec::new(),
        selected_action: None,
        optimal_requests: Vec::new(),
        selected_request: None,
        worst_case_cost: None,
        worst_case_depth: None,
        reason,
        requested_slot: None,
        proof: json!({
            "num_completions": completions.len(),
            "per_completion_optima": per_comp_proof,
            "pareto_frontier": frontier_json,
            "candidate_requests_checked": req_audit,
        }),
    })
}
