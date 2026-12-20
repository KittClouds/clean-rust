//! Bounded geometric primitives for GF-03. Dense identifiers and row-major arrays
//! keep the candidate paths predictable; each matrix is immutable per generation.
use std::fmt;

pub const MAX_OBJECTS: usize = 128;
pub const MAX_MATRIX_BYTES: usize = 256 * 1024 * 1024;

#[derive(Clone, Debug, PartialEq)]
pub enum GeoError {
    Empty,
    TooLarge,
    Shape,
    NonFinite,
    InvalidK,
    NoCandidate,
    BadCoordinate,
    InvalidConstraint,
}
impl fmt::Display for GeoError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for GeoError {}

#[derive(Clone, Debug)]
pub struct DistanceMatrix {
    n: usize,
    values: Vec<f64>,
}
impl DistanceMatrix {
    pub fn new(n: usize, values: Vec<f64>) -> Result<Self, GeoError> {
        if n == 0 {
            return Err(GeoError::Empty);
        }
        if n > MAX_OBJECTS
            || n.checked_mul(n)
                .and_then(|x| x.checked_mul(8))
                .filter(|b| *b <= MAX_MATRIX_BYTES)
                .is_none()
        {
            return Err(GeoError::TooLarge);
        }
        if values.len() != n * n {
            return Err(GeoError::Shape);
        }
        if values.iter().any(|x| !x.is_finite()) {
            return Err(GeoError::NonFinite);
        }
        Ok(Self { n, values })
    }
    #[inline]
    pub fn n(&self) -> usize {
        self.n
    }
    #[inline]
    pub fn get(&self, a: usize, b: usize) -> f64 {
        self.values[a * self.n + b]
    }
    pub fn row(&self, a: usize) -> &[f64] {
        &self.values[a * self.n..(a + 1) * self.n]
    }
    pub fn bytes(&self) -> usize {
        self.values.capacity() * 8
    }
    pub fn validate_metric(&self, tol: f64) -> Result<(), MetricViolation> {
        for i in 0..self.n {
            if self.get(i, i).abs() > tol {
                return Err(MetricViolation::Diagonal(i, self.get(i, i)));
            }
            for j in 0..self.n {
                let d = self.get(i, j);
                if d < -tol {
                    return Err(MetricViolation::Negative(i, j, d));
                }
                if (d - self.get(j, i)).abs() > tol {
                    return Err(MetricViolation::Asymmetric(i, j, d, self.get(j, i)));
                }
            }
        }
        for i in 0..self.n {
            for j in 0..self.n {
                for k in 0..self.n {
                    let (a, b, c) = (self.get(i, j), self.get(j, k), self.get(i, k));
                    if c > a + b + tol {
                        return Err(MetricViolation::Triangle {
                            i,
                            j,
                            k,
                            direct: c,
                            via: a + b,
                        });
                    }
                }
            }
        }
        Ok(())
    }
}

#[derive(Clone, Debug, PartialEq)]
pub enum MetricViolation {
    Diagonal(usize, f64),
    Negative(usize, usize, f64),
    Asymmetric(usize, usize, f64, f64),
    Triangle {
        i: usize,
        j: usize,
        k: usize,
        direct: f64,
        via: f64,
    },
}
#[derive(Clone, Debug, PartialEq)]
pub struct ConstraintWitness {
    pub lower_pair: (usize, usize),
    pub demanded_lower: f64,
    pub upper_closure: f64,
    pub path: Vec<usize>,
}
#[derive(Clone, Debug, PartialEq)]
pub enum ConstraintFailure {
    InvalidInput(GeoError),
    Contradiction(ConstraintWitness),
}
impl fmt::Display for ConstraintFailure {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for ConstraintFailure {}
#[derive(Clone, Debug)]
pub struct MetricClosure {
    pub n: usize,
    distances: Vec<f64>,
    pub within_component: Vec<bool>,
    pub completion_distance: Option<f64>,
}
impl MetricClosure {
    pub fn distance(&self, a: usize, b: usize) -> f64 {
        self.distances[a * self.n + b]
    }
    pub fn dense(&self) -> &[f64] {
        &self.distances
    }
}

/// Sparse positive upper constraints close by shortest paths. A lower bound above that closure
/// returns a concrete upper-path witness. Disconnected components can be completed with one
/// constant cross-distance, keeping absence distinct from an infinite negative result.
pub fn close_metric_constraints(
    n: usize,
    upper: &[(usize, usize, f64)],
    lower: &[(usize, usize, f64)],
) -> Result<MetricClosure, ConstraintFailure> {
    if n == 0 {
        return Err(ConstraintFailure::InvalidInput(GeoError::Empty));
    }
    if n > MAX_OBJECTS {
        return Err(ConstraintFailure::InvalidInput(GeoError::TooLarge));
    }
    let mut d = vec![f64::INFINITY; n * n];
    let mut next = vec![None; n * n];
    for i in 0..n {
        d[i * n + i] = 0.0;
        next[i * n + i] = Some(i)
    }
    for &(a, b, w) in upper {
        if a >= n || b >= n || !w.is_finite() || w <= 0.0 {
            return Err(ConstraintFailure::InvalidInput(GeoError::InvalidConstraint));
        }
        if w < d[a * n + b] {
            d[a * n + b] = w;
            d[b * n + a] = w;
            next[a * n + b] = Some(b);
            next[b * n + a] = Some(a)
        }
    }
    for k in 0..n {
        for i in 0..n {
            let ik = d[i * n + k];
            if !ik.is_finite() {
                continue;
            }
            for j in 0..n {
                let kj = d[k * n + j];
                if !kj.is_finite() {
                    continue;
                }
                let cand = ik + kj;
                if cand < d[i * n + j] {
                    d[i * n + j] = cand;
                    next[i * n + j] = next[i * n + k]
                }
            }
        }
    }
    let mut component = vec![usize::MAX; n];
    let mut nc = 0;
    for i in 0..n {
        if component[i] == usize::MAX {
            for j in i..n {
                if d[i * n + j].is_finite() {
                    component[j] = nc
                }
            }
            nc += 1
        }
    }
    for &(a, b, lo) in lower {
        if a >= n || b >= n || !lo.is_finite() || lo < 0.0 {
            return Err(ConstraintFailure::InvalidInput(GeoError::InvalidConstraint));
        }
        let hi = d[a * n + b];
        if hi.is_finite() && lo > hi {
            let mut path = vec![a];
            let mut u = a;
            for _ in 0..=n {
                if u == b {
                    break;
                }
                let Some(v) = next[u * n + b] else { break };
                u = v;
                path.push(u)
            }
            return Err(ConstraintFailure::Contradiction(ConstraintWitness {
                lower_pair: (a, b),
                demanded_lower: lo,
                upper_closure: hi,
                path,
            }));
        }
    }
    let mut max_d = 0.0_f64;
    for x in &d {
        if x.is_finite() {
            max_d = max_d.max(*x)
        }
    }
    let mut max_cross_lower = 0.0_f64;
    for &(a, b, lo) in lower {
        if a < n && b < n && component[a] != component[b] {
            max_cross_lower = max_cross_lower.max(lo)
        }
    }
    let has_cross = nc > 1;
    let completion = if has_cross {
        Some(max_d.max(max_cross_lower).max(f64::MIN_POSITIVE))
    } else {
        None
    };
    let mut same = vec![false; n * n];
    for i in 0..n {
        for j in 0..n {
            same[i * n + j] = component[i] == component[j];
            if !same[i * n + j] {
                d[i * n + j] = completion.unwrap_or(f64::INFINITY)
            }
        }
    }
    Ok(MetricClosure {
        n,
        distances: d,
        within_component: same,
        completion_distance: completion,
    })
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Bound {
    pub lower: f64,
    pub upper: f64,
}
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Ranked {
    pub object: usize,
    pub distance: f64,
}
#[derive(Clone, Debug, PartialEq)]
pub struct TopK {
    pub hits: Vec<Ranked>,
    pub refined: usize,
    pub bound_checks: usize,
    pub delivered_bytes: usize,
}
#[derive(Clone, Debug)]
pub struct LandmarkIndex {
    n: usize,
    pub landmarks: Vec<usize>,
    lower: Vec<f64>,
    upper: Vec<f64>,
}
impl LandmarkIndex {
    pub fn build(dm: &DistanceMatrix, landmarks: Vec<usize>, step: f64) -> Self {
        let mut lower = Vec::with_capacity(landmarks.len() * dm.n);
        let mut upper = Vec::with_capacity(landmarks.len() * dm.n);
        for &l in &landmarks {
            for &d in dm.row(l) {
                let (lo, hi) = coded(d, step);
                lower.push(lo);
                upper.push(hi);
            }
        }
        Self {
            n: dm.n,
            landmarks,
            lower,
            upper,
        }
    }
    pub fn bytes(&self) -> usize {
        self.landmarks.capacity() * 8 + (self.lower.capacity() + self.upper.capacity()) * 8
    }
}

#[inline]
fn next_down(x: f64) -> f64 {
    if x.is_nan() || x == f64::NEG_INFINITY {
        return x;
    }
    if x == 0.0 {
        return -f64::from_bits(1);
    }
    if x > 0.0 {
        f64::from_bits(x.to_bits() - 1)
    } else {
        f64::from_bits(x.to_bits() + 1)
    }
}
#[inline]
fn next_up(x: f64) -> f64 {
    if x.is_nan() || x == f64::INFINITY {
        return x;
    }
    if x == 0.0 {
        return f64::from_bits(1);
    }
    if x > 0.0 {
        f64::from_bits(x.to_bits() + 1)
    } else {
        f64::from_bits(x.to_bits() - 1)
    }
}
#[inline]
fn coded(x: f64, step: f64) -> (f64, f64) {
    let (lo, hi) = if step <= 0.0 {
        (x, x)
    } else {
        ((x / step).floor() * step, (x / step).ceil() * step)
    };
    (next_down(lo).max(0.0), next_up(hi))
}
#[inline]
fn gap(a: (f64, f64), b: (f64, f64)) -> f64 {
    next_down((a.0 - b.1).max(b.0 - a.1)).max(0.0)
}

/// Triangle lower bound from outward-rounded landmark distances; sum upper is conservative.
pub fn landmark_bound(
    dm: &DistanceMatrix,
    landmarks: &[usize],
    query: usize,
    candidate: usize,
    step: f64,
) -> Bound {
    let (mut lo, mut hi) = (0.0_f64, f64::INFINITY);
    for &l in landmarks {
        let a = coded(dm.get(l, query), step);
        let b = coded(dm.get(l, candidate), step);
        lo = lo.max(gap(a, b));
        hi = hi.min(next_up(a.1 + b.1));
    }
    Bound {
        lower: lo,
        upper: hi,
    }
}

/// Certified exact top-k over the explicit complete pool. Equal lower bounds are refined,
/// preserving deterministic object-ID tie order. The closure is called only for refined items.
pub fn certified_topk_query<F: FnMut(usize) -> f64>(
    dm: &DistanceMatrix,
    landmarks: &[usize],
    query_to_landmarks: &[f64],
    k: usize,
    step: f64,
    mut exact: F,
) -> Result<TopK, GeoError> {
    if k == 0 || k > dm.n || query_to_landmarks.len() != landmarks.len() {
        return Err(GeoError::InvalidK);
    }
    let mut order: Vec<(f64, usize)> = (0..dm.n)
        .map(|x| {
            let mut lo = 0.0_f64;
            for (ix, &l) in landmarks.iter().enumerate() {
                lo = lo.max(gap(
                    coded(query_to_landmarks[ix], step),
                    coded(dm.get(l, x), step),
                ));
            }
            (lo, x)
        })
        .collect();
    order.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)));
    let mut hits: Vec<Ranked> = Vec::with_capacity(k);
    let mut refined = 0;
    for (lo, id) in order {
        hits.sort_by(|a, b| {
            a.distance
                .total_cmp(&b.distance)
                .then(a.object.cmp(&b.object))
        });
        if hits.len() >= k && lo > hits[k - 1].distance {
            break;
        }
        hits.push(Ranked {
            object: id,
            distance: exact(id),
        });
        refined += 1;
    }
    hits.sort_by(|a, b| {
        a.distance
            .total_cmp(&b.distance)
            .then(a.object.cmp(&b.object))
    });
    if hits.len() < k {
        return Err(GeoError::NoCandidate);
    }
    hits.truncate(k);
    Ok(TopK {
        hits,
        refined,
        bound_checks: dm.n * landmarks.len(),
        delivered_bytes: k * std::mem::size_of::<Ranked>(),
    })
}

/// Search against the materialized interval rows. Only landmark distances are acquired before
/// the candidate scan; exact numerical calls happen solely for ambiguous candidates.
pub fn certified_topk_index<F: FnMut(usize) -> f64>(
    index: &LandmarkIndex,
    query_to_landmarks: &[f64],
    k: usize,
    step: f64,
    mut exact: F,
) -> Result<TopK, GeoError> {
    if k == 0 || k > index.n || query_to_landmarks.len() != index.landmarks.len() {
        return Err(GeoError::InvalidK);
    }
    let q: Vec<(f64, f64)> = query_to_landmarks.iter().map(|d| coded(*d, step)).collect();
    let mut order: Vec<(f64, usize)> = (0..index.n)
        .map(|x| {
            let mut lo = 0.0_f64;
            for (lix, _) in index.landmarks.iter().enumerate() {
                let ix = lix * index.n + x;
                lo = lo.max(gap(q[lix], (index.lower[ix], index.upper[ix])));
            }
            (lo, x)
        })
        .collect();
    order.sort_by(|a, b| a.0.total_cmp(&b.0).then(a.1.cmp(&b.1)));
    let mut hits: Vec<Ranked> = Vec::with_capacity(k);
    let mut refined = 0;
    for (lo, id) in order {
        hits.sort_by(|a, b| {
            a.distance
                .total_cmp(&b.distance)
                .then(a.object.cmp(&b.object))
        });
        if hits.len() >= k && lo > hits[k - 1].distance {
            break;
        }
        hits.push(Ranked {
            object: id,
            distance: exact(id),
        });
        refined += 1;
    }
    hits.sort_by(|a, b| {
        a.distance
            .total_cmp(&b.distance)
            .then(a.object.cmp(&b.object))
    });
    if hits.len() < k {
        return Err(GeoError::NoCandidate);
    }
    hits.truncate(k);
    Ok(TopK {
        hits,
        refined,
        bound_checks: index.n * index.landmarks.len(),
        delivered_bytes: k * std::mem::size_of::<Ranked>(),
    })
}

pub fn farthest_first(dm: &DistanceMatrix, k: usize, start: usize) -> Vec<usize> {
    let k = k.min(dm.n);
    if k == 0 {
        return Vec::new();
    }
    let mut out = Vec::with_capacity(k);
    let mut mins = vec![f64::INFINITY; dm.n];
    let mut cur = start % dm.n;
    while out.len() < k {
        out.push(cur);
        for (i, m) in mins.iter_mut().enumerate() {
            *m = m.min(dm.get(cur, i));
        }
        cur = (0..dm.n)
            .filter(|i| !out.contains(i))
            .max_by(|a, b| mins[*a].total_cmp(&mins[*b]).then_with(|| b.cmp(a)))
            .unwrap_or(cur);
    }
    out
}
pub fn uniform_landmarks(n: usize, k: usize) -> Vec<usize> {
    if n == 0 || k == 0 {
        return Vec::new();
    }
    let k = k.min(n);
    (0..k).map(|i| i * n / k).collect()
}
pub fn degree_landmarks(n: usize, k: usize, edges: &[(usize, usize, f64)]) -> Vec<usize> {
    let mut degree = vec![0; n];
    for &(a, b, _) in edges {
        if a < n && b < n {
            degree[a] += 1;
            degree[b] += 1;
        }
    }
    let mut ids: Vec<usize> = (0..n).collect();
    ids.sort_by(|a, b| degree[*b].cmp(&degree[*a]).then(a.cmp(b)));
    ids.truncate(k.min(n));
    ids
}
pub fn deterministic_random_landmarks(n: usize, k: usize, seed: u64) -> Vec<usize> {
    let mut ids: Vec<usize> = (0..n).collect();
    let mut x = seed | 1;
    for i in (1..n).rev() {
        x = x
            .wrapping_mul(6364136223846793005)
            .wrapping_add(1442695040888963407);
        ids.swap(i, (x as usize) % (i + 1));
    }
    ids.truncate(k.min(n));
    ids
}
/// Central-point farthest-first heuristic, used as a decision-oriented strategy proxy.
pub fn decision_landmarks(dm: &DistanceMatrix, k: usize) -> Vec<usize> {
    let center = (0..dm.n)
        .min_by(|a, b| {
            dm.row(*a)
                .iter()
                .sum::<f64>()
                .total_cmp(&dm.row(*b).iter().sum::<f64>())
                .then(a.cmp(b))
        })
        .unwrap_or(0);
    farthest_first(dm, k, center)
}
pub fn interval_intersection(a: Bound, b: Bound) -> Option<Bound> {
    let lo = a.lower.max(b.lower);
    let hi = a.upper.min(b.upper);
    (lo <= hi).then_some(Bound {
        lower: lo,
        upper: hi,
    })
}
pub fn separator_lower(dm: &DistanceMatrix, landmarks: &[usize], a: usize, b: usize) -> f64 {
    landmarks
        .iter()
        .map(|&l| (dm.get(l, a) - dm.get(l, b)).abs())
        .fold(0.0, f64::max)
}

pub fn euclidean(a: &[f64], b: &[f64]) -> Result<f64, GeoError> {
    if a.len() != b.len() {
        return Err(GeoError::BadCoordinate);
    }
    Ok(a.iter()
        .zip(b)
        .map(|(x, y)| (x - y) * (x - y))
        .sum::<f64>()
        .sqrt())
}
/// SIMD Euclidean distance with a zero-filled scalar tail. Kept separate so its complete
/// construction cost can be compared against the scalar numerical reference.
pub fn euclidean_simd(a: &[f64], b: &[f64]) -> Result<f64, GeoError> {
    if a.len() != b.len() {
        return Err(GeoError::BadCoordinate);
    }
    let mut sum = wide::f64x4::splat(0.0);
    for (aa, bb) in a.chunks(4).zip(b.chunks(4)) {
        let mut av = [0.0; 4];
        let mut bv = [0.0; 4];
        av[..aa.len()].copy_from_slice(aa);
        bv[..bb.len()].copy_from_slice(bb);
        let delta = wide::f64x4::from(av) - wide::f64x4::from(bv);
        sum += delta * delta;
    }
    Ok(sum.reduce_add().sqrt())
}
/// Spherical geodesic via atan2(cross-norm,dot), avoiding acos loss near zero and pi.
pub fn spherical(a: &[f64], b: &[f64], radius: f64) -> Result<f64, GeoError> {
    if a.len() != 3 || b.len() != 3 || radius <= 0.0 {
        return Err(GeoError::BadCoordinate);
    }
    let norm = |v: &[f64]| v.iter().map(|x| x * x).sum::<f64>().sqrt();
    let (na, nb) = (norm(a), norm(b));
    if na == 0.0 || nb == 0.0 {
        return Err(GeoError::BadCoordinate);
    }
    let u = [a[0] / na, a[1] / na, a[2] / na];
    let v = [b[0] / nb, b[1] / nb, b[2] / nb];
    let c = [
        u[1] * v[2] - u[2] * v[1],
        u[2] * v[0] - u[0] * v[2],
        u[0] * v[1] - u[1] * v[0],
    ];
    let sn = c.iter().map(|x| x * x).sum::<f64>().sqrt();
    let cs = u.iter().zip(v).map(|(x, y)| x * y).sum::<f64>();
    Ok(radius * sn.atan2(cs))
}
/// Poincare ball distance for curvature -c. ln_1p keeps the near-zero case resolved.
pub fn hyperbolic_poincare(a: &[f64], b: &[f64], curvature: f64) -> Result<f64, GeoError> {
    if a.len() != b.len() || a.is_empty() || curvature <= 0.0 {
        return Err(GeoError::BadCoordinate);
    }
    let aa = a.iter().map(|x| x * x).sum::<f64>();
    let bb = b.iter().map(|x| x * x).sum::<f64>();
    if aa >= 1.0 || bb >= 1.0 {
        return Err(GeoError::BadCoordinate);
    }
    let dd = a.iter().zip(b).map(|(x, y)| (x - y) * (x - y)).sum::<f64>();
    let z = 2.0 * curvature * dd / ((1.0 - curvature * aa) * (1.0 - curvature * bb));
    if !z.is_finite() || z < 0.0 {
        return Err(GeoError::BadCoordinate);
    }
    Ok((z + (z * (z + 2.0)).sqrt()).ln_1p() / curvature.sqrt())
}

/// Double-centered Gram eigenvalues. Capped at 32 because this Jacobi reference is cubic.
pub fn classical_spectrum(dm: &DistanceMatrix) -> Result<Vec<f64>, GeoError> {
    let n = dm.n;
    if n > 32 {
        return Err(GeoError::TooLarge);
    }
    let rows: Vec<f64> = (0..n)
        .map(|i| dm.row(i).iter().map(|d| d * d).sum::<f64>() / n as f64)
        .collect();
    let mean = rows.iter().sum::<f64>() / n as f64;
    let mut a = vec![0.0; n * n];
    for i in 0..n {
        for j in 0..n {
            a[i * n + j] = -0.5 * (dm.get(i, j).powi(2) - rows[i] - rows[j] + mean);
        }
    }
    for _ in 0..64 {
        let mut largest = 0.0_f64;
        for p in 0..n {
            for q in p + 1..n {
                let apq = a[p * n + q];
                largest = largest.max(apq.abs());
                if apq.abs() <= 1e-13 {
                    continue;
                }
                let tau = (a[q * n + q] - a[p * n + p]) / (2.0 * apq);
                let sign = if tau >= 0.0 { 1.0 } else { -1.0 };
                let t = sign / (tau.abs() + (1.0 + tau * tau).sqrt());
                let c = 1.0 / (1.0 + t * t).sqrt();
                let s = t * c;
                let app = a[p * n + p];
                let aqq = a[q * n + q];
                a[p * n + p] = app - t * apq;
                a[q * n + q] = aqq + t * apq;
                a[p * n + q] = 0.0;
                a[q * n + p] = 0.0;
                for r in 0..n {
                    if r != p && r != q {
                        let rp = a[r * n + p];
                        let rq = a[r * n + q];
                        let np = c * rp - s * rq;
                        let nq = s * rp + c * rq;
                        a[r * n + p] = np;
                        a[p * n + r] = np;
                        a[r * n + q] = nq;
                        a[q * n + r] = nq;
                    }
                }
            }
        }
        if largest < 1e-11 {
            break;
        }
    }
    let mut e: Vec<f64> = (0..n).map(|i| a[i * n + i]).collect();
    e.sort_by(|x, y| y.total_cmp(x));
    Ok(e)
}
pub fn ordinal_mismatch_count(
    a: &DistanceMatrix,
    b: &DistanceMatrix,
) -> Result<(usize, usize), GeoError> {
    if a.n != b.n {
        return Err(GeoError::Shape);
    }
    let n = a.n;
    let pairs: Vec<(usize, usize)> = (0..n)
        .flat_map(|i| (i + 1..n).map(move |j| (i, j)))
        .collect();
    let (mut bad, mut count) = (0, 0);
    for x in 0..pairs.len() {
        for y in x + 1..pairs.len() {
            let (i, j) = pairs[x];
            let (k, l) = pairs[y];
            if (a.get(i, j) - a.get(k, l)).total_cmp(&0.0)
                != (b.get(i, j) - b.get(k, l)).total_cmp(&0.0)
            {
                bad += 1
            }
            count += 1
        }
    }
    Ok((bad, count))
}
pub fn f32_collision_count(points: &[Vec<f64>]) -> usize {
    let mut n = 0;
    for i in 0..points.len() {
        for j in 0..i {
            if points[i].len() == points[j].len()
                && points[i]
                    .iter()
                    .zip(&points[j])
                    .all(|(a, b)| (*a as f32) == (*b as f32))
            {
                n += 1;
                break;
            }
        }
    }
    n
}
/// Return a concrete closed precedence cycle when an ordinal constraint set is inconsistent.
pub fn precedence_cycle(n: usize, edges: &[(usize, usize)]) -> Option<Vec<usize>> {
    let mut a = vec![Vec::new(); n];
    for &(u, v) in edges {
        if u < n && v < n {
            a[u].push(v)
        }
    }
    fn go(u: usize, a: &[Vec<usize>], c: &mut [u8], s: &mut Vec<usize>) -> Option<Vec<usize>> {
        c[u] = 1;
        s.push(u);
        for &v in &a[u] {
            if c[v] == 0 {
                if let Some(x) = go(v, a, c, s) {
                    return Some(x);
                }
            } else if c[v] == 1 {
                let p = s.iter().position(|x| *x == v).unwrap_or(0);
                let mut x = s[p..].to_vec();
                x.push(v);
                return Some(x);
            }
        }
        s.pop();
        c[u] = 2;
        None
    }
    let mut c = vec![0; n];
    let mut s = Vec::new();
    for u in 0..n {
        if c[u] == 0 {
            if let Some(x) = go(u, &a, &mut c, &mut s) {
                return Some(x);
            }
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;
    fn dm(v: &[f64], n: usize) -> DistanceMatrix {
        DistanceMatrix::new(n, v.to_vec()).unwrap()
    }
    #[test]
    fn metric_and_contradiction() {
        assert!(dm(&[0., 1., 2., 1., 0., 1., 2., 1., 0.], 3)
            .validate_metric(0.)
            .is_ok());
        assert!(matches!(
            dm(&[0., 1., 3., 1., 0., 1., 3., 1., 0.], 3).validate_metric(0.),
            Err(MetricViolation::Triangle { .. })
        ));
    }
    #[test]
    fn outward_bounds_hold_and_ties_refine() {
        let x = dm(&[0., 1.1, 2.2, 1.1, 0., 1.1, 2.2, 1.1, 0.], 3);
        for q in 0..3 {
            for c in 0..3 {
                let b = landmark_bound(&x, &[0, 2], q, c, 0.1);
                assert!(b.lower <= x.get(q, c) && x.get(q, c) <= b.upper)
            }
        }
        let t = dm(&[0., 1., 1., 1., 0., 2., 1., 2., 0.], 3);
        let r = certified_topk_query(&t, &[], &[], 2, 0.1, |i| t.get(0, i)).unwrap();
        assert_eq!(
            r.hits.iter().map(|x| x.object).collect::<Vec<_>>(),
            vec![0, 1]
        );
        assert_eq!(r.refined, 3);
    }
    #[test]
    fn atlas_and_curvature() {
        assert!(interval_intersection(
            Bound {
                lower: 2.,
                upper: 3.
            },
            Bound {
                lower: 0.,
                upper: 1.
            }
        )
        .is_none());
        assert!(
            (spherical(&[1., 0., 0.], &[0., 1., 0.], 1.).unwrap() - std::f64::consts::FRAC_PI_2)
                .abs()
                < 1e-14
        );
        assert!(hyperbolic_poincare(&[0., 0.], &[1e-9, 0.], 1.).unwrap() > 0.0);
    }
    #[test]
    fn simd_distance_matches_scalar_for_tails() {
        for n in 1..18 {
            let a: Vec<f64> = (0..n).map(|i| i as f64 * 0.125).collect();
            let b: Vec<f64> = (0..n).map(|i| (i as f64 - 3.0) * 0.0625).collect();
            assert!(
                (euclidean(&a, &b).unwrap() - euclidean_simd(&a, &b).unwrap()).abs()
                    < 1e-12 * n as f64
            );
        }
    }
    #[test]
    fn mds_order_and_precision_controls() {
        let s = dm(
            &[
                0.,
                1.,
                2_f64.sqrt(),
                1.,
                1.,
                0.,
                1.,
                2_f64.sqrt(),
                2_f64.sqrt(),
                1.,
                0.,
                1.,
                1.,
                2_f64.sqrt(),
                1.,
                0.,
            ],
            4,
        );
        assert!(
            classical_spectrum(&s)
                .unwrap()
                .iter()
                .filter(|x| **x > 1e-8)
                .count()
                <= 2
        );
        assert_eq!(
            classical_spectrum(&dm(&[0., 1., 1., 1., 0., 1., 1., 1., 0.], 3))
                .unwrap()
                .iter()
                .filter(|x| **x > 1e-8)
                .count(),
            2
        );
        assert_eq!(
            precedence_cycle(3, &[(0, 1), (1, 2), (2, 0)]).unwrap(),
            vec![0, 1, 2, 0]
        );
        assert_eq!(f32_collision_count(&[vec![16777216.], vec![16777217.]]), 1);
    }
    #[test]
    fn sparse_constraint_closure_and_path_certificate() {
        let upper = [(0, 1, 2.0), (1, 2, 3.0)];
        let feasible = close_metric_constraints(3, &upper, &[(0, 2, 5.0)]).unwrap();
        assert_eq!(feasible.distance(0, 2), 5.0);
        let e = close_metric_constraints(3, &upper, &[(0, 2, 6.0)]).unwrap_err();
        assert!(
            matches!(e,ConstraintFailure::Contradiction(ConstraintWitness{path,..}) if path==vec![0,1,2])
        );
    }
    #[test]
    fn disconnected_completion_is_explicit_and_metric() {
        let c = close_metric_constraints(4, &[(0, 1, 2.0), (2, 3, 4.0)], &[(0, 2, 7.0)]).unwrap();
        assert_eq!(c.completion_distance, Some(7.0));
        let m = dm(c.dense(), 4);
        assert!(m.validate_metric(0.0).is_ok());
        assert!(!c.within_component[0 * 4 + 2]);
    }
}
