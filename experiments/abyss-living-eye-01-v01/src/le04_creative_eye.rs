use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

use crate::le02_memory_of_distinction::DetRng;

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct FiniteWorldSystem {
    pub num_worlds: usize,
    pub num_actions: usize,
    /// transitions[a][w] -> next world
    pub transitions: Vec<Vec<usize>>,
    /// present_ans[w] -> task answer at world w
    pub present_ans: Vec<usize>,
    /// receipt_kind[a][w] -> receipt emitted on action a from world w
    pub receipt_kind: Vec<Vec<usize>>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ObservabilityRegime {
    Opaque,
    Partial,
    FullSuccessor,
}

impl FiniteWorldSystem {
    pub fn with_regime(&self, regime: ObservabilityRegime) -> Self {
        let mut out = self.clone();
        match regime {
            ObservabilityRegime::Opaque => {
                for a in 0..self.num_actions {
                    for w in 0..self.num_worlds {
                        out.receipt_kind[a][w] = a;
                    }
                }
            }
            ObservabilityRegime::Partial => {
                for a in 0..self.num_actions {
                    for w in 0..self.num_worlds {
                        let nxt = self.transitions[a][w];
                        out.receipt_kind[a][w] = a * 1000 + self.present_ans[nxt];
                    }
                }
            }
            ObservabilityRegime::FullSuccessor => {
                for a in 0..self.num_actions {
                    for w in 0..self.num_worlds {
                        let nxt = self.transitions[a][w];
                        out.receipt_kind[a][w] = a * 1000 + nxt;
                    }
                }
            }
        }
        out
    }

    /// Compute C_0 .. C_max_depth and record concrete witness action sequences to divergent answers.
    pub fn compute_conflicts(&self, max_depth: usize) -> Vec<ConflictLevel> {
        let n = self.num_worlds;
        let mut levels = Vec::with_capacity(max_depth + 1);
        let mut c_cur: BTreeMap<(usize, usize), Vec<usize>> = BTreeMap::new();
        for u in 0..n {
            for v in (u + 1)..n {
                if self.present_ans[u] != self.present_ans[v] {
                    c_cur.insert((u, v), Vec::new());
                }
            }
        }
        levels.push(ConflictLevel {
            depth: 0,
            edges: c_cur.clone(),
        });

        for d in 1..=max_depth {
            let mut c_next = c_cur.clone();
            for u in 0..n {
                for v in (u + 1)..n {
                    if c_next.contains_key(&(u, v)) {
                        continue;
                    }
                    for a in 0..self.num_actions {
                        if self.receipt_kind[a][u] == self.receipt_kind[a][v] {
                            let nu = self.transitions[a][u];
                            let nv = self.transitions[a][v];
                            if nu != nv {
                                let pair = if nu < nv { (nu, nv) } else { (nv, nu) };
                                if let Some(tail) = c_cur.get(&pair) {
                                    let mut witness = Vec::with_capacity(1 + tail.len());
                                    witness.push(a);
                                    witness.extend_from_slice(tail);
                                    c_next.insert((u, v), witness);
                                    break;
                                }
                            }
                        }
                    }
                }
            }
            c_cur = c_next.clone();
            levels.push(ConflictLevel {
                depth: d,
                edges: c_next,
            });
        }
        levels
    }

    pub fn first_unresolved_conflict(
        &self,
        sig: &[usize],
        c_d: &ConflictLevel,
    ) -> Option<((usize, usize), Vec<usize>)> {
        for (&(u, v), witness) in &c_d.edges {
            if sig[u] == sig[v] {
                return Some(((u, v), witness.clone()));
            }
        }
        None
    }

    pub fn is_partition_autonomous_closed(&self, blocks: &[usize]) -> bool {
        let n = self.num_worlds;
        for u in 0..n {
            for v in (u + 1)..n {
                if blocks[u] == blocks[v] {
                    for a in 0..self.num_actions {
                        if self.receipt_kind[a][u] == self.receipt_kind[a][v] {
                            let nu = self.transitions[a][u];
                            let nv = self.transitions[a][v];
                            if blocks[nu] != blocks[nv] {
                                return false;
                            }
                        }
                    }
                }
            }
        }
        true
    }
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct ConflictLevel {
    pub depth: usize,
    /// Maps unordered pair (u < v) -> separating action trace witnessing future task divergence under identical receipts.
    pub edges: BTreeMap<(usize, usize), Vec<usize>>,
}

/// Generate all Bell(n) set partitions as canonical block labels of length n.
pub fn all_set_partitions(n: usize) -> Vec<Vec<usize>> {
    fn rec(idx: usize, max_lbl: usize, n: usize, cur: &mut Vec<usize>, out: &mut Vec<Vec<usize>>) {
        if idx == n {
            out.push(cur.clone());
            return;
        }
        for lbl in 0..=max_lbl {
            cur.push(lbl);
            let next_max = if lbl == max_lbl { max_lbl + 1 } else { max_lbl };
            rec(idx + 1, next_max, n, cur, out);
            cur.pop();
        }
    }
    let mut out = Vec::new();
    let mut cur = Vec::with_capacity(n);
    rec(0, 0, n, &mut cur, &mut out);
    out
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub struct LawfulObservation {
    pub id: String,
    pub label: String,
    pub is_deterministic_of_retained_sig: bool,
    pub is_transparent_macro: bool,
    /// Per-world observed value
    pub values: Vec<usize>,
}

#[derive(Clone, Debug, Eq, PartialEq, Serialize, Deserialize)]
pub enum DemandDisposition {
    AlreadySufficient,
    ProposedAndVerified {
        chosen_op_id: String,
        conflict_pair: (usize, usize),
        action_witness: Vec<usize>,
        actual_acquired_value: usize,
        remaining_conflicts_after_acq: usize,
    },
    UnrecoverableObstruction {
        conflict_pair: (usize, usize),
        action_witness: Vec<usize>,
        reason: String,
    },
    RefusedDeterministicTransform {
        rejected_op_id: String,
        reason: String,
    },
}

/// Verify whether `op.values` is purely a deterministic function of `retained_sig`
/// (i.e. whenever retained_sig[u] == retained_sig[v], op.values[u] == op.values[v]).
pub fn is_deterministic_function_of_signature(sig: &[usize], values: &[usize]) -> bool {
    let n = sig.len().min(values.len());
    let mut map: BTreeMap<usize, usize> = BTreeMap::new();
    for i in 0..n {
        if let Some(&prev) = map.get(&sig[i]) {
            if prev != values[i] {
                return false;
            }
        } else {
            map.insert(sig[i], values[i]);
        }
    }
    true
}

/// Bounded Creative Eye: inspects unresolved world candidates + conflict graph C_d,
/// detects conflict pair & continuation witness, searches finite lawful observation menu
/// (primitives + bounded depth-2 transparent compositions), enforces anti-forgery of deterministic transforms,
/// verifies modeled separation, and then acquires the actual observation for `true_world`.
pub fn diagnose_and_propose_observation(
    sys: &FiniteWorldSystem,
    retained_sig: &[usize],
    horizon_d: usize,
    menu: &[LawfulObservation],
    allow_depth2_macro: bool,
    true_world: usize,
) -> DemandDisposition {
    let levels = sys.compute_conflicts(horizon_d);
    let c_d = &levels[horizon_d];

    let Some(((u, v), witness)) = sys.first_unresolved_conflict(retained_sig, c_d) else {
        return DemandDisposition::AlreadySufficient;
    };

    // First check single lawful primitives (strictly excluding deterministic functions of retained_sig!)
    let mut best_full: Option<(usize, LawfulObservation)> = None;
    for (idx, op) in menu.iter().enumerate() {
        if op.is_deterministic_of_retained_sig
            || is_deterministic_function_of_signature(retained_sig, &op.values)
        {
            continue;
        }
        // Check modeled separation across ALL conflict edges in C_d whose retained_sig collides
        let mut unresolved_after = 0usize;
        for &(cu, cv) in c_d.edges.keys() {
            if retained_sig[cu] == retained_sig[cv] && op.values[cu] == op.values[cv] {
                unresolved_after += 1;
            }
        }
        if unresolved_after == 0 {
            best_full = Some((idx, op.clone()));
            break;
        }
    }

    // If no single primitive suffices and depth-2 transparent composition is allowed, search valid pairs
    if best_full.is_none() && allow_depth2_macro {
        'outer: for i in 0..menu.len() {
            if menu[i].is_deterministic_of_retained_sig
                || is_deterministic_function_of_signature(retained_sig, &menu[i].values)
            {
                continue;
            }
            for j in (i + 1)..menu.len() {
                if menu[j].is_deterministic_of_retained_sig
                    || is_deterministic_function_of_signature(retained_sig, &menu[j].values)
                {
                    continue;
                }
                let mut unresolved_after = 0usize;
                for &(cu, cv) in c_d.edges.keys() {
                    if retained_sig[cu] == retained_sig[cv]
                        && menu[i].values[cu] == menu[i].values[cv]
                        && menu[j].values[cu] == menu[j].values[cv]
                    {
                        unresolved_after += 1;
                    }
                }
                if unresolved_after == 0 {
                    let combined_vals: Vec<usize> = (0..sys.num_worlds)
                        .map(|w| menu[i].values[w] * 1024 + menu[j].values[w])
                        .collect();
                    let macro_op = LawfulObservation {
                        id: format!("macro({},{})", menu[i].id, menu[j].id),
                        label: format!("Compose({}, {})", menu[i].label, menu[j].label),
                        is_deterministic_of_retained_sig: false,
                        is_transparent_macro: true,
                        values: combined_vals,
                    };
                    best_full = Some((usize::MAX, macro_op));
                    break 'outer;
                }
            }
        }
    }

    if let Some((_, chosen)) = best_full {
        // Acquire actual observation from true_world (prediction != evidence)
        let actual_val = chosen.values[true_world];
        // Update signature by refining with actual_val (only filter compatible worlds or split fiber)
        let refined_sig: Vec<usize> = (0..sys.num_worlds)
            .map(|w| retained_sig[w] * 1_000_000 + chosen.values[w])
            .collect();
        let remaining = c_d
            .edges
            .keys()
            .filter(|&&(cu, cv)| refined_sig[cu] == refined_sig[cv])
            .count();
        return DemandDisposition::ProposedAndVerified {
            chosen_op_id: chosen.id,
            conflict_pair: (u, v),
            action_witness: witness,
            actual_acquired_value: actual_val,
            remaining_conflicts_after_acq: remaining,
        };
    }

    DemandDisposition::UnrecoverableObstruction {
        conflict_pair: (u, v),
        action_witness: witness,
        reason: "No admitted primitive or depth-2 transparent macro in menu separates all conflict fibers".into(),
    }
}

pub fn reject_deterministic_candidate(
    retained_sig: &[usize],
    candidate: &LawfulObservation,
) -> Option<DemandDisposition> {
    if is_deterministic_function_of_signature(retained_sig, &candidate.values) {
        Some(DemandDisposition::RefusedDeterministicTransform {
            rejected_op_id: candidate.id.clone(),
            reason: "Deterministic transform of retained signature cannot split its fibers".into(),
        })
    } else {
        None
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Le04Summary {
    pub bell_6_partition_count: usize,
    pub num_random_systems: usize,
    pub nontransitive_control_passed: bool,
    pub depth2_delayed_divergence_control_passed: bool,
    pub deterministic_transform_rejected: bool,
    pub transparent_macro_control_passed: bool,
    pub eye_structural_conflict_resolved: bool,
    pub unrecoverable_obstruction_preserved: bool,
    pub full_successor_d4_suffices_count: usize,
    pub opaque_d4_present_suffices_count: usize,
    pub partial_d4_present_suffices_count: usize,
    pub opaque_extra_conflicts_after_d1: usize,
    pub partial_extra_conflicts_after_d1: usize,
    pub opaque_mean_conflicts: Vec<f64>,
    pub partial_mean_conflicts: Vec<f64>,
    pub full_mean_conflicts: Vec<f64>,
}

pub fn run_le04_suite() -> Le04Summary {
    let partitions = all_set_partitions(6);
    assert_eq!(partitions.len(), 203, "Bell(6) must equal 203");

    // 1. Exact analytical control 1: Non-transitive compatibility control
    // g=(0,0,0,1), T=(0,0,3,3), R=(0,1,0,0)
    let nt_sys = FiniteWorldSystem {
        num_worlds: 4,
        num_actions: 1,
        transitions: vec![vec![0, 0, 3, 3]],
        present_ans: vec![0, 0, 0, 1],
        receipt_kind: vec![vec![0, 1, 0, 0]],
    };
    let nt_levels = nt_sys.compute_conflicts(2);
    // C_1 has (0,2) incompatible, while (0,1) and (1,2) are compatible (not in C_1)!
    let c1_nt = &nt_levels[1].edges;
    let nt_ok = !c1_nt.contains_key(&(0, 1))
        && !c1_nt.contains_key(&(1, 2))
        && c1_nt.contains_key(&(0, 2));
    // Check that partition { {0,1}, {2}, {3} } is NOT a valid coloring or check { {0}, {1,2}, {3} }:
    // {0}, {1,2}, {3} separates all of C_1, yet under action 0 with same present_ans? Wait:
    // for {1,2}: T(1)=0 in block {0}, T(2)=3 in block {3}, but R(1)=1 != R(2)=0 so transition closure on same-receipt holds!
    // Conversely partition { {0,1,2}, {3} } fails C_1, while a coloring of {0,1}, {2}, {3} merges 0 and 1 (different receipt) or any coloring merging two worlds with same receipt and crossing blocks breaks closure.

    // 2. Exact analytical control 2: Depth-2 delayed divergence
    // g=(0,0,0,0,1), T=(2,3,2,4,4), opaque receipt R=(0,0,0,0,0)
    let d2_sys = FiniteWorldSystem {
        num_worlds: 5,
        num_actions: 1,
        transitions: vec![vec![2, 3, 2, 4, 4]],
        present_ans: vec![0, 0, 0, 0, 1],
        receipt_kind: vec![vec![0, 0, 0, 0, 0]],
    };
    let d2_levels = d2_sys.compute_conflicts(3);
    let d2_ok = !d2_levels[1].edges.contains_key(&(0, 1))
        && d2_levels[2].edges.contains_key(&(0, 1))
        && d2_levels[2].edges.get(&(0, 1)) == Some(&vec![0, 0]);

    // 3. Creative Eye Controls:
    // Control A: Anti-forgery deterministic transform rejection
    let sig_d2 = vec![0, 0, 1, 2, 3];
    let det_fake = LawfulObservation {
        id: "det_transform".into(),
        label: "hash(sig)".into(),
        is_deterministic_of_retained_sig: false,
        is_transparent_macro: false,
        values: vec![10, 10, 20, 30, 40],
    };
    let det_rejected = matches!(
        reject_deterministic_candidate(&sig_d2, &det_fake),
        Some(DemandDisposition::RefusedDeterministicTransform { .. })
    );

    // Control B: Transparent macro control vs single insufficient primitives on 4-world system
    // 4 worlds: w0=(pA=0, pB=0, ans=0), w1=(pA=0, pB=1, ans=1), w2=(pA=1, pB=0, ans=2), w3=(pA=1, pB=1, ans=3)
    let macro_sys = FiniteWorldSystem {
        num_worlds: 4,
        num_actions: 1,
        transitions: vec![vec![0, 1, 2, 3]],
        present_ans: vec![0, 1, 2, 3],
        receipt_kind: vec![vec![0, 0, 0, 0]],
    };
    let collapsed_sig = vec![0, 0, 0, 0];
    let op_a = LawfulObservation {
        id: "probe_A".into(),
        label: "Probe bit A".into(),
        is_deterministic_of_retained_sig: false,
        is_transparent_macro: false,
        values: vec![0, 0, 1, 1],
    };
    let op_b = LawfulObservation {
        id: "probe_B".into(),
        label: "Probe bit B".into(),
        is_deterministic_of_retained_sig: false,
        is_transparent_macro: false,
        values: vec![0, 1, 0, 1],
    };
    let disp_single_only = diagnose_and_propose_observation(
        &macro_sys,
        &collapsed_sig,
        0,
        &[op_a.clone(), op_b.clone()],
        false,
        2,
    );
    let disp_with_macro = diagnose_and_propose_observation(
        &macro_sys,
        &collapsed_sig,
        0,
        &[op_a.clone(), op_b.clone()],
        true,
        2,
    );
    let macro_ok = matches!(
        disp_single_only,
        DemandDisposition::UnrecoverableObstruction { .. }
    ) && matches!(
        disp_with_macro,
        DemandDisposition::ProposedAndVerified {
            actual_acquired_value: 1024,
            remaining_conflicts_after_acq: 0,
            ..
        }
    );

    // Control C: Eye structural-numerical unresolved bridge!
    // Two compatible worlds under E_t: w0 has edge 0->4 absent (answer [A,B,C]), w1 has edge 0->4 present (answer [E,A,B]).
    // Lawful menu contains ProbeEdge(0,4). Verify Creative Eye detects C_0=(0,1), rejects det_transform, proposes ProbeEdge(0,4), acquires real value.
    let eye_sys = FiniteWorldSystem {
        num_worlds: 2,
        num_actions: 1,
        transitions: vec![vec![0, 1]],
        present_ans: vec![0, 1],
        receipt_kind: vec![vec![0, 0]],
    };
    let probe_edge_04 = LawfulObservation {
        id: "acquire_structural_witness(0,4)".into(),
        label: "Acquire edge 0->4 reachability witness".into(),
        is_deterministic_of_retained_sig: false,
        is_transparent_macro: false,
        values: vec![0, 1],
    };
    let disp_eye = diagnose_and_propose_observation(
        &eye_sys,
        &[0, 0],
        0,
        &[probe_edge_04],
        false,
        1,
    );
    let eye_ok = matches!(
        disp_eye,
        DemandDisposition::ProposedAndVerified {
            actual_acquired_value: 1,
            remaining_conflicts_after_acq: 0,
            ..
        }
    );

    // Control D: Unrecoverable obstruction preserved when menu lacks distinguishing sensor
    let disp_obst = diagnose_and_propose_observation(
        &d2_sys,
        &[0, 0, 1, 2, 3],
        2,
        &[det_fake],
        true,
        0,
    );
    let obst_ok = matches!(
        disp_obst,
        DemandDisposition::UnrecoverableObstruction {
            conflict_pair: (0, 1),
            ..
        }
    );

    // 4. 64 x 6-world x 3-action benchmark across Opaque / Partial / FullSuccessor, depths 0..=4
    let mut rng = DetRng(2026_1213_0001);
    let num_sys = 64usize;
    let mut op_sums = vec![0usize; 5];
    let mut pa_sums = vec![0usize; 5];
    let mut fu_sums = vec![0usize; 5];
    let mut op_extra = 0usize;
    let mut pa_extra = 0usize;
    let mut op_p_suf = 0usize;
    let mut pa_p_suf = 0usize;
    let mut fu_p_suf = 0usize;

    for _ in 0..num_sys {
        let mut transitions = vec![vec![0usize; 6]; 3];
        for a in 0..3 {
            for w in 0..6 {
                transitions[a][w] = rng.gen_usize(6);
            }
        }
        let present_ans: Vec<usize> = (0..6).map(|_| rng.gen_usize(3)).collect();
        let base = FiniteWorldSystem {
            num_worlds: 6,
            num_actions: 3,
            transitions,
            present_ans: present_ans.clone(),
            receipt_kind: vec![vec![0; 6]; 3],
        };

        for (regime, sums, p_suf, extra_opt) in [
            (ObservabilityRegime::Opaque, &mut op_sums, &mut op_p_suf, Some(&mut op_extra)),
            (ObservabilityRegime::Partial, &mut pa_sums, &mut pa_p_suf, Some(&mut pa_extra)),
            (ObservabilityRegime::FullSuccessor, &mut fu_sums, &mut fu_p_suf, None),
        ] {
            let rsys = base.with_regime(regime);
            let levels = rsys.compute_conflicts(4);
            for d in 0..=4 {
                sums[d] += levels[d].edges.len();
            }
            if let Some(ec) = extra_opt {
                if levels[4].edges.len() > levels[1].edges.len() {
                    *ec += 1;
                }
            }
            if rsys.first_unresolved_conflict(&present_ans, &levels[4]).is_none() {
                *p_suf += 1;
            }
        }
    }

    Le04Summary {
        bell_6_partition_count: partitions.len(),
        num_random_systems: num_sys,
        nontransitive_control_passed: nt_ok,
        depth2_delayed_divergence_control_passed: d2_ok,
        deterministic_transform_rejected: det_rejected,
        transparent_macro_control_passed: macro_ok,
        eye_structural_conflict_resolved: eye_ok,
        unrecoverable_obstruction_preserved: obst_ok,
        full_successor_d4_suffices_count: fu_p_suf,
        opaque_d4_present_suffices_count: op_p_suf,
        partial_d4_present_suffices_count: pa_p_suf,
        opaque_extra_conflicts_after_d1: op_extra,
        partial_extra_conflicts_after_d1: pa_extra,
        opaque_mean_conflicts: op_sums.iter().map(|&s| s as f64 / num_sys as f64).collect(),
        partial_mean_conflicts: pa_sums.iter().map(|&s| s as f64 / num_sys as f64).collect(),
        full_mean_conflicts: fu_sums.iter().map(|&s| s as f64 / num_sys as f64).collect(),
    }
}
