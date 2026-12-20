use crate::score::{ScoredId, dot_i128, top_k};

#[derive(Clone, Debug)]
pub struct MutationReceipt<'a> {
    pub source: &'a str,
    pub old_generation: &'a str,
    pub new_generation: &'a str,
    pub changed_ids: &'a [u32],
    pub population_size: usize,
    pub complete: bool,
}

pub fn repair_retained_all_scores(
    receipt: &MutationReceipt<'_>,
    retained: &[ScoredId],
    changed_vectors: &[(u32, &[i16])],
    query: &[i16],
    k: usize,
) -> Result<Vec<ScoredId>, &'static str> {
    if !receipt.complete
        || receipt.old_generation == receipt.new_generation
        || receipt.source.is_empty()
    {
        return Err("mutation receipt incomplete or generation/source invalid");
    }
    if receipt.population_size == 0 || retained.len() != receipt.population_size {
        return Err("retained score index does not cover the complete population");
    }
    let mut retained_ids: Vec<u32> = retained.iter().map(|s| s.id).collect();
    retained_ids.sort_unstable();
    if retained_ids
        .iter()
        .enumerate()
        .any(|(i, &id)| id as usize != i)
    {
        return Err("retained score index has missing or duplicate population IDs");
    }
    if changed_vectors.len() != receipt.changed_ids.len() {
        return Err("changed vector coverage differs from receipt");
    }
    let mut ids: Vec<u32> = changed_vectors.iter().map(|x| x.0).collect();
    ids.sort_unstable();
    let mut expected = receipt.changed_ids.to_vec();
    expected.sort_unstable();
    if expected
        .iter()
        .any(|&id| id as usize >= receipt.population_size)
        || expected.windows(2).any(|w| w[0] == w[1])
    {
        return Err("mutation receipt has out-of-range or duplicate changed IDs");
    }
    if ids != expected {
        return Err("changed vector IDs differ from authenticated receipt");
    }
    let mut repaired = retained.to_vec();
    for &(id, row) in changed_vectors {
        let entry = repaired
            .iter_mut()
            .find(|s| s.id == id)
            .ok_or("changed ID missing from retained complete score index")?;
        entry.score = dot_i128(row, query).map_err(|_| "score overflow or dimension mismatch")?;
    }
    top_k(repaired, k).map_err(|_| "invalid k")
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn mutation_requires_complete_exact_delta() {
        let prior: Vec<_> = (0..4)
            .map(|id| ScoredId {
                id,
                score: i128::from(id),
            })
            .collect();
        let r = MutationReceipt {
            source: "s",
            old_generation: "g0",
            new_generation: "g1",
            changed_ids: &[3],
            population_size: 4,
            complete: true,
        };
        let got = repair_retained_all_scores(&r, &prior, &[(3, &[10i16])], &[1i16], 2).unwrap();
        assert_eq!(got[0].id, 3);
        let bad = MutationReceipt {
            complete: false,
            ..r
        };
        assert!(repair_retained_all_scores(&bad, &prior, &[(3, &[10i16])], &[1i16], 2).is_err());
    }
}
