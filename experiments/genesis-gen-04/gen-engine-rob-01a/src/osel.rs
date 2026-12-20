//! GEN-V4-SCALE-O-SEL-1: exact bounded acquisition selection.
//!
//! The acquisition order of V3 admission is a strict total order on eligible candidate tuples
//! `(score, document, coverage)`:
//!
//! * `Continuous`: score descending by `f32::total_cmp`, then internal document index ascending.
//! * `Tiered`: tier ascending, then score descending by `total_cmp`, then internal document index
//!   ascending. The tier is the per-document tier recorded for the current query.
//!
//! Document indices are unique within an eligible inventory, so no two distinct tuples compare
//! equal. Under a strict total order, the first `P` elements of the sorted sequence are the unique
//! set of `P` smallest elements, and their sorted order is unique. Selecting that set with
//! `select_nth_unstable_by` and sorting only the selected prefix therefore yields exactly the
//! prefix of the full sort. See `V4_SCALE_O_SEL_1_SELECTION_PROOF_V01.md`.
//!
//! The comparators below are byte-for-byte the historical comparators of `v3_build_pool`
//! (direct_runtime.rs); they are not re-expressed.

use std::cmp::Ordering;

/// Eligible candidate tuple `(acquisition score, internal document index, coverage)`.
pub type Cand = (f32, u32, f32);

/// Historical Continuous admission order.
#[inline]
pub fn continuous_cmp(a: &Cand, b: &Cand) -> Ordering {
    b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1))
}

/// Historical Tiered admission order. `tiers` is indexed by internal document index.
#[inline]
pub fn tiered_cmp(tiers: &[u8], a: &Cand, b: &Cand) -> Ordering {
    tiers[a.1 as usize]
        .cmp(&tiers[b.1 as usize])
        .then_with(|| b.0.total_cmp(&a.0))
        .then_with(|| a.1.cmp(&b.1))
}

/// Exact bounded selection under a strict total order.
///
/// Let `p = min(len, cap)`. Afterwards `cands[..p]` holds the first `p` elements of the full sort of
/// `cands` under `cmp`, in sorted order. Elements at `p..` are the remaining elements in an
/// unspecified order. Returns `p`. For `p == 0` the slice is untouched. For `p == len` the whole
/// slice is sorted, which is the historical full order.
///
/// Callers must pass a comparator that is a strict total order on the slice contents; otherwise the
/// selected prefix is not unique.
pub fn select_exact_prefix<T, F>(cands: &mut [T], cap: usize, mut cmp: F) -> usize
where
    F: FnMut(&T, &T) -> Ordering,
{
    let p = cands.len().min(cap);
    if p == 0 {
        return 0;
    }
    if p < cands.len() {
        cands.select_nth_unstable_by(p - 1, &mut cmp);
    }
    cands[..p].sort_unstable_by(&mut cmp);
    p
}

#[cfg(test)]
mod tests {
    use super::*;

    fn full_sort_prefix(v: &[Cand], cap: usize, tiers: Option<&[u8]>) -> Vec<Cand> {
        let mut all = v.to_vec();
        match tiers {
            Some(t) => all.sort_unstable_by(|a, b| tiered_cmp(t, a, b)),
            None => all.sort_unstable_by(continuous_cmp),
        }
        all.truncate(cap);
        all
    }

    fn bits(v: &[Cand]) -> Vec<(u32, u32, u32)> {
        v.iter().map(|c| (c.0.to_bits(), c.1, c.2.to_bits())).collect()
    }

    fn check(v: &[Cand], cap: usize, tiers: Option<&[u8]>) {
        let want = full_sort_prefix(v, cap, tiers);
        let mut got = v.to_vec();
        let p = match tiers {
            Some(t) => select_exact_prefix(&mut got, cap, |a, b| tiered_cmp(t, a, b)),
            None => select_exact_prefix(&mut got, cap, continuous_cmp),
        };
        assert_eq!(p, want.len(), "prefix length");
        assert_eq!(bits(&got[..p]), bits(&want), "prefix identity and order");
        // The multiset of the whole slice is preserved.
        let mut a = bits(v);
        let mut b = bits(&got);
        a.sort_unstable();
        b.sort_unstable();
        assert_eq!(a, b, "selection must permute, not replace");
    }

    /// Deterministic generator (xorshift) for controls without external crates.
    fn lcg(seed: &mut u64) -> u64 {
        *seed ^= *seed << 13;
        *seed ^= *seed >> 7;
        *seed ^= *seed << 17;
        *seed
    }

    #[test]
    fn empty_and_zero_cap() {
        check(&[], 0, None);
        check(&[], 5, None);
        check(&[(1.0, 0, 1.0)], 0, None);
        let tiers = [0u8, 1, 0];
        check(&[(1.0, 0, 1.0), (2.0, 2, 1.0)], 0, Some(&tiers));
    }

    #[test]
    fn single_and_boundary_sizes() {
        let v = [(0.5_f32, 3, 1.0), (0.9, 1, 1.0), (0.1, 2, 0.5), (0.9, 0, 0.5)];
        for cap in 0..=6 {
            check(&v, cap, None);
        }
        check(&v[..1], 1, None);
        check(&v[..1], 2, None);
    }

    #[test]
    fn equal_scores_and_ties_across_boundary() {
        // Equal scores everywhere: document ascending decides, so the boundary tie is resolved.
        let v: Vec<Cand> = (0..40u32).map(|d| (0.25, 39 - d, 1.0)).collect();
        for cap in [1, 7, 20, 39, 40, 41] {
            check(&v, cap, None);
        }
        let tiers: Vec<u8> = (0..40).map(|d| (d % 3) as u8).collect();
        let vt: Vec<Cand> = (0..40u32).map(|d| (0.25, d, 1.0)).collect();
        for cap in [1, 7, 20, 39, 40] {
            check(&vt, cap, Some(&tiers));
        }
    }

    #[test]
    fn signed_zero_and_nan_are_total() {
        let v = [
            (0.0_f32, 0, 1.0),
            (-0.0, 1, 1.0),
            (f32::NAN, 2, 1.0),
            (-f32::NAN, 3, 1.0),
            (f32::INFINITY, 4, 1.0),
            (f32::NEG_INFINITY, 5, 1.0),
            (1.0, 6, 1.0),
        ];
        for cap in 0..=7 {
            check(&v, cap, None);
        }
    }

    #[test]
    fn tier_boundaries_dominate_score() {
        // Tier 1 documents have far higher scores but must follow every tier 0 document.
        let tiers = [0u8, 1, 0, 1, 0, 1];
        let v: Vec<Cand> = vec![
            (0.1, 0, 1.0),
            (9.0, 1, 1.0),
            (0.2, 2, 1.0),
            (8.0, 3, 1.0),
            (0.3, 4, 1.0),
            (7.0, 5, 1.0),
        ];
        for cap in 0..=6 {
            check(&v, cap, Some(&tiers));
        }
    }

    #[test]
    fn randomized_oracle_both_branches() {
        let mut seed = 0x9E37_79B9_7F4A_7C15_u64;
        for trial in 0..400 {
            let n = (lcg(&mut seed) % 300) as usize;
            let docs = n as u32 + 5;
            let tiers: Vec<u8> = (0..docs).map(|_| (lcg(&mut seed) % 2) as u8).collect();
            let mut used = vec![false; docs as usize];
            let mut v: Vec<Cand> = Vec::with_capacity(n);
            while v.len() < n {
                let d = (lcg(&mut seed) % u64::from(docs)) as usize;
                if used[d] {
                    continue;
                }
                used[d] = true;
                // Few distinct score values to force many exact ties.
                let s = (lcg(&mut seed) % 5) as f32 * 0.5 - 1.0;
                v.push((s, d as u32, 1.0));
            }
            let cap = (lcg(&mut seed) % (n as u64 + 3)) as usize;
            check(&v, cap, None);
            check(&v, cap, Some(&tiers));
            if trial % 50 == 0 {
                check(&v, n, Some(&tiers));
            }
        }
    }
}
