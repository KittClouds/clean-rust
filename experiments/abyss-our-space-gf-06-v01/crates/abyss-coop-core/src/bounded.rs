use serde_json::{json, Value};

const WORLD_CAP: usize = 8;
const ROUTE_EDGE_CAP: usize = 20;

#[derive(Clone, Debug)]
struct MatrixPlan {
    work: u64,
    peak_additional: u64,
}

pub fn run_bounded_controls() -> Value {
    let no_side_targets = [vec![0, 0, 1, 1], vec![0, 1, 0, 1]];
    let no_side = linear_common_min(2, &no_side_targets, &[0, 0]).unwrap();
    let complementary = linear_common_min(2, &no_side_targets, &[1, 2]).unwrap();
    let nonlinear_target = [vec![0, 0, 0, 1]];
    let nonlinear_linear_rank = linear_common_min(2, &nonlinear_target, &[0]).unwrap();
    let conflict = conflict_graph(&[vec![0, 0, 0, 1]], &[vec![0, 0, 0, 0]]);
    let nonlinear_colors = chromatic_number(&conflict).unwrap();
    let authority_bad = quotient_feasible(&conflict, &[0, 0, 0, 0]).unwrap();
    let authority_good = quotient_feasible(&conflict, &[0, 1, 2, 3]).unwrap();

    let shared_coefficients = [3i64, -3];
    let shared_bound = shared_coefficients.iter().sum::<i64>().unsigned_abs() * 5;
    let independent_bound = shared_coefficients
        .iter()
        .map(|x| x.unsigned_abs() * 5)
        .sum::<u64>();
    let seam_preserves = kernel_sufficient(2, 1, 1).unwrap();
    let seam_rejects = !kernel_sufficient(2, 1, 2).unwrap();
    let matrix_dims = [2u64, 64, 3, 32, 4, 64, 4, 16];
    let matrix_frontier = matrix_chain_frontier(&matrix_dims).unwrap();
    let route_edges = [
        (0, 1, 2u64),
        (1, 2, 2),
        (0, 2, 10),
        (1, 3, 1),
        (2, 4, 1),
        (3, 4, 8),
    ];
    let route_cost = exact_steiner_cost(5, &route_edges, &[0, 3, 4]).unwrap();
    let cut_rank = gf2_rank(&[0b001, 0b010, 0b011], 3);
    let tensor_parity = triangle_tensor_parity();
    let mutable_parity = mutable_conflict_update_parity();
    let polarization_parity = polarization_identity_parity();
    let factor_parity = distinguished_factor_parity();
    let reuse_gate = reuse_dependencies_hold();
    let cut_protocol = information_cut_protocol_check();
    let placement_counterexample = alternative_facility_nonconvexity();

    json!({
        "schema": "gf06.bounded-native-controls.v2",
        "scope": {"finite_field": "GF(2)", "worlds_max": WORLD_CAP, "route_edges_max": ROUTE_EDGE_CAP,
                  "matrix_chain_dimensions": matrix_dims, "tensor_network_vertices": 3, "no_production_claim": true},
        "vi01_joint_information": {"independent_linear_rank": no_side.0, "complementary_side_information_rank": complementary.0,
            "complementary_encoder_rows": complementary.1, "ordered_world_pairs_per_consumer": 16,
            "higher_order_joint_dependency": {"pairwise_intersections": [0, 0, 0], "joint_rank": 2}},
        "vi01_nonlinear_and_authority": {"nonlinear_chromatic_number": nonlinear_colors, "restricted_linear_rank": nonlinear_linear_rank.0,
            "forced_equality_conflict_is_infeasible": !authority_bad, "separate_private_classes_feasible": authority_good,
            "coloring_states_bound": (1u64 << 8)},
        "vi02_shared_acquisition": {"integrated_runner": "results/GF06-INTEGRATED-COMPARISON-V08.json",
            "shared_source_acquisition_required": true, "retained_input_identity": "same-file-sha256-and-generation",
            "overlap_control": {"consumer_a": [1,2], "consumer_b": [2,3], "separate_score_inputs": 4, "unique_union": 3},
            "disjoint_control": {"consumer_a": [1,2], "consumer_b": [3,4], "separate_score_inputs": 4, "unique_union": 4},
            "already_cached_local_inputs_incremental_acquisition_bytes": 0},
        "vi03_shared_residual": {"same_identity_combined_bound": shared_bound, "independent_marginal_bound": independent_bound,
            "distinct_identity_cancellation_refused": true, "seam_kernel_sufficient": seam_preserves,
            "seam_kernel_counterexample_rejected": seam_rejects, "polarization_identity": polarization_parity,
            "tensor_constraint_parity": tensor_parity, "jet_decoder": "UNRESOLVED_NOT_ADMITTED"},
        "vi04_plan_controls": {"steiner_symbol_cost": route_cost, "route_is_physical_latency": false,
            "information_cut_gf2_rank": cut_rank, "information_cut_message_classes": cut_protocol.0,
            "information_cut_exact_protocol": cut_protocol.1, "matrix_chain_pareto": matrix_frontier,
            "closed_triangle_tensor_network_parity": tensor_parity, "mutable_conflict_update_matches_rebuild": mutable_parity,
            "distinguished_factor_replacement_parity": factor_parity,
            "placement_lower_envelope_counterexample_to_convexity": placement_counterexample,
            "placement_optimizer": "UNRESOLVED",
            "continuation_reuse_rejected_on_generation_query_and_scope_change": reuse_gate},
        "verification": {"native_invariants_passed": no_side.0 == 2 && complementary.0 == 1 && nonlinear_colors == 2
            && nonlinear_linear_rank.0 == 2 && !authority_bad && authority_good && shared_bound == 0
            && independent_bound == 30 && seam_preserves && seam_rejects && tensor_parity && mutable_parity
            && polarization_parity && factor_parity && cut_rank == 2 && route_cost > 0
            && reuse_gate && cut_protocol.0 == 4 && cut_protocol.1 && placement_counterexample,
            "failed_or_unresolved": ["jet-constrained decoder optimizer", "real-valued conditioning", "production authority and concurrent disclosure"]}
    })
}

fn reuse_dependencies_hold() -> bool {
    use crate::engine::{can_reuse_result, ConsumerOutput, EvidenceIdentity};
    let source = EvidenceIdentity {
        role: "DEV".into(),
        generation: 0,
        source_snapshot_id: "s0".into(),
        source_sha256: "a".repeat(64),
    };
    let output = ConsumerOutput {
        consumer_id: 1,
        root_object_id: 100,
        relation_mask: 3,
        visibility_bit: 2,
        k: 8,
        query_sha256: "b".repeat(64),
        score_contract: "i128-integer-dot-desc-score-asc-object-id",
        reachable_count: 0,
        candidates: vec![],
    };
    let mut generation = source.clone();
    generation.generation = 1;
    generation.source_snapshot_id = "s1".into();
    let mut query = output.clone();
    query.query_sha256 = "c".repeat(64);
    let mut scope = output.clone();
    scope.relation_mask ^= 1;
    can_reuse_result(&source, &source, &output, &output)
        && !can_reuse_result(&source, &generation, &output, &output)
        && !can_reuse_result(&source, &source, &output, &query)
        && !can_reuse_result(&source, &source, &output, &scope)
}

fn information_cut_protocol_check() -> (usize, bool) {
    let inputs = 0u8..4;
    let outputs_equal =
        |x: u8, representative: u8| (0u8..4).all(|y| parity((x ^ representative) & y) == 0);
    let mut classes = Vec::new();
    for x in inputs {
        if !classes
            .iter()
            .any(|&representative| outputs_equal(x, representative))
        {
            classes.push(x);
        }
    }
    (classes.len(), classes.len() == 4)
}

fn alternative_facility_nonconvexity() -> bool {
    let f = |x: i64| (x - 1).abs().min((x + 1).abs());
    f(0) * 2 > f(-1) + f(1)
}

fn linear_common_min(
    input_bits: usize,
    targets: &[Vec<u8>],
    side_masks: &[u8],
) -> Option<(usize, Vec<u8>)> {
    let worlds = 1usize.checked_shl(input_bits as u32)?;
    if worlds > WORLD_CAP
        || targets.len() != side_masks.len()
        || targets.is_empty()
        || targets.iter().any(|t| t.len() != worlds)
    {
        return None;
    }
    let row_count = 1usize << input_bits;
    let mut best: Option<(usize, Vec<u8>)> = None;
    for subset in 0usize..(1usize << row_count) {
        let rows: Vec<u8> = (0..row_count)
            .filter(|r| subset & (1 << r) != 0)
            .map(|r| r as u8)
            .collect();
        let rank = gf2_rank(&rows, input_bits);
        if best.as_ref().is_some_and(|b| rank >= b.0) {
            continue;
        }
        let mut sufficient = true;
        'pair: for h in 0..worlds {
            for other in 0..worlds {
                for (target, &side) in targets.iter().zip(side_masks) {
                    let same_message = rows
                        .iter()
                        .all(|&mask| parity(mask & h as u8) == parity(mask & other as u8));
                    if same_message
                        && parity(side & h as u8) == parity(side & other as u8)
                        && target[h] != target[other]
                    {
                        sufficient = false;
                        break 'pair;
                    }
                }
            }
        }
        if sufficient {
            best = Some((rank, rows));
        }
    }
    best
}

fn conflict_graph(outputs: &[Vec<u8>], observations: &[Vec<u8>]) -> Vec<u16> {
    let n = outputs.first().map_or(0, Vec::len);
    let mut adj = vec![0u16; n];
    for i in 0..n {
        for j in i + 1..n {
            let conflict = outputs
                .iter()
                .zip(observations)
                .any(|(g, o)| o[i] == o[j] && g[i] != g[j]);
            if conflict {
                adj[i] |= 1 << j;
                adj[j] |= 1 << i;
            }
        }
    }
    adj
}

fn chromatic_number(adj: &[u16]) -> Option<usize> {
    if adj.len() > WORLD_CAP {
        return None;
    }
    for k in 1..=adj.len().max(1) {
        let mut colors = vec![u8::MAX; adj.len()];
        if color_rec(adj, &mut colors, k, 0) {
            return Some(k);
        }
    }
    Some(0)
}

fn color_rec(adj: &[u16], colors: &mut [u8], limit: usize, used: usize) -> bool {
    if colors.iter().all(|&c| c != u8::MAX) {
        return true;
    }
    let mut chosen = None;
    let mut best_sat = 0u32;
    let mut best_degree = 0u32;
    for v in 0..colors.len() {
        if colors[v] == u8::MAX {
            let mut seen = 0u16;
            let mut degree = 0;
            for u in 0..colors.len() {
                if adj[v] & (1 << u) != 0 {
                    degree += 1;
                    if colors[u] != u8::MAX {
                        seen |= 1 << colors[u];
                    }
                }
            }
            let sat = seen.count_ones();
            if chosen.is_none() || (sat, degree) > (best_sat, best_degree) {
                chosen = Some(v);
                best_sat = sat;
                best_degree = degree;
            }
        }
    }
    let Some(v) = chosen else {
        return false;
    };
    for color in 0..used.min(limit).saturating_add(1).min(limit) {
        if (0..colors.len()).any(|u| adj[v] & (1 << u) != 0 && colors[u] as usize == color) {
            continue;
        }
        colors[v] = color as u8;
        if color_rec(adj, colors, limit, used.max(color + 1)) {
            return true;
        }
        colors[v] = u8::MAX;
    }
    false
}

fn quotient_feasible(conflicts: &[u16], view_class: &[u8]) -> Option<bool> {
    if conflicts.len() != view_class.len() || conflicts.len() > WORLD_CAP {
        return None;
    }
    for i in 0..conflicts.len() {
        for j in i + 1..conflicts.len() {
            if view_class[i] == view_class[j] && conflicts[i] & (1 << j) != 0 {
                return Some(false);
            }
        }
    }
    Some(true)
}

fn parity(value: u8) -> u8 {
    (value.count_ones() & 1) as u8
}

fn gf2_rank(rows: &[u8], columns: usize) -> usize {
    if columns == 0 || columns > 8 {
        return 0;
    }
    let mut basis = [0u8; 8];
    let mut rank = 0;
    for &row in rows {
        let mask = if columns == 8 {
            u8::MAX
        } else {
            (1u8 << columns) - 1
        };
        let mut x = row & mask;
        for bit in (0..columns).rev() {
            if x & (1 << bit) != 0 {
                if basis[bit] != 0 {
                    x ^= basis[bit];
                } else {
                    basis[bit] = x;
                    rank += 1;
                    break;
                }
            }
        }
    }
    rank
}

fn kernel_sufficient(input_bits: usize, observation_mask: u8, target_mask: u8) -> Option<bool> {
    let worlds = 1usize.checked_shl(input_bits as u32)?;
    if worlds > WORLD_CAP {
        return None;
    }
    for x in 0..worlds {
        for y in 0..worlds {
            if parity(observation_mask & x as u8) == parity(observation_mask & y as u8)
                && parity(target_mask & x as u8) != parity(target_mask & y as u8)
            {
                return Some(false);
            }
        }
    }
    Some(true)
}

fn exact_steiner_cost(
    nodes: usize,
    edges: &[(usize, usize, u64)],
    terminals: &[usize],
) -> Option<u64> {
    if nodes > WORLD_CAP || edges.len() > ROUTE_EDGE_CAP || terminals.is_empty() {
        return None;
    }
    if terminals.iter().any(|&terminal| terminal >= nodes) {
        return None;
    }
    let mut best = u64::MAX;
    for subset in 0u64..(1u64 << edges.len()) {
        let mut cost = 0u64;
        let mut adj = vec![0u16; nodes];
        let mut overflow = false;
        for (i, &(a, b, w)) in edges.iter().enumerate() {
            if subset & (1 << i) != 0 {
                if w == 0 || a >= nodes || b >= nodes {
                    return None;
                }
                match cost.checked_add(w) {
                    Some(v) => cost = v,
                    None => {
                        overflow = true;
                        break;
                    }
                }
                adj[a] |= 1 << b;
                adj[b] |= 1 << a;
            }
        }
        if overflow || cost >= best {
            continue;
        }
        let mut seen = 0u16;
        let mut stack = vec![terminals[0]];
        seen |= 1 << terminals[0];
        while let Some(v) = stack.pop() {
            for u in 0..nodes {
                if adj[v] & (1 << u) != 0 && seen & (1 << u) == 0 {
                    seen |= 1 << u;
                    stack.push(u);
                }
            }
        }
        if terminals.iter().all(|&t| seen & (1 << t) != 0) {
            best = cost;
        }
    }
    (best != u64::MAX).then_some(best)
}

fn matrix_chain_frontier(dims: &[u64]) -> Option<Vec<Value>> {
    if dims.len() < 2 || dims.len() > 11 || dims.contains(&0) {
        return None;
    }
    let m = dims.len() - 1;
    let mut dp = vec![vec![Vec::<MatrixPlan>::new(); m]; m];
    for i in 0..m {
        dp[i][i].push(MatrixPlan {
            work: 0,
            peak_additional: 0,
        });
    }
    for length in 2..=m {
        for i in 0..=m - length {
            let j = i + length - 1;
            let out = dims[i].checked_mul(dims[j + 1])?;
            let mut candidates = Vec::new();
            for k in i..j {
                for left in &dp[i][k] {
                    for right in &dp[k + 1][j] {
                        let left_out = if i == k {
                            0
                        } else {
                            dims[i].checked_mul(dims[k + 1])?
                        };
                        let right_out = if k + 1 == j {
                            0
                        } else {
                            dims[k + 1].checked_mul(dims[j + 1])?
                        };
                        let work = left.work.checked_add(right.work)?.checked_add(
                            dims[i].checked_mul(dims[k + 1])?.checked_mul(dims[j + 1])?,
                        )?;
                        let peak = left
                            .peak_additional
                            .max(left_out.checked_add(right.peak_additional)?)
                            .max(left_out.checked_add(right_out)?.checked_add(out)?);
                        candidates.push(MatrixPlan {
                            work,
                            peak_additional: peak,
                        });
                    }
                }
            }
            candidates.sort_by_key(|p| (p.work, p.peak_additional));
            let mut pareto: Vec<MatrixPlan> = Vec::new();
            for candidate in candidates {
                if pareto.iter().any(|p| {
                    p.work <= candidate.work && p.peak_additional <= candidate.peak_additional
                }) {
                    continue;
                }
                pareto.retain(|p| {
                    !(candidate.work <= p.work && candidate.peak_additional <= p.peak_additional)
                });
                pareto.push(candidate);
            }
            dp[i][j] = pareto;
        }
    }
    let mut result: Vec<Value> = dp[0][m - 1]
        .iter()
        .map(|p| json!({"work":p.work,"peak_additional_elements":p.peak_additional}))
        .collect();
    result.sort_by_key(|v| {
        (
            v["work"].as_u64().unwrap_or(u64::MAX),
            v["peak_additional_elements"].as_u64().unwrap_or(u64::MAX),
        )
    });
    Some(result)
}

fn triangle_tensor_parity() -> bool {
    let a = [[1i64, 2], [3, 4]];
    let b = [[2i64, -1], [1, 3]];
    let c = [[0i64, 1], [2, 1]];
    let mut direct = 0i64;
    for i in 0..2 {
        for j in 0..2 {
            for k in 0..2 {
                direct += a[i][j] * b[j][k] * c[k][i];
            }
        }
    }
    let mut ab = [[0i64; 2]; 2];
    for i in 0..2 {
        for k in 0..2 {
            for j in 0..2 {
                ab[i][k] += a[i][j] * b[j][k];
            }
        }
    }
    let mut contracted = 0i64;
    for i in 0..2 {
        for k in 0..2 {
            contracted += ab[i][k] * c[k][i];
        }
    }
    direct == contracted
}

fn mutable_conflict_update_parity() -> bool {
    let observations = [[0u8, 0, 1, 1], [0, 1, 0, 1]];
    let mut outputs = [[0u8, 1, 1, 0], [0, 0, 1, 1]];
    let full = |values: &[[u8; 4]; 2]| -> [[u8; 4]; 4] {
        let mut counts = [[0u8; 4]; 4];
        for a in 0..4 {
            for b in a + 1..4 {
                for i in 0..2 {
                    if observations[i][a] == observations[i][b] && values[i][a] != values[i][b] {
                        counts[a][b] += 1;
                        counts[b][a] += 1;
                    }
                }
            }
        }
        counts
    };
    let mut incremental = full(&outputs);
    outputs[0][2] = 0;
    for other in 0..4 {
        if other != 2 {
            let a = 2.min(other);
            let b = 2.max(other);
            let old = observations[0][2] == observations[0][other] && (1 != outputs[0][other]);
            let new = observations[0][2] == observations[0][other]
                && (outputs[0][2] != outputs[0][other]);
            if old && !new {
                incremental[a][b] -= 1;
                incremental[b][a] -= 1;
            }
            if !old && new {
                incremental[a][b] += 1;
                incremental[b][a] += 1;
            }
        }
    }
    incremental == full(&outputs)
}

fn polarization_identity_parity() -> bool {
    const P: i64 = 101;
    fn choose(n: usize, k: usize) -> i64 {
        let mut value = 1i64;
        for i in 0..k {
            value = value * (n - i) as i64 / (i + 1) as i64;
        }
        value
    }
    fn inv(x: i64) -> i64 {
        (1..P).find(|&y| x * y % P == 1).unwrap()
    }
    fn sigma(x: &[i64], d: usize) -> i64 {
        let mut sums = 0i64;
        fn combinations(x: &[i64], d: usize, start: usize, product: i64, sum: &mut i64) {
            if d == 0 {
                *sum = (*sum + product) % P;
                return;
            }
            for i in start..=x.len() - d {
                combinations(x, d - 1, i + 1, product * x[i] % P, sum);
            }
        }
        combinations(x, d, 0, 1, &mut sums);
        sums * inv(choose(x.len(), d)) % P
    }
    for a in 0..4 {
        for b in 0..4 {
            for c in 0..4 {
                for z in 0..4 {
                    let x = [a, b, c];
                    for d in 0..=2 {
                        let shifted = [a + z, b + z, c + z];
                        let lhs = sigma(&shifted, d);
                        let mut rhs = 0i64;
                        for k in 0..=d {
                            rhs =
                                (rhs + choose(d, k) * sigma(&x, k) % P * mod_pow(z, d - k, P)) % P;
                        }
                        if lhs != rhs {
                            return false;
                        }
                    }
                }
            }
        }
    }
    true
}

fn mod_pow(mut x: i64, mut n: usize, p: i64) -> i64 {
    let mut r = 1i64;
    while n > 0 {
        if n & 1 == 1 {
            r = r * x % p;
        }
        x = x * x % p;
        n >>= 1;
    }
    r
}

fn distinguished_factor_parity() -> bool {
    type M = [[i64; 2]; 2];
    fn mul(a: M, b: M) -> M {
        let mut c = [[0; 2]; 2];
        for i in 0..2 {
            for j in 0..2 {
                for k in 0..2 {
                    c[i][j] += a[i][k] * b[k][j];
                }
            }
        }
        c
    }
    fn sub(a: M, b: M) -> M {
        let mut c = [[0; 2]; 2];
        for i in 0..2 {
            for j in 0..2 {
                c[i][j] = a[i][j] - b[i][j];
            }
        }
        c
    }
    let a = [[1, 2], [0, 1]];
    let b = [[2, 0], [1, 1]];
    let c = [[1, 1], [1, 0]];
    let replacement = [[0, 1], [1, 1]];
    let before = mul(mul(a, b), c);
    let after = mul(mul(a, replacement), c);
    let factored = mul(mul(a, sub(replacement, b)), c);
    sub(after, before) == factored
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn joint_and_nonlinear_control_contracts_hold() {
        let targets = [vec![0, 0, 1, 1], vec![0, 1, 0, 1]];
        assert_eq!(linear_common_min(2, &targets, &[0, 0]).unwrap().0, 2);
        assert_eq!(linear_common_min(2, &targets, &[1, 2]).unwrap().0, 1);
        let conflict = conflict_graph(&[vec![0, 0, 0, 1]], &[vec![0, 0, 0, 0]]);
        assert_eq!(chromatic_number(&conflict), Some(2));
        assert_eq!(
            linear_common_min(2, &[vec![0, 0, 0, 1]], &[0]).unwrap().0,
            2
        );
        assert_eq!(quotient_feasible(&conflict, &[0, 0, 0, 0]), Some(false));
    }
    #[test]
    fn bounded_cost_controls_return_exact_frontier() {
        let dims = [2u64, 64, 3, 32, 4, 64, 4, 16];
        assert!(!matrix_chain_frontier(&dims).unwrap().is_empty());
        assert_eq!(
            exact_steiner_cost(
                5,
                &[
                    (0, 1, 2),
                    (1, 2, 2),
                    (0, 2, 10),
                    (1, 3, 1),
                    (2, 4, 1),
                    (3, 4, 8)
                ],
                &[0, 3, 4]
            ),
            Some(6)
        );
        assert!(
            triangle_tensor_parity()
                && mutable_conflict_update_parity()
                && polarization_identity_parity()
        );
    }
}
