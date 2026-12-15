//! Regressions for the two defects found while discharging the obligations. Each fails on the shipped crate.
use abyss_living_eye_01_corrected::le01_contract::*;
use abyss_living_eye_01_corrected::le05_inhabited_eye::*;
use std::cmp::Ordering;

#[test]
fn expansion_keeps_the_low_part() {
    // a 2^-60 term next to 1.0 must survive in the expansion and tip the comparison
    let h = 2f32.powi(-60);
    let q = [1.0f32; 4];
    assert_eq!(cmp_exact_real_dots(&q, &[1.0, h, h, h], &[1.0, 0.0, 0.0, 0.0]).unwrap(), Ordering::Greater);
}

#[test]
fn permutations_compare_equal() {
    let a = [3.0e5f32, 1.25e-7, -2.0e5, 7.5e-9, 1.0, -1.0e-3, 4096.5, -9.0e-6];
    let q = [1.0f32; 8];
    for shift in 1..8 {
        let mut b = a;
        b.rotate_left(shift);
        assert_eq!(cmp_exact_real_dots(&q, &a, &b).unwrap(), Ordering::Equal, "rotation {shift}");
    }
}

#[test]
fn reload_is_bit_identical() {
    let c = load_wild_body_cohort(std::path::Path::new(WILD_BODY_BUNDLE_DIR)).unwrap();
    let q = c.w1_queries[0].clone();
    let task = TaskContract {
        root: c.rel_task_roots[0].1,
        k: 5,
        arithmetic: ArithmeticMode::FiniteReal,
        obligations: OutputObligations::default(),
        relation_filter: None,
    };
    let mut st = LivingEyeRealState::new(c.nodes.clone(), c.auth.clone(), task, true, q.clone());
    for (row, x) in c.vectors.iter().enumerate().take(64) {
        st.retained_anchors[row] =
            Some(abyss_living_eye_01_corrected::le02_memory_of_distinction::RealNumericalAnchor::from_exact(&q, x, 0).unwrap());
    }
    let bytes = st.to_json_bytes().unwrap();
    let back = LivingEyeRealState::from_json_bytes(&bytes).unwrap();
    assert_eq!(format!("{back:?}"), format!("{st:?}"));
    assert_eq!(back.to_json_bytes().unwrap(), bytes);
}
