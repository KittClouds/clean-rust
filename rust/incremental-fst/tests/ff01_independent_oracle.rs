//! FFQ-01 independent logical verification over the admitted key domain.
//!
//! `v02_differential.rs` checks both containers against `BTreeSet` and `BTreeMap`, on short
//! keys drawn from six letters. This file widens the domain to the production envelope:
//! arbitrary bytes, keys up to 256 bytes, UTF-8 text, the full `u64` value range, bulk
//! ingestion up to 4,096 operations per call, and automaton search over arbitrary bytes.
//!
//! Every step is compared with the model. Change types follow the documented contract:
//! `NoChange` exactly when the logical state already agreed with the request.

use incremental_fst::fst::automaton::Automaton;
use incremental_fst::{FstChangeType, FstConfigOptions, IncrementalFstMap, IncrementalFstSet};
use std::collections::{BTreeMap, BTreeSet};

const MAX_KEY: usize = 256;
const BULK_CAP: usize = 4_096;
const UTF8_SAMPLES: [&str; 5] = ["café", "naïve", "日本語", "мир", "🦀 crab"];
const SEEDS: [u64; 3] = [11, 23, 37];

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

/// Matches every key that begins with a byte prefix. Unlike `fst::automaton::Str`, it accepts
/// arbitrary bytes, which the admitted key domain requires.
#[derive(Clone)]
struct BytePrefix(Vec<u8>);

impl Automaton for BytePrefix {
    type State = Option<usize>;

    fn start(&self) -> Option<usize> {
        Some(0)
    }

    fn is_match(&self, state: &Option<usize>) -> bool {
        matches!(state, Some(n) if *n == self.0.len())
    }

    fn can_match(&self, state: &Option<usize>) -> bool {
        state.is_some()
    }

    fn will_always_match(&self, state: &Option<usize>) -> bool {
        self.is_match(state)
    }

    fn accept(&self, state: &Option<usize>, byte: u8) -> Option<usize> {
        match *state {
            Some(n) if n < self.0.len() && self.0[n] == byte => Some(n + 1),
            Some(n) if n == self.0.len() => Some(n),
            _ => None,
        }
    }
}

/// A key from across the admitted domain: empty, boundary lengths, UTF-8 text, short keys
/// that collide and share prefixes, and arbitrary bytes.
fn random_key(rng: &mut XorShift) -> Vec<u8> {
    match rng.below(10) {
        0 => Vec::new(),
        1 => vec![rng.below(256) as u8; MAX_KEY],
        2 => (0..MAX_KEY - 1).map(|_| rng.below(256) as u8).collect(),
        3 => UTF8_SAMPLES[rng.below(UTF8_SAMPLES.len() as u64) as usize]
            .as_bytes()
            .to_vec(),
        4 | 5 => (0..1 + rng.below(4))
            .map(|_| b'a' + rng.below(3) as u8)
            .collect(),
        _ => (0..1 + rng.below(MAX_KEY as u64))
            .map(|_| rng.below(256) as u8)
            .collect(),
    }
}

/// Values across the full `u64` range, weighted toward the edges.
fn random_value(rng: &mut XorShift) -> u64 {
    match rng.below(5) {
        0 => 0,
        1 => u64::MAX,
        2 => 1 << 63,
        3 => (1u64 << 32) + rng.below(4),
        _ => rng.next(),
    }
}

/// A prefix that is often a real key's prefix, so searches return hits as well as misses.
fn random_prefix(rng: &mut XorShift, keys: &BTreeSet<Vec<u8>>) -> Vec<u8> {
    let base = if keys.is_empty() || rng.below(4) == 0 {
        random_key(rng)
    } else {
        keys.iter()
            .nth(rng.below(keys.len() as u64) as usize)
            .unwrap()
            .clone()
    };
    let cut = rng.below(base.len() as u64 + 1) as usize;
    base[..cut.min(4)].to_vec()
}

fn options() -> Option<FstConfigOptions> {
    Some(FstConfigOptions::new().with_rebuild_adds_count(64))
}

#[test]
fn set_matches_btreeset_over_the_admitted_domain() {
    for seed in SEEDS {
        let mut rng = XorShift(seed);
        let mut set = IncrementalFstSet::new(options()).unwrap();
        let mut model: BTreeSet<Vec<u8>> = BTreeSet::new();

        for step in 0..2_000 {
            match rng.below(100) {
                0..=39 => {
                    let key = random_key(&mut rng);
                    let outcome = set.insert(key.clone()).unwrap();
                    let fresh = model.insert(key);
                    assert_eq!(
                        matches!(outcome.change_type, FstChangeType::NoChange),
                        !fresh,
                        "seed {seed} step {step}: insert change type"
                    );
                }
                40..=69 => {
                    let key = if !model.is_empty() && rng.below(2) == 0 {
                        model
                            .iter()
                            .nth(rng.below(model.len() as u64) as usize)
                            .unwrap()
                            .clone()
                    } else {
                        random_key(&mut rng)
                    };
                    let outcome = set.remove(&key).unwrap();
                    let present = model.remove(&key);
                    assert_eq!(
                        matches!(outcome.change_type, FstChangeType::NoChange),
                        !present,
                        "seed {seed} step {step}: remove change type"
                    );
                }
                70..=79 => {
                    let batch: Vec<Vec<u8>> = (0..1 + rng.below(128))
                        .map(|_| random_key(&mut rng))
                        .collect();
                    set.bulk_insert(batch.iter().cloned()).unwrap();
                    model.extend(batch);
                }
                80..=84 => {
                    set.force_rebuild().unwrap();
                }
                85..=87 => {
                    let checkpoint = set.checkpoint();
                    set = IncrementalFstSet::from_checkpoint(checkpoint, options()).unwrap();
                }
                _ => {
                    let prefix = random_prefix(&mut rng, &model);
                    let got = set.search(BytePrefix(prefix.clone())).unwrap();
                    let want: Vec<Vec<u8>> = model
                        .iter()
                        .filter(|key| key.starts_with(&prefix))
                        .cloned()
                        .collect();
                    assert_eq!(got, want, "seed {seed} step {step}: search {prefix:?}");
                }
            }

            let probe = random_key(&mut rng);
            assert_eq!(
                set.contains(&probe).unwrap(),
                model.contains(&probe),
                "seed {seed} step {step}: contains"
            );
            assert_eq!(
                set.len().unwrap(),
                model.len(),
                "seed {seed} step {step}: len"
            );
            if step % 250 == 0 {
                let got: Vec<Vec<u8>> = set.stream().unwrap().collect();
                let want: Vec<Vec<u8>> = model.iter().cloned().collect();
                assert_eq!(got, want, "seed {seed} step {step}: enumeration");
            }
        }
    }
}

#[test]
fn map_matches_btreemap_over_the_full_u64_value_range() {
    for seed in SEEDS {
        let mut rng = XorShift(seed);
        let mut map = IncrementalFstMap::new(options()).unwrap();
        let mut model: BTreeMap<Vec<u8>, u64> = BTreeMap::new();

        for step in 0..2_000 {
            match rng.below(100) {
                0..=39 => {
                    let key = random_key(&mut rng);
                    let value = random_value(&mut rng);
                    let outcome = map.insert(key.clone(), value).unwrap();
                    let unchanged = model.get(&key) == Some(&value);
                    assert_eq!(
                        matches!(outcome.change_type, FstChangeType::NoChange),
                        unchanged,
                        "seed {seed} step {step}: insert change type"
                    );
                    model.insert(key, value);
                }
                40..=59 => {
                    let key = if !model.is_empty() && rng.below(2) == 0 {
                        model
                            .keys()
                            .nth(rng.below(model.len() as u64) as usize)
                            .unwrap()
                            .clone()
                    } else {
                        random_key(&mut rng)
                    };
                    let outcome = map.remove(&key).unwrap();
                    let present = model.remove(&key).is_some();
                    assert_eq!(
                        matches!(outcome.change_type, FstChangeType::NoChange),
                        !present,
                        "seed {seed} step {step}: remove change type"
                    );
                }
                60..=69 => {
                    // Deduplicated through a BTreeMap, so no key repeats inside one call.
                    let batch: BTreeMap<Vec<u8>, u64> = (0..1 + rng.below(128))
                        .map(|_| (random_key(&mut rng), random_value(&mut rng)))
                        .collect();
                    map.bulk_insert(batch.iter().map(|(k, v)| (k.clone(), *v)))
                        .unwrap();
                    model.extend(batch);
                }
                70..=71 => {
                    map.force_rebuild().unwrap();
                }
                72..=73 => {
                    let checkpoint = map.checkpoint();
                    map = IncrementalFstMap::from_checkpoint(checkpoint, options()).unwrap();
                }
                _ => {
                    let keys: BTreeSet<Vec<u8>> = model.keys().cloned().collect();
                    let prefix = random_prefix(&mut rng, &keys);
                    let got = map.search(BytePrefix(prefix.clone())).unwrap();
                    let want: Vec<(Vec<u8>, u64)> = model
                        .iter()
                        .filter(|(key, _)| key.starts_with(&prefix))
                        .map(|(k, v)| (k.clone(), *v))
                        .collect();
                    assert_eq!(got, want, "seed {seed} step {step}: search {prefix:?}");
                }
            }

            let probe = random_key(&mut rng);
            assert_eq!(
                map.get(&probe).unwrap(),
                model.get(&probe).copied(),
                "seed {seed} step {step}: get"
            );
            assert_eq!(
                map.len().unwrap(),
                model.len(),
                "seed {seed} step {step}: len"
            );
            if step % 250 == 0 {
                let got: Vec<(Vec<u8>, u64)> = map.stream().unwrap().collect();
                let want: Vec<(Vec<u8>, u64)> =
                    model.iter().map(|(k, v)| (k.clone(), *v)).collect();
                assert_eq!(got, want, "seed {seed} step {step}: enumeration");
            }
        }
    }
}

#[test]
fn bulk_ingestion_at_the_4096_operation_cap_matches_the_model() {
    let mut rng = XorShift(91);
    let set = IncrementalFstSet::new(options()).unwrap();
    let map = IncrementalFstMap::new(options()).unwrap();
    let mut model_set: BTreeSet<Vec<u8>> = BTreeSet::new();
    let mut model_map: BTreeMap<Vec<u8>, u64> = BTreeMap::new();

    for round in 0..3 {
        let keys: BTreeSet<Vec<u8>> = (0..BULK_CAP).map(|_| random_key(&mut rng)).collect();
        assert!(keys.len() <= BULK_CAP);

        set.bulk_insert(keys.iter().cloned()).unwrap();
        model_set.extend(keys.iter().cloned());

        let entries: BTreeMap<Vec<u8>, u64> = keys
            .iter()
            .cloned()
            .map(|k| {
                let v = random_value(&mut rng);
                (k, v)
            })
            .collect();
        map.bulk_insert(entries.iter().map(|(k, v)| (k.clone(), *v)))
            .unwrap();
        model_map.extend(entries);

        assert_eq!(
            set.len().unwrap(),
            model_set.len(),
            "round {round}: set len"
        );
        assert_eq!(
            map.len().unwrap(),
            model_map.len(),
            "round {round}: map len"
        );
        let got: Vec<Vec<u8>> = set.stream().unwrap().collect();
        let want: Vec<Vec<u8>> = model_set.iter().cloned().collect();
        assert_eq!(got, want, "round {round}: set enumeration");
        let got: Vec<(Vec<u8>, u64)> = map.stream().unwrap().collect();
        let want: Vec<(Vec<u8>, u64)> = model_map.iter().map(|(k, v)| (k.clone(), *v)).collect();
        assert_eq!(got, want, "round {round}: map enumeration");
    }
}

#[test]
fn longest_admitted_key_round_trips_through_rebuild_checkpoint_and_search() {
    let key: Vec<u8> = (0..MAX_KEY).map(|i| (i * 131 % 256) as u8).collect();

    let set = IncrementalFstSet::new(options()).unwrap();
    set.insert(key.clone()).unwrap();
    assert!(set.contains(&key).unwrap());
    set.force_rebuild().unwrap();
    assert!(set.contains(&key).unwrap());

    let restored = IncrementalFstSet::from_checkpoint(set.checkpoint(), options()).unwrap();
    assert!(restored.contains(&key).unwrap());
    assert_eq!(
        restored.search(BytePrefix(key[..200].to_vec())).unwrap(),
        vec![key.clone()]
    );

    let map = IncrementalFstMap::new(options()).unwrap();
    map.insert(key.clone(), u64::MAX).unwrap();
    map.force_rebuild().unwrap();
    assert_eq!(map.get(&key).unwrap(), Some(u64::MAX));
}
