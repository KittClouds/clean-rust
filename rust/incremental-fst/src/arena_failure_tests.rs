//! Per-call failure controls for the arena (CH-G5, CH-04, CH-08).
//!
//! A mutating call that returns `Err` leaves the logical state, the base, the pending entries,
//! the arena length, the outcome counters and the rebuild flags exactly as they were. A call that
//! returned `Ok` earlier stays committed, and a retry once the cause is gone succeeds.
//!
//! Small arena limits (set per thread) and rebuild-failure injection make every path reachable
//! without a real 4 GiB arena. The tests live inside the crate because both hooks are `cfg(test)`.

use crate::core::{
    admit_append, Core, MergeCursor, MutationBuffer, ARENA_LIMIT, ARENA_LIMIT_OVERRIDE,
    FAIL_REBUILDS,
};
use crate::error::{ArenaLimit, IncrementalFstError};
use crate::{FstChangeType, IncrementalFstMap, IncrementalFstSet};

fn fail_next_rebuilds(count: usize) {
    FAIL_REBUILDS.with(|cell| cell.set(count));
}

/// Lowers the arena limit on this thread until the guard is dropped.
struct LimitGuard {
    previous: Option<usize>,
}

fn lower_arena_limit(limit: usize) -> LimitGuard {
    let previous = ARENA_LIMIT_OVERRIDE.with(|cell| cell.replace(Some(limit)));
    LimitGuard { previous }
}

impl Drop for LimitGuard {
    fn drop(&mut self) {
        ARENA_LIMIT_OVERRIDE.with(|cell| cell.set(self.previous));
    }
}

/// Everything a failed call must leave alone, read under one lock.
#[derive(Debug, PartialEq, Eq)]
struct Observed {
    /// Live entries in key order, read through the merge the rebuild itself uses.
    logical: Vec<(Vec<u8>, u64)>,
    /// Pending entries in key order. `None` marks a tombstone.
    pending: Vec<(Vec<u8>, Option<u64>)>,
    /// Address and length of the persisted FST's bytes: the base's identity.
    base_addr: usize,
    base_len: usize,
    /// Arena bytes, live or dead.
    arena_bytes: usize,
    generation: u64,
    revision: u64,
    buffer_touched: bool,
    rebuild_overdue: bool,
    logical_mutations: usize,
    noop_mutations: usize,
    cancelled_entries: usize,
}

fn observe<B: MutationBuffer>(core: &Core<B>, arena_bytes: usize) -> Observed {
    let mut logical = Vec::new();
    let mut cursor = MergeCursor::new();
    while let Some(entry) = cursor.next(&core.persisted, &core.buffer) {
        logical.push(entry);
    }
    let mut pending = Vec::new();
    let mut idx = 0;
    while let Some((key, value)) = core.buffer.entry_at(idx) {
        pending.push((key.to_vec(), value));
        idx += 1;
    }
    let base = core.persisted.as_bytes();
    let metrics = core.metrics();
    Observed {
        logical,
        pending,
        base_addr: base.as_ptr() as usize,
        base_len: base.len(),
        arena_bytes,
        generation: core.generation,
        revision: core.revision,
        buffer_touched: core.buffer_touched,
        rebuild_overdue: core.rebuild_overdue,
        logical_mutations: metrics.logical_mutations,
        noop_mutations: metrics.noop_mutations,
        cancelled_entries: metrics.cancelled_entries,
    }
}

fn observe_set(set: &IncrementalFstSet) -> Observed {
    let core = set.core_for_test();
    observe(&*core, core.buffer.arena_bytes())
}

fn observe_map(map: &IncrementalFstMap) -> Observed {
    let core = map.core_for_test();
    observe(&*core, core.buffer.arena_bytes())
}

/// Base keys that keep a single tombstone under the default deletion ratio, so removing one
/// does not trigger a rebuild during set-up.
const FILLER_KEYS: [&str; 8] = ["f0", "f1", "f2", "f3", "f4", "f5", "f6", "f7"];

// ---------------------------------------------------------------------------------------------
// Checked arithmetic for admission.
// ---------------------------------------------------------------------------------------------

#[test]
fn admit_append_accepts_up_to_and_including_the_limit() {
    assert_eq!(admit_append(0, 10, 10), Ok(10));
    assert_eq!(admit_append(7, 3, 10), Ok(10));
    assert_eq!(admit_append(10, 0, 10), Ok(10));
}

#[test]
fn admit_append_refuses_one_byte_past_the_limit() {
    assert_eq!(
        admit_append(7, 4, 10),
        Err(ArenaLimit {
            requested: 11,
            limit: 10
        })
    );
}

#[test]
fn admit_append_refuses_overflow_without_wrapping() {
    assert_eq!(
        admit_append(usize::MAX - 1, 5, usize::MAX),
        Err(ArenaLimit {
            requested: usize::MAX,
            limit: usize::MAX
        })
    );
}

#[cfg(target_pointer_width = "64")]
#[test]
fn admit_append_enforces_the_u32_limit_in_production() {
    let top = ARENA_LIMIT - 3;
    assert_eq!(admit_append(top, 3, ARENA_LIMIT), Ok(ARENA_LIMIT));
    assert_eq!(
        admit_append(top, 4, ARENA_LIMIT),
        Err(ArenaLimit {
            requested: ARENA_LIMIT + 1,
            limit: ARENA_LIMIT
        })
    );
}

// ---------------------------------------------------------------------------------------------
// A single mutation refused at the arena limit: admission fails before anything changes.
// ---------------------------------------------------------------------------------------------

#[test]
fn set_insert_refused_at_the_limit_changes_nothing() {
    let set = IncrementalFstSet::new(None).unwrap();
    set.insert(b"ab").unwrap();
    set.insert(b"cd").unwrap(); // arena is now 4 bytes
    let limit = lower_arena_limit(4);
    let before = observe_set(&set);

    let err = set.insert(b"e").unwrap_err();
    assert!(matches!(
        err,
        IncrementalFstError::ArenaLimitExceeded {
            requested: 5,
            limit: 4
        }
    ));
    assert_eq!(observe_set(&set), before);
    assert!(!set.contains(b"e").unwrap());

    // Once the limit is restored, the same insert succeeds on the same state.
    drop(limit);
    set.insert(b"e").unwrap();
    assert!(set.contains(b"e").unwrap());
    assert!(set.contains(b"ab").unwrap() && set.contains(b"cd").unwrap());
}

#[test]
fn map_insert_refused_at_the_limit_changes_nothing() {
    let map = IncrementalFstMap::new(None).unwrap();
    map.insert(b"ab", 1).unwrap(); // arena is 2 bytes
    let limit = lower_arena_limit(2);
    let before = observe_map(&map);

    let err = map.insert(b"c", 3).unwrap_err();
    assert!(matches!(
        err,
        IncrementalFstError::ArenaLimitExceeded {
            requested: 3,
            limit: 2
        }
    ));
    assert_eq!(observe_map(&map), before);
    assert_eq!(map.get(b"c").unwrap(), None);

    drop(limit);
    map.insert(b"c", 3).unwrap();
    assert_eq!(map.get(b"c").unwrap(), Some(3));
}

#[test]
fn set_remove_refused_at_the_limit_changes_nothing() {
    let set = IncrementalFstSet::new(None).unwrap();
    set.insert(b"ab").unwrap();
    set.force_rebuild().unwrap(); // "ab" is now in the base and the arena is empty
    let limit = lower_arena_limit(1);
    let before = observe_set(&set);

    // A tombstone for a base key is a new arena entry of two bytes, above the limit of one.
    let err = set.remove(b"ab").unwrap_err();
    assert!(matches!(
        err,
        IncrementalFstError::ArenaLimitExceeded {
            requested: 2,
            limit: 1
        }
    ));
    assert_eq!(observe_set(&set), before);
    assert!(set.contains(b"ab").unwrap());

    drop(limit);
    set.remove(b"ab").unwrap();
    assert!(!set.contains(b"ab").unwrap());
}

#[test]
fn map_remove_refused_at_the_limit_changes_nothing() {
    let map = IncrementalFstMap::new(None).unwrap();
    map.insert(b"ab", 1).unwrap();
    map.force_rebuild().unwrap(); // "ab" is now in the base and the arena is empty
    let limit = lower_arena_limit(1);
    let before = observe_map(&map);

    let err = map.remove(b"ab").unwrap_err();
    assert!(matches!(
        err,
        IncrementalFstError::ArenaLimitExceeded {
            requested: 2,
            limit: 1
        }
    ));
    assert_eq!(observe_map(&map), before);
    assert_eq!(map.get(b"ab").unwrap(), Some(1));

    drop(limit);
    map.remove(b"ab").unwrap();
    assert_eq!(map.get(b"ab").unwrap(), None);
}

#[test]
fn map_override_of_a_live_key_is_admitted_at_the_limit() {
    let map = IncrementalFstMap::new(None).unwrap();
    map.insert(b"ab", 1).unwrap(); // arena is 2 bytes
    let limit = lower_arena_limit(2);

    // An override rewrites the value in place and appends no key bytes, so it fits exactly.
    map.insert(b"ab", 2).unwrap();
    assert_eq!(map.get(b"ab").unwrap(), Some(2));
    assert_eq!(observe_map(&map).arena_bytes, 2);

    // A new key still needs arena bytes and is refused.
    assert!(matches!(
        map.insert(b"c", 3),
        Err(IncrementalFstError::ArenaLimitExceeded {
            requested: 3,
            limit: 2
        })
    ));
    drop(limit);
}

// ---------------------------------------------------------------------------------------------
// A bulk call that fails part-way: earlier keys of the same call are applied, then undone.
// ---------------------------------------------------------------------------------------------

#[test]
fn set_bulk_refused_mid_call_undoes_the_call_and_keeps_earlier_calls() {
    let set = IncrementalFstSet::new(None).unwrap();
    let mut base = vec!["m", "n"];
    base.extend(FILLER_KEYS);
    set.bulk_insert(base).unwrap();
    set.force_rebuild().unwrap(); // base holds m, n and the fillers; arena empty
    set.remove(b"n").unwrap(); // committed: tombstone for n, arena "n"
    set.bulk_insert(["x"]).unwrap(); // committed: live x, arena "nx"
    let committed = observe_set(&set);
    assert_eq!(committed.arena_bytes, 2);

    let limit = lower_arena_limit(4);
    // Within this call "n" cancels its tombstone without appending, and "a" appends (arena 3).
    // "bb" then needs two more bytes and is refused, after earlier keys were already applied.
    let err = set.bulk_insert(["n", "a", "bb"]).unwrap_err();
    assert!(matches!(
        err,
        IncrementalFstError::ArenaLimitExceeded {
            requested: 5,
            limit: 4
        }
    ));
    assert_eq!(
        observe_set(&set),
        committed,
        "a refused bulk call must leave no trace"
    );
    assert!(set.contains(b"x").unwrap(), "the earlier committed call stays committed");
    assert!(!set.contains(b"n").unwrap(), "the cancelled tombstone is restored");
    assert!(!set.contains(b"a").unwrap());

    drop(limit);
    set.bulk_insert(["n", "a", "bb"]).unwrap();
    // The base holds m, n and the fillers; the retry adds a and bb, and x was already live.
    assert_eq!(set.len().unwrap(), 2 + FILLER_KEYS.len() + 3);
    for key in ["a", "bb", "m", "n", "x"] {
        assert!(set.contains(key.as_bytes()).unwrap(), "{key} must be live after the retry");
    }
    assert_eq!(
        set.force_rebuild().unwrap().change_type,
        FstChangeType::FstRebuilt
    );
    assert_eq!(observe_set(&set).arena_bytes, 0);
}

#[test]
fn map_bulk_refused_mid_call_undoes_overrides_cancels_and_appends() {
    let map = IncrementalFstMap::new(None).unwrap();
    let mut base: Vec<(Vec<u8>, u64)> = vec![(b"m".to_vec(), 1), (b"n".to_vec(), 2)];
    base.extend(FILLER_KEYS.iter().map(|key| (key.as_bytes().to_vec(), 7)));
    map.bulk_insert(base).unwrap();
    map.force_rebuild().unwrap(); // base holds m=1, n=2 and the fillers; arena empty
    map.remove(b"n").unwrap(); // committed: tombstone for n, arena "n"
    map.bulk_insert([(b"x".to_vec(), 9u64)]).unwrap(); // committed: live x=9, arena "nx"
    let committed = observe_map(&map);
    assert_eq!(committed.arena_bytes, 2);

    let call = || {
        vec![
            (b"x".to_vec(), 10u64), // overrides a pending value in place
            (b"n".to_vec(), 2),     // cancels a pending tombstone
            (b"a".to_vec(), 1),     // appends (arena 3)
            (b"bb".to_vec(), 3),    // needs two more bytes: refused
        ]
    };

    let limit = lower_arena_limit(4);
    let err = map.bulk_insert(call()).unwrap_err();
    assert!(matches!(
        err,
        IncrementalFstError::ArenaLimitExceeded {
            requested: 5,
            limit: 4
        }
    ));
    assert_eq!(
        observe_map(&map),
        committed,
        "a refused bulk call must leave no trace"
    );
    assert_eq!(map.get(b"x").unwrap(), Some(9), "the refused override must not stand");
    assert_eq!(map.get(b"n").unwrap(), None, "the cancelled tombstone is restored");
    assert_eq!(map.get(b"a").unwrap(), None);

    drop(limit);
    map.bulk_insert(call()).unwrap();
    assert_eq!(map.get(b"x").unwrap(), Some(10));
    assert_eq!(map.get(b"n").unwrap(), Some(2));
    assert_eq!(map.get(b"a").unwrap(), Some(1));
    assert_eq!(map.get(b"bb").unwrap(), Some(3));
    assert_eq!(
        map.force_rebuild().unwrap().change_type,
        FstChangeType::FstRebuilt
    );
    assert_eq!(observe_map(&map).arena_bytes, 0);
}

// ---------------------------------------------------------------------------------------------
// A single mutation whose rebuild fails after the buffer change was applied.
// ---------------------------------------------------------------------------------------------

#[test]
fn failed_set_insert_leaves_the_arena_as_it_was() {
    let set = IncrementalFstSet::new(None).unwrap();
    set.insert(b"a").unwrap();
    fail_next_rebuilds(1);
    assert!(set.force_rebuild().is_err()); // makes the next mutation attempt a rebuild
    let before = observe_set(&set);

    fail_next_rebuilds(1);
    assert!(set.insert(b"bb").is_err());
    assert_eq!(
        observe_set(&set),
        before,
        "a failed insert must leave the arena as it found it"
    );

    // The rebuild that was due runs on the retry, and folding the buffer clears the arena.
    assert_eq!(
        set.insert(b"bb").unwrap().change_type,
        FstChangeType::FstRebuilt
    );
    assert_eq!(observe_set(&set).arena_bytes, 0);
    assert!(set.contains(b"bb").unwrap());
}

#[test]
fn failed_map_insert_leaves_the_arena_as_it_was() {
    let map = IncrementalFstMap::new(None).unwrap();
    map.insert(b"a", 1).unwrap();
    fail_next_rebuilds(1);
    assert!(map.force_rebuild().is_err());
    let before = observe_map(&map);

    fail_next_rebuilds(1);
    assert!(map.insert(b"bb", 2).is_err());
    assert_eq!(
        observe_map(&map),
        before,
        "a failed insert must leave the arena as it found it"
    );

    assert_eq!(
        map.insert(b"bb", 2).unwrap().change_type,
        FstChangeType::FstRebuilt
    );
    assert_eq!(map.get(b"bb").unwrap(), Some(2));
}

#[test]
fn failed_set_remove_of_a_base_key_leaves_the_arena_as_it_was() {
    let set = IncrementalFstSet::new(None).unwrap();
    set.insert(b"a").unwrap();
    set.force_rebuild().unwrap(); // "a" is in the base
    set.insert(b"b").unwrap(); // a pending live entry
    fail_next_rebuilds(1);
    assert!(set.force_rebuild().is_err());
    let before = observe_set(&set);

    // The tombstone is a new arena entry; the failed rebuild must give its bytes back.
    fail_next_rebuilds(1);
    assert!(set.remove(b"a").is_err());
    assert_eq!(
        observe_set(&set),
        before,
        "a failed removal must leave the arena as it found it"
    );
    assert!(set.contains(b"a").unwrap());
}

#[test]
fn failed_map_remove_of_a_base_key_leaves_the_arena_as_it_was() {
    let map = IncrementalFstMap::new(None).unwrap();
    map.insert(b"a", 1).unwrap();
    map.force_rebuild().unwrap();
    map.insert(b"b", 2).unwrap();
    fail_next_rebuilds(1);
    assert!(map.force_rebuild().is_err());
    let before = observe_map(&map);

    fail_next_rebuilds(1);
    assert!(map.remove(b"a").is_err());
    assert_eq!(
        observe_map(&map),
        before,
        "a failed removal must leave the arena as it found it"
    );
    assert_eq!(map.get(b"a").unwrap(), Some(1));
}

#[test]
fn failed_map_override_restores_the_previous_value_in_place() {
    let map = IncrementalFstMap::new(None).unwrap();
    map.insert(b"a", 1).unwrap();
    map.force_rebuild().unwrap(); // base: a=1
    map.insert(b"a", 2).unwrap(); // pending live a=2
    fail_next_rebuilds(1);
    assert!(map.force_rebuild().is_err());
    let before = observe_map(&map);

    // Overriding the pending value rewrites its span in place. The failed rebuild must put
    // the previous value back.
    fail_next_rebuilds(1);
    assert!(map.insert(b"a", 3).is_err());
    assert_eq!(observe_map(&map), before);
    assert_eq!(map.get(b"a").unwrap(), Some(2));
}

#[test]
fn failed_set_remove_cancelling_a_pending_insert_restores_it() {
    let set = IncrementalFstSet::new(None).unwrap();
    set.insert(b"a").unwrap();
    fail_next_rebuilds(1);
    assert!(set.force_rebuild().is_err());
    let before = observe_set(&set);

    // Removing a pending live key cancels its span without appending; the undo restores it.
    fail_next_rebuilds(1);
    assert!(set.remove(b"a").is_err());
    assert_eq!(observe_set(&set), before);
    assert!(set.contains(b"a").unwrap());
}

#[test]
fn failed_map_resurrection_restores_the_tombstone() {
    let map = IncrementalFstMap::new(None).unwrap();
    for key in ["a", "b", "c", "d", "e", "f", "g", "h", "i", "j"] {
        map.insert(key.as_bytes(), 1).unwrap();
    }
    map.force_rebuild().unwrap(); // ten base keys, so one tombstone stays under the ratio
    map.remove(b"a").unwrap(); // pending tombstone
    fail_next_rebuilds(1);
    assert!(map.force_rebuild().is_err());
    let before = observe_map(&map);

    // Re-inserting the base value cancels the tombstone; the failed rebuild must restore it.
    fail_next_rebuilds(1);
    assert!(map.insert(b"a", 1).is_err());
    assert_eq!(observe_map(&map), before);
    assert_eq!(map.get(b"a").unwrap(), None);
}
