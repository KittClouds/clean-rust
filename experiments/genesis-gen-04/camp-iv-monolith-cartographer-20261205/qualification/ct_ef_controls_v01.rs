#![allow(dead_code)]

#[path = r#"C:\code land\clean-rust\experiments\genesis-gen-04\camp-iv-monolith-cartographer-20261205\source-ct1-candidate\src\doc_id_ef.rs"#]
mod code_under_test;

use code_under_test::EliasFanoChannel;

#[test]
fn public_constructor_rejects_noncanonical_source_lists() {
    assert!(EliasFanoChannel::from_lists(vec![vec![2, 2]], 8).is_err());
    assert!(EliasFanoChannel::from_lists(vec![vec![4, 3]], 8).is_err());
    assert!(EliasFanoChannel::from_lists(vec![vec![8]], 8).is_err());
    assert!(EliasFanoChannel::from_lists(vec![vec![0, 1]], 1).is_err());
}

#[test]
fn empty_and_partial_populations_remain_valid() {
    let empty = EliasFanoChannel::from_lists(vec![vec![], vec![]], 0).unwrap();
    assert_eq!(empty.posting_count(), 0);
    assert_eq!(empty.term_count(), 2);

    let partial = EliasFanoChannel::from_lists(vec![vec![0, 63, 64, 4097, 99999]], 100_000).unwrap();
    let mut cursor = partial.cursor(0).unwrap();
    let decoded: Vec<u32> = std::iter::from_fn(|| cursor.next_checked().unwrap().map(|row| row.1)).collect();
    assert_eq!(decoded, vec![0, 63, 64, 4097, 99_999]);
}
