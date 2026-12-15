//! O-DFG-1 synthetic fixture controls (pure decision logic, exact float32 semantics).
//!
//! These fixtures exercise `gen_engine::dfg_gate` directly with constructed slot states, class
//! assignments, frequencies, thresholds and corpus sizes. Engine-level behaviour is verified by the
//! shadow gate on populations (see O_DFG_1_SHADOW_PARITY_V01.json).

use gen_engine::dfg_gate::{
    classify, gate_1a, gate_1b, historical_passes, passes, threshold_is_fast_path, CLASS_ALL_RARE,
    CLASS_MIXED, CLASS_NONE_RARE,
};

/// Historical expression, written out exactly as in `min_df_ratio`.
fn historical_ratio(min_df: usize, n_docs: usize) -> f32 {
    let n = n_docs.max(1) as f32;
    min_df as f32 / n
}

fn lcg(seed: &mut u64) -> u64 {
    *seed ^= *seed << 13;
    *seed ^= *seed >> 7;
    *seed ^= *seed << 17;
    *seed
}

fn ulp_up(x: f32) -> f32 {
    f32::from_bits(x.to_bits() + 1)
}

fn ulp_down(x: f32) -> f32 {
    f32::from_bits(x.to_bits() - 1)
}

// ---------- Numerical boundaries ----------

#[test]
fn exact_threshold_equality_is_inclusive() {
    for &(df, n_docs) in &[(1usize, 3usize), (2, 3), (7, 10), (1, 1), (100, 1000), (12345, 987654)] {
        let theta = historical_ratio(df, n_docs);
        assert!(passes(df, n_docs as f32, theta, false), "df {df} n {n_docs} equality must pass");
        assert!(!passes(df, n_docs as f32, theta, true), "strict control must fail at equality");
    }
}

#[test]
fn neighbours_of_the_computed_ratio() {
    let (df, n_docs) = (7usize, 10usize);
    let r = historical_ratio(df, n_docs);
    assert!(passes(df, n_docs as f32, ulp_up(r), false));
    assert!(!passes(df, n_docs as f32, ulp_down(r), false));
}

#[test]
fn zero_and_one_thresholds() {
    assert!(passes(0, 5.0, 0.0, false), "zero frequency passes threshold zero");
    assert!(!passes(1, 5.0, 0.0, false), "positive frequency fails threshold zero");
    assert!(passes(5, 5.0, 1.0, false), "df equal to n passes threshold one");
    assert!(!passes(6, 5.0, 1.0, false), "df above n fails threshold one");
}

#[test]
fn float32_rounding_boundary_near_two_pow_24() {
    let n_docs = 16_777_216usize + 3; // corpus size near 2^24
    let n = n_docs as f32;
    // Frequencies 2^24 and 2^24+1 round to the same float32; the historical expression is shared.
    let a = 16_777_216usize;
    let b = 16_777_217usize;
    assert_eq!((a as f32).to_bits(), (b as f32).to_bits(), "2^24 and 2^24+1 share a float32");
    for theta in [historical_ratio(a, n_docs), ulp_up(historical_ratio(a, n_docs)), ulp_down(historical_ratio(a, n_docs))] {
        assert_eq!(passes(a, n, theta, false), historical_passes(Some(a), n, theta));
        assert_eq!(passes(b, n, theta, false), historical_passes(Some(b), n, theta));
    }
}

#[test]
fn nonfinite_thresholds_take_the_historical_fallback() {
    assert!(!threshold_is_fast_path(f32::INFINITY));
    assert!(!threshold_is_fast_path(f32::NEG_INFINITY));
    assert!(!threshold_is_fast_path(f32::NAN));
    assert!(threshold_is_fast_path(0.25));
    // Why the fallback exists: with no winner, historical INF <= INF is true.
    assert!(historical_passes(None, 10.0, f32::INFINITY));
    assert!(!historical_passes(None, 10.0, 0.25));
    // NaN never passes the historical inclusive comparison.
    assert!(!historical_passes(Some(3), 10.0, f32::NAN));
    assert!(!passes(3, 10.0, f32::NAN, false));
}

// ---------- Classification ----------

#[test]
fn classification_classes() {
    let n = 100.0f32;
    let theta = 0.25f32; // passes for df <= 25
    assert_eq!(classify(std::iter::empty::<usize>(), n, theta, false, false), CLASS_NONE_RARE, "empty expansion set is NoneRare");
    assert_eq!(classify([10usize, 20], n, theta, false, false), CLASS_ALL_RARE, "all expansions pass");
    assert_eq!(classify([60usize, 90], n, theta, false, false), CLASS_NONE_RARE, "no expansion passes");
    assert_eq!(classify([10usize, 60], n, theta, false, false), CLASS_MIXED, "some pass, some fail");
    assert_eq!(classify([10usize, 60], n, theta, false, true), CLASS_ALL_RARE, "defect control collapses Mixed to AllRare");
    assert_eq!(classify([60usize], n, theta, false, true), CLASS_NONE_RARE, "defect control leaves NoneRare alone");
}

#[test]
fn single_expansion_groups_are_all_or_none() {
    let n = 50.0f32;
    for df in [0usize, 1, 12, 25, 26, 49, 50] {
        let c = classify([df], n, 0.5, false, false);
        assert!(c == CLASS_ALL_RARE || c == CLASS_NONE_RARE, "single expansion can never be Mixed (df {df})");
    }
}

#[test]
fn channel_specific_frequency_lookup() {
    // Two channels for the same concept: literal list length 5, alias list length 40.
    let n = 100.0f32;
    let theta = 0.1f32;
    assert_eq!(classify([5usize, 40], n, theta, false, false), CLASS_MIXED);
    assert!(passes(5, n, theta, false));
    assert!(!passes(40, n, theta, false));
}

// ---------- Claim E and C: equivalence with the historical predicate ----------

#[test]
fn claim_e_randomized_bare_gate_matches_historical() {
    let mut seed = 0x2545_F491_4F6C_DD1Du64;
    let mut trials = 0usize;
    for _ in 0..20_000 {
        let n_docs = (lcg(&mut seed) % 5000 + 1) as usize;
        let groups = (lcg(&mut seed) % 8) as usize;
        let slots: Vec<Option<usize>> = (0..groups)
            .map(|_| {
                if lcg(&mut seed) % 3 == 0 {
                    None
                } else {
                    Some((lcg(&mut seed) % (n_docs as u64 + 3)) as usize)
                }
            })
            .collect();
        let min_df = slots.iter().flatten().copied().min();
        // thresholds: the exact ratio of one of the frequencies, its neighbours, zero and one
        let pick = match slots.iter().flatten().next() {
            Some(&d) => historical_ratio(d, n_docs),
            None => 0.5,
        };
        for theta in [pick, ulp_up(pick), ulp_down(pick), 0.0, 1.0, 0.25] {
            let n = n_docs.max(1) as f32;
            let hist = historical_passes(min_df, n, theta);
            let bare = gate_1a(slots.iter().copied(), n, theta, false);
            assert_eq!(bare, hist, "Claim E mismatch: slots {slots:?} theta {theta} n {n_docs}");
            trials += 1;
        }
    }
    assert!(trials >= 100_000);
}

#[test]
fn claim_c_randomized_classified_gate_matches_historical() {
    let mut seed = 0x9E37_79B9_7F4A_7C15u64;
    let mut trials = 0usize;
    for _ in 0..20_000 {
        let n_docs = (lcg(&mut seed) % 5000 + 1) as usize;
        let n = n_docs as f32;
        let theta = [0.0f32, 0.25, 0.5, 1.0][(lcg(&mut seed) % 4) as usize];
        let groups = (lcg(&mut seed) % 8) as usize;
        let mut classes = Vec::with_capacity(groups);
        let mut slots = Vec::with_capacity(groups);
        let mut all_dfs: Vec<usize> = Vec::new();
        for _ in 0..groups {
            let k = (lcg(&mut seed) % 4) as usize; // expansions in the group, 0..=3
            let dfs: Vec<usize> = (0..k).map(|_| (lcg(&mut seed) % (n_docs as u64 + 2)) as usize).collect();
            let class = classify(dfs.iter().copied(), n, theta, false, false);
            // retained winner must come from the group's own expansion set (Claim W)
            let winner = if dfs.is_empty() || lcg(&mut seed) % 3 == 0 {
                None
            } else {
                Some(dfs[(lcg(&mut seed) as usize) % dfs.len()])
            };
            // Claim C: NoneRare never passes; AllRare non-None always passes
            if let Some(df) = winner {
                if class == CLASS_NONE_RARE {
                    assert!(!passes(df, n, theta, false));
                }
                if class == CLASS_ALL_RARE {
                    assert!(passes(df, n, theta, false));
                }
            }
            all_dfs.extend(winner);
            classes.push(class);
            slots.push(winner);
        }
        let min_df = all_dfs.iter().copied().min();
        let hist = historical_passes(min_df, n, theta);
        let gated = gate_1b(&classes, &slots, n, theta, false);
        assert_eq!(gated, hist, "Claim C mismatch: classes {classes:?} slots {slots:?} theta {theta} n {n_docs}");
        trials += 1;
    }
    assert!(trials >= 20_000);
}

// ---------- Transitions and group-slot semantics ----------

#[test]
fn rare_to_common_replacement_uses_only_the_final_winner() {
    // Transient winner: rare kind (df 2, passes). Final winner after replacement: common kind (df 100).
    let (n, theta) = (1000.0f32, 0.01f32); // df <= 10 passes
    let transient = 2usize;
    let final_kind = 100usize;
    assert!(passes(transient, n, theta, false));
    assert!(!passes(final_kind, n, theta, false));
    // Gate over the final slots must reject; a transient fold would accept.
    assert!(!gate_1a([Some(final_kind)], n, theta, false));
    assert!(gate_1a([Some(transient)], n, theta, false), "transient value would pass: this is the defect the shadow must catch");
}

#[test]
fn common_to_rare_replacement_passes() {
    let (n, theta) = (1000.0f32, 0.01f32);
    assert!(gate_1a([Some(3usize)], n, theta, false));
    assert!(!gate_1a([Some(300usize)], n, theta, false));
}

#[test]
fn multiple_replacements_keep_the_last_write() {
    let (n, theta) = (1000.0f32, 0.05f32); // passes for df <= 50
    let writes = [5usize, 200, 30, 900]; // final write 900 fails
    assert!(!gate_1a([Some(*writes.last().unwrap())], n, theta, false));
}

#[test]
fn equal_impact_first_seen_winner_is_retained() {
    // A tie does not replace the stored winner, so the first-seen kind (df 500) is final.
    let (n, theta) = (1000.0f32, 0.1f32);
    assert!(!gate_1a([Some(500usize)], n, theta, false));
}

#[test]
fn literal_first_suppression_leaves_literal_final() {
    // Stem write suppressed: the literal kind (df 80, ratio 0.08 <= 0.1) remains final; the stem
    // frequency (df 500) is never retained, so the final decision is the literal's: accept.
    let (n, theta) = (1000.0f32, 0.1f32);
    assert!(gate_1a([Some(80usize)], n, theta, false));
    assert!(!gate_1a([Some(500usize)], n, theta, false), "the suppressed stem alone would reject");
}

#[test]
fn additive_retained_kind_and_mixed_group_semantics() {
    // Additive group keeps the first additive kind; a non-additive expansion of the same group is
    // Mixed. The gate reads the retained kind only.
    let (n, theta) = (1000.0f32, 0.1f32);
    let classes = [classify([20usize, 800], n, theta, false, false)];
    assert_eq!(classes[0], CLASS_MIXED);
    // retained kind is the common additive kind (df 800): reject
    assert!(!gate_1b(&classes, &[Some(800usize)], n, theta, false));
    // retained kind is the rare kind (df 20): accept
    assert!(gate_1b(&classes, &[Some(20usize)], n, theta, false));
}

#[test]
fn all_mixed_query_still_short_circuits() {
    let (n, theta) = (1000.0f32, 0.05f32);
    let classes = [CLASS_MIXED, CLASS_MIXED, CLASS_MIXED];
    // first mixed winner passes: early acceptance without visiting the rest
    assert!(gate_1b(&classes, &[Some(10usize), Some(900), Some(900)], n, theta, false));
}

#[test]
fn no_winner_and_empty_expansion_sets() {
    let (n, theta) = (1000.0f32, 0.5f32);
    assert!(!gate_1a(std::iter::empty::<Option<usize>>(), n, theta, false));
    assert!(!historical_passes(None, n, theta));
    let classes = [CLASS_NONE_RARE, CLASS_NONE_RARE];
    assert!(!gate_1b(&classes, &[None, None], n, theta, false));
}

#[test]
fn allrare_group_without_retained_winner_does_not_accept() {
    let (n, theta) = (1000.0f32, 0.5f32);
    assert!(!gate_1b(&[CLASS_ALL_RARE], &[None], n, theta, false));
}

// ---------- Defective controls must produce observable decision errors ----------

#[test]
fn defect_strict_inequality_is_detected_at_equality() {
    let (df, n_docs) = (7usize, 10usize);
    let theta = historical_ratio(df, n_docs);
    assert_ne!(
        passes(df, n_docs as f32, theta, true),
        historical_passes(Some(df), n_docs as f32, theta),
        "strict control must differ from the historical decision at exact equality"
    );
}

#[test]
fn defect_mixed_as_allrare_is_detected() {
    let (n, theta) = (1000.0f32, 0.05f32);
    let dfs = [10usize, 900]; // Mixed
    let defect_class = classify(dfs, n, theta, false, true);
    assert_eq!(defect_class, CLASS_ALL_RARE);
    // Retained winner is the common kind (df 900): historical rejects, defective gate accepts.
    let defect = gate_1b(&[defect_class], &[Some(900usize)], n, theta, false);
    let hist = historical_passes(Some(900), n, theta);
    assert!(!hist);
    assert!(defect, "defective Mixed-as-AllRare must accept");
    assert_ne!(defect, hist, "the instrument must observe a decision error");
}
