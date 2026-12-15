//! GEN-V4-SCALE-O-DFG-1: exact existential rarity gate (pure decision logic).
//!
//! The historical below-floor test is `min_df_ratio(d) <= theta_df`, where
//! `min_df_ratio(d) = min_df as f32 / n` over the non-None final winners of `d`, and
//! `f32::INFINITY` when there is no such winner. `n = external_ids.len().max(1) as f32`.
//!
//! Claim E (existential equivalence). `usize -> f32` rounding and float32 division by a
//! positive `n` are monotone non-decreasing, so `fl(fl(min_g df_g) / n) = min_g fl(fl(df_g) / n)`.
//! Hence `min_g a_g <= theta` iff `exists g: a_g <= theta`, for every finite `theta`.
//! For no winner, the historical value is `INF`, and `INF <= theta` is false for finite
//! `theta`, matching the empty existential. The two differ only when `theta == INF`, which is
//! why non-finite thresholds fall back to the historical expression.
//!
//! The expression `df as f32 / n` below is byte-for-byte the historical one.

/// Query-classification of a group: no expansion passes the frequency predicate.
pub const CLASS_NONE_RARE: u8 = 0;
/// Query-classification of a group: every expansion passes.
pub const CLASS_ALL_RARE: u8 = 1;
/// Query-classification of a group: some expansions pass and some do not.
pub const CLASS_MIXED: u8 = 2;

/// Historical per-expansion predicate: `df as f32 / n <= theta` (strict `<` only as a control).
#[inline]
pub fn passes(df: usize, n: f32, theta: f32, strict: bool) -> bool {
    let r = df as f32 / n;
    if strict {
        r < theta
    } else {
        r <= theta
    }
}

/// Historical reference decision: `min_df_ratio <= theta`, where `None` is the no-winner case.
#[inline]
pub fn historical_passes(min_df: Option<usize>, n: f32, theta: f32) -> bool {
    let r = match min_df {
        Some(m) => m as f32 / n,
        None => f32::INFINITY,
    };
    r <= theta
}

/// Query-level class of one group from its expansion frequencies. An empty expansion set is
/// `NoneRare`. `defect_mixed` is a control that classifies any passing expansion as `AllRare`.
#[inline]
pub fn classify<I: IntoIterator<Item = usize>>(dfs: I, n: f32, theta: f32, strict: bool, defect_mixed: bool) -> u8 {
    let mut total = 0usize;
    let mut pass = 0usize;
    for df in dfs {
        total += 1;
        if passes(df, n, theta, strict) {
            pass += 1;
        }
    }
    if total == 0 || pass == 0 {
        CLASS_NONE_RARE
    } else if pass == total || defect_mixed {
        CLASS_ALL_RARE
    } else {
        CLASS_MIXED
    }
}

/// Bare existential gate (DFG-1A). `slots` yields the non-None final winner frequency of each
/// active group in historical group order, or `None` for an empty slot.
#[inline]
pub fn gate_1a<I: IntoIterator<Item = Option<usize>>>(slots: I, n: f32, theta: f32, strict: bool) -> bool {
    for s in slots {
        if let Some(df) = s {
            if passes(df, n, theta, strict) {
                return true;
            }
        }
    }
    false
}

/// Query-classified existential gate (DFG-1B). `classes[g]` is the class of group `g`; `slots[g]`
/// is the non-None retained winner frequency (`Some(df)`) or `None`. `AllRare` groups answer from
/// occupancy alone; `Mixed` groups evaluate the retained winner; `NoneRare` groups are skipped.
#[inline]
pub fn gate_1b(classes: &[u8], slots: &[Option<usize>], n: f32, theta: f32, strict: bool) -> bool {
    debug_assert_eq!(classes.len(), slots.len());
    for g in 0..classes.len() {
        if classes[g] == CLASS_ALL_RARE && slots[g].is_some() {
            return true;
        }
    }
    for g in 0..classes.len() {
        if classes[g] == CLASS_MIXED {
            if let Some(df) = slots[g] {
                if passes(df, n, theta, strict) {
                    return true;
                }
            }
        }
    }
    false
}

/// Finite-threshold guard. Non-finite thresholds must use the historical expression.
#[inline]
pub fn threshold_is_fast_path(theta: f32) -> bool {
    theta.is_finite()
}
