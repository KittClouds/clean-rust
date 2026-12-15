//! FFQ-04 correction check: `bulk_insert` must match sequential single mutations.
//!
//! The bulk path plans a whole call against its pending changes and rewrites the buffer once.
//! Here the same random calls run on two containers from the same persisted base: one through
//! `bulk_insert`, the other through one `insert` per key, with the same removals interleaved.
//! After every round both must hold the same keys and values, and the counters for no-ops,
//! logical mutations and cancellations must agree. The sizes keep every rebuild threshold out
//! of reach, so the two paths cannot diverge in rebuild timing.

use incremental_fst::{IncrementalFstMap, IncrementalFstSet};

const SEEDS: [u64; 6] = [1, 2, 3, 4, 5, 6];
const ROUNDS: usize = 20;
/// The removal budget per container. The base holds about 150 keys, so 20 tombstones stay
/// below the 0.3 deletion ratio that would trigger a rebuild.
const REMOVAL_BUDGET: usize = 20;

/// xorshift64, so every run sees the same calls.
fn next(rng: &mut u64) -> u64 {
    *rng ^= *rng << 13;
    *rng ^= *rng >> 7;
    *rng ^= *rng << 17;
    *rng
}

fn seeded(seed: u64) -> u64 {
    seed.wrapping_mul(0x9E37_79B9_7F4A_7C15) | 1
}

fn pick(rng: &mut u64, len: usize) -> usize {
    (next(rng) % len as u64) as usize
}

/// Every key of length 1 to 4 over `a` to `d`: 340 keys. Short keys over a small alphabet make
/// duplicates, prefixes and cancellations frequent.
fn universe() -> Vec<Vec<u8>> {
    let mut keys = Vec::new();
    for len in 1..=4u32 {
        for code in 0..4u32.pow(len) {
            keys.push(
                (0..len)
                    .map(|i| b'a' + ((code >> (2 * i)) & 3) as u8)
                    .collect(),
            );
        }
    }
    keys
}

#[test]
fn set_bulk_matches_sequential_inserts() {
    let keys = universe();
    for seed in SEEDS {
        let bulk = IncrementalFstSet::new(None).unwrap();
        let seq = IncrementalFstSet::new(None).unwrap();
        let mut rng = seeded(seed);

        for key in &keys {
            if next(&mut rng) % 100 < 45 {
                bulk.insert(key).unwrap();
                seq.insert(key).unwrap();
            }
        }
        bulk.force_rebuild().unwrap();
        seq.force_rebuild().unwrap();
        let base_bulk = bulk.get_metrics().unwrap();
        let base_seq = seq.get_metrics().unwrap();

        let mut removed = 0;
        for round in 0..ROUNDS {
            let count = next(&mut rng) % 41;
            let mut batch: Vec<Vec<u8>> = Vec::new();
            for _ in 0..count {
                batch.push(keys[pick(&mut rng, keys.len())].clone());
            }
            bulk.bulk_insert(batch.iter()).unwrap();
            for key in &batch {
                seq.insert(key).unwrap();
            }

            for _ in 0..2 {
                if removed < REMOVAL_BUDGET {
                    let key = &keys[pick(&mut rng, keys.len())];
                    bulk.remove(key).unwrap();
                    seq.remove(key).unwrap();
                    removed += 1;
                }
            }

            assert_eq!(
                bulk.len().unwrap(),
                seq.len().unwrap(),
                "seed {seed} round {round}"
            );
            for key in &keys {
                assert_eq!(
                    bulk.contains(key).unwrap(),
                    seq.contains(key).unwrap(),
                    "seed {seed} round {round} key {key:?}"
                );
            }
            let streamed_bulk: Vec<Vec<u8>> = bulk.stream().unwrap().collect();
            let streamed_seq: Vec<Vec<u8>> = seq.stream().unwrap().collect();
            assert_eq!(streamed_bulk, streamed_seq, "seed {seed} round {round}");
        }

        let end_bulk = bulk.get_metrics().unwrap();
        let end_seq = seq.get_metrics().unwrap();
        assert_eq!(
            end_bulk.num_rebuilds, base_bulk.num_rebuilds,
            "no rebuild may fire"
        );
        assert_eq!(
            end_seq.num_rebuilds, base_seq.num_rebuilds,
            "no rebuild may fire"
        );
        assert_eq!(
            end_bulk.noop_mutations - base_bulk.noop_mutations,
            end_seq.noop_mutations - base_seq.noop_mutations,
            "seed {seed}: no-op counts"
        );
        assert_eq!(
            end_bulk.logical_mutations - base_bulk.logical_mutations,
            end_seq.logical_mutations - base_seq.logical_mutations,
            "seed {seed}: logical mutation counts"
        );
        assert_eq!(
            end_bulk.cancelled_entries - base_bulk.cancelled_entries,
            end_seq.cancelled_entries - base_seq.cancelled_entries,
            "seed {seed}: cancellation counts"
        );
    }
}

#[test]
fn map_bulk_matches_sequential_inserts() {
    let keys = universe();
    for seed in SEEDS {
        let bulk = IncrementalFstMap::new(None).unwrap();
        let seq = IncrementalFstMap::new(None).unwrap();
        let mut rng = seeded(seed);

        for key in &keys {
            if next(&mut rng) % 100 < 45 {
                let value = next(&mut rng) % 3;
                bulk.insert(key, value).unwrap();
                seq.insert(key, value).unwrap();
            }
        }
        bulk.force_rebuild().unwrap();
        seq.force_rebuild().unwrap();
        let base_bulk = bulk.get_metrics().unwrap();
        let base_seq = seq.get_metrics().unwrap();

        let mut removed = 0;
        for round in 0..ROUNDS {
            let count = next(&mut rng) % 41;
            let mut batch: Vec<(Vec<u8>, u64)> = Vec::new();
            for _ in 0..count {
                let key = keys[pick(&mut rng, keys.len())].clone();
                let value = next(&mut rng) % 3;
                batch.push((key, value));
            }
            bulk.bulk_insert(batch.iter().cloned()).unwrap();
            for (key, value) in &batch {
                seq.insert(key, *value).unwrap();
            }

            for _ in 0..2 {
                if removed < REMOVAL_BUDGET {
                    let key = &keys[pick(&mut rng, keys.len())];
                    bulk.remove(key).unwrap();
                    seq.remove(key).unwrap();
                    removed += 1;
                }
            }

            assert_eq!(
                bulk.len().unwrap(),
                seq.len().unwrap(),
                "seed {seed} round {round}"
            );
            for key in &keys {
                assert_eq!(
                    bulk.get(key).unwrap(),
                    seq.get(key).unwrap(),
                    "seed {seed} round {round} key {key:?}"
                );
            }
        }

        let end_bulk = bulk.get_metrics().unwrap();
        let end_seq = seq.get_metrics().unwrap();
        assert_eq!(
            end_bulk.num_rebuilds, base_bulk.num_rebuilds,
            "no rebuild may fire"
        );
        assert_eq!(
            end_seq.num_rebuilds, base_seq.num_rebuilds,
            "no rebuild may fire"
        );
        assert_eq!(
            end_bulk.noop_mutations - base_bulk.noop_mutations,
            end_seq.noop_mutations - base_seq.noop_mutations,
            "seed {seed}: no-op counts"
        );
        assert_eq!(
            end_bulk.logical_mutations - base_bulk.logical_mutations,
            end_seq.logical_mutations - base_seq.logical_mutations,
            "seed {seed}: logical mutation counts"
        );
        assert_eq!(
            end_bulk.cancelled_entries - base_bulk.cancelled_entries,
            end_seq.cancelled_entries - base_seq.cancelled_entries,
            "seed {seed}: cancellation counts"
        );
    }
}
