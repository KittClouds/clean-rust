//! Differential tests: fixed-seed random traces against `BTreeSet` and `BTreeMap`.
//!
//! After every step the container must agree with the model on membership, length and
//! order. The base-relative invariant is also checked: every buffer entry must be necessary.
//! A live entry must differ from the base; a tombstone must shadow a key the base holds.
//! Traces mix mutations, forced rebuilds, bulk loads and checkpoint round trips.

use incremental_fst::{FstChangeType, FstConfigOptions, IncrementalFstMap, IncrementalFstSet};
use std::collections::{BTreeMap, BTreeSet};

struct XorShift(u64);

impl XorShift {
    fn next(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }

    fn below(&mut self, bound: u64) -> u64 {
        self.next() % bound
    }
}

/// Short keys over a small alphabet, so collisions, empty keys and prefixes all occur.
fn random_key(rng: &mut XorShift) -> Vec<u8> {
    let len = rng.below(4) as usize;
    (0..len).map(|_| b'a' + rng.below(6) as u8).collect()
}

fn set_options() -> Option<FstConfigOptions> {
    Some(
        FstConfigOptions::new()
            .with_rebuild_adds_count(12)
            .with_rebuild_dels_ratio(0.25),
    )
}

fn map_options() -> Option<FstConfigOptions> {
    set_options()
}

fn assert_set_is_minimal(set: &IncrementalFstSet) {
    let checkpoint = set.checkpoint();
    let base = fst::Set::new(checkpoint.base_bytes()).expect("base is a valid fst set");
    for (key, is_tombstone) in checkpoint.buffer().iter_raw() {
        let in_base = base.contains(key);
        if is_tombstone {
            assert!(in_base, "tombstone for {key:?} shadows nothing");
        } else {
            assert!(!in_base, "live entry {key:?} duplicates the base");
        }
    }
}

fn assert_map_is_minimal(map: &IncrementalFstMap) {
    let checkpoint = map.checkpoint();
    let base = fst::Map::new(checkpoint.base_bytes()).expect("base is a valid fst map");
    for (key, value) in checkpoint.buffer().iter_raw() {
        match value {
            None => assert!(base.contains_key(key), "tombstone for {key:?} shadows nothing"),
            Some(value) => assert_ne!(
                base.get(key),
                Some(value),
                "live entry {key:?} duplicates the base"
            ),
        }
    }
}

#[test]
fn set_matches_btreeset_through_mutations_rebuilds_and_restores() {
    for seed in [1u64, 7, 42, 0xDEAD_BEEF, 0x1234_5678_9ABC_DEF0] {
        let mut rng = XorShift(seed);
        let mut set = IncrementalFstSet::new(set_options()).unwrap();
        let mut model: BTreeSet<Vec<u8>> = BTreeSet::new();

        for step in 0..3_000 {
            match rng.below(100) {
                0..=39 => {
                    let key = random_key(&mut rng);
                    let expect_change = model.insert(key.clone());
                    let outcome = set.insert(key.clone()).unwrap();
                    assert_eq!(
                        outcome.change_type != FstChangeType::NoChange,
                        expect_change,
                        "seed {seed} step {step}: insert {key:?}"
                    );
                }
                40..=74 => {
                    let key = random_key(&mut rng);
                    let expect_change = model.remove(&key);
                    let outcome = set.remove(&key).unwrap();
                    assert_eq!(
                        outcome.change_type != FstChangeType::NoChange,
                        expect_change,
                        "seed {seed} step {step}: remove {key:?}"
                    );
                }
                75..=79 => {
                    set.force_rebuild().unwrap();
                }
                80..=87 => {
                    let keys: Vec<Vec<u8>> =
                        (0..rng.below(6)).map(|_| random_key(&mut rng)).collect();
                    let mut expect_any = false;
                    for key in &keys {
                        expect_any |= model.insert(key.clone());
                    }
                    let outcome = set.bulk_insert(keys).unwrap();
                    assert_eq!(
                        outcome.change_type != FstChangeType::NoChange,
                        expect_any,
                        "seed {seed} step {step}: bulk insert"
                    );
                    set.finish_bulk_operations_and_rebuild_if_needed().unwrap();
                }
                _ => {
                    let checkpoint = set.checkpoint();
                    set = IncrementalFstSet::from_checkpoint(checkpoint, set_options()).unwrap();
                }
            }

            assert_eq!(set.len().unwrap(), model.len(), "seed {seed} step {step}: len");
            let streamed: Vec<Vec<u8>> = set.stream().unwrap().collect();
            let expected: Vec<Vec<u8>> = model.iter().cloned().collect();
            assert_eq!(streamed, expected, "seed {seed} step {step}: stream order");
            for _ in 0..3 {
                let probe = random_key(&mut rng);
                assert_eq!(
                    set.contains(&probe).unwrap(),
                    model.contains(&probe),
                    "seed {seed} step {step}: contains {probe:?}"
                );
            }
            assert_set_is_minimal(&set);
        }
    }
}

#[test]
fn map_matches_btreemap_through_mutations_rebuilds_and_restores() {
    for seed in [3u64, 11, 99, 0xCAFE_F00D, 0x0BAD_C0DE_0000_0001] {
        let mut rng = XorShift(seed);
        let mut map = IncrementalFstMap::new(map_options()).unwrap();
        let mut model: BTreeMap<Vec<u8>, u64> = BTreeMap::new();

        for step in 0..3_000 {
            match rng.below(100) {
                0..=39 => {
                    let key = random_key(&mut rng);
                    let value = rng.below(4);
                    let expect_change = model.get(&key) != Some(&value);
                    model.insert(key.clone(), value);
                    let outcome = map.insert(key.clone(), value).unwrap();
                    assert_eq!(
                        outcome.change_type != FstChangeType::NoChange,
                        expect_change,
                        "seed {seed} step {step}: insert {key:?}={value}"
                    );
                }
                40..=74 => {
                    let key = random_key(&mut rng);
                    let expect_change = model.remove(&key).is_some();
                    let outcome = map.remove(&key).unwrap();
                    assert_eq!(
                        outcome.change_type != FstChangeType::NoChange,
                        expect_change,
                        "seed {seed} step {step}: remove {key:?}"
                    );
                }
                75..=79 => {
                    map.force_rebuild().unwrap();
                }
                80..=87 => {
                    let entries: Vec<(Vec<u8>, u64)> = (0..rng.below(6))
                        .map(|_| (random_key(&mut rng), rng.below(4)))
                        .collect();
                    let mut expect_any = false;
                    for (key, value) in &entries {
                        expect_any |= model.get(key) != Some(value);
                        model.insert(key.clone(), *value);
                    }
                    let outcome = map.bulk_insert(entries).unwrap();
                    assert_eq!(
                        outcome.change_type != FstChangeType::NoChange,
                        expect_any,
                        "seed {seed} step {step}: bulk insert"
                    );
                    map.finish_bulk_operations_and_rebuild_if_needed().unwrap();
                }
                _ => {
                    let checkpoint = map.checkpoint();
                    map = IncrementalFstMap::from_checkpoint(checkpoint, map_options()).unwrap();
                }
            }

            assert_eq!(map.len().unwrap(), model.len(), "seed {seed} step {step}: len");
            let streamed: Vec<(Vec<u8>, u64)> = map.stream().unwrap().collect();
            let expected: Vec<(Vec<u8>, u64)> =
                model.iter().map(|(k, v)| (k.clone(), *v)).collect();
            assert_eq!(streamed, expected, "seed {seed} step {step}: stream order");
            for _ in 0..3 {
                let probe = random_key(&mut rng);
                assert_eq!(
                    map.get(&probe).unwrap(),
                    model.get(&probe).copied(),
                    "seed {seed} step {step}: get {probe:?}"
                );
            }
            assert_map_is_minimal(&map);
        }
    }
}

#[test]
fn metrics_account_for_every_mutation() {
    let mut rng = XorShift(0xACE);
    let set = IncrementalFstSet::new(set_options()).unwrap();
    let mut attempts = 0usize;
    for _ in 0..500 {
        let key = random_key(&mut rng);
        attempts += 1;
        if rng.below(2) == 0 {
            set.insert(key).unwrap();
        } else {
            set.remove(&key).unwrap();
        }
    }
    let metrics = set.get_metrics().unwrap();
    assert_eq!(
        metrics.logical_mutations + metrics.noop_mutations,
        attempts,
        "every mutation is either committed or a no-op"
    );
    assert_eq!(metrics.failed_rebuilds, 0);
    // Coverage: the trace must actually exercise rebuilds and cancellations.
    assert!(metrics.num_rebuilds > 0, "trace never rebuilt");
    assert!(metrics.cancelled_entries > 0, "trace never cancelled an entry");
}
