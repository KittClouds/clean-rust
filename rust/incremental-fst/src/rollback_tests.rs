//! Unit tests for the mutation contract: a mutation that fails leaves no trace.
//!
//! They live inside the crate because the failure injection hook is `cfg(test)` only.
//!
//! A mutation attempts a rebuild only when a threshold is crossed or a rebuild is already
//! overdue. A failed forced rebuild marks the rebuild overdue, so each test first fails a
//! forced rebuild. That makes the next mutation attempt a rebuild, which is then failed too.

use crate::core::FAIL_REBUILDS;
use crate::{FstChangeType, FstConfigOptions, IncrementalFstMap, IncrementalFstSet};

fn fail_next_rebuilds(count: usize) {
    FAIL_REBUILDS.with(|cell| cell.set(count));
}

/// Makes the next rebuild due by failing one forced rebuild.
fn leave_rebuild_overdue_set(force_rebuild: impl FnOnce() -> bool) {
    fail_next_rebuilds(1);
    assert!(force_rebuild(), "the forced rebuild must fail");
}

#[test]
fn failed_rebuild_rolls_back_an_insert() {
    let set = IncrementalFstSet::new(None).unwrap();
    set.insert(b"a").unwrap();
    let raw_before = set.buffers_snapshot().buffer().len_raw();

    leave_rebuild_overdue_set(|| set.force_rebuild().is_err());

    fail_next_rebuilds(1);
    assert!(set.insert(b"b").is_err());

    assert!(!set.contains(b"b").unwrap(), "failed insert must not be visible");
    assert_eq!(set.buffers_snapshot().buffer().len_raw(), raw_before);
    assert_eq!(set.len().unwrap(), 1);
    assert_eq!(set.get_metrics().unwrap().failed_rebuilds, 2);

    // The rebuild that was due runs on the next attempt.
    let retry = set.insert(b"b").unwrap();
    assert_eq!(retry.change_type, FstChangeType::FstRebuilt);
    assert!(set.contains(b"b").unwrap());
}

#[test]
fn failed_rebuild_restores_a_cancelled_tombstone() {
    // Ten base keys, so removing one keeps the tombstone ratio (0.1) below the default 0.3
    // threshold and the tombstone stays pending.
    let set = IncrementalFstSet::new(None).unwrap();
    for byte in b'a'..=b'j' {
        set.insert(vec![byte]).unwrap();
    }
    set.force_rebuild().unwrap();
    set.remove(b"a").unwrap(); // pending tombstone
    assert_eq!(set.buffers_snapshot().buffer().len_raw(), 1);

    leave_rebuild_overdue_set(|| set.force_rebuild().is_err());

    // Re-inserting cancels the tombstone; the rebuild that follows fails.
    fail_next_rebuilds(1);
    assert!(set.insert(b"a").is_err());

    assert!(!set.contains(b"a").unwrap(), "the removal must still stand");
    let snapshot = set.buffers_snapshot();
    assert_eq!(snapshot.buffer().len_raw(), 1, "tombstone must be restored");
    assert_eq!(snapshot.buffer().get_status(b"a"), Some(false));
}

#[test]
fn failed_rebuild_restores_a_map_value() {
    let map = IncrementalFstMap::new(None).unwrap();
    map.insert(b"k", 1).unwrap();
    map.force_rebuild().unwrap();
    map.insert(b"k", 2).unwrap();

    leave_rebuild_overdue_set(|| map.force_rebuild().is_err());

    fail_next_rebuilds(1);
    assert!(map.insert(b"k", 3).is_err());

    assert_eq!(map.get(b"k").unwrap(), Some(2));
    let snapshot = map.buffers_snapshot();
    assert_eq!(snapshot.buffer().get_status(b"k"), Some(Some(2)));
}

#[test]
fn failed_remove_rolls_back_to_the_live_entry() {
    let map = IncrementalFstMap::new(None).unwrap();
    map.insert(b"k", 7).unwrap();
    map.force_rebuild().unwrap();

    leave_rebuild_overdue_set(|| map.force_rebuild().is_err());

    fail_next_rebuilds(1);
    assert!(map.remove(b"k").is_err());

    assert_eq!(map.get(b"k").unwrap(), Some(7));
    assert_eq!(map.len().unwrap(), 1);
}

#[test]
fn deferred_rebuild_is_not_an_error() {
    let set = IncrementalFstSet::new(Some(
        FstConfigOptions::new()
            .with_rebuild_adds_count(1)
            .with_min_rebuild_interval_ms(60_000),
    ))
    .unwrap();
    set.insert(b"a").unwrap(); // first rebuild runs: nothing precedes it
    let deferred = set.insert(b"b").unwrap();
    assert_eq!(deferred.change_type, FstChangeType::BuffersModified);
    assert!(set.contains(b"b").unwrap());
}

/// `bulk_insert` commits each call on `Ok`, as V01 did: its keys are visible at once and it
/// never rebuilds. `finish` is the rebuild step. When that rebuild fails, `finish` returns
/// `Err`, leaves the buffer as it found it, and keeps the rebuild due for the next call.
/// The keys already committed by `bulk_insert` are not undone by a failed `finish`.
#[test]
fn failed_finish_keeps_committed_bulk_keys_and_retries() {
    let set = IncrementalFstSet::new(Some(FstConfigOptions::new().with_rebuild_adds_count(2))).unwrap();
    set.bulk_insert([b"a".to_vec(), b"b".to_vec()]).unwrap();
    let raw_before = set.buffers_snapshot().buffer().len_raw();
    assert_eq!(raw_before, 2, "bulk_insert must not rebuild");

    fail_next_rebuilds(1);
    assert!(set.finish_bulk_operations_and_rebuild_if_needed().is_err());

    assert_eq!(set.buffers_snapshot().buffer().len_raw(), raw_before);
    assert!(set.contains(b"a").unwrap());
    assert!(set.contains(b"b").unwrap());
    assert_eq!(set.len().unwrap(), 2);
    assert_eq!(set.get_metrics().unwrap().failed_rebuilds, 1);

    let retry = set.finish_bulk_operations_and_rebuild_if_needed().unwrap();
    assert_eq!(retry.change_type, FstChangeType::FstRebuilt);
    assert_eq!(set.buffers_snapshot().buffer().len_raw(), 0);
    assert_eq!(set.len().unwrap(), 2);
}

#[test]
fn failed_map_finish_keeps_committed_bulk_entries_and_retries() {
    let map = IncrementalFstMap::new(Some(FstConfigOptions::new().with_rebuild_adds_count(2))).unwrap();
    map.bulk_insert([(b"a".to_vec(), 1u64), (b"b".to_vec(), 2u64)]).unwrap();
    let raw_before = map.buffers_snapshot().buffer().len_raw();
    assert_eq!(raw_before, 2, "bulk_insert must not rebuild");

    fail_next_rebuilds(1);
    assert!(map.finish_bulk_operations_and_rebuild_if_needed().is_err());

    assert_eq!(map.buffers_snapshot().buffer().len_raw(), raw_before);
    assert_eq!(map.get(b"a").unwrap(), Some(1));
    assert_eq!(map.get(b"b").unwrap(), Some(2));
    assert_eq!(map.len().unwrap(), 2);
    assert_eq!(map.get_metrics().unwrap().failed_rebuilds, 1);

    let retry = map.finish_bulk_operations_and_rebuild_if_needed().unwrap();
    assert_eq!(retry.change_type, FstChangeType::FstRebuilt);
    assert_eq!(map.buffers_snapshot().buffer().len_raw(), 0);
    assert_eq!(map.get(b"b").unwrap(), Some(2));
}
