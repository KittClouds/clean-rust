//! V02 contract tests: the negative controls that V01 failed, now asserting the fixed
//! behaviour, plus the checkpoint, validation, owned-activation and non-blocking-stream
//! contracts.
//!
//! Each control's V01 defect is recorded in `CHRYSALIS-CH00-AUDIT-AND-BASELINE-V01.md`.

use incremental_fst::{
    CompactArenaSet, FstChangeType, FstConfigOptions, IncrementalFstMap,
    IncrementalFstSet,
};
#[cfg(feature = "serde")]
use incremental_fst::CompactArenaMap;
use std::sync::mpsc;
use std::time::Duration;

fn set_keys(set: &IncrementalFstSet) -> Vec<Vec<u8>> {
    set.stream().unwrap().collect()
}

/// NC1 (V01 defect F1): the split `persisted_fst_as_bytes` + `buffers_snapshot` pair could
/// straddle a rebuild and lose a mutation. V02's `checkpoint` captures both under one lock.
#[test]
fn nc1_checkpoint_keeps_a_mutation_across_a_rebuild() {
    let set = IncrementalFstSet::new(None).unwrap();
    set.insert(b"k").unwrap();
    let checkpoint = set.checkpoint();
    set.force_rebuild().unwrap();

    let restored = IncrementalFstSet::from_checkpoint(checkpoint, None).unwrap();
    assert!(restored.contains(b"k").unwrap(), "checkpoint lost a mutation");
}

/// NC2 (V01 defect F2, F15): a restored arena with an out-of-range span was admitted and
/// then panicked on read. V02 rejects it at deserialisation.
#[cfg(feature = "serde")]
#[test]
fn nc2_restore_rejects_an_out_of_range_span() {
    let json = r#"{"data":[97],"spans":[{"start":0,"len":99,"tombstone":false}],"live":1}"#;
    let err = serde_json::from_str::<CompactArenaSet>(json).unwrap_err();
    assert!(err.to_string().contains("outside the arena"), "{err}");
}

#[cfg(feature = "serde")]
#[test]
fn restore_rejects_unsorted_keys() {
    // "b" then "a": keys out of order.
    let json = r#"{"data":[98,97],"spans":[{"start":0,"len":1,"tombstone":false},{"start":1,"len":1,"tombstone":false}],"live":2}"#;
    let err = serde_json::from_str::<CompactArenaSet>(json).unwrap_err();
    assert!(err.to_string().contains("not strictly sorted"), "{err}");
}

#[cfg(feature = "serde")]
#[test]
fn restore_rejects_overlapping_spans() {
    // Keys "ab" and "b" are sorted, but the second points into the first's bytes.
    let json = r#"{"data":[97,98],"spans":[{"start":0,"len":2,"tombstone":false},{"start":1,"len":1,"tombstone":false}],"live":2}"#;
    let err = serde_json::from_str::<CompactArenaSet>(json).unwrap_err();
    assert!(err.to_string().contains("overlap"), "{err}");
}

#[cfg(feature = "serde")]
#[test]
fn restore_rejects_a_wrong_live_count() {
    let json = r#"{"data":[97],"spans":[{"start":0,"len":1,"tombstone":false}],"live":2}"#;
    let err = serde_json::from_str::<CompactArenaSet>(json).unwrap_err();
    assert!(err.to_string().contains("live count"), "{err}");
}

#[cfg(feature = "serde")]
#[test]
fn restore_rejects_a_map_tombstone_carrying_a_value() {
    let json = r#"{"data":[97],"spans":[{"start":0,"len":1,"value":5,"tombstone":true}],"live":0}"#;
    let err = serde_json::from_str::<CompactArenaMap>(json).unwrap_err();
    assert!(err.to_string().contains("non-zero value"), "{err}");
}

#[cfg(feature = "serde")]
#[test]
fn restore_accepts_a_valid_snapshot_and_round_trips_it() {
    let mut buffer: CompactArenaSet = [b"alpha".as_slice(), b"beta".as_slice()]
        .into_iter()
        .collect();
    buffer.remove(b"gamma");
    let json = serde_json::to_string(&buffer).unwrap();
    let restored: CompactArenaSet = serde_json::from_str(&json).unwrap();
    assert_eq!(restored, buffer);
    assert!(restored.contains(b"alpha"));
}

/// NC3 (V01 defect F5, F6): churning absent keys left one tombstone per key forever. V02
/// cancels the pending entry, so the buffer returns to empty.
#[test]
fn nc3_absent_key_churn_leaves_no_residue() {
    let set = IncrementalFstSet::new(Some(
        FstConfigOptions::new().with_rebuild_adds_count(usize::MAX),
    ))
    .unwrap();
    for i in 0..10_000u32 {
        let key = format!("churn-{i:08}").into_bytes();
        set.insert(key.clone()).unwrap();
        set.remove(&key).unwrap();
    }
    assert!(set.is_empty().unwrap());
    let snapshot = set.buffers_snapshot();
    assert_eq!(snapshot.buffer().len_raw(), 0, "absent-key churn left residue");
    assert!(
        snapshot.buffer().size_in_bytes() < 16 * 1024,
        "dead key bytes were not reclaimed"
    );
    assert!(set.get_metrics().unwrap().compactions > 0);
}

/// NC4 (V01 defect F4): an insert the persisted FST already satisfies was reported as a
/// change and wrote a redundant entry. V02 reports `NoChange` and writes nothing.
#[test]
fn nc4_redundant_operations_report_no_change_and_write_nothing() {
    let set = IncrementalFstSet::new(None).unwrap();
    set.insert(b"a").unwrap();
    set.force_rebuild().unwrap();

    assert_eq!(
        set.insert(b"a").unwrap().change_type,
        FstChangeType::NoChange
    );
    assert_eq!(
        set.remove(b"absent").unwrap().change_type,
        FstChangeType::NoChange
    );
    assert_eq!(set.buffers_snapshot().buffer().len_raw(), 0);
    assert_eq!(set.get_metrics().unwrap().noop_mutations, 2);
}

#[test]
fn nc4_map_redundant_insert_reports_no_change() {
    let map = IncrementalFstMap::new(None).unwrap();
    map.insert(b"a", 9).unwrap();
    map.force_rebuild().unwrap();

    assert_eq!(
        map.insert(b"a", 9).unwrap().change_type,
        FstChangeType::NoChange
    );
    assert_eq!(map.buffers_snapshot().buffer().len_raw(), 0);
}

/// A change that restores the base cancels its entry instead of leaving a tombstone.
#[test]
fn restoring_the_base_cancels_the_pending_entry() {
    let map = IncrementalFstMap::new(None).unwrap();
    map.insert(b"k", 1).unwrap();
    map.force_rebuild().unwrap();

    map.insert(b"k", 2).unwrap();
    assert_eq!(map.buffers_snapshot().buffer().len_raw(), 1);
    map.insert(b"k", 1).unwrap(); // back to the base value
    assert_eq!(map.buffers_snapshot().buffer().len_raw(), 0);
    assert_eq!(map.get_metrics().unwrap().cancelled_entries, 1);
    assert_eq!(map.get(b"k").unwrap(), Some(1));
}

/// Checkpoints carry the generation and revision they were taken at.
#[test]
fn checkpoint_identifies_its_generation_and_revision() {
    let set = IncrementalFstSet::new(None).unwrap();
    set.insert(b"a").unwrap();
    let before = set.checkpoint();
    set.force_rebuild().unwrap();
    let after = set.checkpoint();

    assert_eq!(before.generation(), 0);
    assert_eq!(after.generation(), 1);
    assert!(after.revision() > before.revision());
    assert!(after.buffer().is_empty());
}

#[test]
fn checkpoint_base_bytes_load_as_a_plain_fst() {
    let map = IncrementalFstMap::new(None).unwrap();
    map.insert(b"x", 4).unwrap();
    map.force_rebuild().unwrap();
    let checkpoint = map.checkpoint();
    let plain = fst::Map::new(checkpoint.base_bytes()).expect("valid fst map");
    assert_eq!(plain.get(b"x"), Some(4));
}

#[test]
fn restore_from_checkpoint_refuses_an_initial_buffer_in_options() {
    let set = IncrementalFstSet::new(None).unwrap();
    let options = FstConfigOptions::new()
        .with_initial_buffer(CompactArenaSet::new());
    let err = IncrementalFstSet::from_checkpoint(set.checkpoint(), Some(options))
        .err()
        .expect("options with an initial buffer must be refused");
    assert!(err.to_string().contains("must not supply one"), "{err}");
}

/// Owned activation: the file is copied, so a later change to it cannot reach the set.
#[test]
fn from_persisted_file_copies_the_file() {
    let path = std::env::temp_dir().join(format!(
        "incremental-fst-owned-{}.fst",
        std::process::id()
    ));
    let source = IncrementalFstSet::new(None).unwrap();
    source.insert(b"kept").unwrap();
    source.force_rebuild().unwrap();
    std::fs::write(&path, source.checkpoint().base_bytes()).unwrap();

    let owned = IncrementalFstSet::from_persisted_file(&path, None).unwrap();
    std::fs::write(&path, b"not an fst at all").unwrap();

    assert!(owned.contains(b"kept").unwrap());
    let _ = std::fs::remove_file(&path);
}

/// F10: a stream used to hold the read lock for its whole life, so a write on the same thread
/// deadlocked. A stream is now a snapshot and writers proceed. The witness runs on a thread
/// with a timeout so a regression fails the test instead of hanging it.
#[test]
fn live_stream_does_not_block_writers() {
    let (done_tx, done_rx) = mpsc::channel();
    std::thread::spawn(move || {
        let set = IncrementalFstSet::new(None).unwrap();
        set.insert(b"a").unwrap();
        let mut stream = set.stream().unwrap();
        assert_eq!(stream.next(), Some(b"a".to_vec()));
        set.insert(b"b").unwrap(); // deadlocked under V01
        assert!(set.contains(b"b").unwrap());
        let _ = done_tx.send(());
    });
    done_rx
        .recv_timeout(Duration::from_secs(10))
        .expect("a writer must not block on a live stream");
}

/// Stream snapshots are frozen: a write after `stream()` is not seen by that stream.
#[test]
fn stream_is_a_snapshot_of_its_creation_time() {
    let set = IncrementalFstSet::new(None).unwrap();
    set.insert(b"a").unwrap();
    let stream = set.stream().unwrap();
    set.insert(b"b").unwrap();
    set.remove(b"a").unwrap();
    assert_eq!(stream.collect::<Vec<_>>(), vec![b"a".to_vec()]);
    assert_eq!(set_keys(&set), vec![b"b".to_vec()]);
}

/// F11: `len` used to walk the whole merged stream. It now uses the base count and the buffer.
#[test]
fn len_agrees_with_the_stream_without_walking_it() {
    let set = IncrementalFstSet::new(Some(
        FstConfigOptions::new().with_rebuild_adds_count(usize::MAX),
    ))
    .unwrap();
    for i in 0..50u8 {
        set.insert(vec![i]).unwrap();
    }
    set.force_rebuild().unwrap();
    for i in (0..50u8).step_by(3) {
        set.remove(&[i]).unwrap();
    }
    for i in 100..110u8 {
        set.insert(vec![i]).unwrap();
    }
    assert_eq!(set.len().unwrap(), set_keys(&set).len());
    assert_eq!(set.len().unwrap(), 50 - 17 + 10);
}

/// Bulk inserts are all-or-nothing and report whether anything changed.
#[test]
fn bulk_insert_reports_change_and_skips_redundant_keys() {
    let set = IncrementalFstSet::new(None).unwrap();
    set.insert(b"a").unwrap();
    set.force_rebuild().unwrap();

    let redundant = set.bulk_insert([b"a".to_vec()]).unwrap();
    assert_eq!(redundant.change_type, FstChangeType::NoChange);

    let fresh = set.bulk_insert([b"b".to_vec(), b"c".to_vec()]).unwrap();
    assert_eq!(fresh.change_type, FstChangeType::BuffersModified);
    set.finish_bulk_operations_and_rebuild_if_needed().unwrap();
    assert_eq!(set.len().unwrap(), 3);
}

/// Arena churn reclaims dead bytes: insert-then-cancel repeatedly must not grow the arena.
#[test]
fn compaction_bounds_arena_growth_under_churn() {
    let set = IncrementalFstSet::new(Some(
        FstConfigOptions::new().with_rebuild_adds_count(usize::MAX),
    ))
    .unwrap();
    for i in 0..5_000u32 {
        let key = format!("long-shared-prefix-{i:08}").into_bytes();
        set.insert(key.clone()).unwrap();
        set.remove(&key).unwrap();
    }
    let metrics = set.get_metrics().unwrap();
    assert!(metrics.compactions > 0);
    assert!(set.buffers_snapshot().buffer().size_in_bytes() < 16 * 1024);
}

/// Owned checkpoints of an empty container restore to an empty container.
#[test]
fn empty_checkpoint_round_trips() {
    let map = IncrementalFstMap::new(None).unwrap();
    let restored =
        IncrementalFstMap::from_checkpoint(map.checkpoint(), None).unwrap();
    assert!(restored.is_empty().unwrap());
    assert_eq!(restored.checkpoint().generation(), 0);
}
