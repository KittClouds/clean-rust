use serde::Serialize;

#[derive(Debug, Clone, Serialize)]
pub struct HorizonCell {
    pub n: usize,
    pub k: usize,
    pub h: usize,
    pub prefix_len: usize,
    pub predicted_classes: u128,
    pub observed_classes: usize,
    pub equivalence_verified: bool,
}

pub fn evaluate_small_horizons() -> Vec<HorizonCell> {
    [(5usize, 2usize, 0usize), (6, 2, 1), (6, 2, 2), (6, 2, 4)]
        .into_iter()
        .map(|(n, k, h)| verify_horizon(n, k, h))
        .collect()
}

pub fn verify_horizon(n: usize, k: usize, h: usize) -> HorizonCell {
    assert!(n <= 8 && k > 0 && k <= n);
    let m = n.min(k.saturating_add(h));
    let predicted = factorial_ratio(n, m);
    let mut permutations = Vec::new();
    permute(&mut (0..n).collect::<Vec<_>>(), 0, &mut permutations);
    let mut signatures = std::collections::HashSet::with_capacity(permutations.len());
    for order in &permutations {
        signatures.insert(continuation_signature(order, k, h));
    }
    let observed = signatures.len();
    HorizonCell {
        n,
        k,
        h,
        prefix_len: m,
        predicted_classes: predicted,
        observed_classes: observed,
        equivalence_verified: predicted == observed as u128,
    }
}

fn factorial_ratio(n: usize, m: usize) -> u128 {
    (n - m + 1..=n).fold(1u128, |acc, v| acc.saturating_mul(v as u128))
}

fn permute(items: &mut [usize], at: usize, out: &mut Vec<Vec<usize>>) {
    if at == items.len() {
        out.push(items.to_vec());
        return;
    }
    for i in at..items.len() {
        items.swap(at, i);
        permute(items, at + 1, out);
        items.swap(at, i);
    }
}

fn continuation_signature(order: &[usize], k: usize, h: usize) -> Vec<Vec<usize>> {
    let mut words = Vec::new();
    words.push(Vec::new());
    expand_deletion_words(order.len(), h, &mut Vec::new(), &mut words);
    let mut signature = Vec::new();
    for word in words {
        let deleted: std::collections::HashSet<usize> = word.iter().copied().collect();
        let answer: Vec<usize> = order
            .iter()
            .copied()
            .filter(|id| !deleted.contains(id))
            .take(k)
            .collect();
        signature.push(answer);
    }
    signature
}

fn expand_deletion_words(n: usize, h: usize, prefix: &mut Vec<usize>, out: &mut Vec<Vec<usize>>) {
    if prefix.len() == h {
        return;
    }
    for id in 0..n {
        if !prefix.contains(&id) {
            prefix.push(id);
            out.push(prefix.clone());
            expand_deletion_words(n, h, prefix, out);
            prefix.pop();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn deletion_only_continuation_classes_match_the_prefix_formula() {
        let cells = evaluate_small_horizons();
        assert!(cells.iter().all(|c| c.equivalence_verified));
        assert_eq!(cells[1].predicted_classes, 120);
        assert_eq!(cells[2].predicted_classes, 360);
    }
}
