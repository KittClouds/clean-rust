use super::*;

#[test]
fn pair_order_balances_first_position() {
    assert_eq!(pair_order(0), [0, 1]);
    assert_eq!(pair_order(1), [1, 0]);
    assert_eq!(pair_order(2), [0, 1]);
}

#[test]
fn bootstrap_interval_is_deterministic_and_contains_sample_median() {
    let values = [-3.0, -1.0, 0.0, 1.0, 3.0];
    let first = bootstrap_median_interval(&values, 42, 10_000);
    let second = bootstrap_median_interval(&values, 42, 10_000);
    assert_eq!(first, second);
    assert!(first[0] <= median(values.to_vec()));
    assert!(first[1] >= median(values.to_vec()));
}

#[test]
fn median_handles_odd_and_even_samples() {
    assert_eq!(median(vec![4.0, 1.0, 3.0]), 3.0);
    assert_eq!(median(vec![4.0, 1.0, 3.0, 2.0]), 2.5);
}

#[test]
fn hex_is_lowercase_and_full_width() {
    assert_eq!(hex(&[0x00, 0xab, 0xff]), "00abff");
}
