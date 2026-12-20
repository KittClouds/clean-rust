use serde::Serialize;

#[derive(Clone, Debug)]
pub struct EyeBounds {
    pub eye_id: String,
    pub source: String,
    pub generation: String,
    pub scope: String,
    pub arithmetic: String,
    pub query_id: String,
    pub candidate_ids: Vec<u32>,
    pub k: usize,
    pub intervals: Vec<(i128, i128)>,
}

#[derive(Clone, Debug, Serialize)]
pub struct IntersectionResult {
    pub status: String,
    pub certifies_ordered_top_k: bool,
    pub top_k: Vec<u32>,
    pub intervals: Vec<(i128, i128)>,
    pub reason: String,
}

pub fn intersect(eyes: &[EyeBounds]) -> IntersectionResult {
    let refuse = |reason: &str| IntersectionResult {
        status: "REFUSED".into(),
        certifies_ordered_top_k: false,
        top_k: vec![],
        intervals: vec![],
        reason: reason.into(),
    };
    if eyes.is_empty() {
        return refuse("no eyes supplied");
    }
    let first = &eyes[0];
    if first.k == 0 || first.k >= first.candidate_ids.len() {
        return refuse("invalid k or incomplete outsider set");
    }
    if first.intervals.len() != first.candidate_ids.len() {
        return refuse("interval coverage incomplete");
    }
    for eye in &eyes[1..] {
        if eye.source != first.source
            || eye.generation != first.generation
            || eye.scope != first.scope
            || eye.arithmetic != first.arithmetic
            || eye.query_id != first.query_id
            || eye.candidate_ids != first.candidate_ids
            || eye.k != first.k
        {
            return refuse("source/generation/scope/arithmetic/query/candidate/k binding mismatch");
        }
        if eye.intervals.len() != eye.candidate_ids.len() {
            return refuse("interval coverage incomplete");
        }
    }
    let mut common = first.intervals.clone();
    for eye in &eyes[1..] {
        for (i, &(lo, hi)) in eye.intervals.iter().enumerate() {
            if lo > hi {
                return refuse("malformed interval");
            }
            common[i].0 = common[i].0.max(lo);
            common[i].1 = common[i].1.min(hi);
            if common[i].0 > common[i].1 {
                return IntersectionResult {
                    status: "CONTRADICTION".into(),
                    certifies_ordered_top_k: false,
                    top_k: vec![],
                    intervals: vec![],
                    reason: "compatible identities carry disjoint intervals".into(),
                };
            }
        }
    }
    if common.iter().any(|&(lo, hi)| lo > hi) {
        return refuse("malformed interval");
    }
    let mut lower_order: Vec<usize> = (0..common.len()).collect();
    lower_order.sort_unstable_by(|&a, &b| {
        common[b]
            .0
            .cmp(&common[a].0)
            .then_with(|| first.candidate_ids[a].cmp(&first.candidate_ids[b]))
    });
    let winners = &lower_order[..first.k];
    let mut certified = true;
    for &w in winners {
        for o in 0..common.len() {
            if winners.contains(&o) {
                continue;
            }
            let safe = common[w].0 > common[o].1
                || (common[w].0 == common[o].1 && first.candidate_ids[w] < first.candidate_ids[o]);
            if !safe {
                certified = false;
            }
        }
    }
    let top_k = winners.iter().map(|&i| first.candidate_ids[i]).collect();
    IntersectionResult {
        status: "INTERSECTED".into(),
        certifies_ordered_top_k: certified,
        top_k,
        intervals: common,
        reason: if certified {
            "all winner lower endpoints dominate every outsider upper endpoint under canonical ID ties".into()
        } else {
            "compatible bounds intersect but leave an ordering ambiguity".into()
        },
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn eye(id: &str, generation: &str, bounds: Vec<(i128, i128)>) -> EyeBounds {
        EyeBounds {
            eye_id: id.into(),
            source: "s".into(),
            generation: generation.into(),
            scope: "c".into(),
            arithmetic: "i128".into(),
            query_id: "q".into(),
            candidate_ids: vec![0, 1, 2],
            k: 1,
            intervals: bounds,
        }
    }
    #[test]
    fn incompatible_generation_refuses() {
        assert_eq!(
            intersect(&[
                eye("a", "g0", vec![(2, 4), (0, 2), (0, 0)]),
                eye("b", "g1", vec![(2, 4), (0, 2), (0, 0)])
            ])
            .status,
            "REFUSED"
        );
    }
    #[test]
    fn intervals_can_certify_after_intersection() {
        let r = intersect(&[
            eye("a", "g0", vec![(9, 13), (8, 12), (1, 7)]),
            eye("b", "g0", vec![(11, 12), (9, 11), (4, 6)]),
        ]);
        assert!(r.certifies_ordered_top_k);
    }
}
