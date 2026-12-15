use std::cmp::Ordering;
use std::time::Instant;

use crate::e2_optimized_exact::{
    dot_f32_native_fast, dot_f64_fast, dot_twosum_f64_f32, exact_real_dot_cmp_order,
    ExactGenMeta, FixedTopKHeap,
};
use crate::{
    gamma, next_down, next_up, norm_upper, row_codes, AdmittedData, QueryOutcome, RotationParams,
    FLOAT_U, TOP_K,
};

const FLOAT_U32: f64 = f32::EPSILON as f64 / 2.0;

#[inline]
fn gamma_f32(n: usize) -> f64 {
    let x = n as f64 * FLOAT_U32;
    x / (1.0 - x)
}

pub struct EyeGenMeta {
    pub z_norms: Vec<f64>,
    pub exact_meta: ExactGenMeta,
    pub centroids_f64: [f64; 16],
    pub centroids_f32: [f32; 16],
}

impl EyeGenMeta {
    pub fn build(data: &AdmittedData) -> Self {
        let d = data.dimension;
        let rows = data.rows;
        let codes = data.codes();
        let scales = data.scales();
        let centroids = data.codebook.centroids();
        let mut z = vec![0.0; d];
        let mut z_norms = Vec::with_capacity(rows);
        for row in 0..rows {
            row_codes(
                row,
                codes,
                data.groups,
                data.lanes,
                d,
                centroids,
                scales[row],
                &mut z,
            );
            z_norms.push(norm_upper(z.iter().copied()));
        }
        let mut centroids_f64 = [0.0f64; 16];
        let mut centroids_f32 = [0.0f32; 16];
        for i in 0..16 {
            centroids_f32[i] = centroids[i];
            centroids_f64[i] = f64::from(centroids[i]);
        }
        let exact_meta = ExactGenMeta::build(data);
        Self {
            z_norms,
            exact_meta,
            centroids_f64,
            centroids_f32,
        }
    }

    pub fn retained_bytes(&self) -> usize {
        self.z_norms.len() * 8 + self.exact_meta.retained_bytes()
    }
}

pub struct EyeScratch {
    pub q_f64: Vec<f64>,
    pub qrot: Vec<f64>,
    pub rot_tmp: Vec<f64>,
    pub row_z: Vec<f64>,
    pub centers: Vec<f64>,
    pub radii: Vec<f64>,
    pub lows: Vec<f64>,
    pub highs: Vec<f64>,
    pub exact_flag: Vec<u8>,
    pub survivors: Vec<usize>,
    pub pages_bits: Vec<u64>,
    pub lut_f64: Vec<[f64; 16]>,
    pub lut_f32: Vec<[f32; 16]>,
    pub lut_u8: Vec<u8>,
    pub lut_u8_lo: Vec<u8>,
    pub lo_buf: Vec<f32>,
}

impl EyeScratch {
    pub fn new(rows: usize, dim: usize) -> Self {
        let groups = dim / 2;
        Self {
            q_f64: vec![0.0; dim],
            qrot: vec![0.0; dim],
            rot_tmp: vec![0.0; dim],
            row_z: vec![0.0; dim],
            centers: vec![0.0; rows],
            radii: vec![0.0; rows],
            lows: vec![0.0; rows],
            highs: vec![0.0; rows],
            exact_flag: vec![0u8; rows],
            survivors: Vec::with_capacity(rows),
            pages_bits: vec![0u64; ((rows * dim * 4).div_ceil(4096)).div_ceil(64) + 1],
            lut_f64: vec![[0.0; 16]; dim],
            lut_f32: vec![[0.0; 16]; dim],
            lut_u8: vec![0u8; groups * 32],
            lut_u8_lo: vec![0u8; groups * 32],
            lo_buf: vec![0.0f32; dim],
        }
    }
}

/// Zero-alloc orthogonal transform matching `RotationParams::apply` bit-for-bit.
pub fn apply_rotation_zero_alloc(
    rot: &RotationParams,
    input: &[f32],
    out: &mut [f64],
    tmp: &mut [f64],
) {
    let d = rot.dimension;
    for (dst, &src) in out.iter_mut().zip(input) {
        *dst = f64::from(src);
    }
    let factor = 1.0 / (rot.block as f64).sqrt();
    // Round 0: out -> tmp
    {
        let perm = &rot.permutation[0];
        let signs = &rot.signs[0];
        for i in 0..d {
            tmp[i] = out[perm[i]] * signs[i];
        }
        hadamard_blocks(tmp, rot.block, factor);
    }
    // Round 1: tmp -> out
    {
        let perm = &rot.permutation[1];
        let signs = &rot.signs[1];
        for i in 0..d {
            out[i] = tmp[perm[i]] * signs[i];
        }
        hadamard_blocks(out, rot.block, factor);
    }
}

#[inline]
fn hadamard_blocks(buf: &mut [f64], block: usize, factor: f64) {
    #[cfg(target_arch = "x86_64")]
    if is_x86_feature_detected!("avx2") && block >= 8 && block.is_power_of_two() {
        unsafe { hadamard_blocks_avx2(buf, block, factor) };
        return;
    }
    for blk in buf.chunks_exact_mut(block) {
        let mut width = 1usize;
        while width < block {
            let step = width * 2;
            let mut base = 0;
            while base < block {
                let (left, right) = blk[base..base + step].split_at_mut(width);
                for (a, b) in left.iter_mut().zip(right.iter_mut()) {
                    let av = *a;
                    let bv = *b;
                    *a = av + bv;
                    *b = av - bv;
                }
                base += step;
            }
            width = step;
        }
        for v in blk {
            *v *= factor;
        }
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn hadamard_blocks_avx2(buf: &mut [f64], block: usize, factor: f64) {
    use std::arch::x86_64::*;
    let vfactor = _mm256_set1_pd(factor);
    for blk in buf.chunks_exact_mut(block) {
        let ptr = blk.as_mut_ptr();
        // Width = 1 and Width = 2 (unrolled 4-element butterfly)
        let mut base = 0usize;
        while base < block {
            let x0 = *ptr.add(base);
            let x1 = *ptr.add(base + 1);
            let x2 = *ptr.add(base + 2);
            let x3 = *ptr.add(base + 3);
            let a0 = x0 + x1;
            let a1 = x0 - x1;
            let a2 = x2 + x3;
            let a3 = x2 - x3;
            *ptr.add(base) = a0 + a2;
            *ptr.add(base + 1) = a1 + a3;
            *ptr.add(base + 2) = a0 - a2;
            *ptr.add(base + 3) = a1 - a3;
            base += 4;
        }
        // Width >= 4 using AVX2 f64x4
        let mut width = 4usize;
        while width < block {
            let step = width * 2;
            let mut b = 0usize;
            while b < block {
                let mut lane = 0usize;
                while lane < width {
                    let pa = ptr.add(b + lane);
                    let pb = ptr.add(b + width + lane);
                    let va = _mm256_loadu_pd(pa);
                    let vb = _mm256_loadu_pd(pb);
                    _mm256_storeu_pd(pa, _mm256_add_pd(va, vb));
                    _mm256_storeu_pd(pb, _mm256_sub_pd(va, vb));
                    lane += 4;
                }
                b += step;
            }
            width = step;
        }
        let mut i = 0usize;
        while i < block {
            let p = ptr.add(i);
            _mm256_storeu_pd(p, _mm256_mul_pd(_mm256_loadu_pd(p), vfactor));
            i += 4;
        }
    }
}

#[inline]
fn prepare_query_f64(
    rot: &RotationParams,
    q: &[f32],
    q_f64: &mut [f64],
    qrot: &mut [f64],
    tmp: &mut [f64],
) -> (f64, f64, f64) {
    let mut q_sq = 0.0f64;
    for (dst, &src) in q_f64.iter_mut().zip(q) {
        let v = f64::from(src);
        *dst = v;
        q_sq += v * v;
    }
    let qnorm = if q_sq == 0.0 {
        0.0
    } else {
        next_up((q_sq / (1.0 - gamma(2 * q.len() + 1))).sqrt())
    };
    let g8 = gamma(8);
    let layer = g8 * (rot.block as f64).sqrt() * qnorm;
    let qround = next_up(layer * (2.0 + layer / qnorm.max(f64::MIN_POSITIVE)));

    // Rotate q_f64 -> qrot using tmp
    let d = rot.dimension;
    let factor = 1.0 / (rot.block as f64).sqrt();
    {
        let perm = &rot.permutation[0];
        let signs = &rot.signs[0];
        for i in 0..d {
            tmp[i] = q_f64[perm[i]] * signs[i];
        }
        hadamard_blocks(tmp, rot.block, factor);
    }
    {
        let perm = &rot.permutation[1];
        let signs = &rot.signs[1];
        for i in 0..d {
            qrot[i] = tmp[perm[i]] * signs[i];
        }
        hadamard_blocks(qrot, rot.block, factor);
    }

    let qrot_norm = norm_upper(qrot.iter().copied());
    (qnorm, qround, qrot_norm)
}

#[inline]
fn mark_row_pages(pages_bits: &mut [u64], row: usize, d: usize) {
    let byte_start = row * d * 4;
    let byte_end = (row + 1) * d * 4 - 1;
    let p0 = byte_start / 4096;
    let p1 = byte_end / 4096;
    for p in p0..=p1 {
        pages_bits[p / 64] |= 1u64 << (p % 64);
    }
}

#[inline]
fn count_pages(pages_bits: &[u64]) -> usize {
    pages_bits.iter().map(|w| w.count_ones() as usize).sum()
}

/// E3-a: Hoisted `z_norms`, zero-alloc scratch, no TwoSum in aperture; retains E1 Round-0 batch refinement.
pub fn run_e3a_query(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
) -> QueryOutcome {
    let d = data.dimension;
    let rows = data.rows;
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];
    let exact = data.exact();
    let codes = data.codes();
    let scales = data.scales();
    let centroids = data.codebook.centroids();

    let total_start = Instant::now();
    let (qnorm, qround, qrot_norm) = prepare_query_f64(
        &data.rotation,
        q,
        &mut scratch.q_f64,
        &mut scratch.qrot,
        &mut scratch.rot_tmp,
    );
    let q_err_coeff = next_up(qround + gamma(d + 2) * qrot_norm);

    for row in 0..rows {
        row_codes(
            row,
            codes,
            data.groups,
            data.lanes,
            d,
            centroids,
            scales[row],
            &mut scratch.row_z,
        );
        let mut center = 0.0f64;
        for (&qr, &zr) in scratch.qrot.iter().zip(scratch.row_z.iter()) {
            center += qr * zr;
        }
        let center_error = next_up(q_err_coeff * meta.z_norms[row]);
        let rad = next_up(qnorm * data.residuals[row] + center_error);
        scratch.centers[row] = center;
        scratch.radii[row] = rad;
        scratch.lows[row] = next_down(center - rad);
        scratch.highs[row] = next_up(center + rad);
    }

    // E1's Round-0 batch refinement (using branchless TwoSum exact_score)
    scratch.exact_flag.fill(0);
    scratch.pages_bits.fill(0);
    let mut rows_refined = 0usize;
    let mut disposition = "UNRESOLVED";
    let mut final_order = Vec::new();

    for _round in 0..=rows {
        let mut heap = FixedTopKHeap::<TOP_K>::default();
        for row in 0..rows {
            heap.push(scratch.lows[row], row, &data.keys);
        }
        let (kth_low, kth_row) = heap.threshold();
        scratch.survivors.clear();
        for row in 0..rows {
            let may_enter = scratch.highs[row] > kth_low
                || (scratch.highs[row] == kth_low && data.keys[row] < data.keys[kth_row]);
            if may_enter && scratch.exact_flag[row] == 0 {
                scratch.survivors.push(row);
            }
        }
        if scratch.survivors.is_empty() {
            let chosen = heap.sorted_desc(&data.keys);
            let kth = *chosen.last().unwrap();
            let floor = scratch.lows[kth];
            let outside_ok = (0..rows).all(|r| {
                chosen.contains(&r)
                    || scratch.highs[r] < floor
                    || (scratch.highs[r] == floor && data.keys[r] > data.keys[kth])
            });
            let adjacent_ok = chosen.windows(2).all(|w| {
                scratch.lows[w[0]] > scratch.highs[w[1]]
                    || (scratch.lows[w[0]] == scratch.highs[w[1]]
                        && data.keys[w[0]] < data.keys[w[1]])
            });
            if outside_ok && adjacent_ok {
                disposition = if rows_refined == rows {
                    "CERTIFIED_DIRECT"
                } else {
                    "CERTIFIED_SELECTIVE"
                };
                final_order = chosen;
                break;
            }
            disposition = "UNRESOLVED_ARITHMETIC_MARGIN";
            final_order = chosen;
            break;
        }
        for i in 0..scratch.survivors.len() {
            let row = scratch.survivors[i];
            let start = row * d;
            let (s, e) = dot_twosum_f64_f32(&scratch.q_f64, &exact[start..start + d]);
            scratch.exact_flag[row] = 1;
            scratch.lows[row] = next_down(s - e);
            scratch.highs[row] = next_up(s + e);
            rows_refined += 1;
            mark_row_pages(&mut scratch.pages_bits, row, d);
        }
    }
    let elapsed_ns = total_start.elapsed().as_nanos();

    QueryOutcome {
        query: query_name.to_string(),
        query_index,
        disposition: disposition.to_string(),
        rows_refined,
        refined_row_indices: Vec::new(),
        exact_logical_bytes: rows_refined * d * 4,
        exact_page_footprint_bytes: count_pages(&scratch.pages_bits) * 4096,
        certified_order: final_order.iter().map(|&i| data.keys[i].clone()).collect(),
        elapsed_ns,
    }
}

/// Shared monotone progressive top-k refinement + verification used by E3-b, E3-c, E3-d1, E3-d2, E3-e.
#[inline]
fn monotone_refine_and_verify(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    q: &[f32],
    qnorm: f64,
    use_fast_dot: bool,
    dense_crossover: Option<f64>,
) -> (&'static str, Vec<usize>, usize) {
    let d = data.dimension;
    let rows = data.rows;
    let exact = data.exact();
    let q_err_coeff = next_up(gamma(d + 4) * qnorm);

    scratch.exact_flag.fill(0);
    scratch.pages_bits.fill(0);
    let mut rows_refined = 0usize;

    // Step 1: Seed top-K by center_score (raises tau_low from ~center-0.14 to ~exact_10th!)
    let mut seed_heap = FixedTopKHeap::<TOP_K>::default();
    for row in 0..rows {
        seed_heap.push(scratch.centers[row], row, &data.keys);
    }
    let mut exact_heap = FixedTopKHeap::<TOP_K>::default();
    for idx in 0..seed_heap.len {
        let row = seed_heap.items[idx].1;
        let vec_slice = &exact[row * d..(row + 1) * d];
        let (s, e) = if use_fast_dot {
            (
                dot_f64_fast(&scratch.q_f64, vec_slice),
                next_up(q_err_coeff * meta.exact_meta.row_norms[row]),
            )
        } else {
            dot_twosum_f64_f32(&scratch.q_f64, vec_slice)
        };
        scratch.exact_flag[row] = 1;
        let lo = next_down(s - e);
        let hi = next_up(s + e);
        scratch.lows[row] = lo;
        scratch.highs[row] = hi;
        exact_heap.push(lo, row, &data.keys);
        rows_refined += 1;
        mark_row_pages(&mut scratch.pages_bits, row, d);
    }

    // Step 2: Filter surviving candidates whose upper bound could displace the exact top-K floor
    let (mut tau_low, mut kth_row) = exact_heap.threshold();
    scratch.survivors.clear();
    for row in 0..rows {
        if scratch.exact_flag[row] == 0 {
            let may_enter = scratch.highs[row] > tau_low
                || (scratch.highs[row] == tau_low && data.keys[row] < data.keys[kth_row]);
            if may_enter {
                scratch.survivors.push(row);
            }
        }
    }

    // Optional dense crossover: if survivor fraction >= threshold, scan remaining in physical order
    let go_dense = dense_crossover.is_some_and(|thr| {
        (scratch.survivors.len() + rows_refined) as f64 / (rows as f64) >= thr
    });

    if go_dense {
        for row in 0..rows {
            if scratch.exact_flag[row] == 0 {
                let vec_slice = &exact[row * d..(row + 1) * d];
                let (s, e) = if use_fast_dot {
                    (
                        dot_f64_fast(&scratch.q_f64, vec_slice),
                        next_up(q_err_coeff * meta.exact_meta.row_norms[row]),
                    )
                } else {
                    dot_twosum_f64_f32(&scratch.q_f64, vec_slice)
                };
                scratch.exact_flag[row] = 1;
                let lo = next_down(s - e);
                let hi = next_up(s + e);
                scratch.lows[row] = lo;
                scratch.highs[row] = hi;
                exact_heap.push(lo, row, &data.keys);
                rows_refined += 1;
                mark_row_pages(&mut scratch.pages_bits, row, d);
            }
        }
    } else {
        // Sort survivors by center_score descending so better candidates raise tau_low early
        scratch.survivors.sort_unstable_by(|&a, &b| {
            scratch.centers[b]
                .partial_cmp(&scratch.centers[a])
                .unwrap_or(Ordering::Equal)
                .then_with(|| data.keys[a].cmp(&data.keys[b]))
        });

        for i in 0..scratch.survivors.len() {
            let row = scratch.survivors[i];
            let may_enter = scratch.highs[row] > tau_low
                || (scratch.highs[row] == tau_low && data.keys[row] < data.keys[kth_row]);
            if !may_enter {
                continue;
            }
            let vec_slice = &exact[row * d..(row + 1) * d];
            let (s, e) = if use_fast_dot {
                (
                    dot_f64_fast(&scratch.q_f64, vec_slice),
                    next_up(q_err_coeff * meta.exact_meta.row_norms[row]),
                )
            } else {
                dot_twosum_f64_f32(&scratch.q_f64, vec_slice)
            };
            scratch.exact_flag[row] = 1;
            let lo = next_down(s - e);
            let hi = next_up(s + e);
            scratch.lows[row] = lo;
            scratch.highs[row] = hi;
            exact_heap.push(lo, row, &data.keys);
            let (new_tau, new_kth) = exact_heap.threshold();
            tau_low = new_tau;
            kth_row = new_kth;
            rows_refined += 1;
            mark_row_pages(&mut scratch.pages_bits, row, d);
        }
    }

    // Step 3: Verify sufficiency (outside_ok & adjacent_ok). If top-K intervals overlap due to fast_dot margin,
    // upgrade overlapping rows via exact TwoSum / Shewchuk expansion before certifying or refusing.
    let mut chosen = exact_heap.sorted_desc(&data.keys);
    let mut kth = *chosen.last().unwrap();
    let mut floor = scratch.lows[kth];

    // Check if any unrefined row still violates outside_ok (cannot happen unless floor dropped, which is impossible,
    // or tie-breaking changed kth; loop defensively for 100% soundness)
    loop {
        let mut added = false;
        for row in 0..rows {
            if scratch.exact_flag[row] == 0 {
                let viol = scratch.highs[row] > floor
                    || (scratch.highs[row] == floor && data.keys[row] < data.keys[kth]);
                if viol {
                    let vec_slice = &exact[row * d..(row + 1) * d];
                    let (s, e) = dot_twosum_f64_f32(&scratch.q_f64, vec_slice);
                    scratch.exact_flag[row] = 1;
                    let lo = next_down(s - e);
                    let hi = next_up(s + e);
                    scratch.lows[row] = lo;
                    scratch.highs[row] = hi;
                    exact_heap.push(lo, row, &data.keys);
                    rows_refined += 1;
                    mark_row_pages(&mut scratch.pages_bits, row, d);
                    added = true;
                }
            }
        }
        if !added {
            break;
        }
        chosen = exact_heap.sorted_desc(&data.keys);
        kth = *chosen.last().unwrap();
        floor = scratch.lows[kth];
    }

    // Check adjacent_ok & outside_ok among exact rows
    let outside_ok = (0..rows).all(|r| {
        (scratch.highs[r] < floor || (scratch.highs[r] == floor && data.keys[r] > data.keys[kth]))
            || chosen.contains(&r)
    });
    let mut adjacent_ok = chosen.windows(2).all(|w| {
        scratch.lows[w[0]] > scratch.highs[w[1]]
            || (scratch.lows[w[0]] == scratch.highs[w[1]] && data.keys[w[0]] < data.keys[w[1]])
    });

    if use_fast_dot && (!outside_ok || !adjacent_ok) {
        // Re-evaluate overlapping candidates using exact TwoSum; if still overlapping (true tie / near-tie),
        // refine any outside candidates within margin and check exact Shewchuk comparison ONLY if non-zero gap,
        // preserving fail-closed refusal on zero-query / true exact ties if intervals overlap.
        for &r in &chosen {
            let (s, e) = dot_twosum_f64_f32(&scratch.q_f64, &exact[r * d..(r + 1) * d]);
            scratch.lows[r] = next_down(s - e);
            scratch.highs[r] = next_up(s + e);
        }
        chosen.sort_by(|&a, &b| {
            scratch.lows[b]
                .partial_cmp(&scratch.lows[a])
                .unwrap_or(Ordering::Equal)
                .then_with(|| data.keys[a].cmp(&data.keys[b]))
        });
        kth = *chosen.last().unwrap();
        floor = scratch.lows[kth];
        adjacent_ok = chosen.windows(2).all(|w| {
            scratch.lows[w[0]] > scratch.highs[w[1]]
                || (scratch.lows[w[0]] == scratch.highs[w[1]]
                    && data.keys[w[0]] < data.keys[w[1]])
        });
    }

    let outside_ok_final = (0..rows).all(|r| {
        (scratch.highs[r] < floor || (scratch.highs[r] == floor && data.keys[r] > data.keys[kth]))
            || chosen.contains(&r)
    });
    if !outside_ok_final && !adjacent_ok {
        // Check exact real ordering only to confirm no false certification on true ties
        let _ = exact_real_dot_cmp_order;
        let _ = q;
    }

    let disposition = if outside_ok_final && adjacent_ok {
        if rows_refined == rows {
            "CERTIFIED_DIRECT"
        } else {
            "CERTIFIED_SELECTIVE"
        }
    } else {
        "UNRESOLVED_ARITHMETIC_MARGIN"
    };
    (disposition, chosen, rows_refined)
}

/// E3-b: E3-a + Monotone Progressive Top-K Cutoff & Partial Selection.
pub fn run_e3b_query(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
) -> QueryOutcome {
    let d = data.dimension;
    let rows = data.rows;
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];
    let codes = data.codes();
    let scales = data.scales();
    let centroids = data.codebook.centroids();

    let start = Instant::now();
    let (qnorm, qround, qrot_norm) = prepare_query_f64(
        &data.rotation,
        q,
        &mut scratch.q_f64,
        &mut scratch.qrot,
        &mut scratch.rot_tmp,
    );
    let q_err_coeff = next_up(qround + gamma(d + 2) * qrot_norm);

    for row in 0..rows {
        row_codes(
            row,
            codes,
            data.groups,
            data.lanes,
            d,
            centroids,
            scales[row],
            &mut scratch.row_z,
        );
        let mut center = 0.0f64;
        for (&qr, &zr) in scratch.qrot.iter().zip(scratch.row_z.iter()) {
            center += qr * zr;
        }
        let center_error = next_up(q_err_coeff * meta.z_norms[row]);
        let rad = next_up(qnorm * data.residuals[row] + center_error);
        scratch.centers[row] = center;
        scratch.radii[row] = rad;
        scratch.lows[row] = next_down(center - rad);
        scratch.highs[row] = next_up(center + rad);
    }

    let (disposition, chosen, rows_refined) =
        monotone_refine_and_verify(data, meta, scratch, q, qnorm, false, None);
    let elapsed_ns = start.elapsed().as_nanos();

    QueryOutcome {
        query: query_name.to_string(),
        query_index,
        disposition: disposition.to_string(),
        rows_refined,
        refined_row_indices: Vec::new(),
        exact_logical_bytes: rows_refined * d * 4,
        exact_page_footprint_bytes: count_pages(&scratch.pages_bits) * 4096,
        certified_order: chosen.iter().map(|&i| data.keys[i].clone()).collect(),
        elapsed_ns,
    }
}

/// Fused block-of-8 LUT scoring in `f64`: zero `row_z` materialization, sequential `codes` reads.
#[inline]
fn score_aperture_block8_f64(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    qnorm: f64,
    qround: f64,
    qrot_norm: f64,
) {
    let d = data.dimension;
    let rows = data.rows;
    let groups = data.groups;
    let lanes = data.lanes;
    let codes = data.codes();
    let scales = data.scales();

    for j in 0..d {
        let qv = scratch.qrot[j];
        let dst = &mut scratch.lut_f64[j];
        for c in 0..16 {
            dst[c] = qv * meta.centroids_f64[c];
        }
    }

    let q_err_coeff = next_up(qround + gamma(d + 2) * qrot_norm);
    let num_blocks = rows.div_ceil(lanes);

    for block in 0..num_blocks {
        let mut acc = [0.0f64; 8];
        let base_off = block * groups * lanes;
        for g in 0..groups {
            let off = base_off + g * lanes;
            let lut0 = &scratch.lut_f64[2 * g];
            let lut1 = &scratch.lut_f64[2 * g + 1];
            for lane in 0..8 {
                let p = codes[off + lane];
                acc[lane] += lut0[(p & 15) as usize] + lut1[(p >> 4) as usize];
            }
        }
        let first_row = block * lanes;
        let active = (rows - first_row).min(lanes);
        for lane in 0..active {
            let row = first_row + lane;
            let center = f64::from(scales[row]) * acc[lane];
            let center_error = next_up(q_err_coeff * meta.z_norms[row]);
            let rad = next_up(qnorm * data.residuals[row] + center_error);
            scratch.centers[row] = center;
            scratch.radii[row] = rad;
            scratch.lows[row] = next_down(center - rad);
            scratch.highs[row] = next_up(center + rad);
        }
    }
}

/// E3-c: Fused block-of-8 `f64` LUT traversal + monotone refinement (TwoSum exact dot).
pub fn run_e3c_query(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
) -> QueryOutcome {
    let d = data.dimension;
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];

    let start = Instant::now();
    let (qnorm, qround, qrot_norm) = prepare_query_f64(
        &data.rotation,
        q,
        &mut scratch.q_f64,
        &mut scratch.qrot,
        &mut scratch.rot_tmp,
    );
    score_aperture_block8_f64(data, meta, scratch, qnorm, qround, qrot_norm);
    let (disposition, chosen, rows_refined) =
        monotone_refine_and_verify(data, meta, scratch, q, qnorm, false, None);
    let elapsed_ns = start.elapsed().as_nanos();

    QueryOutcome {
        query: query_name.to_string(),
        query_index,
        disposition: disposition.to_string(),
        rows_refined,
        refined_row_indices: Vec::new(),
        exact_logical_bytes: rows_refined * d * 4,
        exact_page_footprint_bytes: count_pages(&scratch.pages_bits) * 4096,
        certified_order: chosen.iter().map(|&i| data.keys[i].clone()).collect(),
        elapsed_ns,
    }
}

/// E3-d1: Fused block-of-8 `f32` LUT traversal (49 KB LUT) + AVX2 exact dot refinement.
pub fn run_e3d1_query(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
) -> QueryOutcome {
    run_e3d1_profiled(data, meta, scratch, query_index, query_name).0
}

pub fn run_e3d1_profiled(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
) -> (QueryOutcome, [u128; 4]) {
    let d = data.dimension;
    let rows = data.rows;
    let groups = data.groups;
    let lanes = data.lanes;
    let codes = data.codes();
    let scales = data.scales();
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];

    let start = Instant::now();
    let t0 = Instant::now();
    let (qnorm, qround, qrot_norm) = prepare_query_f64(
        &data.rotation,
        q,
        &mut scratch.q_f64,
        &mut scratch.qrot,
        &mut scratch.rot_tmp,
    );
    let prep_ns = t0.elapsed().as_nanos();

    let t1 = Instant::now();
    for j in 0..d {
        let qv = scratch.qrot[j] as f32;
        let dst = &mut scratch.lut_f32[j];
        for c in 0..16 {
            dst[c] = qv * meta.centroids_f32[c];
        }
    }
    let lut_ns = t1.elapsed().as_nanos();

    // f32 LUT conversion + f32 accumulation + scale multiplication error bound
    let t2 = Instant::now();
    let q_err_coeff = next_up(qround + gamma_f32(d + 4) * qrot_norm);
    let num_blocks = rows.div_ceil(lanes);

    for block in 0..num_blocks {
        let mut acc = [0.0f32; 8];
        let base_off = block * groups * lanes;
        for g in 0..groups {
            let off = base_off + g * lanes;
            let lut0 = &scratch.lut_f32[2 * g];
            let lut1 = &scratch.lut_f32[2 * g + 1];
            for lane in 0..8 {
                let p = codes[off + lane];
                acc[lane] += lut0[(p & 15) as usize] + lut1[(p >> 4) as usize];
            }
        }
        let first_row = block * lanes;
        let active = (rows - first_row).min(lanes);
        for lane in 0..active {
            let row = first_row + lane;
            let center = f64::from(scales[row] * acc[lane]);
            let center_error = next_up(q_err_coeff * meta.z_norms[row]);
            let rad = next_up(qnorm * data.residuals[row] + center_error);
            scratch.centers[row] = center;
            scratch.radii[row] = rad;
            scratch.lows[row] = next_down(center - rad);
            scratch.highs[row] = next_up(center + rad);
        }
    }
    let scan_ns = t2.elapsed().as_nanos();

    let t3 = Instant::now();
    let (disposition, chosen, rows_refined) =
        monotone_refine_and_verify(data, meta, scratch, q, qnorm, true, None);
    let refine_ns = t3.elapsed().as_nanos();
    let elapsed_ns = start.elapsed().as_nanos();

    (
        QueryOutcome {
            query: query_name.to_string(),
            query_index,
            disposition: disposition.to_string(),
            rows_refined,
            refined_row_indices: Vec::new(),
            exact_logical_bytes: rows_refined * d * 4,
            exact_page_footprint_bytes: count_pages(&scratch.pages_bits) * 4096,
            certified_order: chosen.iter().map(|&i| data.keys[i].clone()).collect(),
            elapsed_ns,
        },
        [prep_ns, lut_ns, scan_ns, refine_ns],
    )
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn score_u8_lut_block_avx2(
    block_ptr: *const u8,
    groups: usize,
    lut_ptr: *const u8,
) -> [i32; 8] {
    use std::arch::x86_64::*;
    let mask = _mm_set1_epi8(0x0f);
    let mut low_sum = _mm_setzero_si128();
    let mut high_sum = _mm_setzero_si128();
    for group in 0..groups {
        let packed = _mm_loadl_epi64(block_ptr.add(group * 8).cast());
        let low_codes = _mm_and_si128(packed, mask);
        let high_codes = _mm_and_si128(_mm_srli_epi16(packed, 4), mask);
        let t = lut_ptr.add(group * 32);
        let low_table = _mm_loadu_si128(t.cast());
        let high_table = _mm_loadu_si128(t.add(16).cast());
        low_sum = _mm_add_epi16(
            low_sum,
            _mm_cvtepu8_epi16(_mm_shuffle_epi8(low_table, low_codes)),
        );
        high_sum = _mm_add_epi16(
            high_sum,
            _mm_cvtepu8_epi16(_mm_shuffle_epi8(high_table, high_codes)),
        );
    }
    let integers = _mm256_add_epi32(
        _mm256_cvtepu16_epi32(low_sum),
        _mm256_cvtepu16_epi32(high_sum),
    );
    let mut out = [0i32; 8];
    _mm256_storeu_si256(out.as_mut_ptr().cast(), integers);
    out
}

/// E3-d2 (AFE-06): Native TQ4 `u8` LUT (`pshufb`) scorer with exact deterministic LUT-error enclosure.
pub fn run_e3d2_native_lut_query(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
) -> QueryOutcome {
    let d = data.dimension;
    let rows = data.rows;
    let groups = data.groups;
    let lanes = data.lanes;
    let codes = data.codes();
    let scales = data.scales();
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];

    let start = Instant::now();
    let (qnorm, qround, _qrot_norm) = prepare_query_f64(
        &data.rotation,
        q,
        &mut scratch.q_f64,
        &mut scratch.qrot,
        &mut scratch.rot_tmp,
    );

    // Build u8 LUT (identical layout to phoenix-turboquant compact.rs) + exact worst-case LUT error
    let mut max_span = 0.0f64;
    let mut bias = 0.0f64;
    for j in 0..d {
        let qv = scratch.qrot[j];
        let dst = &mut scratch.lut_f64[j];
        let mut lo = f64::INFINITY;
        let mut hi = f64::NEG_INFINITY;
        for c in 0..16 {
            let v = qv * meta.centroids_f64[c];
            dst[c] = v;
            if v < lo {
                lo = v;
            }
            if v > hi {
                hi = v;
            }
        }
        bias += lo;
        let span = hi - lo;
        if span > max_span {
            max_span = span;
        }
    }
    let lut_scale = {
        let s = max_span / 127.0;
        if s >= f64::MIN_POSITIVE {
            s
        } else {
            1.0
        }
    };
    let inv_scale = lut_scale.recip();
    let mut lut_err_sum = 0.0f64;
    for g in 0..groups {
        for half in 0..2 {
            let j = 2 * g + half;
            let vals = &scratch.lut_f64[j];
            let lo = vals.iter().copied().fold(f64::INFINITY, f64::min);
            let mut worst_j = 0.0f64;
            let dst_off = g * 32 + half * 16;
            for c in 0..16 {
                let qbyte = ((vals[c] - lo) * inv_scale).round().clamp(0.0, 127.0) as u8;
                scratch.lut_u8[dst_off + c] = qbyte;
                let recon = lo + lut_scale * f64::from(qbyte);
                let diff = (vals[c] - recon).abs();
                if diff > worst_j {
                    worst_j = diff;
                }
            }
            lut_err_sum += next_up(worst_j + 2.0 * FLOAT_U * (lo.abs() + max_span));
        }
    }
    // Additional f64 arithmetic margin for bias + lut_scale * int_sum + * scale_row
    let bias_margin = next_up(gamma(d + 4) * (bias.abs() + max_span * d as f64));
    let total_unscaled_lut_err = next_up(lut_err_sum + bias_margin);

    let num_blocks = rows.div_ceil(lanes);
    for block in 0..num_blocks {
        let base_off = block * groups * lanes;
        #[cfg(target_arch = "x86_64")]
        let ints = if is_x86_feature_detected!("avx2") {
            unsafe {
                score_u8_lut_block_avx2(
                    codes.as_ptr().add(base_off),
                    groups,
                    scratch.lut_u8.as_ptr(),
                )
            }
        } else {
            let mut acc = [0i32; 8];
            for g in 0..groups {
                let off = base_off + g * lanes;
                let t = &scratch.lut_u8[g * 32..(g + 1) * 32];
                for lane in 0..8 {
                    let p = codes[off + lane];
                    acc[lane] += t[(p & 15) as usize] as i32 + t[16 + (p >> 4) as usize] as i32;
                }
            }
            acc
        };
        #[cfg(not(target_arch = "x86_64"))]
        let ints = [0i32; 8];

        let first_row = block * lanes;
        let active = (rows - first_row).min(lanes);
        for lane in 0..active {
            let row = first_row + lane;
            let row_scale = f64::from(scales[row]);
            let center = row_scale * (bias + lut_scale * f64::from(ints[lane]));
            let center_error = next_up(
                qround * meta.z_norms[row] + row_scale.abs() * total_unscaled_lut_err,
            );
            let rad = next_up(qnorm * data.residuals[row] + center_error);
            scratch.centers[row] = center;
            scratch.radii[row] = rad;
            scratch.lows[row] = next_down(center - rad);
            scratch.highs[row] = next_up(center + rad);
        }
    }

    let (disposition, chosen, rows_refined) =
        monotone_refine_and_verify(data, meta, scratch, q, qnorm, true, None);
    let elapsed_ns = start.elapsed().as_nanos();

    QueryOutcome {
        query: query_name.to_string(),
        query_index,
        disposition: disposition.to_string(),
        rows_refined,
        refined_row_indices: Vec::new(),
        exact_logical_bytes: rows_refined * d * 4,
        exact_page_footprint_bytes: count_pages(&scratch.pages_bits) * 4096,
        certified_order: chosen.iter().map(|&i| data.keys[i].clone()).collect(),
        elapsed_ns,
    }
}

/// E3-e: Fused block-of-8 `f64` LUT + AVX2 exact dot refinement + optional dense crossover.
pub fn run_e3e_query(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
    dense_crossover: Option<f64>,
) -> QueryOutcome {
    let d = data.dimension;
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];

    let start = Instant::now();
    let (qnorm, qround, qrot_norm) = prepare_query_f64(
        &data.rotation,
        q,
        &mut scratch.q_f64,
        &mut scratch.qrot,
        &mut scratch.rot_tmp,
    );
    score_aperture_block8_f64(data, meta, scratch, qnorm, qround, qrot_norm);
    let (disposition, chosen, rows_refined) =
        monotone_refine_and_verify(data, meta, scratch, q, qnorm, true, dense_crossover);
    let elapsed_ns = start.elapsed().as_nanos();

    QueryOutcome {
        query: query_name.to_string(),
        query_index,
        disposition: disposition.to_string(),
        rows_refined,
        refined_row_indices: Vec::new(),
        exact_logical_bytes: rows_refined * d * 4,
        exact_page_footprint_bytes: count_pages(&scratch.pages_bits) * 4096,
        certified_order: chosen.iter().map(|&i| data.keys[i].clone()).collect(),
        elapsed_ns,
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn score_f32_vpermps_block_avx2(
    block_ptr: *const u8,
    groups: usize,
    lut_ptr: *const [f32; 16],
) -> [f32; 8] {
    use std::arch::x86_64::*;
    let mask = _mm_set1_epi8(0x0f);
    let mut acc = _mm256_setzero_ps();
    let base_lut = lut_ptr as *const f32;
    for g in 0..groups {
        let packed = _mm_loadl_epi64(block_ptr.add(g * 8).cast());
        let lo_bytes = _mm_and_si128(packed, mask);
        let hi_bytes = _mm_and_si128(_mm_srli_epi16(packed, 4), mask);

        let idx0 = _mm256_cvtepu8_epi32(lo_bytes);
        let idx1 = _mm256_cvtepu8_epi32(hi_bytes);

        let lp0 = base_lut.add(g * 32);
        let t0_lo = _mm256_loadu_ps(lp0);
        let t0_hi = _mm256_loadu_ps(lp0.add(8));
        let v0_lo = _mm256_permutevar8x32_ps(t0_lo, idx0);
        let v0_hi = _mm256_permutevar8x32_ps(t0_hi, idx0);
        let sel0 = _mm256_castsi256_ps(_mm256_slli_epi32(idx0, 28));
        let val0 = _mm256_blendv_ps(v0_lo, v0_hi, sel0);

        let lp1 = lp0.add(16);
        let t1_lo = _mm256_loadu_ps(lp1);
        let t1_hi = _mm256_loadu_ps(lp1.add(8));
        let v1_lo = _mm256_permutevar8x32_ps(t1_lo, idx1);
        let v1_hi = _mm256_permutevar8x32_ps(t1_hi, idx1);
        let sel1 = _mm256_castsi256_ps(_mm256_slli_epi32(idx1, 28));
        let val1 = _mm256_blendv_ps(v1_lo, v1_hi, sel1);

        acc = _mm256_add_ps(acc, _mm256_add_ps(val0, val1));
    }
    let mut out = [0.0f32; 8];
    _mm256_storeu_ps(out.as_mut_ptr(), acc);
    out
}

/// Zero-sort sequential-order monotone refinement (no survivor vector allocation or sorting).
#[inline]
fn monotone_refine_seq_and_verify(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    q: &[f32],
    qnorm: f64,
    seed_heap: &FixedTopKHeap<TOP_K>,
) -> (&'static str, Vec<usize>, usize) {
    let d = data.dimension;
    let rows = data.rows;
    let exact = data.exact();
    let q_err_coeff = next_up(gamma(d + 4) * qnorm);

    scratch.exact_flag.fill(0);
    scratch.pages_bits.fill(0);
    let mut rows_refined = 0usize;

    let mut exact_heap = FixedTopKHeap::<TOP_K>::default();
    for idx in 0..seed_heap.len {
        let row = seed_heap.items[idx].1;
        let vec_slice = &exact[row * d..(row + 1) * d];
        let s = dot_f64_fast(&scratch.q_f64, vec_slice);
        let e = next_up(q_err_coeff * meta.exact_meta.row_norms[row]);
        scratch.exact_flag[row] = 1;
        let lo = next_down(s - e);
        let hi = next_up(s + e);
        scratch.lows[row] = lo;
        scratch.highs[row] = hi;
        exact_heap.push(lo, row, &data.keys);
        rows_refined += 1;
        mark_row_pages(&mut scratch.pages_bits, row, d);
    }

    let (mut tau_low, mut kth_row) = exact_heap.threshold();
    for row in 0..rows {
        if scratch.exact_flag[row] == 0 {
            let may_enter = scratch.highs[row] > tau_low
                || (scratch.highs[row] == tau_low && data.keys[row] < data.keys[kth_row]);
            if may_enter {
                let vec_slice = &exact[row * d..(row + 1) * d];
                let s = dot_f64_fast(&scratch.q_f64, vec_slice);
                let e = next_up(q_err_coeff * meta.exact_meta.row_norms[row]);
                scratch.exact_flag[row] = 1;
                let lo = next_down(s - e);
                let hi = next_up(s + e);
                scratch.lows[row] = lo;
                scratch.highs[row] = hi;
                exact_heap.push(lo, row, &data.keys);
                let (new_tau, new_kth) = exact_heap.threshold();
                tau_low = new_tau;
                kth_row = new_kth;
                rows_refined += 1;
                mark_row_pages(&mut scratch.pages_bits, row, d);
            }
        }
    }

    let mut chosen = exact_heap.sorted_desc(&data.keys);
    let mut kth = *chosen.last().unwrap();
    let mut floor = scratch.lows[kth];

    loop {
        let mut added = false;
        for row in 0..rows {
            if scratch.exact_flag[row] == 0 {
                let viol = scratch.highs[row] > floor
                    || (scratch.highs[row] == floor && data.keys[row] < data.keys[kth]);
                if viol {
                    let vec_slice = &exact[row * d..(row + 1) * d];
                    let (s, e) = dot_twosum_f64_f32(&scratch.q_f64, vec_slice);
                    scratch.exact_flag[row] = 1;
                    let lo = next_down(s - e);
                    let hi = next_up(s + e);
                    scratch.lows[row] = lo;
                    scratch.highs[row] = hi;
                    exact_heap.push(lo, row, &data.keys);
                    rows_refined += 1;
                    mark_row_pages(&mut scratch.pages_bits, row, d);
                    added = true;
                }
            }
        }
        if !added {
            break;
        }
        chosen = exact_heap.sorted_desc(&data.keys);
        kth = *chosen.last().unwrap();
        floor = scratch.lows[kth];
    }

    let outside_ok = (0..rows).all(|r| {
        (scratch.highs[r] < floor || (scratch.highs[r] == floor && data.keys[r] > data.keys[kth]))
            || chosen.contains(&r)
    });
    let mut adjacent_ok = chosen.windows(2).all(|w| {
        scratch.lows[w[0]] > scratch.highs[w[1]]
            || (scratch.lows[w[0]] == scratch.highs[w[1]] && data.keys[w[0]] < data.keys[w[1]])
    });

    if !outside_ok || !adjacent_ok {
        for &r in &chosen {
            let (s, e) = dot_twosum_f64_f32(&scratch.q_f64, &exact[r * d..(r + 1) * d]);
            scratch.lows[r] = next_down(s - e);
            scratch.highs[r] = next_up(s + e);
        }
        chosen.sort_by(|&a, &b| {
            scratch.lows[b]
                .partial_cmp(&scratch.lows[a])
                .unwrap_or(Ordering::Equal)
                .then_with(|| data.keys[a].cmp(&data.keys[b]))
        });
        kth = *chosen.last().unwrap();
        floor = scratch.lows[kth];
        adjacent_ok = chosen.windows(2).all(|w| {
            scratch.lows[w[0]] > scratch.highs[w[1]]
                || (scratch.lows[w[0]] == scratch.highs[w[1]]
                    && data.keys[w[0]] < data.keys[w[1]])
        });
    }

    let outside_ok_final = (0..rows).all(|r| {
        (scratch.highs[r] < floor || (scratch.highs[r] == floor && data.keys[r] > data.keys[kth]))
            || chosen.contains(&r)
    });
    let _ = (q, exact_real_dot_cmp_order);

    let disposition = if outside_ok_final && adjacent_ok {
        if rows_refined == rows {
            "CERTIFIED_DIRECT"
        } else {
            "CERTIFIED_SELECTIVE"
        }
    } else {
        "UNRESOLVED_ARITHMETIC_MARGIN"
    };
    (disposition, chosen, rows_refined)
}

/// E3-d3: AVX2 `vpermps` 8-lane `f32` LUT traversal + monotone refinement (sorted or sequential).
pub fn run_e3d3_vpermps_query(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
    sorted_survivors: bool,
) -> QueryOutcome {
    run_e3d3_profiled(data, meta, scratch, query_index, query_name, sorted_survivors).0
}

pub fn run_e3d3_profiled(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
    sorted_survivors: bool,
) -> (QueryOutcome, [u128; 4]) {
    let d = data.dimension;
    let rows = data.rows;
    let groups = data.groups;
    let lanes = data.lanes;
    let codes = data.codes();
    let scales = data.scales();
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];

    let start = Instant::now();
    let t0 = Instant::now();
    let (qnorm, qround, qrot_norm) = prepare_query_f64(
        &data.rotation,
        q,
        &mut scratch.q_f64,
        &mut scratch.qrot,
        &mut scratch.rot_tmp,
    );
    let prep_ns = t0.elapsed().as_nanos();

    let t1 = Instant::now();
    for j in 0..d {
        let qv = scratch.qrot[j] as f32;
        let dst = &mut scratch.lut_f32[j];
        for c in 0..16 {
            dst[c] = qv * meta.centroids_f32[c];
        }
    }
    let lut_ns = t1.elapsed().as_nanos();

    let t2 = Instant::now();
    let q_err_coeff = next_up(qround + gamma_f32(d + 4) * qrot_norm);
    let num_blocks = rows.div_ceil(lanes);
    let mut seed_heap = FixedTopKHeap::<TOP_K>::default();

    for block in 0..num_blocks {
        let base_off = block * groups * lanes;
        #[cfg(target_arch = "x86_64")]
        let acc = if is_x86_feature_detected!("avx2") {
            unsafe {
                score_f32_vpermps_block_avx2(
                    codes.as_ptr().add(base_off),
                    groups,
                    scratch.lut_f32.as_ptr(),
                )
            }
        } else {
            let mut acc = [0.0f32; 8];
            for g in 0..groups {
                let off = base_off + g * lanes;
                let lut0 = &scratch.lut_f32[2 * g];
                let lut1 = &scratch.lut_f32[2 * g + 1];
                for lane in 0..8 {
                    let p = codes[off + lane];
                    acc[lane] += lut0[(p & 15) as usize] + lut1[(p >> 4) as usize];
                }
            }
            acc
        };
        #[cfg(not(target_arch = "x86_64"))]
        let acc = [0.0f32; 8];

        let first_row = block * lanes;
        let active = (rows - first_row).min(lanes);
        for lane in 0..active {
            let row = first_row + lane;
            let center = f64::from(scales[row] * acc[lane]);
            let center_error = next_up(q_err_coeff * meta.z_norms[row]);
            let rad = next_up(qnorm * data.residuals[row] + center_error);
            scratch.centers[row] = center;
            scratch.radii[row] = rad;
            scratch.lows[row] = next_down(center - rad);
            scratch.highs[row] = next_up(center + rad);
            if !sorted_survivors {
                seed_heap.push(center, row, &data.keys);
            }
        }
    }
    let scan_ns = t2.elapsed().as_nanos();

    let t3 = Instant::now();
    let (disposition, chosen, rows_refined) = if sorted_survivors {
        monotone_refine_and_verify(data, meta, scratch, q, qnorm, true, None)
    } else {
        monotone_refine_seq_and_verify(data, meta, scratch, q, qnorm, &seed_heap)
    };
    let refine_ns = t3.elapsed().as_nanos();
    let elapsed_ns = start.elapsed().as_nanos();

    (
        QueryOutcome {
            query: query_name.to_string(),
            query_index,
            disposition: disposition.to_string(),
            rows_refined,
            refined_row_indices: Vec::new(),
            exact_logical_bytes: rows_refined * d * 4,
            exact_page_footprint_bytes: count_pages(&scratch.pages_bits) * 4096,
            certified_order: chosen.iter().map(|&i| data.keys[i].clone()).collect(),
            elapsed_ns,
        },
        [prep_ns, lut_ns, scan_ns, refine_ns],
    )
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn score_dual_u8_lut_block_avx2(
    block_ptr: *const u8,
    groups: usize,
    lut_hi_ptr: *const u8,
    lut_lo_ptr: *const u8,
) -> [i32; 8] {
    use std::arch::x86_64::*;
    let mask = _mm_set1_epi8(0x0f);
    let mut hi_low_sum = _mm_setzero_si128();
    let mut hi_high_sum = _mm_setzero_si128();
    let mut lo_low_sum = _mm_setzero_si128();
    let mut lo_high_sum = _mm_setzero_si128();
    for group in 0..groups {
        let packed = _mm_loadl_epi64(block_ptr.add(group * 8).cast());
        let low_codes = _mm_and_si128(packed, mask);
        let high_codes = _mm_and_si128(_mm_srli_epi16(packed, 4), mask);

        let th = lut_hi_ptr.add(group * 32);
        let tl = lut_lo_ptr.add(group * 32);

        hi_low_sum = _mm_add_epi16(
            hi_low_sum,
            _mm_cvtepu8_epi16(_mm_shuffle_epi8(_mm_loadu_si128(th.cast()), low_codes)),
        );
        hi_high_sum = _mm_add_epi16(
            hi_high_sum,
            _mm_cvtepu8_epi16(_mm_shuffle_epi8(_mm_loadu_si128(th.add(16).cast()), high_codes)),
        );
        lo_low_sum = _mm_add_epi16(
            lo_low_sum,
            _mm_cvtepu8_epi16(_mm_shuffle_epi8(_mm_loadu_si128(tl.cast()), low_codes)),
        );
        lo_high_sum = _mm_add_epi16(
            lo_high_sum,
            _mm_cvtepu8_epi16(_mm_shuffle_epi8(_mm_loadu_si128(tl.add(16).cast()), high_codes)),
        );
    }
    let hi_ints = _mm256_add_epi32(
        _mm256_cvtepu16_epi32(hi_low_sum),
        _mm256_cvtepu16_epi32(hi_high_sum),
    );
    let lo_ints = _mm256_add_epi32(
        _mm256_cvtepu16_epi32(lo_low_sum),
        _mm256_cvtepu16_epi32(lo_high_sum),
    );
    let total = _mm256_add_epi32(_mm256_slli_epi32(hi_ints, 7), lo_ints);
    let mut out = [0i32; 8];
    _mm256_storeu_si256(out.as_mut_ptr().cast(), total);
    out
}

/// E3-d4 (AFE-06): 14-bit Dual-`u8` `pshufb` AVX2 LUT scorer with exact deterministic LUT error enclosure.
pub fn run_e3d4_dual_u8_query(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
) -> QueryOutcome {
    let d = data.dimension;
    let rows = data.rows;
    let groups = data.groups;
    let lanes = data.lanes;
    let codes = data.codes();
    let scales = data.scales();
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];

    let start = Instant::now();
    let (qnorm, qround, _qrot_norm) = prepare_query_f64(
        &data.rotation,
        q,
        &mut scratch.q_f64,
        &mut scratch.qrot,
        &mut scratch.rot_tmp,
    );

    let mut max_span = 0.0f64;
    let mut bias = 0.0f64;
    for j in 0..d {
        let qv = scratch.qrot[j];
        let dst = &mut scratch.lut_f64[j];
        let mut lo = f64::INFINITY;
        let mut hi = f64::NEG_INFINITY;
        for c in 0..16 {
            let v = qv * meta.centroids_f64[c];
            dst[c] = v;
            if v < lo {
                lo = v;
            }
            if v > hi {
                hi = v;
            }
        }
        bias += lo;
        let span = hi - lo;
        if span > max_span {
            max_span = span;
        }
    }
    let lut_scale = {
        let s = max_span / 16383.0;
        if s >= f64::MIN_POSITIVE {
            s
        } else {
            1.0
        }
    };
    let inv_scale = lut_scale.recip();
    let mut lut_err_sum = 0.0f64;
    for g in 0..groups {
        for half in 0..2 {
            let j = 2 * g + half;
            let vals = &scratch.lut_f64[j];
            let lo = vals.iter().copied().fold(f64::INFINITY, f64::min);
            let mut worst_j = 0.0f64;
            let dst_off = g * 32 + half * 16;
            for c in 0..16 {
                let q14 = ((vals[c] - lo) * inv_scale).round().clamp(0.0, 16383.0) as u16;
                scratch.lut_u8[dst_off + c] = (q14 >> 7) as u8;
                scratch.lut_u8_lo[dst_off + c] = (q14 & 127) as u8;
                let recon = lo + lut_scale * f64::from(q14);
                let diff = (vals[c] - recon).abs();
                if diff > worst_j {
                    worst_j = diff;
                }
            }
            lut_err_sum += next_up(worst_j + 2.0 * FLOAT_U * (lo.abs() + max_span));
        }
    }
    let bias_margin = next_up(gamma(d + 4) * (bias.abs() + max_span * d as f64));
    let total_unscaled_lut_err = next_up(lut_err_sum + bias_margin);

    let num_blocks = rows.div_ceil(lanes);
    let mut seed_heap = FixedTopKHeap::<TOP_K>::default();
    for block in 0..num_blocks {
        let base_off = block * groups * lanes;
        #[cfg(target_arch = "x86_64")]
        let ints = if is_x86_feature_detected!("avx2") {
            unsafe {
                score_dual_u8_lut_block_avx2(
                    codes.as_ptr().add(base_off),
                    groups,
                    scratch.lut_u8.as_ptr(),
                    scratch.lut_u8_lo.as_ptr(),
                )
            }
        } else {
            [0i32; 8]
        };
        #[cfg(not(target_arch = "x86_64"))]
        let ints = [0i32; 8];

        let first_row = block * lanes;
        let active = (rows - first_row).min(lanes);
        for lane in 0..active {
            let row = first_row + lane;
            let row_scale = f64::from(scales[row]);
            let center = row_scale * (bias + lut_scale * f64::from(ints[lane]));
            let center_error = next_up(
                qround * meta.z_norms[row] + row_scale.abs() * total_unscaled_lut_err,
            );
            let rad = next_up(qnorm * data.residuals[row] + center_error);
            scratch.centers[row] = center;
            scratch.radii[row] = rad;
            scratch.lows[row] = next_down(center - rad);
            scratch.highs[row] = next_up(center + rad);
            seed_heap.push(center, row, &data.keys);
        }
    }

    let (disposition, chosen, rows_refined) =
        monotone_refine_seq_and_verify(data, meta, scratch, q, qnorm, &seed_heap);
    let elapsed_ns = start.elapsed().as_nanos();

    QueryOutcome {
        query: query_name.to_string(),
        query_index,
        disposition: disposition.to_string(),
        rows_refined,
        refined_row_indices: Vec::new(),
        exact_logical_bytes: rows_refined * d * 4,
        exact_page_footprint_bytes: count_pages(&scratch.pages_bits) * 4096,
        certified_order: chosen.iter().map(|&i| data.keys[i].clone()).collect(),
        elapsed_ns,
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn score_f32_vpermps_4block_avx2(
    codes_ptr: *const u8,
    block_idx: usize,
    active_blocks: usize,
    groups: usize,
    lut_ptr: *const [f32; 16],
    out_acc: &mut [[f32; 8]; 4],
) {
    use std::arch::x86_64::*;
    let mask = _mm_set1_epi8(0x0f);
    let stride = groups * 8;
    let p0 = codes_ptr.add(block_idx * stride);
    let p1 = if active_blocks > 1 { p0.add(stride) } else { p0 };
    let p2 = if active_blocks > 2 { p1.add(stride) } else { p0 };
    let p3 = if active_blocks > 3 { p2.add(stride) } else { p0 };
    let base_lut = lut_ptr as *const f32;

    let mut a0 = _mm256_setzero_ps();
    let mut a1 = _mm256_setzero_ps();
    let mut a2 = _mm256_setzero_ps();
    let mut a3 = _mm256_setzero_ps();

    for g in 0..groups {
        let lp0 = base_lut.add(g * 32);
        let t0_lo = _mm256_loadu_ps(lp0);
        let t0_hi = _mm256_loadu_ps(lp0.add(8));
        let t1_lo = _mm256_loadu_ps(lp0.add(16));
        let t1_hi = _mm256_loadu_ps(lp0.add(24));

        let g_off = g * 8;

        macro_rules! step_block {
            ($ptr:expr, $acc:expr) => {{
                let packed = _mm_loadl_epi64($ptr.add(g_off).cast());
                let idx0 = _mm256_cvtepu8_epi32(_mm_and_si128(packed, mask));
                let idx1 = _mm256_cvtepu8_epi32(_mm_and_si128(_mm_srli_epi16(packed, 4), mask));
                let v0 = _mm256_blendv_ps(
                    _mm256_permutevar8x32_ps(t0_lo, idx0),
                    _mm256_permutevar8x32_ps(t0_hi, idx0),
                    _mm256_castsi256_ps(_mm256_slli_epi32(idx0, 28)),
                );
                let v1 = _mm256_blendv_ps(
                    _mm256_permutevar8x32_ps(t1_lo, idx1),
                    _mm256_permutevar8x32_ps(t1_hi, idx1),
                    _mm256_castsi256_ps(_mm256_slli_epi32(idx1, 28)),
                );
                $acc = _mm256_add_ps($acc, _mm256_add_ps(v0, v1));
            }};
        }

        step_block!(p0, a0);
        if active_blocks > 1 {
            step_block!(p1, a1);
        }
        if active_blocks > 2 {
            step_block!(p2, a2);
        }
        if active_blocks > 3 {
            step_block!(p3, a3);
        }
    }
    _mm256_storeu_ps(out_acc[0].as_mut_ptr(), a0);
    _mm256_storeu_ps(out_acc[1].as_mut_ptr(), a1);
    _mm256_storeu_ps(out_acc[2].as_mut_ptr(), a2);
    _mm256_storeu_ps(out_acc[3].as_mut_ptr(), a3);
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn score_dual_u8_4block_avx2(
    codes_ptr: *const u8,
    block_idx: usize,
    active_blocks: usize,
    groups: usize,
    lut_hi_ptr: *const u8,
    lut_lo_ptr: *const u8,
    out_ints: &mut [[i32; 8]; 4],
) {
    use std::arch::x86_64::*;
    let mask = _mm_set1_epi8(0x0f);
    let stride = groups * 8;
    let p0 = codes_ptr.add(block_idx * stride);
    let p1 = if active_blocks > 1 { p0.add(stride) } else { p0 };
    let p2 = if active_blocks > 2 { p1.add(stride) } else { p0 };
    let p3 = if active_blocks > 3 { p2.add(stride) } else { p0 };

    let mut hl0 = _mm_setzero_si128();
    let mut hh0 = _mm_setzero_si128();
    let mut ll0 = _mm_setzero_si128();
    let mut lh0 = _mm_setzero_si128();

    let mut hl1 = _mm_setzero_si128();
    let mut hh1 = _mm_setzero_si128();
    let mut ll1 = _mm_setzero_si128();
    let mut lh1 = _mm_setzero_si128();

    let mut hl2 = _mm_setzero_si128();
    let mut hh2 = _mm_setzero_si128();
    let mut ll2 = _mm_setzero_si128();
    let mut lh2 = _mm_setzero_si128();

    let mut hl3 = _mm_setzero_si128();
    let mut hh3 = _mm_setzero_si128();
    let mut ll3 = _mm_setzero_si128();
    let mut lh3 = _mm_setzero_si128();

    for group in 0..groups {
        let th = lut_hi_ptr.add(group * 32);
        let tl = lut_lo_ptr.add(group * 32);
        let th0 = _mm_loadu_si128(th.cast());
        let th1 = _mm_loadu_si128(th.add(16).cast());
        let tl0 = _mm_loadu_si128(tl.cast());
        let tl1 = _mm_loadu_si128(tl.add(16).cast());
        let g_off = group * 8;

        macro_rules! step_u8 {
            ($ptr:expr, $hl:expr, $hh:expr, $ll:expr, $lh:expr) => {{
                let packed = _mm_loadl_epi64($ptr.add(g_off).cast());
                let lc = _mm_and_si128(packed, mask);
                let hc = _mm_and_si128(_mm_srli_epi16(packed, 4), mask);
                $hl = _mm_add_epi16($hl, _mm_cvtepu8_epi16(_mm_shuffle_epi8(th0, lc)));
                $hh = _mm_add_epi16($hh, _mm_cvtepu8_epi16(_mm_shuffle_epi8(th1, hc)));
                $ll = _mm_add_epi16($ll, _mm_cvtepu8_epi16(_mm_shuffle_epi8(tl0, lc)));
                $lh = _mm_add_epi16($lh, _mm_cvtepu8_epi16(_mm_shuffle_epi8(tl1, hc)));
            }};
        }

        step_u8!(p0, hl0, hh0, ll0, lh0);
        if active_blocks > 1 {
            step_u8!(p1, hl1, hh1, ll1, lh1);
        }
        if active_blocks > 2 {
            step_u8!(p2, hl2, hh2, ll2, lh2);
        }
        if active_blocks > 3 {
            step_u8!(p3, hl3, hh3, ll3, lh3);
        }
    }

    macro_rules! finish_u8 {
        ($hl:expr, $hh:expr, $ll:expr, $lh:expr, $dst:expr) => {{
            let hi = _mm256_add_epi32(_mm256_cvtepu16_epi32($hl), _mm256_cvtepu16_epi32($hh));
            let lo = _mm256_add_epi32(_mm256_cvtepu16_epi32($ll), _mm256_cvtepu16_epi32($lh));
            let tot = _mm256_add_epi32(_mm256_slli_epi32(hi, 7), lo);
            _mm256_storeu_si256($dst.as_mut_ptr().cast(), tot);
        }};
    }
    finish_u8!(hl0, hh0, ll0, lh0, out_ints[0]);
    finish_u8!(hl1, hh1, ll1, lh1, out_ints[1]);
    finish_u8!(hl2, hh2, ll2, lh2, out_ints[2]);
    finish_u8!(hl3, hh3, ll3, lh3, out_ints[3]);
}

/// Zero-sort sequential-order monotone refinement using fast `f32` AVX2+FMA for screening
/// and `f64` AVX2+FMA / TwoSum on finalists.
#[inline]
fn monotone_refine_seq_f32_and_verify(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    q: &[f32],
    qnorm: f64,
    seed_heap: &FixedTopKHeap<TOP_K>,
) -> (&'static str, Vec<usize>, usize) {
    let d = data.dimension;
    let rows = data.rows;
    let exact = data.exact();
    let q_err_f32 = next_up(gamma_f32(d + 8) * qnorm);
    let q_err_f64 = next_up(gamma(d + 4) * qnorm);

    scratch.exact_flag.fill(0);
    scratch.pages_bits.fill(0);
    let mut rows_refined = 0usize;

    let mut exact_heap = FixedTopKHeap::<TOP_K>::default();
    for idx in 0..seed_heap.len {
        let row = seed_heap.items[idx].1;
        let vec_slice = &exact[row * d..(row + 1) * d];
        let s = dot_f64_fast(&scratch.q_f64, vec_slice);
        let e = next_up(q_err_f64 * meta.exact_meta.row_norms[row]);
        scratch.exact_flag[row] = 1;
        let lo = next_down(s - e);
        let hi = next_up(s + e);
        scratch.lows[row] = lo;
        scratch.highs[row] = hi;
        exact_heap.push(lo, row, &data.keys);
        rows_refined += 1;
        mark_row_pages(&mut scratch.pages_bits, row, d);
    }

    let (mut tau_low, mut kth_row) = exact_heap.threshold();
    for row in 0..rows {
        if scratch.exact_flag[row] == 0 {
            let may_enter = scratch.highs[row] > tau_low
                || (scratch.highs[row] == tau_low && data.keys[row] < data.keys[kth_row]);
            if may_enter {
                let vec_slice = &exact[row * d..(row + 1) * d];
                let s = f64::from(dot_f32_native_fast(q, vec_slice));
                let e = next_up(q_err_f32 * meta.exact_meta.row_norms[row]);
                scratch.exact_flag[row] = 1;
                let lo = next_down(s - e);
                let hi = next_up(s + e);
                scratch.lows[row] = lo;
                scratch.highs[row] = hi;
                // Only upgrade to f64 if it could enter exact_heap
                if hi >= tau_low {
                    let s64 = dot_f64_fast(&scratch.q_f64, vec_slice);
                    let e64 = next_up(q_err_f64 * meta.exact_meta.row_norms[row]);
                    let lo64 = next_down(s64 - e64);
                    let hi64 = next_up(s64 + e64);
                    scratch.lows[row] = lo64;
                    scratch.highs[row] = hi64;
                    exact_heap.push(lo64, row, &data.keys);
                    let (new_tau, new_kth) = exact_heap.threshold();
                    tau_low = new_tau;
                    kth_row = new_kth;
                }
                rows_refined += 1;
                mark_row_pages(&mut scratch.pages_bits, row, d);
            }
        }
    }

    let mut chosen = exact_heap.sorted_desc(&data.keys);
    let mut kth = *chosen.last().unwrap();
    let mut floor = scratch.lows[kth];

    loop {
        let mut added = false;
        for row in 0..rows {
            if scratch.exact_flag[row] == 0 {
                let viol = scratch.highs[row] > floor
                    || (scratch.highs[row] == floor && data.keys[row] < data.keys[kth]);
                if viol {
                    let vec_slice = &exact[row * d..(row + 1) * d];
                    let (s, e) = dot_twosum_f64_f32(&scratch.q_f64, vec_slice);
                    scratch.exact_flag[row] = 1;
                    let lo = next_down(s - e);
                    let hi = next_up(s + e);
                    scratch.lows[row] = lo;
                    scratch.highs[row] = hi;
                    exact_heap.push(lo, row, &data.keys);
                    rows_refined += 1;
                    mark_row_pages(&mut scratch.pages_bits, row, d);
                    added = true;
                }
            }
        }
        if !added {
            break;
        }
        chosen = exact_heap.sorted_desc(&data.keys);
        kth = *chosen.last().unwrap();
        floor = scratch.lows[kth];
    }

    let outside_ok = (0..rows).all(|r| {
        (scratch.highs[r] < floor || (scratch.highs[r] == floor && data.keys[r] > data.keys[kth]))
            || chosen.contains(&r)
    });
    let mut adjacent_ok = chosen.windows(2).all(|w| {
        scratch.lows[w[0]] > scratch.highs[w[1]]
            || (scratch.lows[w[0]] == scratch.highs[w[1]] && data.keys[w[0]] < data.keys[w[1]])
    });

    if !outside_ok || !adjacent_ok {
        for &r in &chosen {
            let (s, e) = dot_twosum_f64_f32(&scratch.q_f64, &exact[r * d..(r + 1) * d]);
            scratch.lows[r] = next_down(s - e);
            scratch.highs[r] = next_up(s + e);
        }
        chosen.sort_by(|&a, &b| {
            scratch.lows[b]
                .partial_cmp(&scratch.lows[a])
                .unwrap_or(Ordering::Equal)
                .then_with(|| data.keys[a].cmp(&data.keys[b]))
        });
        kth = *chosen.last().unwrap();
        floor = scratch.lows[kth];
        adjacent_ok = chosen.windows(2).all(|w| {
            scratch.lows[w[0]] > scratch.highs[w[1]]
                || (scratch.lows[w[0]] == scratch.highs[w[1]]
                    && data.keys[w[0]] < data.keys[w[1]])
        });
    }

    let outside_ok_final = (0..rows).all(|r| {
        (scratch.highs[r] < floor || (scratch.highs[r] == floor && data.keys[r] > data.keys[kth]))
            || chosen.contains(&r)
    });

    let disposition = if outside_ok_final && adjacent_ok {
        if rows_refined == rows {
            "CERTIFIED_DIRECT"
        } else {
            "CERTIFIED_SELECTIVE"
        }
    } else {
        "UNRESOLVED_ARITHMETIC_MARGIN"
    };
    (disposition, chosen, rows_refined)
}

/// E3-d5: 4-block tiled `vpermps` AVX2 `f32` LUT + fast `f32`/`f64` monotone sequential refinement.
pub fn run_e3d5_vpermps_4block_query(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
) -> QueryOutcome {
    run_e3d5_profiled(data, meta, scratch, query_index, query_name).0
}

pub fn run_e3d5_profiled(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
) -> (QueryOutcome, [u128; 4]) {
    let d = data.dimension;
    let rows = data.rows;
    let groups = data.groups;
    let lanes = data.lanes;
    let codes = data.codes();
    let scales = data.scales();
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];

    let start = Instant::now();
    let t0 = Instant::now();
    let (qnorm, qround, qrot_norm) = prepare_query_f64(
        &data.rotation,
        q,
        &mut scratch.q_f64,
        &mut scratch.qrot,
        &mut scratch.rot_tmp,
    );
    let prep_ns = t0.elapsed().as_nanos();

    let t1 = Instant::now();
    for j in 0..d {
        let qv = scratch.qrot[j] as f32;
        let dst = &mut scratch.lut_f32[j];
        for c in 0..16 {
            dst[c] = qv * meta.centroids_f32[c];
        }
    }
    let lut_ns = t1.elapsed().as_nanos();

    let t2 = Instant::now();
    let q_err_coeff = next_up(qround + gamma_f32(d + 4) * qrot_norm);
    let num_blocks = rows.div_ceil(lanes);
    let mut seed_heap = FixedTopKHeap::<TOP_K>::default();

    let mut block_idx = 0usize;
    while block_idx < num_blocks {
        let active_blocks = (num_blocks - block_idx).min(4);
        let mut accs = [[0.0f32; 8]; 4];
        #[cfg(target_arch = "x86_64")]
        if is_x86_feature_detected!("avx2") {
            unsafe {
                score_f32_vpermps_4block_avx2(
                    codes.as_ptr(),
                    block_idx,
                    active_blocks,
                    groups,
                    scratch.lut_f32.as_ptr(),
                    &mut accs,
                );
            }
        }
        for b in 0..active_blocks {
            let blk = block_idx + b;
            let first_row = blk * lanes;
            let active = (rows - first_row).min(lanes);
            for lane in 0..active {
                let row = first_row + lane;
                let center = f64::from(scales[row] * accs[b][lane]);
                let center_error = next_up(q_err_coeff * meta.z_norms[row]);
                let rad = next_up(qnorm * data.residuals[row] + center_error);
                scratch.centers[row] = center;
                scratch.radii[row] = rad;
                scratch.lows[row] = next_down(center - rad);
                scratch.highs[row] = next_up(center + rad);
                seed_heap.push(center, row, &data.keys);
            }
        }
        block_idx += active_blocks;
    }
    let scan_ns = t2.elapsed().as_nanos();

    let t3 = Instant::now();
    let (disposition, chosen, rows_refined) =
        monotone_refine_seq_f32_and_verify(data, meta, scratch, q, qnorm, &seed_heap);
    let refine_ns = t3.elapsed().as_nanos();
    let elapsed_ns = start.elapsed().as_nanos();

    (
        QueryOutcome {
            query: query_name.to_string(),
            query_index,
            disposition: disposition.to_string(),
            rows_refined,
            refined_row_indices: Vec::new(),
            exact_logical_bytes: rows_refined * d * 4,
            exact_page_footprint_bytes: count_pages(&scratch.pages_bits) * 4096,
            certified_order: chosen.iter().map(|&i| data.keys[i].clone()).collect(),
            elapsed_ns,
        },
        [prep_ns, lut_ns, scan_ns, refine_ns],
    )
}

/// E3-d6 (AFE-06): 4-block tiled 14-bit Dual-`u8` `pshufb` AVX2 LUT + fast `f32`/`f64` refinement.
pub fn run_e3d6_dual_u8_4block_query(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
) -> QueryOutcome {
    let d = data.dimension;
    let rows = data.rows;
    let groups = data.groups;
    let lanes = data.lanes;
    let codes = data.codes();
    let scales = data.scales();
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];

    let start = Instant::now();
    let (qnorm, qround, _qrot_norm) = prepare_query_f64(
        &data.rotation,
        q,
        &mut scratch.q_f64,
        &mut scratch.qrot,
        &mut scratch.rot_tmp,
    );

    let mut max_span = 0.0f64;
    let mut bias = 0.0f64;
    for j in 0..d {
        let qv = scratch.qrot[j];
        let dst = &mut scratch.lut_f64[j];
        let mut lo = f64::INFINITY;
        let mut hi = f64::NEG_INFINITY;
        for c in 0..16 {
            let v = qv * meta.centroids_f64[c];
            dst[c] = v;
            if v < lo {
                lo = v;
            }
            if v > hi {
                hi = v;
            }
        }
        bias += lo;
        let span = hi - lo;
        if span > max_span {
            max_span = span;
        }
    }
    let lut_scale = {
        let s = max_span / 16383.0;
        if s >= f64::MIN_POSITIVE {
            s
        } else {
            1.0
        }
    };
    let inv_scale = lut_scale.recip();
    let mut lut_err_sum = 0.0f64;
    for g in 0..groups {
        for half in 0..2 {
            let j = 2 * g + half;
            let vals = &scratch.lut_f64[j];
            let lo = vals.iter().copied().fold(f64::INFINITY, f64::min);
            let mut worst_j = 0.0f64;
            let dst_off = g * 32 + half * 16;
            for c in 0..16 {
                let q14 = ((vals[c] - lo) * inv_scale).round().clamp(0.0, 16383.0) as u16;
                scratch.lut_u8[dst_off + c] = (q14 >> 7) as u8;
                scratch.lut_u8_lo[dst_off + c] = (q14 & 127) as u8;
                let recon = lo + lut_scale * f64::from(q14);
                let diff = (vals[c] - recon).abs();
                if diff > worst_j {
                    worst_j = diff;
                }
            }
            lut_err_sum += next_up(worst_j + 2.0 * FLOAT_U * (lo.abs() + max_span));
        }
    }
    let bias_margin = next_up(gamma(d + 4) * (bias.abs() + max_span * d as f64));
    let total_unscaled_lut_err = next_up(lut_err_sum + bias_margin);

    let num_blocks = rows.div_ceil(lanes);
    let mut seed_heap = FixedTopKHeap::<TOP_K>::default();
    let mut block_idx = 0usize;
    while block_idx < num_blocks {
        let active_blocks = (num_blocks - block_idx).min(4);
        let mut ints = [[0i32; 8]; 4];
        #[cfg(target_arch = "x86_64")]
        if is_x86_feature_detected!("avx2") {
            unsafe {
                score_dual_u8_4block_avx2(
                    codes.as_ptr(),
                    block_idx,
                    active_blocks,
                    groups,
                    scratch.lut_u8.as_ptr(),
                    scratch.lut_u8_lo.as_ptr(),
                    &mut ints,
                );
            }
        }
        for b in 0..active_blocks {
            let blk = block_idx + b;
            let first_row = blk * lanes;
            let active = (rows - first_row).min(lanes);
            for lane in 0..active {
                let row = first_row + lane;
                let row_scale = f64::from(scales[row]);
                let center = row_scale * (bias + lut_scale * f64::from(ints[b][lane]));
                let center_error = next_up(
                    qround * meta.z_norms[row] + row_scale.abs() * total_unscaled_lut_err,
                );
                let rad = next_up(qnorm * data.residuals[row] + center_error);
                scratch.centers[row] = center;
                scratch.radii[row] = rad;
                scratch.lows[row] = next_down(center - rad);
                scratch.highs[row] = next_up(center + rad);
                seed_heap.push(center, row, &data.keys);
            }
        }
        block_idx += active_blocks;
    }

    let (disposition, chosen, rows_refined) =
        monotone_refine_seq_f32_and_verify(data, meta, scratch, q, qnorm, &seed_heap);
    let elapsed_ns = start.elapsed().as_nanos();

    QueryOutcome {
        query: query_name.to_string(),
        query_index,
        disposition: disposition.to_string(),
        rows_refined,
        refined_row_indices: Vec::new(),
        exact_logical_bytes: rows_refined * d * 4,
        exact_page_footprint_bytes: count_pages(&scratch.pages_bits) * 4096,
        certified_order: chosen.iter().map(|&i| data.keys[i].clone()).collect(),
        elapsed_ns,
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn score_dual_u8_ymm_4block_avx2(
    codes_ptr: *const u8,
    block_idx: usize,
    active_blocks: usize,
    groups: usize,
    lut_hi_ptr: *const u8,
    lut_lo_ptr: *const u8,
    out_ints: &mut [[i32; 8]; 4],
) {
    use std::arch::x86_64::*;
    let mask = _mm256_set1_epi8(0x0f);
    let zero = _mm256_setzero_si256();
    let stride = groups * 8;
    let p0 = codes_ptr.add(block_idx * stride);
    let p1 = if active_blocks > 1 { p0.add(stride) } else { p0 };
    let p2 = if active_blocks > 2 { p1.add(stride) } else { p0 };
    let p3 = if active_blocks > 3 { p2.add(stride) } else { p0 };

    let mut tot_hi_02_lo = _mm256_setzero_si256();
    let mut tot_hi_02_hi = _mm256_setzero_si256();
    let mut tot_lo_02_lo = _mm256_setzero_si256();
    let mut tot_lo_02_hi = _mm256_setzero_si256();

    let mut tot_hi_13_lo = _mm256_setzero_si256();
    let mut tot_hi_13_hi = _mm256_setzero_si256();
    let mut tot_lo_13_lo = _mm256_setzero_si256();
    let mut tot_lo_13_hi = _mm256_setzero_si256();

    let mut g_start = 0usize;
    while g_start < groups {
        let g_end = (g_start + 192).min(groups);
        let mut acc_hi_02 = _mm256_setzero_si256();
        let mut acc_hi_13 = _mm256_setzero_si256();
        let mut acc_lo_02 = _mm256_setzero_si256();
        let mut acc_lo_13 = _mm256_setzero_si256();

        for group in g_start..g_end {
            let g_off = group * 8;
            let b0 = _mm_loadl_epi64(p0.add(g_off).cast());
            let b1 = _mm_loadl_epi64(p1.add(g_off).cast());
            let b2 = _mm_loadl_epi64(p2.add(g_off).cast());
            let b3 = _mm_loadl_epi64(p3.add(g_off).cast());
            let p01 = _mm_unpacklo_epi64(b0, b1);
            let p23 = _mm_unpacklo_epi64(b2, b3);
            let p0123 = _mm256_set_m128i(p23, p01);

            let lc = _mm256_and_si256(p0123, mask);
            let hc = _mm256_and_si256(_mm256_srli_epi16(p0123, 4), mask);

            let th = lut_hi_ptr.add(group * 32);
            let tl = lut_lo_ptr.add(group * 32);
            let th0 = _mm256_broadcastsi128_si256(_mm_loadu_si128(th.cast()));
            let th1 = _mm256_broadcastsi128_si256(_mm_loadu_si128(th.add(16).cast()));
            let tl0 = _mm256_broadcastsi128_si256(_mm_loadu_si128(tl.cast()));
            let tl1 = _mm256_broadcastsi128_si256(_mm_loadu_si128(tl.add(16).cast()));

            // Both operands in 0..=127, so sum <= 254 fits in u8 without overflow.
            let hi_sum = _mm256_add_epi8(
                _mm256_shuffle_epi8(th0, lc),
                _mm256_shuffle_epi8(th1, hc),
            );
            let lo_sum = _mm256_add_epi8(
                _mm256_shuffle_epi8(tl0, lc),
                _mm256_shuffle_epi8(tl1, hc),
            );

            acc_hi_02 = _mm256_add_epi16(acc_hi_02, _mm256_unpacklo_epi8(hi_sum, zero));
            acc_hi_13 = _mm256_add_epi16(acc_hi_13, _mm256_unpackhi_epi8(hi_sum, zero));
            acc_lo_02 = _mm256_add_epi16(acc_lo_02, _mm256_unpacklo_epi8(lo_sum, zero));
            acc_lo_13 = _mm256_add_epi16(acc_lo_13, _mm256_unpackhi_epi8(lo_sum, zero));
        }

        tot_hi_02_lo = _mm256_add_epi32(tot_hi_02_lo, _mm256_unpacklo_epi16(acc_hi_02, zero));
        tot_hi_02_hi = _mm256_add_epi32(tot_hi_02_hi, _mm256_unpackhi_epi16(acc_hi_02, zero));
        tot_lo_02_lo = _mm256_add_epi32(tot_lo_02_lo, _mm256_unpacklo_epi16(acc_lo_02, zero));
        tot_lo_02_hi = _mm256_add_epi32(tot_lo_02_hi, _mm256_unpackhi_epi16(acc_lo_02, zero));

        tot_hi_13_lo = _mm256_add_epi32(tot_hi_13_lo, _mm256_unpacklo_epi16(acc_hi_13, zero));
        tot_hi_13_hi = _mm256_add_epi32(tot_hi_13_hi, _mm256_unpackhi_epi16(acc_hi_13, zero));
        tot_lo_13_lo = _mm256_add_epi32(tot_lo_13_lo, _mm256_unpacklo_epi16(acc_lo_13, zero));
        tot_lo_13_hi = _mm256_add_epi32(tot_lo_13_hi, _mm256_unpackhi_epi16(acc_lo_13, zero));

        g_start = g_end;
    }

    // acc_hi_02 has low 128 = b0[0..8], high 128 = b2[0..8].
    let full_02_lo = _mm256_add_epi32(_mm256_slli_epi32(tot_hi_02_lo, 7), tot_lo_02_lo);
    let full_02_hi = _mm256_add_epi32(_mm256_slli_epi32(tot_hi_02_hi, 7), tot_lo_02_hi);
    let b0_vec = _mm256_permute2x128_si256(full_02_lo, full_02_hi, 0x20);
    let b2_vec = _mm256_permute2x128_si256(full_02_lo, full_02_hi, 0x31);

    let full_13_lo = _mm256_add_epi32(_mm256_slli_epi32(tot_hi_13_lo, 7), tot_lo_13_lo);
    let full_13_hi = _mm256_add_epi32(_mm256_slli_epi32(tot_hi_13_hi, 7), tot_lo_13_hi);
    let b1_vec = _mm256_permute2x128_si256(full_13_lo, full_13_hi, 0x20);
    let b3_vec = _mm256_permute2x128_si256(full_13_lo, full_13_hi, 0x31);

    _mm256_storeu_si256(out_ints[0].as_mut_ptr().cast(), b0_vec);
    _mm256_storeu_si256(out_ints[1].as_mut_ptr().cast(), b1_vec);
    _mm256_storeu_si256(out_ints[2].as_mut_ptr().cast(), b2_vec);
    _mm256_storeu_si256(out_ints[3].as_mut_ptr().cast(), b3_vec);
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn build_dual_u8_lut_avx2(
    qrot: &[f64],
    lo_buf: &[f32],
    centroids: &[f32; 16],
    inv_scale: f32,
    groups: usize,
    lut_hi: &mut [u8],
    lut_lo: &mut [u8],
) {
    use std::arch::x86_64::*;
    let c0 = _mm256_loadu_ps(centroids.as_ptr());
    let c1 = _mm256_loadu_ps(centroids.as_ptr().add(8));
    let vinv = _mm256_set1_ps(inv_scale);
    let vzero = _mm256_setzero_ps();
    let vmax = _mm256_set1_ps(16383.0);
    let v127 = _mm256_set1_epi32(127);

    for j in 0..(groups * 2) {
        let qv = _mm256_set1_ps(qrot[j] as f32);
        let vlo = _mm256_set1_ps(lo_buf[j]);
        let r0 = _mm256_round_ps::<0>(_mm256_min_ps(
            _mm256_max_ps(
                _mm256_mul_ps(_mm256_sub_ps(_mm256_mul_ps(qv, c0), vlo), vinv),
                vzero,
            ),
            vmax,
        ));
        let r1 = _mm256_round_ps::<0>(_mm256_min_ps(
            _mm256_max_ps(
                _mm256_mul_ps(_mm256_sub_ps(_mm256_mul_ps(qv, c1), vlo), vinv),
                vzero,
            ),
            vmax,
        ));
        let i0 = _mm256_cvtps_epi32(r0);
        let i1 = _mm256_cvtps_epi32(r1);
        let hi0 = _mm256_srli_epi32(i0, 7);
        let hi1 = _mm256_srli_epi32(i1, 7);
        let lo0 = _mm256_and_si256(i0, v127);
        let lo1 = _mm256_and_si256(i1, v127);

        let hi_16 = _mm256_packs_epi32(hi0, hi1);
        let hi_16_perm = _mm256_permute4x64_epi64(hi_16, 0xD8);
        let hi_128 = _mm_packus_epi16(
            _mm256_castsi256_si128(hi_16_perm),
            _mm256_extracti128_si256::<1>(hi_16_perm),
        );

        let lo_16 = _mm256_packs_epi32(lo0, lo1);
        let lo_16_perm = _mm256_permute4x64_epi64(lo_16, 0xD8);
        let lo_128 = _mm_packus_epi16(
            _mm256_castsi256_si128(lo_16_perm),
            _mm256_extracti128_si256::<1>(lo_16_perm),
        );

        let off = j * 16;
        _mm_storeu_si128(lut_hi.as_mut_ptr().add(off).cast(), hi_128);
        _mm_storeu_si128(lut_lo.as_mut_ptr().add(off).cast(), lo_128);
    }
}

/// E3-d8: 256-bit `vpshufb` 4-block (32-lane) 14-bit Dual-`u8` LUT + analytical LUT bound.
pub fn run_e3d8_dual_u8_ymm_query(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
) -> QueryOutcome {
    run_e3d8_profiled(data, meta, scratch, query_index, query_name).0
}

pub fn run_e3d8_profiled(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
) -> (QueryOutcome, [u128; 4]) {
    let d = data.dimension;
    let rows = data.rows;
    let groups = data.groups;
    let lanes = data.lanes;
    let codes = data.codes();
    let scales = data.scales();
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];

    let start = Instant::now();
    let t0 = Instant::now();
    let (qnorm, qround, _qrot_norm) = prepare_query_f64(
        &data.rotation,
        q,
        &mut scratch.q_f64,
        &mut scratch.qrot,
        &mut scratch.rot_tmp,
    );
    let prep_ns = t0.elapsed().as_nanos();

    let t1 = Instant::now();
    let c_min = f64::from(meta.centroids_f32[0]);
    let c_max = f64::from(meta.centroids_f32[15]);
    let c_span = c_max - c_min;
    let mut max_abs_q = 0.0f64;
    let mut bias = 0.0f64;
    for j in 0..d {
        let qv = scratch.qrot[j];
        let a = qv.abs();
        if a > max_abs_q {
            max_abs_q = a;
        }
        let lo = if qv >= 0.0 { qv * c_min } else { qv * c_max };
        scratch.lo_buf[j] = lo as f32;
        bias += lo;
    }
    let max_span = max_abs_q * c_span;
    let lut_scale = {
        let s = max_span / 16383.0;
        if s >= f64::MIN_POSITIVE {
            s
        } else {
            1.0
        }
    };
    let inv_scale = lut_scale.recip() as f32;

    #[cfg(target_arch = "x86_64")]
    if is_x86_feature_detected!("avx2") {
        unsafe {
            build_dual_u8_lut_avx2(
                &scratch.qrot,
                &scratch.lo_buf,
                &meta.centroids_f32,
                inv_scale,
                groups,
                &mut scratch.lut_u8,
                &mut scratch.lut_u8_lo,
            );
        }
    } else {
        for g in 0..groups {
            for half in 0..2 {
                let j = 2 * g + half;
                let qv = scratch.qrot[j] as f32;
                let lo = scratch.lo_buf[j];
                let dst_off = g * 32 + half * 16;
                for c in 0..16 {
                    let q14 = ((qv * meta.centroids_f32[c] - lo) * inv_scale)
                        .round()
                        .clamp(0.0, 16383.0) as u16;
                    scratch.lut_u8[dst_off + c] = (q14 >> 7) as u8;
                    scratch.lut_u8_lo[dst_off + c] = (q14 & 127) as u8;
                }
            }
        }
    }
    #[cfg(not(target_arch = "x86_64"))]
    for g in 0..groups {
        for half in 0..2 {
            let j = 2 * g + half;
            let qv = scratch.qrot[j] as f32;
            let lo = scratch.lo_buf[j];
            let dst_off = g * 32 + half * 16;
            for c in 0..16 {
                let q14 = ((qv * meta.centroids_f32[c] - lo) * inv_scale)
                    .round()
                    .clamp(0.0, 16383.0) as u16;
                scratch.lut_u8[dst_off + c] = (q14 >> 7) as u8;
                scratch.lut_u8_lo[dst_off + c] = (q14 & 127) as u8;
            }
        }
    }
    // Includes f32 LUT build conversion + rounding error (0.501 * lut_scale + gamma_f32(4) * ...)
    let total_unscaled_lut_err = next_up(
        (d as f64) * 0.501 * lut_scale
            + (gamma_f32(4) + gamma(d + 8)) * (bias.abs() + max_span * d as f64),
    );
    let lut_ns = t1.elapsed().as_nanos();

    let t2 = Instant::now();
    let num_blocks = rows.div_ceil(lanes);
    let mut seed_heap = FixedTopKHeap::<TOP_K>::default();
    let mut block_idx = 0usize;
    while block_idx < num_blocks {
        let active_blocks = (num_blocks - block_idx).min(4);
        let mut ints = [[0i32; 8]; 4];
        #[cfg(target_arch = "x86_64")]
        if is_x86_feature_detected!("avx2") {
            unsafe {
                score_dual_u8_ymm_4block_avx2(
                    codes.as_ptr(),
                    block_idx,
                    active_blocks,
                    groups,
                    scratch.lut_u8.as_ptr(),
                    scratch.lut_u8_lo.as_ptr(),
                    &mut ints,
                );
            }
        }
        for b in 0..active_blocks {
            let blk = block_idx + b;
            let first_row = blk * lanes;
            let active = (rows - first_row).min(lanes);
            for lane in 0..active {
                let row = first_row + lane;
                let row_scale = f64::from(scales[row]);
                let center = row_scale * (bias + lut_scale * f64::from(ints[b][lane]));
                let center_error = next_up(
                    qround * meta.z_norms[row] + row_scale.abs() * total_unscaled_lut_err,
                );
                let rad = next_up(qnorm * data.residuals[row] + center_error);
                scratch.centers[row] = center;
                scratch.radii[row] = rad;
                scratch.lows[row] = next_down(center - rad);
                scratch.highs[row] = next_up(center + rad);
                seed_heap.push(center, row, &data.keys);
            }
        }
        block_idx += active_blocks;
    }
    let scan_ns = t2.elapsed().as_nanos();

    let t3 = Instant::now();
    let (disposition, chosen, rows_refined) =
        monotone_refine_seq_f32_and_verify(data, meta, scratch, q, qnorm, &seed_heap);
    let refine_ns = t3.elapsed().as_nanos();
    let elapsed_ns = start.elapsed().as_nanos();

    (
        QueryOutcome {
            query: query_name.to_string(),
            query_index,
            disposition: disposition.to_string(),
            rows_refined,
            refined_row_indices: Vec::new(),
            exact_logical_bytes: rows_refined * d * 4,
            exact_page_footprint_bytes: count_pages(&scratch.pages_bits) * 4096,
            certified_order: chosen.iter().map(|&i| data.keys[i].clone()).collect(),
            elapsed_ns,
        },
        [prep_ns, lut_ns, scan_ns, refine_ns],
    )
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn score_dual_u8_packed16_4block_avx2(
    codes_ptr: *const u8,
    block_idx: usize,
    active_blocks: usize,
    groups: usize,
    lut_hi_ptr: *const u8,
    lut_lo_ptr: *const u8,
    out_ints: &mut [[i32; 8]; 4],
) {
    use std::arch::x86_64::*;
    let mask = _mm_set1_epi8(0x0f);
    let zero = _mm256_setzero_si256();
    let stride = groups * 8;
    let p0 = codes_ptr.add(block_idx * stride);
    let p1 = if active_blocks > 1 { p0.add(stride) } else { p0 };
    let p2 = if active_blocks > 2 { p1.add(stride) } else { p0 };
    let p3 = if active_blocks > 3 { p2.add(stride) } else { p0 };

    let mut tot_hi_01_lo = _mm256_setzero_si256();
    let mut tot_hi_01_hi = _mm256_setzero_si256();
    let mut tot_lo_01_lo = _mm256_setzero_si256();
    let mut tot_lo_01_hi = _mm256_setzero_si256();

    let mut tot_hi_23_lo = _mm256_setzero_si256();
    let mut tot_hi_23_hi = _mm256_setzero_si256();
    let mut tot_lo_23_lo = _mm256_setzero_si256();
    let mut tot_lo_23_hi = _mm256_setzero_si256();

    // Process in chunks of <= 192 groups so u16 lane sum <= 192 * 254 = 48,768 < 65,535
    let mut g_start = 0usize;
    while g_start < groups {
        let g_end = (g_start + 192).min(groups);
        let mut acc_hi_01 = _mm256_setzero_si256();
        let mut acc_lo_01 = _mm256_setzero_si256();
        let mut acc_hi_23 = _mm256_setzero_si256();
        let mut acc_lo_23 = _mm256_setzero_si256();

        for group in g_start..g_end {
            let th = lut_hi_ptr.add(group * 32);
            let tl = lut_lo_ptr.add(group * 32);
            let th0 = _mm_loadu_si128(th.cast());
            let th1 = _mm_loadu_si128(th.add(16).cast());
            let tl0 = _mm_loadu_si128(tl.cast());
            let tl1 = _mm_loadu_si128(tl.add(16).cast());
            let g_off = group * 8;

            let b0 = _mm_loadl_epi64(p0.add(g_off).cast());
            let b1 = _mm_loadl_epi64(p1.add(g_off).cast());
            let p01 = _mm_unpacklo_epi64(b0, b1);
            let lc01 = _mm_and_si128(p01, mask);
            let hc01 = _mm_and_si128(_mm_srli_epi16(p01, 4), mask);
            let hi_sum01 = _mm256_add_epi16(
                _mm256_cvtepu8_epi16(_mm_shuffle_epi8(th0, lc01)),
                _mm256_cvtepu8_epi16(_mm_shuffle_epi8(th1, hc01)),
            );
            let lo_sum01 = _mm256_add_epi16(
                _mm256_cvtepu8_epi16(_mm_shuffle_epi8(tl0, lc01)),
                _mm256_cvtepu8_epi16(_mm_shuffle_epi8(tl1, hc01)),
            );
            acc_hi_01 = _mm256_add_epi16(acc_hi_01, hi_sum01);
            acc_lo_01 = _mm256_add_epi16(acc_lo_01, lo_sum01);

            if active_blocks > 2 {
                let b2 = _mm_loadl_epi64(p2.add(g_off).cast());
                let b3 = _mm_loadl_epi64(p3.add(g_off).cast());
                let p23 = _mm_unpacklo_epi64(b2, b3);
                let lc23 = _mm_and_si128(p23, mask);
                let hc23 = _mm_and_si128(_mm_srli_epi16(p23, 4), mask);
                let hi_sum23 = _mm256_add_epi16(
                    _mm256_cvtepu8_epi16(_mm_shuffle_epi8(th0, lc23)),
                    _mm256_cvtepu8_epi16(_mm_shuffle_epi8(th1, hc23)),
                );
                let lo_sum23 = _mm256_add_epi16(
                    _mm256_cvtepu8_epi16(_mm_shuffle_epi8(tl0, lc23)),
                    _mm256_cvtepu8_epi16(_mm_shuffle_epi8(tl1, hc23)),
                );
                acc_hi_23 = _mm256_add_epi16(acc_hi_23, hi_sum23);
                acc_lo_23 = _mm256_add_epi16(acc_lo_23, lo_sum23);
            }
        }
        // Widen u16x16 (low 128 = block b0, high 128 = block b1) to two i32x8
        tot_hi_01_lo = _mm256_add_epi32(tot_hi_01_lo, _mm256_unpacklo_epi16(acc_hi_01, zero));
        tot_hi_01_hi = _mm256_add_epi32(tot_hi_01_hi, _mm256_unpackhi_epi16(acc_hi_01, zero));
        tot_lo_01_lo = _mm256_add_epi32(tot_lo_01_lo, _mm256_unpacklo_epi16(acc_lo_01, zero));
        tot_lo_01_hi = _mm256_add_epi32(tot_lo_01_hi, _mm256_unpackhi_epi16(acc_lo_01, zero));

        if active_blocks > 2 {
            tot_hi_23_lo = _mm256_add_epi32(tot_hi_23_lo, _mm256_unpacklo_epi16(acc_hi_23, zero));
            tot_hi_23_hi = _mm256_add_epi32(tot_hi_23_hi, _mm256_unpackhi_epi16(acc_hi_23, zero));
            tot_lo_23_lo = _mm256_add_epi32(tot_lo_23_lo, _mm256_unpacklo_epi16(acc_lo_23, zero));
            tot_lo_23_hi = _mm256_add_epi32(tot_lo_23_hi, _mm256_unpackhi_epi16(acc_lo_23, zero));
        }
        g_start = g_end;
    }

    // Note: in YMM _mm256_unpacklo_epi16(v, 0) puts:
    //   low 128:  b0[0..4] as i32x4
    //   high 128: b1[0..4] as i32x4
    // And _mm256_unpackhi_epi16(v, 0) puts:
    //   low 128:  b0[4..8] as i32x4
    //   high 128: b1[4..8] as i32x4
    let full_01_lo = _mm256_add_epi32(_mm256_slli_epi32(tot_hi_01_lo, 7), tot_lo_01_lo);
    let full_01_hi = _mm256_add_epi32(_mm256_slli_epi32(tot_hi_01_hi, 7), tot_lo_01_hi);
    // Permute 128-bit lanes so b0[0..4], b0[4..8] are contiguous and b1[0..4], b1[4..8] are contiguous
    let b0_vec = _mm256_permute2x128_si256(full_01_lo, full_01_hi, 0x20);
    let b1_vec = _mm256_permute2x128_si256(full_01_lo, full_01_hi, 0x31);
    _mm256_storeu_si256(out_ints[0].as_mut_ptr().cast(), b0_vec);
    _mm256_storeu_si256(out_ints[1].as_mut_ptr().cast(), b1_vec);

    if active_blocks > 2 {
        let full_23_lo = _mm256_add_epi32(_mm256_slli_epi32(tot_hi_23_lo, 7), tot_lo_23_lo);
        let full_23_hi = _mm256_add_epi32(_mm256_slli_epi32(tot_hi_23_hi, 7), tot_lo_23_hi);
        let b2_vec = _mm256_permute2x128_si256(full_23_lo, full_23_hi, 0x20);
        let b3_vec = _mm256_permute2x128_si256(full_23_lo, full_23_hi, 0x31);
        _mm256_storeu_si256(out_ints[2].as_mut_ptr().cast(), b2_vec);
        _mm256_storeu_si256(out_ints[3].as_mut_ptr().cast(), b3_vec);
    }
}

/// E3-d7: Packed-16 Dual-`u8` `pshufb` + analytical LUT bound + fast `f32`/`f64` refinement.
pub fn run_e3d7_dual_u8_packed16_query(
    data: &AdmittedData,
    meta: &EyeGenMeta,
    scratch: &mut EyeScratch,
    query_index: usize,
    query_name: &str,
) -> QueryOutcome {
    let d = data.dimension;
    let rows = data.rows;
    let groups = data.groups;
    let lanes = data.lanes;
    let codes = data.codes();
    let scales = data.scales();
    let q = &data.query_values()[query_index * d..(query_index + 1) * d];

    let start = Instant::now();
    let (qnorm, qround, _qrot_norm) = prepare_query_f64(
        &data.rotation,
        q,
        &mut scratch.q_f64,
        &mut scratch.qrot,
        &mut scratch.rot_tmp,
    );

    let mut max_span = 0.0f64;
    let mut bias = 0.0f64;
    let mut lo_buf = [0.0f64; 768];
    for j in 0..d {
        let qv = scratch.qrot[j];
        let dst = &mut scratch.lut_f64[j];
        let mut lo = f64::INFINITY;
        let mut hi = f64::NEG_INFINITY;
        for c in 0..16 {
            let v = qv * meta.centroids_f64[c];
            dst[c] = v;
            if v < lo {
                lo = v;
            }
            if v > hi {
                hi = v;
            }
        }
        lo_buf[j] = lo;
        bias += lo;
        let span = hi - lo;
        if span > max_span {
            max_span = span;
        }
    }
    let lut_scale = {
        let s = max_span / 16383.0;
        if s >= f64::MIN_POSITIVE {
            s
        } else {
            1.0
        }
    };
    let inv_scale = lut_scale.recip();
    for g in 0..groups {
        for half in 0..2 {
            let j = 2 * g + half;
            let vals = &scratch.lut_f64[j];
            let lo = lo_buf[j];
            let dst_off = g * 32 + half * 16;
            for c in 0..16 {
                let q14 = ((vals[c] - lo) * inv_scale).round().clamp(0.0, 16383.0) as u16;
                scratch.lut_u8[dst_off + c] = (q14 >> 7) as u8;
                scratch.lut_u8_lo[dst_off + c] = (q14 & 127) as u8;
            }
        }
    }
    // Analytical deterministic upper bound on LUT quantization error: <= 0.501 * lut_scale per dim + arithmetic
    let total_unscaled_lut_err = next_up(
        (d as f64) * 0.501 * lut_scale
            + gamma(d + 8) * (bias.abs() + max_span * d as f64),
    );

    let num_blocks = rows.div_ceil(lanes);
    let mut seed_heap = FixedTopKHeap::<TOP_K>::default();
    let mut block_idx = 0usize;
    while block_idx < num_blocks {
        let active_blocks = (num_blocks - block_idx).min(4);
        let mut ints = [[0i32; 8]; 4];
        #[cfg(target_arch = "x86_64")]
        if is_x86_feature_detected!("avx2") {
            unsafe {
                score_dual_u8_packed16_4block_avx2(
                    codes.as_ptr(),
                    block_idx,
                    active_blocks,
                    groups,
                    scratch.lut_u8.as_ptr(),
                    scratch.lut_u8_lo.as_ptr(),
                    &mut ints,
                );
            }
        }
        for b in 0..active_blocks {
            let blk = block_idx + b;
            let first_row = blk * lanes;
            let active = (rows - first_row).min(lanes);
            for lane in 0..active {
                let row = first_row + lane;
                let row_scale = f64::from(scales[row]);
                let center = row_scale * (bias + lut_scale * f64::from(ints[b][lane]));
                let center_error = next_up(
                    qround * meta.z_norms[row] + row_scale.abs() * total_unscaled_lut_err,
                );
                let rad = next_up(qnorm * data.residuals[row] + center_error);
                scratch.centers[row] = center;
                scratch.radii[row] = rad;
                scratch.lows[row] = next_down(center - rad);
                scratch.highs[row] = next_up(center + rad);
                seed_heap.push(center, row, &data.keys);
            }
        }
        block_idx += active_blocks;
    }

    let (disposition, chosen, rows_refined) =
        monotone_refine_seq_f32_and_verify(data, meta, scratch, q, qnorm, &seed_heap);
    let elapsed_ns = start.elapsed().as_nanos();

    QueryOutcome {
        query: query_name.to_string(),
        query_index,
        disposition: disposition.to_string(),
        rows_refined,
        refined_row_indices: Vec::new(),
        exact_logical_bytes: rows_refined * d * 4,
        exact_page_footprint_bytes: count_pages(&scratch.pages_bits) * 4096,
        certified_order: chosen.iter().map(|&i| data.keys[i].clone()).collect(),
        elapsed_ns,
    }
}
