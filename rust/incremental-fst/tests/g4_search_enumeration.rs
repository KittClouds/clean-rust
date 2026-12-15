//! FFQ-07 gate FF-G4: search, enumeration and cardinality against the model.
//!
//! `ff01_independent_oracle.rs` checks search only with a byte-prefix automaton. This file adds
//! automaton shapes that behave differently from a prefix: match-all (the start state already
//! accepts), match-none (the start state cannot match, so the search must prune at once), and
//! unanchored substring matching, whose state carries enough trailing bytes to find a match that
//! starts in the middle of a key. Each search result is compared with the `BTreeSet` or
//! `BTreeMap` model filtered by the same rule. Equality in key order also rules out duplicates,
//! out-of-order results and tombstoned keys. Cardinality is checked by `len()` after every step
//! and by counting the stream periodically.
//!
//! Equality alone could pass vacuously if every substring query returned nothing. Each seed
//! therefore also requires substring queries that hit and queries that missed.

use incremental_fst::fst::automaton::Automaton;
use incremental_fst::{FstConfigOptions, IncrementalFstMap, IncrementalFstSet};
use std::collections::{BTreeMap, BTreeSet};

const MAX_KEY: usize = 256;
const SEEDS: [u64; 3] = [101, 211, 317];
const STEPS: usize = 1_500;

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

/// Matches every key. Its start state already accepts, so `will_always_match` holds.
#[derive(Clone)]
struct MatchAll;

impl Automaton for MatchAll {
    type State = ();

    fn start(&self) {}

    fn is_match(&self, _: &()) -> bool {
        true
    }

    fn can_match(&self, _: &()) -> bool {
        true
    }

    fn will_always_match(&self, _: &()) -> bool {
        true
    }

    fn accept(&self, _: &(), _: u8) {}
}

/// Matches no key. Its start state cannot match, so the search must return nothing.
#[derive(Clone)]
struct MatchNone;

impl Automaton for MatchNone {
    type State = ();

    fn start(&self) {}

    fn is_match(&self, _: &()) -> bool {
        false
    }

    fn can_match(&self, _: &()) -> bool {
        false
    }

    fn accept(&self, _: &(), _: u8) {}
}

#[derive(Clone, Debug, PartialEq, Eq)]
struct Seen {
    found: bool,
    /// The last `needle.len() - 1` bytes read, enough to recognise a match that ends now.
    tail: Vec<u8>,
}

/// Matches every key that contains `needle` anywhere. The needle is never empty.
#[derive(Clone)]
struct Contains {
    needle: Vec<u8>,
}

impl Automaton for Contains {
    type State = Seen;

    fn start(&self) -> Seen {
        Seen {
            found: false,
            tail: Vec::new(),
        }
    }

    fn is_match(&self, state: &Seen) -> bool {
        state.found
    }

    fn can_match(&self, _: &Seen) -> bool {
        true
    }

    fn will_always_match(&self, state: &Seen) -> bool {
        state.found
    }

    fn accept(&self, state: &Seen, byte: u8) -> Seen {
        if state.found {
            return state.clone();
        }
        let mut window = state.tail.clone();
        window.push(byte);
        let found = window
            .windows(self.needle.len())
            .any(|w| w == self.needle.as_slice());
        let keep = self.needle.len() - 1;
        let start = window.len().saturating_sub(keep);
        Seen {
            found,
            tail: window[start..].to_vec(),
        }
    }
}

fn contains_bytes(hay: &[u8], needle: &[u8]) -> bool {
    hay.windows(needle.len()).any(|w| w == needle)
}

/// A key from across the admitted domain: empty, boundary lengths, short keys that collide,
/// UTF-8 text, and arbitrary bytes.
fn random_key(rng: &mut XorShift) -> Vec<u8> {
    match rng.below(10) {
        0 => Vec::new(),
        1 => vec![rng.below(256) as u8; MAX_KEY],
        2 => (0..MAX_KEY - 1).map(|_| rng.below(256) as u8).collect(),
        3 => "日本語 café 🦀".as_bytes().to_vec(),
        4 | 5 => (0..1 + rng.below(4))
            .map(|_| b'a' + rng.below(3) as u8)
            .collect(),
        _ => (0..1 + rng.below(MAX_KEY as u64))
            .map(|_| rng.below(256) as u8)
            .collect(),
    }
}

fn random_value(rng: &mut XorShift) -> u64 {
    match rng.below(4) {
        0 => 0,
        1 => u64::MAX,
        _ => rng.next(),
    }
}

/// A needle of 1 to 3 bytes. Usually a slice of a real key, so searches hit; sometimes drawn
/// from a small alphabet, so short needles occur in many keys.
fn random_needle(rng: &mut XorShift, keys: &BTreeSet<Vec<u8>>) -> Vec<u8> {
    let len = 1 + rng.below(3) as usize;
    if !keys.is_empty() && rng.below(3) != 0 {
        let key = keys
            .iter()
            .nth(rng.below(keys.len() as u64) as usize)
            .unwrap();
        if !key.is_empty() {
            let take = len.min(key.len());
            let at = rng.below((key.len() - take + 1) as u64) as usize;
            return key[at..at + take].to_vec();
        }
    }
    (0..len).map(|_| b'a' + rng.below(3) as u8).collect()
}

fn options() -> Option<FstConfigOptions> {
    Some(FstConfigOptions::new().with_rebuild_adds_count(64))
}

/// Runs the match-all, match-none and one substring search against the set, and returns how
/// many keys the substring search should have returned.
fn check_set_search(
    set: &IncrementalFstSet,
    model: &BTreeSet<Vec<u8>>,
    rng: &mut XorShift,
    ctx: &str,
) -> usize {
    let all: Vec<Vec<u8>> = model.iter().cloned().collect();
    assert_eq!(set.search(MatchAll).unwrap(), all, "{ctx}: match-all");
    assert!(
        set.search(MatchNone).unwrap().is_empty(),
        "{ctx}: match-none"
    );

    let needle = random_needle(rng, model);
    let want: Vec<Vec<u8>> = model
        .iter()
        .filter(|k| contains_bytes(k, &needle))
        .cloned()
        .collect();
    let got = set
        .search(Contains {
            needle: needle.clone(),
        })
        .unwrap();
    assert_eq!(got, want, "{ctx}: contains {needle:?}");
    want.len()
}

/// The map counterpart of `check_set_search`.
fn check_map_search(
    map: &IncrementalFstMap,
    model: &BTreeMap<Vec<u8>, u64>,
    rng: &mut XorShift,
    ctx: &str,
) -> usize {
    let all: Vec<(Vec<u8>, u64)> = model.iter().map(|(k, v)| (k.clone(), *v)).collect();
    assert_eq!(map.search(MatchAll).unwrap(), all, "{ctx}: match-all");
    assert!(
        map.search(MatchNone).unwrap().is_empty(),
        "{ctx}: match-none"
    );

    let keys: BTreeSet<Vec<u8>> = model.keys().cloned().collect();
    let needle = random_needle(rng, &keys);
    let want: Vec<(Vec<u8>, u64)> = model
        .iter()
        .filter(|(k, _)| contains_bytes(k, &needle))
        .map(|(k, v)| (k.clone(), *v))
        .collect();
    let got = map
        .search(Contains {
            needle: needle.clone(),
        })
        .unwrap();
    assert_eq!(got, want, "{ctx}: contains {needle:?}");
    want.len()
}

#[test]
fn set_search_and_enumeration_match_the_model() {
    for seed in SEEDS {
        let mut rng = XorShift(seed);
        let mut set = IncrementalFstSet::new(options()).unwrap();
        let mut model: BTreeSet<Vec<u8>> = BTreeSet::new();
        // Substring queries that returned at least one key, and queries that returned fewer
        // than the whole model. Both must occur for the comparison to mean anything.
        let mut hits = 0usize;
        let mut misses = 0usize;

        for step in 0..STEPS {
            let ctx = format!("seed {seed} step {step}");
            match rng.below(100) {
                0..=44 => {
                    let key = random_key(&mut rng);
                    set.insert(key.clone()).unwrap();
                    model.insert(key);
                }
                45..=64 => {
                    let key = if !model.is_empty() && rng.below(2) == 0 {
                        model
                            .iter()
                            .nth(rng.below(model.len() as u64) as usize)
                            .unwrap()
                            .clone()
                    } else {
                        random_key(&mut rng)
                    };
                    set.remove(&key).unwrap();
                    model.remove(&key);
                }
                65..=69 => {
                    let batch: Vec<Vec<u8>> = (0..1 + rng.below(64))
                        .map(|_| random_key(&mut rng))
                        .collect();
                    set.bulk_insert(batch.iter().cloned()).unwrap();
                    model.extend(batch);
                }
                70..=72 => {
                    set.force_rebuild().unwrap();
                }
                73..=74 => {
                    let checkpoint = set.checkpoint();
                    set = IncrementalFstSet::from_checkpoint(checkpoint, options()).unwrap();
                }
                _ => {
                    let n = check_set_search(&set, &model, &mut rng, &ctx);
                    hits += usize::from(n > 0);
                    misses += usize::from(n < model.len());
                }
            }

            assert_eq!(set.len().unwrap(), model.len(), "{ctx}: len");
            if step % 50 == 0 {
                let streamed: Vec<Vec<u8>> = set.stream().unwrap().collect();
                let want: Vec<Vec<u8>> = model.iter().cloned().collect();
                assert_eq!(streamed.len(), model.len(), "{ctx}: stream cardinality");
                assert_eq!(streamed, want, "{ctx}: enumeration");
                let n = check_set_search(&set, &model, &mut rng, &ctx);
                hits += usize::from(n > 0);
                misses += usize::from(n < model.len());
            }
        }
        assert!(
            hits > 0 && misses > 0,
            "seed {seed}: substring hits {hits}, misses {misses}"
        );
    }
}

#[test]
fn map_search_and_enumeration_match_the_model() {
    for seed in SEEDS {
        let mut rng = XorShift(seed);
        let mut map = IncrementalFstMap::new(options()).unwrap();
        let mut model: BTreeMap<Vec<u8>, u64> = BTreeMap::new();
        let mut hits = 0usize;
        let mut misses = 0usize;

        for step in 0..STEPS {
            let ctx = format!("seed {seed} step {step}");
            match rng.below(100) {
                0..=44 => {
                    let key = random_key(&mut rng);
                    let value = random_value(&mut rng);
                    map.insert(key.clone(), value).unwrap();
                    model.insert(key, value);
                }
                45..=64 => {
                    let key = if !model.is_empty() && rng.below(2) == 0 {
                        model
                            .keys()
                            .nth(rng.below(model.len() as u64) as usize)
                            .unwrap()
                            .clone()
                    } else {
                        random_key(&mut rng)
                    };
                    map.remove(&key).unwrap();
                    model.remove(&key);
                }
                65..=69 => {
                    let batch: BTreeMap<Vec<u8>, u64> = (0..1 + rng.below(64))
                        .map(|_| (random_key(&mut rng), random_value(&mut rng)))
                        .collect();
                    map.bulk_insert(batch.iter().map(|(k, v)| (k.clone(), *v)))
                        .unwrap();
                    model.extend(batch);
                }
                70..=72 => {
                    map.force_rebuild().unwrap();
                }
                73..=74 => {
                    let checkpoint = map.checkpoint();
                    map = IncrementalFstMap::from_checkpoint(checkpoint, options()).unwrap();
                }
                _ => {
                    let n = check_map_search(&map, &model, &mut rng, &ctx);
                    hits += usize::from(n > 0);
                    misses += usize::from(n < model.len());
                }
            }

            assert_eq!(map.len().unwrap(), model.len(), "{ctx}: len");
            if step % 50 == 0 {
                let streamed: Vec<(Vec<u8>, u64)> = map.stream().unwrap().collect();
                let want: Vec<(Vec<u8>, u64)> =
                    model.iter().map(|(k, v)| (k.clone(), *v)).collect();
                assert_eq!(streamed.len(), model.len(), "{ctx}: stream cardinality");
                assert_eq!(streamed, want, "{ctx}: enumeration");
                let n = check_map_search(&map, &model, &mut rng, &ctx);
                hits += usize::from(n > 0);
                misses += usize::from(n < model.len());
            }
        }
        assert!(
            hits > 0 && misses > 0,
            "seed {seed}: substring hits {hits}, misses {misses}"
        );
    }
}
