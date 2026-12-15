#[derive(Clone, Debug, serde::Serialize)]
pub struct SynthesisResult {
    pub status: String,
    pub selected_rows: Vec<usize>,
    pub cost: u128,
    pub evaluations: u64,
    pub observed_rank: usize,
    pub target_rank: usize,
    pub reason: String,
}

pub fn synthesize_min_cost(
    prime: u16,
    dimension: usize,
    observed: &[Vec<u16>],
    targets: &[Vec<u16>],
    candidates: &[Vec<u16>],
    costs: &[u64],
    evaluation_budget: u64,
) -> Result<SynthesisResult, &'static str> {
    if !is_prime(prime)
        || dimension == 0
        || dimension > 32
        || candidates.len() != costs.len()
        || candidates.len() > 20
    {
        return Err("finite-field shape/search outside admitted bounds");
    }
    if observed
        .iter()
        .chain(targets)
        .chain(candidates)
        .any(|r| r.len() != dimension || r.iter().any(|&x| x >= prime))
    {
        return Err("row invalid for declared field/dimension");
    }
    let obs_rank = rank(prime, observed.to_vec())?;
    let target_rank = rank(prime, targets.to_vec())?;
    let mut best: Option<(u128, usize, u64)> = None;
    let mut evals = 0u64;
    for mask in 0u64..(1u64 << candidates.len()) {
        evals += 1;
        if evals > evaluation_budget {
            return Ok(SynthesisResult {
                status: "REFUSED_BUDGET".into(),
                selected_rows: vec![],
                cost: 0,
                evaluations: evals - 1,
                observed_rank: obs_rank,
                target_rank,
                reason: "bounded candidate evaluation cap reached before complete search".into(),
            });
        }
        let mut rows = observed.to_vec();
        let mut cost = 0u128;
        let mut selected = Vec::new();
        for (i, row) in candidates.iter().enumerate() {
            if mask & (1 << i) != 0 {
                rows.push(row.clone());
                selected.push(i);
                cost = cost
                    .checked_add(u128::from(costs[i]))
                    .ok_or("candidate cost overflow")?;
            }
        }
        if targets
            .iter()
            .all(|t| in_span(prime, &rows, t).unwrap_or(false))
        {
            let key = (cost, selected.len(), mask);
            if best.map_or(true, |(bc, bcnt, bm)| key < (bc, bcnt, bm)) {
                best = Some(key);
            }
        }
    }
    match best {
        Some((cost, _, mask)) => Ok(SynthesisResult {
            status: "SUFFICIENT_ADMITTED_SYNTHESIS".into(),
            selected_rows: (0..candidates.len())
                .filter(|&i| mask & (1 << i) != 0)
                .collect(),
            cost,
            evaluations: evals,
            observed_rank: obs_rank,
            target_rank,
            reason:
                "exact exhaustive minimum-cost subset within the bounded frozen candidate language"
                    .into(),
        }),
        None => Ok(SynthesisResult {
            status: "OBSTRUCTION_NO_ADMITTED_SET".into(),
            selected_rows: vec![],
            cost: 0,
            evaluations: evals,
            observed_rank: obs_rank,
            target_rank,
            reason: "no admitted candidate subset spans all target directions".into(),
        }),
    }
}

pub fn rank(prime: u16, mut rows: Vec<Vec<u16>>) -> Result<usize, &'static str> {
    if !is_prime(prime) || rows.iter().any(|r| r.iter().any(|&x| x >= prime)) {
        return Err("invalid prime field row");
    }
    let d = rows.first().map_or(0, Vec::len);
    if rows.iter().any(|r| r.len() != d) {
        return Err("ragged rows");
    }
    let mut pivot = 0;
    for col in 0..d {
        let Some(sel) = (pivot..rows.len()).find(|&r| rows[r][col] % prime != 0) else {
            continue;
        };
        rows.swap(pivot, sel);
        let inv = mod_pow(rows[pivot][col], prime - 2, prime);
        for x in &mut rows[pivot][col..] {
            *x = (*x as u32 * inv as u32 % prime as u32) as u16;
        }
        for r in 0..rows.len() {
            if r == pivot {
                continue;
            }
            let factor = rows[r][col];
            if factor != 0 {
                for c in col..d {
                    let sub = factor as u32 * rows[pivot][c] as u32 % prime as u32;
                    rows[r][c] = ((rows[r][c] as u32 + prime as u32 - sub) % prime as u32) as u16;
                }
            }
        }
        pivot += 1;
        if pivot == rows.len() {
            break;
        }
    }
    Ok(pivot)
}
pub fn in_span(prime: u16, rows: &[Vec<u16>], target: &[u16]) -> Result<bool, &'static str> {
    if rows.iter().any(|r| r.len() != target.len()) {
        return Err("span dimension mismatch");
    }
    let mut with = rows.to_vec();
    let before = rank(prime, with.clone())?;
    with.push(target.to_vec());
    Ok(rank(prime, with)? == before)
}
fn mod_pow(mut x: u16, mut p: u16, m: u16) -> u16 {
    let mut out = 1u32;
    let mut b = x as u32;
    while p > 0 {
        if p & 1 == 1 {
            out = out * b % m as u32;
        }
        b = b * b % m as u32;
        p >>= 1;
    }
    x = (out % m as u32) as u16;
    x
}

fn is_prime(p: u16) -> bool {
    if p < 2 {
        return false;
    }
    let mut d = 2u16;
    while u32::from(d) * u32::from(d) <= u32::from(p) {
        if p % d == 0 {
            return false;
        }
        d += 1;
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn finds_rank_minimal_missing_direction() {
        let r = synthesize_min_cost(
            101,
            3,
            &[vec![1, 0, 0]],
            &[vec![1, 0, 0], vec![0, 1, 0]],
            &[vec![1, 0, 0], vec![0, 1, 0], vec![0, 0, 1]],
            &[2, 1, 5],
            100,
        )
        .unwrap();
        assert_eq!(r.selected_rows, vec![1]);
    }
}
