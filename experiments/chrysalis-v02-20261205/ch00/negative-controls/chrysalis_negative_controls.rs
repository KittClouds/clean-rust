//! Negative controls against the pristine V01 crate. Each test is `should_panic` and passes
//! only while the documented defect is present. They are the baseline that V02 must clear.

use incremental_fst::{CompactArenaSet, FstChangeType, FstConfigOptions, IncrementalFstSet};

/// NC1: persisted bytes and the mutation buffer are captured by two separate calls. A
/// rebuild between them leaves a base that lacks the key and a buffer that no longer has it.
#[test]
#[should_panic(expected = "NC1: mutation lost across split capture")]
fn nc1_split_snapshot_capture_loses_mutation() {
    let set = IncrementalFstSet::new(None).unwrap();
    set.insert(b"k".to_vec()).unwrap();
    let base = set.persisted_fst_as_bytes(); // capture 1: base without "k"
    set.force_rebuild().unwrap(); // rebuild lands between the two captures
    let buffer = set.buffers_snapshot().into_buffer(); // capture 2: empty buffer
    let restored = IncrementalFstSet::from_data(
        Some(base),
        Some(FstConfigOptions::new().with_initial_buffer(buffer)),
    )
    .unwrap();
    assert!(
        restored.contains(b"k").unwrap(),
        "NC1: mutation lost across split capture"
    );
}

/// NC2: a restored arena is admitted without checking its offsets, so a read panics.
#[test]
#[should_panic]
fn nc2_out_of_range_span_is_admitted_then_panics_on_read() {
    let json = r#"{"data":[97],"spans":[{"start":0,"len":99,"tombstone":false}],"live":1}"#;
    let buffer: CompactArenaSet = serde_json::from_str(json).unwrap();
    let set = IncrementalFstSet::from_data(
        None,
        Some(FstConfigOptions::new().with_initial_buffer(buffer)),
    )
    .expect("admitted without validation");
    let _ = set.contains(b"a"); // slice out of range
}

/// NC3: inserting and removing keys the base never held leaves a tombstone per key, and no
/// rebuild ever reclaims them (the delete ratio is undefined without persisted keys).
#[test]
#[should_panic(expected = "NC3: absent-key churn left 10000 tombstones")]
fn nc3_absent_key_churn_grows_buffer_without_bound() {
    let set = IncrementalFstSet::new(Some(
        FstConfigOptions::new().with_rebuild_adds_count(usize::MAX),
    ))
    .unwrap();
    for i in 0..10_000u32 {
        let key = format!("churn-{i:08}").into_bytes();
        set.insert(key.clone()).unwrap();
        set.remove(&key).unwrap();
    }
    assert!(set.is_empty().unwrap(), "logically empty");
    let raw = set.buffers_snapshot().buffer().len_raw();
    // Desired: a key the base never held leaves no trace once it is removed.
    assert_eq!(raw, 0, "NC3: absent-key churn left {raw} tombstones");
}

/// NC4: an insert that the persisted FST already satisfies is reported as a buffer change
/// and writes a redundant live entry.
#[test]
#[should_panic(expected = "NC4: redundant insert reported as a change")]
fn nc4_redundant_insert_reports_change() {
    let set = IncrementalFstSet::new(None).unwrap();
    set.insert(b"a".to_vec()).unwrap();
    set.force_rebuild().unwrap();
    let outcome = set.insert(b"a".to_vec()).unwrap();
    assert_eq!(
        outcome.change_type,
        FstChangeType::NoChange,
        "NC4: redundant insert reported as a change"
    );
}
