use serde::Serialize;

#[derive(Clone, Debug, Serialize)]
pub struct Request {
    pub weight: u64,
    pub items: Vec<usize>,
}

#[derive(Clone, Debug, Serialize)]
pub struct PlacementResult {
    pub assignment: Vec<usize>,
    pub weighted_block_visits: u128,
    pub exact_partitions_examined: u64,
}

pub fn request_cost(requests: &[Request], assignment: &[usize]) -> Result<u128, &'static str> {
    let mut cost = 0_u128;
    let mut seen = vec![false; assignment.iter().copied().max().unwrap_or(0) + 1];
    for request in requests {
        seen.fill(false);
        let mut count = 0_u128;
        for &item in &request.items {
            let Some(&block) = assignment.get(item) else {
                return Err("request item out of range");
            };
            if !seen[block] {
                seen[block] = true;
                count += 1;
            }
        }
        cost = cost
            .checked_add(count * request.weight as u128)
            .ok_or("placement cost overflow")?;
    }
    Ok(cost)
}

pub fn exact_balanced_placement(
    requests: &[Request],
    items: usize,
    blocks: usize,
    capacity: usize,
) -> Result<PlacementResult, &'static str> {
    if items == 0 || blocks == 0 || capacity == 0 || items > blocks * capacity {
        return Err("infeasible placement dimensions");
    }
    if items > 12 {
        return Err("exact reference is bounded to at most 12 items");
    }
    let mut best = u128::MAX;
    let mut best_assignment = Vec::new();
    let mut assignment = vec![0; items];
    let mut loads = vec![0_usize; blocks];
    let mut examined = 0_u64;
    enumerate(
        0,
        0,
        blocks,
        capacity,
        &mut assignment,
        &mut loads,
        requests,
        &mut examined,
        &mut best,
        &mut best_assignment,
    )?;
    if best == u128::MAX {
        return Err("no feasible balanced placement");
    }
    Ok(PlacementResult {
        assignment: best_assignment,
        weighted_block_visits: best,
        exact_partitions_examined: examined,
    })
}

fn enumerate(
    at: usize,
    max_block: usize,
    blocks: usize,
    capacity: usize,
    assignment: &mut [usize],
    loads: &mut [usize],
    requests: &[Request],
    examined: &mut u64,
    best: &mut u128,
    best_assignment: &mut Vec<usize>,
) -> Result<(), &'static str> {
    if at == assignment.len() {
        if loads.iter().any(|&n| n == 0) {
            return Ok(());
        }
        *examined = examined.saturating_add(1);
        let value = request_cost(requests, assignment)?;
        if value < *best {
            *best = value;
            best_assignment.clear();
            best_assignment.extend_from_slice(assignment);
        }
        return Ok(());
    }
    let upper = if at == 0 {
        0
    } else {
        (max_block + 1).min(blocks - 1)
    };
    for block in 0..=upper {
        if loads[block] >= capacity {
            continue;
        }
        assignment[at] = block;
        loads[block] += 1;
        enumerate(
            at + 1,
            max_block.max(block),
            blocks,
            capacity,
            assignment,
            loads,
            requests,
            examined,
            best,
            best_assignment,
        )?;
        loads[block] -= 1;
    }
    Ok(())
}

#[derive(Clone, Debug, Serialize)]
pub struct PairwiseWeights {
    pub matrix: Vec<Vec<u64>>,
}

pub fn pairwise_coaccess(requests: &[Request], items: usize) -> PairwiseWeights {
    let mut matrix = vec![vec![0_u64; items]; items];
    for r in requests {
        for (i, &a) in r.items.iter().enumerate() {
            for &b in r.items.iter().skip(i + 1) {
                if a < items && b < items {
                    matrix[a][b] = matrix[a][b].saturating_add(r.weight);
                    matrix[b][a] = matrix[b][a].saturating_add(r.weight);
                }
            }
        }
    }
    PairwiseWeights { matrix }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn exact_partition_reference_matches_manual_two_pair_case() {
        let requests = vec![
            Request {
                weight: 1,
                items: vec![0, 1],
            },
            Request {
                weight: 1,
                items: vec![2, 3],
            },
        ];
        let got = exact_balanced_placement(&requests, 4, 2, 2).unwrap();
        assert_eq!(got.weighted_block_visits, 2);
        assert!(got.assignment[0] == got.assignment[1]);
        assert!(got.assignment[2] == got.assignment[3]);
    }

    #[test]
    fn pairwise_matrix_is_symmetric_and_diagonal_free() {
        let req = [Request {
            weight: 3,
            items: vec![0, 2, 3],
        }];
        let got = pairwise_coaccess(&req, 4);
        assert_eq!(got.matrix[0][2], 3);
        assert_eq!(got.matrix[2][0], 3);
        assert_eq!(got.matrix[3][3], 0);
    }
}
