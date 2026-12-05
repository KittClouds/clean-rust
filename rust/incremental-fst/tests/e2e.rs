//! End-to-end tests for the incremental FST set and map.
//!
//! These treat the crate as a black box: build state through the public API, compare it
//! with an in-memory `BTreeSet`/`BTreeMap` model, fold buffers back with rebuilds, and
//! round-trip the persisted bytes and buffer snapshots.

use std::collections::{BTreeMap, BTreeSet};
use std::time::Duration;

#[cfg(feature = "mmap")]
use std::time::{SystemTime, UNIX_EPOCH};

use fst::{Automaton, Streamer};

use incremental_fst::{
    CompactArenaMap, CompactArenaSet, FstChangeType, FstConfigOptions, IncrementalFstError,
    IncrementalFstMap, IncrementalFstSet,
};

fn set_with_options(options: FstConfigOptions) -> IncrementalFstSet {
    IncrementalFstSet::new(Some(options)).expect("build set")
}

fn map_with_options(options: FstConfigOptions) -> IncrementalFstMap {
    IncrementalFstMap::new(Some(options)).expect("build map")
}

fn set_keys(set: &IncrementalFstSet) -> Vec<Vec<u8>> {
    set.stream().expect("stream").collect()
}

fn map_entries(map: &IncrementalFstMap) -> Vec<(Vec<u8>, u64)> {
    map.stream().expect("stream").collect()
}

fn model_keys(set: &BTreeSet<Vec<u8>>) -> Vec<Vec<u8>> {
    set.iter().cloned().collect()
}

fn model_entries(map: &BTreeMap<Vec<u8>, u64>) -> Vec<(Vec<u8>, u64)> {
    map.iter().map(|(k, v)| (k.clone(), *v)).collect()
}

fn persisted_set_keys(bytes: Vec<u8>) -> Vec<Vec<u8>> {
    let set = fst::Set::new(bytes).expect("valid fst set");
    let mut stream = set.stream();
    let mut keys = Vec::new();
    while let Some(key) = stream.next() {
        keys.push(key.to_vec());
    }
    keys
}

fn persisted_map_entries(bytes: Vec<u8>) -> Vec<(Vec<u8>, u64)> {
    let map = fst::Map::new(bytes).expect("valid fst map");
    let mut stream = map.stream();
    let mut entries = Vec::new();
    while let Some((key, value)) = stream.next() {
        entries.push((key.to_vec(), value));
    }
    entries
}

#[test]
fn set_insert_contains_remove_and_rebuild() {
    // A high delete ratio keeps removals in the buffer while the add threshold is low
    // enough to exercise an automatic rebuild.
    let set = set_with_options(
        FstConfigOptions::new()
            .with_rebuild_adds_count(4)
            .with_rebuild_dels_ratio(10.0),
    );

    assert!(set.is_empty().unwrap());
    assert_eq!(set.len().unwrap(), 0);

    assert_eq!(
        set.insert(b"apple".to_vec()).unwrap().change_type,
        FstChangeType::BuffersModified
    );
    assert_eq!(
        set.insert(b"banana".to_vec()).unwrap().change_type,
        FstChangeType::BuffersModified
    );
    assert!(set.contains(b"apple").unwrap());
    assert!(!set.contains(b"cherry").unwrap());
    assert_eq!(set.len().unwrap(), 2);

    // Duplicates only touch the buffer's view, so they are a no-op.
    assert_eq!(
        set.insert(b"apple".to_vec()).unwrap().change_type,
        FstChangeType::NoChange
    );

    assert_eq!(
        set.insert(b"cherry".to_vec()).unwrap().change_type,
        FstChangeType::BuffersModified
    );
    // Fourth live entry trips the threshold.
    assert_eq!(
        set.insert(b"date".to_vec()).unwrap().change_type,
        FstChangeType::FstRebuilt
    );

    let metrics = set.get_metrics().unwrap();
    assert_eq!(metrics.num_rebuilds, 1);
    assert_eq!(metrics.persisted_keys_at_rebuild_sum, 0);
    assert_eq!(metrics.add_buffer_items_at_rebuild_sum, 4);

    // The buffer was folded in; removals now land in a fresh buffer.
    assert_eq!(set.buffers_snapshot().buffer().len_raw(), 0);
    assert!(set.contains(b"date").unwrap());

    set.remove(b"banana").unwrap();
    assert!(!set.contains(b"banana").unwrap());
    assert_eq!(set.len().unwrap(), 3);
    assert_eq!(
        set.remove(b"banana").unwrap().change_type,
        FstChangeType::NoChange
    );

    assert_eq!(
        set.force_rebuild().unwrap().change_type,
        FstChangeType::FstRebuilt
    );
    assert_eq!(
        set_keys(&set),
        vec![b"apple".to_vec(), b"cherry".to_vec(), b"date".to_vec()]
    );
}

#[test]
fn set_tombstone_shadows_persisted_key_until_rebuild() {
    let set = set_with_options(FstConfigOptions::new().with_rebuild_dels_ratio(10.0));
    set.bulk_insert(vec![b"a".to_vec(), b"b".to_vec(), b"c".to_vec()])
        .unwrap();
    assert_eq!(
        set.finish_bulk_operations_and_rebuild_if_needed()
            .unwrap()
            .change_type,
        FstChangeType::BuffersModified
    );
    assert_eq!(
        set.force_rebuild().unwrap().change_type,
        FstChangeType::FstRebuilt
    );
    assert_eq!(set.buffers_snapshot().buffer().len_raw(), 0);

    // `b` is now in the persisted FST, so the removal can only be a tombstone.
    set.remove(b"b").unwrap();
    assert!(!set.contains(b"b").unwrap());
    assert_eq!(set_keys(&set), vec![b"a".to_vec(), b"c".to_vec()]);
    assert_eq!(set.buffers_snapshot().buffer().len_raw(), 1);
    assert_eq!(
        set.buffers_snapshot().buffer().get_status(b"b"),
        Some(false)
    );

    // Fold the tombstone in; the key disappears from the persisted bytes too.
    set.force_rebuild().unwrap();
    assert_eq!(set.buffers_snapshot().buffer().len_raw(), 0);
    assert!(!set.contains(b"b").unwrap());

    let persisted_keys = persisted_set_keys(set.persisted_fst_as_bytes());
    assert_eq!(persisted_keys, vec![b"a".to_vec(), b"c".to_vec()]);
}

#[test]
fn set_delete_ratio_triggers_rebuild() {
    let set = set_with_options(
        FstConfigOptions::new()
            .with_rebuild_adds_count(1_000)
            .with_rebuild_dels_ratio(0.3),
    );
    for key in [b"a", b"b", b"c", b"d"] {
        set.insert(key.to_vec()).unwrap();
    }
    set.force_rebuild().unwrap();

    // 1 of 4 persisted keys is below the 0.3 ratio.
    set.remove(b"a").unwrap();
    assert_eq!(set.get_metrics().unwrap().num_rebuilds, 1);
    // 2 of 4 reaches it, so the tombstone is folded in.
    set.remove(b"b").unwrap();
    assert_eq!(set.get_metrics().unwrap().num_rebuilds, 2);
    assert_eq!(set.buffers_snapshot().buffer().len_raw(), 0);
    assert_eq!(set_keys(&set), vec![b"c".to_vec(), b"d".to_vec()]);
}

#[test]
fn set_stream_merges_persisted_and_buffered_keys_in_order() {
    let set = set_with_options(FstConfigOptions::new().with_rebuild_dels_ratio(10.0));
    set.bulk_insert([b"b".to_vec(), b"d".to_vec(), b"f".to_vec(), b"h".to_vec()])
        .unwrap();
    set.force_rebuild().unwrap();

    // Interleave inserts and a tombstone that sits between persisted keys.
    set.insert(b"a".to_vec()).unwrap();
    set.insert(b"e".to_vec()).unwrap();
    set.remove(b"d").unwrap();
    set.insert(b"i".to_vec()).unwrap();

    assert_eq!(
        set_keys(&set),
        vec![
            b"a".to_vec(),
            b"b".to_vec(),
            b"e".to_vec(),
            b"f".to_vec(),
            b"h".to_vec(),
            b"i".to_vec()
        ]
    );

    // Streaming twice must agree; the first stream has been dropped by now.
    assert_eq!(set_keys(&set), set_keys(&set));
    assert_eq!(set.len().unwrap(), 6);
}

#[test]
fn set_persistence_round_trip_with_pending_buffer() {
    let set = set_with_options(FstConfigOptions::new().with_rebuild_dels_ratio(10.0));
    set.bulk_insert(vec![b"alpha".to_vec(), b"beta".to_vec(), b"gamma".to_vec()])
        .unwrap();
    set.force_rebuild().unwrap();

    // Leave the buffer non-empty on purpose.
    set.insert(b"delta".to_vec()).unwrap();
    set.remove(b"beta").unwrap();

    let bytes = set.persisted_fst_as_bytes();
    let snapshot = set.buffers_snapshot();
    let expected = set_keys(&set);

    let restored = IncrementalFstSet::from_data(
        Some(bytes),
        Some(FstConfigOptions::new().with_initial_buffer(snapshot.into_buffer())),
    )
    .expect("restore set");

    assert_eq!(set_keys(&restored), expected);
    assert_eq!(restored.len().unwrap(), 3);
    assert!(restored.contains(b"delta").unwrap());
    assert!(!restored.contains(b"beta").unwrap());

    // The restored pending buffer still rebuilt correctly.
    restored.force_rebuild().unwrap();
    assert_eq!(set_keys(&restored), expected);
}

#[cfg(feature = "serde")]
#[test]
fn set_snapshot_serde_round_trip() {
    let mut buffer = CompactArenaSet::new();
    buffer.insert(b"one");
    buffer.insert(b"two");
    buffer.remove(b"gone");

    let snapshot = incremental_fst::SetBufferSnapshot::new(buffer);
    let json = serde_json::to_string(&snapshot).expect("serialize snapshot");
    let decoded: incremental_fst::SetBufferSnapshot =
        serde_json::from_str(&json).expect("deserialize snapshot");
    assert_eq!(decoded, snapshot);

    let buffer = decoded.into_buffer();
    assert!(buffer.contains(b"one"));
    assert!(buffer.contains(b"two"));
    assert_eq!(buffer.get_status(b"gone"), Some(false));
    assert_eq!(buffer.len(), 2);
}

#[test]
fn set_search_sees_persisted_and_buffered_keys_and_hides_tombstones() {
    use fst::automaton::Str;

    let set = set_with_options(FstConfigOptions::new().with_rebuild_dels_ratio(10.0));
    set.bulk_insert(vec![
        b"apple".to_vec(),
        b"app".to_vec(),
        b"banana".to_vec(),
        b"avocado".to_vec(),
    ])
    .unwrap();
    set.force_rebuild().unwrap();

    set.insert(b"apricot".to_vec()).unwrap();
    set.remove(b"app").unwrap();

    let matches = set.search(Str::new("ap").starts_with()).unwrap();
    assert_eq!(
        matches,
        vec![b"apple".to_vec(), b"apricot".to_vec()],
        "buffered insert matched, tombstoned persisted key hidden"
    );

    let matches = set.search(Str::new("avocado")).unwrap();
    assert_eq!(matches, vec![b"avocado".to_vec()]);
}

#[test]
fn map_insert_update_remove_and_rebuild() {
    let map = map_with_options(
        FstConfigOptions::new()
            .with_rebuild_adds_count(3)
            .with_rebuild_dels_ratio(10.0),
    );

    assert_eq!(
        map.insert(b"a".to_vec(), 1).unwrap().change_type,
        FstChangeType::BuffersModified
    );
    assert_eq!(
        map.insert(b"a".to_vec(), 1).unwrap().change_type,
        FstChangeType::NoChange
    );
    assert_eq!(
        map.insert(b"a".to_vec(), 2).unwrap().change_type,
        FstChangeType::BuffersModified
    );
    map.insert(b"b".to_vec(), 20).unwrap();
    assert_eq!(
        map.insert(b"c".to_vec(), 30).unwrap().change_type,
        FstChangeType::FstRebuilt
    );

    assert_eq!(map.get(b"a").unwrap(), Some(2));
    assert_eq!(map.get(b"b").unwrap(), Some(20));
    assert_eq!(map.get(b"missing").unwrap(), None);
    assert!(map.contains_key(b"c").unwrap());
    assert_eq!(map.len().unwrap(), 3);

    // Update a persisted value through the buffer, then fold it in.
    map.insert(b"a".to_vec(), 7).unwrap();
    assert_eq!(map.get(b"a").unwrap(), Some(7));
    map.force_rebuild().unwrap();
    assert_eq!(map.get(b"a").unwrap(), Some(7));

    let persisted = fst::Map::new(map.persisted_fst_as_bytes()).expect("valid fst map");
    assert_eq!(persisted.get(b"a"), Some(7));
    assert_eq!(persisted.get(b"b"), Some(20));

    map.remove(b"b").unwrap();
    assert_eq!(map.get(b"b").unwrap(), None);
    assert_eq!(
        map_entries(&map),
        vec![(b"a".to_vec(), 7), (b"c".to_vec(), 30)]
    );

    map.force_rebuild().unwrap();
    let persisted = fst::Map::new(map.persisted_fst_as_bytes()).expect("valid fst map");
    assert_eq!(persisted.get(b"b"), None);
}

#[test]
fn map_persistence_round_trip_with_pending_buffer() {
    let map = map_with_options(FstConfigOptions::new().with_rebuild_dels_ratio(10.0));
    map.bulk_insert(vec![
        (b"one".to_vec(), 1),
        (b"two".to_vec(), 2),
        (b"three".to_vec(), 3),
    ])
    .unwrap();
    map.force_rebuild().unwrap();

    map.insert(b"four".to_vec(), 4).unwrap();
    map.insert(b"two".to_vec(), 22).unwrap();
    map.remove(b"three").unwrap();

    let bytes = map.persisted_fst_as_bytes();
    let snapshot = map.buffers_snapshot();
    let expected = map_entries(&map);

    let restored = IncrementalFstMap::from_data(
        Some(bytes),
        Some(FstConfigOptions::new().with_initial_map_buffer(snapshot.into_buffer())),
    )
    .expect("restore map");

    assert_eq!(map_entries(&restored), expected);
    assert_eq!(restored.get(b"two").unwrap(), Some(22));
    assert_eq!(restored.get(b"three").unwrap(), None);
    assert_eq!(restored.len().unwrap(), 3);

    restored.force_rebuild().unwrap();
    assert_eq!(map_entries(&restored), expected);
}

#[cfg(feature = "serde")]
#[test]
fn map_snapshot_serde_round_trip() {
    let mut buffer = CompactArenaMap::new();
    buffer.insert(b"one", 1);
    buffer.insert(b"two", 2);
    buffer.remove(b"gone");

    let snapshot = incremental_fst::MapBufferSnapshot::new(buffer);
    let json = serde_json::to_string(&snapshot).expect("serialize snapshot");
    let decoded: incremental_fst::MapBufferSnapshot =
        serde_json::from_str(&json).expect("deserialize snapshot");
    assert_eq!(decoded, snapshot);

    let buffer = decoded.into_buffer();
    assert_eq!(buffer.get(b"one"), Some(1));
    assert_eq!(buffer.get(b"two"), Some(2));
    assert_eq!(buffer.get_status(b"gone"), Some(None));
}

#[test]
fn map_search_merges_and_filters() {
    use fst::automaton::Str;

    let map = map_with_options(FstConfigOptions::new().with_rebuild_dels_ratio(10.0));
    map.bulk_insert(vec![
        (b"apple".to_vec(), 1),
        (b"app".to_vec(), 2),
        (b"banana".to_vec(), 3),
        (b"avocado".to_vec(), 4),
    ])
    .unwrap();
    map.force_rebuild().unwrap();

    map.insert(b"apricot".to_vec(), 5).unwrap();
    map.insert(b"apple".to_vec(), 10).unwrap();
    map.remove(b"app").unwrap();

    let matches = map.search(Str::new("ap").starts_with()).unwrap();
    assert_eq!(
        matches,
        vec![(b"apple".to_vec(), 10), (b"apricot".to_vec(), 5)]
    );

    let matches = map.search(Str::new("avocado")).unwrap();
    assert_eq!(matches, vec![(b"avocado".to_vec(), 4)]);
}

#[test]
fn from_data_rejects_invalid_fst_bytes() {
    let error = IncrementalFstSet::from_data(Some(vec![1, 2, 3, 4]), None)
        .err()
        .expect("invalid set bytes must be rejected");
    assert!(matches!(error, IncrementalFstError::Fst(_)));

    let error = IncrementalFstMap::from_data(Some(vec![1, 2, 3, 4]), None)
        .err()
        .expect("invalid map bytes must be rejected");
    assert!(matches!(error, IncrementalFstError::Fst(_)));
}

#[test]
fn constructors_reject_the_other_buffer_kind() {
    let error = IncrementalFstSet::new(Some(
        FstConfigOptions::new().with_initial_map_buffer(CompactArenaMap::new()),
    ))
    .err()
    .expect("a set must reject a map buffer");
    assert!(matches!(error, IncrementalFstError::WrongBufferKind));

    let error = IncrementalFstMap::new(Some(
        FstConfigOptions::new().with_initial_buffer(CompactArenaSet::new()),
    ))
    .err()
    .expect("a map must reject a set buffer");
    assert!(matches!(error, IncrementalFstError::WrongBufferKind));
}

#[test]
fn bulk_insert_never_rebuilds_until_finished() {
    let set = set_with_options(FstConfigOptions::new().with_rebuild_adds_count(2));
    let result = set
        .bulk_insert(vec![b"a".to_vec(), b"b".to_vec(), b"c".to_vec()])
        .unwrap();
    assert_eq!(result.change_type, FstChangeType::BuffersModified);
    assert_eq!(set.get_metrics().unwrap().num_rebuilds, 0);

    let result = set.finish_bulk_operations_and_rebuild_if_needed().unwrap();
    assert_eq!(result.change_type, FstChangeType::FstRebuilt);
    assert_eq!(set.get_metrics().unwrap().num_rebuilds, 1);
    assert_eq!(set.len().unwrap(), 3);

    // Nothing pending now.
    assert_eq!(
        set.finish_bulk_operations_and_rebuild_if_needed()
            .unwrap()
            .change_type,
        FstChangeType::NoChange
    );
}

#[test]
fn minimum_rebuild_interval_defers_then_allows() {
    let set = set_with_options(
        FstConfigOptions::new()
            .with_rebuild_adds_count(1)
            .with_min_rebuild_interval_ms(50),
    );

    assert_eq!(
        set.insert(b"a".to_vec()).unwrap().change_type,
        FstChangeType::FstRebuilt
    );
    // Inside the window: due, but deferred.
    assert_eq!(
        set.insert(b"b".to_vec()).unwrap().change_type,
        FstChangeType::BuffersModified
    );
    assert_eq!(set.get_metrics().unwrap().num_rebuilds, 1);

    std::thread::sleep(Duration::from_millis(80));

    // The deferred rebuild now runs; it carries both pending entries.
    assert_eq!(
        set.insert(b"c".to_vec()).unwrap().change_type,
        FstChangeType::FstRebuilt
    );
    assert_eq!(
        set_keys(&set),
        vec![b"a".to_vec(), b"b".to_vec(), b"c".to_vec()]
    );
    assert_eq!(set.buffers_snapshot().buffer().len_raw(), 0);
}

#[cfg(feature = "mmap")]
#[test]
fn mmap_round_trip() {
    let set = set_with_options(FstConfigOptions::new().with_rebuild_dels_ratio(10.0));
    set.bulk_insert(vec![b"aa".to_vec(), b"bb".to_vec(), b"cc".to_vec()])
        .unwrap();
    set.force_rebuild().unwrap();

    let path = std::env::temp_dir().join(format!(
        "incremental-fst-mmap-{}-{}.fst",
        std::process::id(),
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos()
    ));
    std::fs::write(&path, set.persisted_fst_as_bytes()).unwrap();

    let mapped = IncrementalFstSet::from_persisted_mmap(&path, None).expect("mmap set");
    let result = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        assert!(mapped.contains(b"aa").unwrap());
        assert!(!mapped.contains(b"zz").unwrap());
        assert_eq!(mapped.len().unwrap(), 3);
        mapped.insert(b"dd".to_vec()).unwrap();
        assert_eq!(
            set_keys(&mapped),
            vec![
                b"aa".to_vec(),
                b"bb".to_vec(),
                b"cc".to_vec(),
                b"dd".to_vec()
            ]
        );
        mapped.force_rebuild().unwrap();
        assert_eq!(mapped.len().unwrap(), 4);
    }));
    std::fs::remove_file(&path).ok();
    result.expect("mmap assertions");
}

/// Small deterministic generator; avoids pulling in `rand` just for tests.
struct Lcg(u64);

impl Lcg {
    fn new(seed: u64) -> Self {
        Self(seed)
    }

    fn next(&mut self) -> u64 {
        self.0 = self
            .0
            .wrapping_mul(6364136223846793005)
            .wrapping_add(1442695040888963407);
        self.0 >> 11
    }

    fn key(&mut self) -> Vec<u8> {
        let len = (self.next() % 4 + 1) as usize;
        (0..len).map(|_| b'a' + (self.next() % 5) as u8).collect()
    }
}

#[test]
fn randomized_set_matches_btreeset() {
    let set = set_with_options(
        FstConfigOptions::new()
            .with_rebuild_adds_count(32)
            .with_rebuild_dels_ratio(0.25),
    );
    let mut model = BTreeSet::new();
    let mut rng = Lcg::new(0x5EED_1234);

    for step in 0..3_000 {
        let roll = rng.next() % 100;
        let key = rng.key();

        if roll < 65 {
            set.insert(key.clone()).unwrap();
            model.insert(key.clone());
        } else if roll < 85 {
            set.remove(&key).unwrap();
            model.remove(&key);
        } else if roll < 90 {
            let extra: Vec<Vec<u8>> = (0..3).map(|_| rng.key()).collect();
            set.bulk_insert(extra.clone()).unwrap();
            for key in extra {
                model.insert(key);
            }
            set.finish_bulk_operations_and_rebuild_if_needed().unwrap();
        } else {
            assert_eq!(set.contains(&key).unwrap(), model.contains(&key));
        }

        assert_eq!(
            set.contains(&key).unwrap(),
            model.contains(&key),
            "membership diverged at step {step}"
        );
        assert_eq!(
            set.len().unwrap(),
            model.len(),
            "length diverged at step {step}"
        );

        if step % 400 == 0 {
            assert_eq!(
                set_keys(&set),
                model_keys(&model),
                "stream diverged at step {step}"
            );
        }
    }

    set.force_rebuild().unwrap();
    assert_eq!(set_keys(&set), model_keys(&model));
    assert_eq!(set.buffers_snapshot().buffer().len_raw(), 0);

    // The persisted bytes are a plain FST set holding exactly the model.
    let persisted_keys = persisted_set_keys(set.persisted_fst_as_bytes());
    assert_eq!(persisted_keys, model_keys(&model));
}

#[test]
fn randomized_map_matches_btreemap() {
    let map = map_with_options(
        FstConfigOptions::new()
            .with_rebuild_adds_count(32)
            .with_rebuild_dels_ratio(0.25),
    );
    let mut model = BTreeMap::new();
    let mut rng = Lcg::new(0xC0FF_EE00);

    for step in 0..3_000 {
        let roll = rng.next() % 100;
        let key = rng.key();

        if roll < 65 {
            let value = rng.next() % 1_000;
            map.insert(key.clone(), value).unwrap();
            model.insert(key.clone(), value);
        } else if roll < 85 {
            map.remove(&key).unwrap();
            model.remove(&key);
        } else if roll < 90 {
            let extra: Vec<(Vec<u8>, u64)> =
                (0..3).map(|_| (rng.key(), rng.next() % 1_000)).collect();
            map.bulk_insert(extra.clone()).unwrap();
            for (key, value) in extra {
                model.insert(key, value);
            }
            map.finish_bulk_operations_and_rebuild_if_needed().unwrap();
        } else {
            assert_eq!(map.get(&key).unwrap(), model.get(&key).copied());
        }

        assert_eq!(
            map.get(&key).unwrap(),
            model.get(&key).copied(),
            "value diverged at step {step}"
        );
        assert_eq!(
            map.len().unwrap(),
            model.len(),
            "length diverged at step {step}"
        );

        if step % 400 == 0 {
            assert_eq!(
                map_entries(&map),
                model_entries(&model),
                "stream diverged at step {step}"
            );
        }
    }

    map.force_rebuild().unwrap();
    assert_eq!(map_entries(&map), model_entries(&model));
    assert_eq!(map.buffers_snapshot().buffer().len_raw(), 0);

    let persisted_entries = persisted_map_entries(map.persisted_fst_as_bytes());
    assert_eq!(persisted_entries, model_entries(&model));
}

#[test]
fn empty_key_round_trips_through_buffer_and_fst() {
    let set = set_with_options(FstConfigOptions::new());
    set.insert(Vec::new()).unwrap();
    set.insert(b"a".to_vec()).unwrap();
    assert!(set.contains(b"").unwrap());
    assert_eq!(set_keys(&set), vec![Vec::new(), b"a".to_vec()]);

    set.force_rebuild().unwrap();
    assert_eq!(set_keys(&set), vec![Vec::new(), b"a".to_vec()]);
    assert!(set.contains(b"").unwrap());

    let map = map_with_options(FstConfigOptions::new());
    map.insert(Vec::new(), 9).unwrap();
    map.force_rebuild().unwrap();
    assert_eq!(map.get(b"").unwrap(), Some(9));
    assert_eq!(map_entries(&map), vec![(Vec::new(), 9)]);
}
