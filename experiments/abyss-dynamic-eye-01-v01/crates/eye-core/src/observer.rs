use crate::{
    fixture::NumericFixture,
    score::{ScoredId, dot_i128, permitted_candidates, top_k},
};

#[derive(Clone, Debug, serde::Serialize)]
pub struct SelectiveResult {
    pub ids: Vec<u32>,
    pub scores: Vec<i128>,
    pub coordinates_observed: usize,
    pub logical_observed_bytes: usize,
    pub index_build_bytes: usize,
    pub blocks_observed: usize,
    pub interval_checks: usize,
    pub elapsed_ns: u128,
    pub certified_membership_before_exact_winner_scores: bool,
    pub certificate_depth: usize,
    pub observed_dimensions: Vec<usize>,
}

#[derive(Clone, Debug)]
pub struct CoordinateEnvelope {
    pub min: Vec<i16>,
    pub max: Vec<i16>,
    pub build_bytes: usize,
    pub build_ns: u128,
}

pub fn build_coordinate_envelope(
    f: &NumericFixture,
    scope_ids: &[u32],
) -> Result<CoordinateEnvelope, &'static str> {
    let started = std::time::Instant::now();
    let mut min = vec![i16::MAX; f.d];
    let mut max = vec![i16::MIN; f.d];
    if scope_ids.is_empty() || scope_ids.iter().any(|&id| id as usize >= f.n) {
        return Err("empty or out-of-range envelope scope");
    }
    for &id in scope_ids {
        let row = f
            .vector(id as usize)
            .ok_or("envelope scope missing source vector")?;
        for j in 0..f.d {
            min[j] = min[j].min(row[j]);
            max[j] = max[j].max(row[j]);
        }
    }
    let build_bytes = scope_ids
        .len()
        .checked_mul(f.d)
        .and_then(|x| x.checked_mul(2))
        .ok_or("envelope byte count overflow")?;
    Ok(CoordinateEnvelope {
        min,
        max,
        build_bytes,
        build_ns: started.elapsed().as_nanos(),
    })
}

pub fn query_selective(
    f: &NumericFixture,
    envelope: &CoordinateEnvelope,
    consumer: usize,
    query_id: usize,
    k: usize,
    adaptive: bool,
) -> Result<SelectiveResult, &'static str> {
    let started = std::time::Instant::now();
    let q = f.query(query_id).ok_or("query id out of range")?;
    let ids = permitted_candidates(f, consumer);
    if ids.len() < k {
        return Err("permitted candidate scope smaller than k");
    }
    if envelope.min.len() != f.d || envelope.max.len() != f.d {
        return Err("coordinate envelope dimension mismatch");
    }
    let lo = &envelope.min;
    let hi = &envelope.max;
    let mut order: Vec<usize> = (0..f.d).collect();
    if adaptive {
        order.sort_unstable_by(|&a, &b| {
            i32::from(q[b])
                .abs()
                .cmp(&i32::from(q[a]).abs())
                .then_with(|| a.cmp(&b))
        });
    }
    let mut partial = vec![0i128; ids.len()];
    let mut lower = vec![0i128; ids.len()];
    let mut upper = vec![0i128; ids.len()];
    for p in 0..ids.len() {
        for j in 0..f.d {
            let a = i128::from(q[j]) * i128::from(lo[j]);
            let b = i128::from(q[j]) * i128::from(hi[j]);
            lower[p] = lower[p]
                .checked_add(a.min(b))
                .ok_or("initial lower bound overflow")?;
            upper[p] = upper[p]
                .checked_add(a.max(b))
                .ok_or("initial upper bound overflow")?;
        }
    }
    let mut interval_checks = ids.len();
    let mut depth = 0usize;
    let mut membership = certify_membership(&ids, &lower, &upper, k)?;
    let mut observed_dimensions = Vec::with_capacity(f.d);
    for &coord in &order {
        if membership {
            break;
        }
        for (p, &id) in ids.iter().enumerate() {
            let x = f
                .vector(id as usize)
                .ok_or("candidate outside vector population")?[coord];
            let exact = i128::from(x) * i128::from(q[coord]);
            let a = i128::from(lo[coord]) * i128::from(q[coord]);
            let b = i128::from(hi[coord]) * i128::from(q[coord]);
            lower[p] = lower[p]
                .checked_sub(a.min(b))
                .and_then(|v| v.checked_add(exact))
                .ok_or("incremental lower bound overflow")?;
            upper[p] = upper[p]
                .checked_sub(a.max(b))
                .and_then(|v| v.checked_add(exact))
                .ok_or("incremental upper bound overflow")?;
            partial[p] = partial[p]
                .checked_add(exact)
                .ok_or("partial score overflow")?;
        }
        depth += 1;
        observed_dimensions.push(coord);
        interval_checks += ids.len();
        membership = certify_membership(&ids, &lower, &upper, k)?;
    }
    if !membership {
        return Err("full coordinate acquisition failed to certify exact membership");
    }
    // Exact scores are a separate obligation: finish only selected winners, then rank them exactly.
    let mut winners: Vec<usize> = (0..ids.len()).collect();
    winners.select_nth_unstable_by(k - 1, |&a, &b| {
        lower[b].cmp(&lower[a]).then_with(|| ids[a].cmp(&ids[b]))
    });
    winners.truncate(k);
    let mut exact = Vec::with_capacity(k);
    let mut exact_coord_count = 0usize;
    for p in winners {
        let id = ids[p];
        let score = if q.iter().all(|&x| x == 0) {
            0
        } else {
            let row = f.vector(id as usize).ok_or("winner outside source")?;
            exact_coord_count = exact_coord_count
                .checked_add(f.d - depth)
                .ok_or("winner acquisition count overflow")?;
            dot_i128(row, q).map_err(|_| "exact score overflow")?
        };
        exact.push(ScoredId { id, score });
    }
    let acquired_coords = ids
        .len()
        .checked_mul(depth)
        .and_then(|x| x.checked_add(exact_coord_count))
        .ok_or("acquisition count overflow")?;
    let exact = top_k(exact, k).map_err(|_| "invalid k")?;
    Ok(SelectiveResult {
        ids: exact.iter().map(|x| x.id).collect(),
        scores: exact.iter().map(|x| x.score).collect(),
        coordinates_observed: acquired_coords,
        logical_observed_bytes: acquired_coords
            .checked_mul(2)
            .ok_or("byte count overflow")?,
        index_build_bytes: envelope.build_bytes,
        blocks_observed: depth,
        interval_checks,
        elapsed_ns: started.elapsed().as_nanos(),
        certified_membership_before_exact_winner_scores: membership,
        certificate_depth: depth,
        observed_dimensions,
    })
}

fn certify_membership(
    ids: &[u32],
    lower: &[i128],
    upper: &[i128],
    k: usize,
) -> Result<bool, &'static str> {
    if k == 0 || k > ids.len() || lower.len() != ids.len() || upper.len() != ids.len() {
        return Err("malformed interval ranking state");
    }
    if k == ids.len() {
        return Ok(true);
    }
    let mut order: Vec<usize> = (0..ids.len()).collect();
    order.select_nth_unstable_by(k - 1, |&a, &b| {
        lower[b].cmp(&lower[a]).then_with(|| ids[a].cmp(&ids[b]))
    });
    let boundary = order[k - 1];
    for &o in &order[k..] {
        if !(lower[boundary] > upper[o] || (lower[boundary] == upper[o] && ids[boundary] < ids[o]))
        {
            return Ok(false);
        }
    }
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn interval_certificate_matches_exact_when_admitted() {
        let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../data/frozen/numeric-dev-isotropic.de01");
        let f = NumericFixture::open(root).unwrap();
        for consumer in 0..3 {
            let allowed = crate::score::permitted_candidates(&f, consumer);
            let env = build_coordinate_envelope(&f, &allowed).unwrap();
            for q in 0..f.nq {
                let a = query_selective(&f, &env, consumer, q, 4, false).unwrap();
                let b = crate::score::exact_permitted_top_k(&f, consumer, q, 4).unwrap();
                assert_eq!(a.ids, b.iter().map(|s| s.id).collect::<Vec<_>>());
                assert_eq!(a.scores, b.iter().map(|s| s.score).collect::<Vec<_>>());
            }
        }
    }
}
