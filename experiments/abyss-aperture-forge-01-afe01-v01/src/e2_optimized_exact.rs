use std::cmp::Ordering;
use std::time::Instant;

use crate::{gamma, next_down, next_up, norm_upper, AdmittedData, QueryOutcome, TOP_K};

/// Precomputed generation-bound exact metadata for E2-b (L2 norms of exact rows).
pub struct ExactGenMeta {
    pub row_norms: Vec<f64>,
}

impl ExactGenMeta {
    pub fn build(data: &AdmittedData) -> Self {
        let exact = data.exact();
        let d = data.dimension;
        let row_norms = (0..data.rows)
            .map(|r| norm_upper(exact[r * d..(r + 1) * d].iter().map(|&v| f64::from(v))))
            .collect();
        Self { row_norms }
    }

    pub fn retained_bytes(&self) -> usize {
        self.row_norms.len() * std::mem::size_of::<f64>()
    }
}

/// Branchless Knuth TwoSum over preconverted `q_f64` and raw `row_f32` (zero allocations).
#[inline]
pub fn dot_twosum_f64_f32(q_f64: &[f64], row_f32: &[f32]) -> (f64, f64) {
    let mut sum0 = 0.0f64;
    let mut corr0 = 0.0f64;
    let mut abs0 = 0.0f64;

    let mut sum1 = 0.0f64;
    let mut corr1 = 0.0f64;
    let mut abs1 = 0.0f64;

    let pairs = q_f64.len() / 2;
    for i in 0..pairs {
        let j = i * 2;
        let p0 = q_f64[j] * f64::from(row_f32[j]);
        abs0 += p0.abs();
        let s0 = sum0 + p0;
        let v0 = s0 - sum0;
        corr0 += (sum0 - (s0 - v0)) + (p0 - v0);
        sum0 = s0;

        let p1 = q_f64[j + 1] * f64::from(row_f32[j + 1]);
        abs1 += p1.abs();
        let s1 = sum1 + p1;
        let v1 = s1 - sum1;
        corr1 += (sum1 - (s1 - v1)) + (p1 - v1);
        sum1 = s1;
    }
    if q_f64.len() & 1 != 0 {
        let j = q_f64.len() - 1;
        let p0 = q_f64[j] * f64::from(row_f32[j]);
        abs0 += p0.abs();
        let s0 = sum0 + p0;
        let v0 = s0 - sum0;
        corr0 += (sum0 - (s0 - v0)) + (p0 - v0);
        sum0 = s0;
    }
    // Combine the two streams with TwoSum
    let s = sum0 + sum1;
    let v = s - sum0;
    let c = (sum0 - (s - v)) + (sum1 - v) + corr0 + corr1;
    let score = s + c;
    let err = next_up(gamma(6 * q_f64.len() + 8) * (abs0 + abs1));
    (score, err)
}

/// Fast AVX2+FMA `f32 -> f64` dot product with 8 YMM accumulators (32 elements per iter).
#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2,fma")]
unsafe fn dot_f32_avx2_fma(q_f64: &[f64], row_f32: &[f32]) -> f64 {
    use std::arch::x86_64::*;
    let len = q_f64.len();
    let mut acc0 = _mm256_setzero_pd();
    let mut acc1 = _mm256_setzero_pd();
    let mut acc2 = _mm256_setzero_pd();
    let mut acc3 = _mm256_setzero_pd();
    let mut acc4 = _mm256_setzero_pd();
    let mut acc5 = _mm256_setzero_pd();
    let mut acc6 = _mm256_setzero_pd();
    let mut acc7 = _mm256_setzero_pd();
    let qp = q_f64.as_ptr();
    let rp = row_f32.as_ptr();

    let mut i = 0usize;
    while i + 32 <= len {
        let x0 = _mm256_cvtps_pd(_mm_loadu_ps(rp.add(i)));
        let x1 = _mm256_cvtps_pd(_mm_loadu_ps(rp.add(i + 4)));
        let x2 = _mm256_cvtps_pd(_mm_loadu_ps(rp.add(i + 8)));
        let x3 = _mm256_cvtps_pd(_mm_loadu_ps(rp.add(i + 12)));
        let x4 = _mm256_cvtps_pd(_mm_loadu_ps(rp.add(i + 16)));
        let x5 = _mm256_cvtps_pd(_mm_loadu_ps(rp.add(i + 20)));
        let x6 = _mm256_cvtps_pd(_mm_loadu_ps(rp.add(i + 24)));
        let x7 = _mm256_cvtps_pd(_mm_loadu_ps(rp.add(i + 28)));

        acc0 = _mm256_fmadd_pd(_mm256_loadu_pd(qp.add(i)), x0, acc0);
        acc1 = _mm256_fmadd_pd(_mm256_loadu_pd(qp.add(i + 4)), x1, acc1);
        acc2 = _mm256_fmadd_pd(_mm256_loadu_pd(qp.add(i + 8)), x2, acc2);
        acc3 = _mm256_fmadd_pd(_mm256_loadu_pd(qp.add(i + 12)), x3, acc3);
        acc4 = _mm256_fmadd_pd(_mm256_loadu_pd(qp.add(i + 16)), x4, acc4);
        acc5 = _mm256_fmadd_pd(_mm256_loadu_pd(qp.add(i + 20)), x5, acc5);
        acc6 = _mm256_fmadd_pd(_mm256_loadu_pd(qp.add(i + 24)), x6, acc6);
        acc7 = _mm256_fmadd_pd(_mm256_loadu_pd(qp.add(i + 28)), x7, acc7);
        i += 32;
    }
    let s01 = _mm256_add_pd(acc0, acc1);
    let s23 = _mm256_add_pd(acc2, acc3);
    let s45 = _mm256_add_pd(acc4, acc5);
    let s67 = _mm256_add_pd(acc6, acc7);
    let sum = _mm256_add_pd(_mm256_add_pd(s01, s23), _mm256_add_pd(s45, s67));
    let mut lanes = [0.0f64; 4];
    _mm256_storeu_pd(lanes.as_mut_ptr(), sum);
    let mut total = (lanes[0] + lanes[1]) + (lanes[2] + lanes[3]);
    while i < len {
        total += *qp.add(i) * f64::from(*rp.add(i));
        i += 1;
    }
    total
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2,fma")]
unsafe fn dot_f32_native_avx2_fma(q_f32: &[f32], row_f32: &[f32]) -> f32 {
    use std::arch::x86_64::*;
    let len = q_f32.len();
    let mut acc0 = _mm256_setzero_ps();
    let mut acc1 = _mm256_setzero_ps();
    let mut acc2 = _mm256_setzero_ps();
    let mut acc3 = _mm256_setzero_ps();
    let qp = q_f32.as_ptr();
    let rp = row_f32.as_ptr();
    let mut i = 0usize;
    while i + 32 <= len {
        acc0 = _mm256_fmadd_ps(_mm256_loadu_ps(qp.add(i)), _mm256_loadu_ps(rp.add(i)), acc0);
        acc1 = _mm256_fmadd_ps(_mm256_loadu_ps(qp.add(i + 8)), _mm256_loadu_ps(rp.add(i + 8)), acc1);
        acc2 = _mm256_fmadd_ps(_mm256_loadu_ps(qp.add(i + 16)), _mm256_loadu_ps(rp.add(i + 16)), acc2);
        acc3 = _mm256_fmadd_ps(_mm256_loadu_ps(qp.add(i + 24)), _mm256_loadu_ps(rp.add(i + 24)), acc3);
        i += 32;
    }
    let s = _mm256_add_ps(_mm256_add_ps(acc0, acc1), _mm256_add_ps(acc2, acc3));
    let mut lanes = [0.0f32; 8];
    _mm256_storeu_ps(lanes.as_mut_ptr(), s);
    let mut total = ((lanes[0] + lanes[1]) + (lanes[2] + lanes[3]))
        + ((lanes[4] + lanes[5]) + (lanes[6] + lanes[7]));
    while i < len {
        total += *qp.add(i) * *rp.add(i);
        i += 1;
    }
    total
}

#[inline]
pub fn dot_f32_native_fast(q_f32: &[f32], row_f32: &[f32]) -> f32 {
    #[cfg(target_arch = "x86_64")]
    if is_x86_feature_detected!("avx2") && is_x86_feature_detected!("fma") {
        return unsafe { dot_f32_native_avx2_fma(q_f32, row_f32) };
    }
    q_f32.iter().zip(row_f32).map(|(a, b)| a * b).sum()
}

#[inline]
pub fn dot_f64_fast(q_f64: &[f64], row_f32: &[f32]) -> f64 {
    #[cfg(target_arch = "x86_64")]
    if is_x86_feature_detected!("avx2") && is_x86_feature_detected!("fma") {
        // SAFETY: runtime checked AVX2 + FMA.
        return unsafe { dot_f32_avx2_fma(q_f64, row_f32) };
    }
    let mut sum = 0.0f64;
    for (&qf, &xf) in q_f64.iter().zip(row_f32) {
        sum += qf * f64::from(xf);
    }
    sum
}

/// Exact Shewchuk-style adaptive expansion dot product for near-tie / tie verification.
/// Since `f64::from(a_f32) * f64::from(b_f32)` is exact (<= 48 bits significand),
/// we accumulate exact products via TwoSum into a growing non-overlapping expansion.
pub fn exact_real_dot_cmp_order(
    q: &[f32],
    a: &[f32],
    b: &[f32],
) -> Ordering {
    let diff = exact_real_dot(q, a) - exact_real_dot(q, b);
    if diff > 0.0 {
        Ordering::Greater
    } else if diff < 0.0 {
        Ordering::Less
    } else {
        // Exact tie check using expansion comparison
        let ea = exact_real_expansion(q, a);
        let eb = exact_real_expansion(q, b);
        cmp_expansions(&ea, &eb)
    }
}

pub fn exact_real_dot(q: &[f32], row: &[f32]) -> f64 {
    let exp = exact_real_expansion(q, row);
    exp.iter().copied().sum()
}

fn exact_real_expansion(q: &[f32], row: &[f32]) -> Vec<f64> {
    let mut exp: Vec<f64> = Vec::with_capacity(8);
    for (&qf, &xf) in q.iter().zip(row) {
        let p = f64::from(qf) * f64::from(xf); // exact in f64
        if p == 0.0 {
            continue;
        }
        grow_expansion(&mut exp, p);
    }
    exp
}

fn grow_expansion(e: &mut Vec<f64>, mut b: f64) {
    let mut write = 0usize;
    for i in 0..e.len() {
        let a = e[i];
        let q = b + a;
        let bv = q - b;
        let av = q - bv;
        let h = (b - bv) + (a - av);
        if h != 0.0 {
            e[write] = h;
            write += 1;
        }
        b = q;
    }
    e.truncate(write);
    if b != 0.0 {
        e.push(b);
    }
}

fn cmp_expansions(a: &[f64], b: &[f64]) -> Ordering {
    // Compute a - b via grow_expansion
    let mut diff = a.to_vec();
    for &x in b {
        grow_expansion(&mut diff, -x);
    }
    if diff.is_empty() {
        Ordering::Equal
    } else {
        let top = *diff.last().unwrap();
        if top > 0.0 {
            Ordering::Greater
        } else if top < 0.0 {
            Ordering::Less
        } else {
            Ordering::Equal
        }
    }
}

#[derive(Clone, Copy)]
struct TopEntry {
    score: f64,
    row: usize,
}

#[inline]
fn entry_better(a: TopEntry, b: TopEntry, keys: &[String]) -> bool {
    a.score > b.score || (a.score == b.score && keys[a.row] < keys[b.row])
}

/// Fixed-capacity min-heap for top-K selection (zero heap allocations).
pub struct FixedTopKHeap<const K: usize> {
    pub items: [(f64, usize); K],
    pub len: usize,
}

impl<const K: usize> Default for FixedTopKHeap<K> {
    fn default() -> Self {
        Self {
            items: [(f64::NEG_INFINITY, usize::MAX); K],
            len: 0,
        }
    }
}

impl<const K: usize> FixedTopKHeap<K> {
    #[inline]
    pub fn clear(&mut self) {
        self.len = 0;
    }

    #[inline]
    pub fn threshold(&self) -> (f64, usize) {
        if self.len < K {
            (f64::NEG_INFINITY, usize::MAX)
        } else {
            self.items[0]
        }
    }

    #[inline]
    fn worse(a: (f64, usize), b: (f64, usize), keys: &[String]) -> bool {
        // Returns true if `a` is worse than `b` (smaller score, or equal score and larger key)
        a.0 < b.0 || (a.0 == b.0 && keys[a.1] > keys[b.1])
    }

    #[inline]
    pub fn push(&mut self, score: f64, row: usize, keys: &[String]) {
        let cand = (score, row);
        if self.len < K {
            let mut idx = self.len;
            self.items[idx] = cand;
            self.len += 1;
            while idx > 0 {
                let p = (idx - 1) / 2;
                if Self::worse(self.items[idx], self.items[p], keys) {
                    self.items.swap(idx, p);
                    idx = p;
                } else {
                    break;
                }
            }
        } else if Self::worse(self.items[0], cand, keys) {
            self.items[0] = cand;
            let mut idx = 0;
            loop {
                let left = idx * 2 + 1;
                if left >= self.len {
                    break;
                }
                let right = left + 1;
                let worst = if right < self.len
                    && Self::worse(self.items[right], self.items[left], keys)
                {
                    right
                } else {
                    left
                };
                if Self::worse(self.items[worst], self.items[idx], keys) {
                    self.items.swap(idx, worst);
                    idx = worst;
                } else {
                    break;
                }
            }
        }
    }

    pub fn sorted_desc(&self, keys: &[String]) -> Vec<usize> {
        let mut slice = self.items[..self.len].to_vec();
        slice.sort_by(|a, b| {
            b.0.partial_cmp(&a.0)
                .unwrap_or(Ordering::Equal)
                .then_with(|| keys[a.1].cmp(&keys[b.1]))
        });
        slice.into_iter().map(|x| x.1).collect()
    }
}

pub struct E2Scratch {
    pub q_f64: Vec<f64>,
    pub scores: Vec<f64>,
    pub errs: Vec<f64>,
}

impl E2Scratch {
    pub fn new(rows: usize, dim: usize) -> Self {
        Self {
            q_f64: vec![0.0; dim],
            scores: vec![0.0; rows],
            errs: vec![0.0; rows],
        }
    }
}

/// E2-a: Zero-alloc, preconverted `q_f64`, branchless TwoSum, inline top-K heap.
pub fn run_e2a_query(
    data: &AdmittedData,
    scratch: &mut E2Scratch,
    query_index: usize,
    query_name: &str,
) -> QueryOutcome {
    let d = data.dimension;
    let rows = data.rows;
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];
    let exact = data.exact();

    let start = Instant::now();
    for (dst, &src) in scratch.q_f64.iter_mut().zip(q) {
        *dst = f64::from(src);
    }
    let mut heap = FixedTopKHeap::<TOP_K>::default();
    for row in 0..rows {
        let (s, e) = dot_twosum_f64_f32(&scratch.q_f64, &exact[row * d..(row + 1) * d]);
        scratch.scores[row] = s;
        scratch.errs[row] = e;
        heap.push(next_down(s - e), row, &data.keys);
    }
    let kth_low = heap.threshold().0;
    let mut finalists = Vec::with_capacity(TOP_K);
    for row in 0..rows {
        let hi = next_up(scratch.scores[row] + scratch.errs[row]);
        if hi >= kth_low {
            finalists.push(TopEntry {
                score: scratch.scores[row],
                row,
            });
        }
    }
    finalists.sort_by(|&a, &b| {
        if entry_better(a, b, &data.keys) {
            Ordering::Less
        } else if entry_better(b, a, &data.keys) {
            Ordering::Greater
        } else {
            Ordering::Equal
        }
    });
    let chosen: Vec<usize> = finalists.iter().take(TOP_K).map(|e| e.row).collect();
    std::hint::black_box(&chosen);
    let elapsed_ns = start.elapsed().as_nanos();

    QueryOutcome {
        query: query_name.to_string(),
        query_index,
        disposition: "OPTIMIZED_DIRECT_E2A".to_string(),
        rows_refined: rows,
        refined_row_indices: Vec::new(),
        exact_logical_bytes: rows * d * 4,
        exact_page_footprint_bytes: (rows * d * 4).div_ceil(4096) * 4096,
        certified_order: chosen.iter().map(|&i| data.keys[i].clone()).collect(),
        elapsed_ns,
    }
}

/// E2-b: AVX2+FMA `f32->f64` dot kernel + precomputed `row_norms` error bound + Shewchuk tie-breaker.
pub fn run_e2b_query(
    data: &AdmittedData,
    meta: &ExactGenMeta,
    scratch: &mut E2Scratch,
    query_index: usize,
    query_name: &str,
) -> QueryOutcome {
    let d = data.dimension;
    let rows = data.rows;
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];
    let exact = data.exact();

    let start = Instant::now();
    let mut q_sq = 0.0f64;
    for (dst, &src) in scratch.q_f64.iter_mut().zip(q) {
        let v = f64::from(src);
        *dst = v;
        q_sq += v * v;
    }
    let q_norm = if q_sq == 0.0 {
        0.0
    } else {
        next_up((q_sq / (1.0 - gamma(2 * d + 1))).sqrt())
    };
    let q_err_coeff = next_up(gamma(d + 4) * q_norm);

    let mut heap = FixedTopKHeap::<TOP_K>::default();
    for (row, vec_slice) in exact.chunks_exact(d).enumerate() {
        let s = dot_f64_fast(&scratch.q_f64, vec_slice);
        let e = next_up(q_err_coeff * meta.row_norms[row]);
        scratch.scores[row] = s;
        scratch.errs[row] = e;
        heap.push(next_down(s - e), row, &data.keys);
    }
    let kth_low = heap.threshold().0;
    let mut finalists = Vec::with_capacity(TOP_K + 4);
    for row in 0..rows {
        let hi = next_up(scratch.scores[row] + scratch.errs[row]);
        if hi >= kth_low {
            finalists.push(row);
        }
    }
    // Check if adjacent finalists or outside finalists overlap within error bounds;
    // if so (e.g. near-ties or zero-query), resolve exactly via Shewchuk expansion.
    finalists.sort_by(|&a, &b| {
        scratch.scores[b]
            .partial_cmp(&scratch.scores[a])
            .unwrap_or(Ordering::Equal)
            .then_with(|| data.keys[a].cmp(&data.keys[b]))
    });
    let need_exact = finalists.len() > TOP_K
        || finalists.windows(2).any(|w| {
            let la = next_down(scratch.scores[w[0]] - scratch.errs[w[0]]);
            let hb = next_up(scratch.scores[w[1]] + scratch.errs[w[1]]);
            la <= hb
        });
    if need_exact {
        finalists.sort_by(|&a, &b| {
            let va = &exact[a * d..(a + 1) * d];
            let vb = &exact[b * d..(b + 1) * d];
            exact_real_dot_cmp_order(q, vb, va).then_with(|| data.keys[a].cmp(&data.keys[b]))
        });
    }
    let chosen: Vec<usize> = finalists.into_iter().take(TOP_K).collect();
    std::hint::black_box(&chosen);
    let elapsed_ns = start.elapsed().as_nanos();

    QueryOutcome {
        query: query_name.to_string(),
        query_index,
        disposition: "OPTIMIZED_DIRECT_E2B".to_string(),
        rows_refined: rows,
        refined_row_indices: Vec::new(),
        exact_logical_bytes: rows * d * 4,
        exact_page_footprint_bytes: (rows * d * 4).div_ceil(4096) * 4096,
        certified_order: chosen.iter().map(|&i| data.keys[i].clone()).collect(),
        elapsed_ns,
    }
}

/// E2-c: Two-tier certified exact scan: `f32` AVX2+FMA scan with `gamma_f32` enclosure,
/// then exact `f64` AVX2 / Shewchuk verification on surviving finalists.
pub fn run_e2c_query(
    data: &AdmittedData,
    meta: &ExactGenMeta,
    scratch: &mut E2Scratch,
    query_index: usize,
    query_name: &str,
) -> QueryOutcome {
    let d = data.dimension;
    let rows = data.rows;
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];
    let exact = data.exact();
    const U32: f64 = f32::EPSILON as f64 / 2.0;
    let gf32 = ((d + 8) as f64 * U32) / (1.0 - (d + 8) as f64 * U32);

    let start = Instant::now();
    let mut q_sq = 0.0f64;
    for (dst, &src) in scratch.q_f64.iter_mut().zip(q) {
        let v = f64::from(src);
        *dst = v;
        q_sq += v * v;
    }
    let q_norm = if q_sq == 0.0 {
        0.0
    } else {
        next_up((q_sq / (1.0 - gamma(2 * d + 1))).sqrt())
    };
    let q_err_f32 = next_up(gf32 * q_norm);
    let q_err_f64 = next_up(gamma(d + 4) * q_norm);

    let mut heap = FixedTopKHeap::<TOP_K>::default();
    for (row, vec_slice) in exact.chunks_exact(d).enumerate() {
        let s = f64::from(dot_f32_native_fast(q, vec_slice));
        let e = next_up(q_err_f32 * meta.row_norms[row]);
        scratch.scores[row] = s;
        scratch.errs[row] = e;
        heap.push(next_down(s - e), row, &data.keys);
    }
    let kth_low = heap.threshold().0;
    let mut finalists = Vec::with_capacity(TOP_K + 4);
    for row in 0..rows {
        let hi = next_up(scratch.scores[row] + scratch.errs[row]);
        if hi >= kth_low {
            // Re-score finalist in f64 AVX2
            let s64 = dot_f64_fast(&scratch.q_f64, &exact[row * d..(row + 1) * d]);
            let e64 = next_up(q_err_f64 * meta.row_norms[row]);
            scratch.scores[row] = s64;
            scratch.errs[row] = e64;
            finalists.push(row);
        }
    }
    finalists.sort_by(|&a, &b| {
        scratch.scores[b]
            .partial_cmp(&scratch.scores[a])
            .unwrap_or(Ordering::Equal)
            .then_with(|| data.keys[a].cmp(&data.keys[b]))
    });
    let chosen: Vec<usize> = if finalists.len() > TOP_K
        || finalists.windows(2).any(|w| {
            next_down(scratch.scores[w[0]] - scratch.errs[w[0]])
                <= next_up(scratch.scores[w[1]] + scratch.errs[w[1]])
        }) {
        // Re-check exact f64 floor after sorting f64 scores
        if finalists.len() > TOP_K {
            let floor64 = next_down(scratch.scores[finalists[TOP_K - 1]] - scratch.errs[finalists[TOP_K - 1]]);
            finalists.retain(|&r| next_up(scratch.scores[r] + scratch.errs[r]) >= floor64);
        }
        if finalists.len() > TOP_K
            || finalists.windows(2).any(|w| {
                next_down(scratch.scores[w[0]] - scratch.errs[w[0]])
                    <= next_up(scratch.scores[w[1]] + scratch.errs[w[1]])
            })
        {
            finalists.sort_by(|&a, &b| {
                let va = &exact[a * d..(a + 1) * d];
                let vb = &exact[b * d..(b + 1) * d];
                exact_real_dot_cmp_order(q, vb, va).then_with(|| data.keys[a].cmp(&data.keys[b]))
            });
        }
        finalists.into_iter().take(TOP_K).collect()
    } else {
        finalists.into_iter().take(TOP_K).collect()
    };
    std::hint::black_box(&chosen);
    let elapsed_ns = start.elapsed().as_nanos();

    QueryOutcome {
        query: query_name.to_string(),
        query_index,
        disposition: "OPTIMIZED_DIRECT_E2C".to_string(),
        rows_refined: rows,
        refined_row_indices: Vec::new(),
        exact_logical_bytes: rows * d * 4,
        exact_page_footprint_bytes: (rows * d * 4).div_ceil(4096) * 4096,
        certified_order: chosen.iter().map(|&i| data.keys[i].clone()).collect(),
        elapsed_ns,
    }
}
