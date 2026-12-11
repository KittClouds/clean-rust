//! Matched-trace benchmark, run identically against V01 and V02.
//!
//! Uses only the API surface both versions share, so the same file compiles against each.
//! Each scenario is driven by a fixed-seed generator, so both versions see the same trace.
//!
//! Usage: `cargo run --release --example bench_trace -- <scenario> [runs]`
//! Scenarios: `mixed`, `redundant`, `churn`, `lookup`, `len`.

use incremental_fst::{FstConfigOptions, IncrementalFstSet};
use std::time::Instant;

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

fn key_for(index: u64) -> Vec<u8> {
    format!("bench-key-{index:010}").into_bytes()
}

struct Outcome {
    elapsed_ms: f64,
    final_len: usize,
    buffer_raw: usize,
    buffer_bytes: usize,
    rebuilds: usize,
    checksum: u64,
}

fn finish(set: &IncrementalFstSet, started: Instant, checksum: u64) -> Outcome {
    let elapsed_ms = started.elapsed().as_secs_f64() * 1e3;
    let snapshot = set.buffers_snapshot();
    Outcome {
        elapsed_ms,
        final_len: set.len().unwrap(),
        buffer_raw: snapshot.buffer().len_raw(),
        buffer_bytes: snapshot.buffer().size_in_bytes(),
        rebuilds: set.get_metrics().unwrap().num_rebuilds,
        checksum,
    }
}

fn options() -> Option<FstConfigOptions> {
    Some(FstConfigOptions::new())
}

/// 200k mixed operations over a 50k key space: 40% insert, 40% remove, 20% contains.
fn mixed(seed: u64) -> Outcome {
    let set = IncrementalFstSet::new(options()).unwrap();
    let mut rng = XorShift(seed);
    let mut hits = 0u64;
    let started = Instant::now();
    for _ in 0..200_000 {
        let key = key_for(rng.below(50_000));
        match rng.below(10) {
            0..=3 => {
                set.insert(key).unwrap();
            }
            4..=7 => {
                set.remove(&key).unwrap();
            }
            _ => hits += u64::from(set.contains(&key).unwrap()),
        }
    }
    finish(&set, started, hits)
}

/// 10k preloaded keys, then 200k operations of which half re-insert present keys and half
/// remove absent ones. Redundant operations are the common case in replayed logs.
fn redundant(seed: u64) -> Outcome {
    let set = IncrementalFstSet::new(options()).unwrap();
    for i in 0..10_000 {
        set.insert(key_for(i)).unwrap();
    }
    set.force_rebuild().unwrap();

    let mut rng = XorShift(seed);
    let started = Instant::now();
    for _ in 0..200_000 {
        if rng.below(2) == 0 {
            set.insert(key_for(rng.below(10_000))).unwrap();
        } else {
            set.remove(&key_for(1_000_000 + rng.below(10_000))).unwrap();
        }
    }
    finish(&set, started, 0)
}

/// 200k inserts of fresh keys, each removed straight after: absent-key churn.
fn churn(_seed: u64) -> Outcome {
    let set = IncrementalFstSet::new(options()).unwrap();
    let started = Instant::now();
    for i in 0..200_000u64 {
        let key = key_for(i);
        set.insert(key.clone()).unwrap();
        set.remove(&key).unwrap();
    }
    finish(&set, started, 0)
}

/// Builds a 200k-key base, then 2M random lookups against it.
fn lookup(seed: u64) -> Outcome {
    let set = IncrementalFstSet::new(options()).unwrap();
    for i in 0..200_000 {
        set.insert(key_for(i)).unwrap();
    }
    set.force_rebuild().unwrap();

    let mut rng = XorShift(seed);
    let started = Instant::now();
    let mut hits = 0u64;
    for _ in 0..2_000_000 {
        hits += u64::from(set.contains(&key_for(rng.below(400_000))).unwrap());
    }
    finish(&set, started, hits)
}

/// A 100k-key base with a small pending buffer, then 200 calls to `len`.
fn len(seed: u64) -> Outcome {
    let set = IncrementalFstSet::new(Some(
        FstConfigOptions::new().with_rebuild_adds_count(usize::MAX),
    ))
    .unwrap();
    for i in 0..100_000 {
        set.insert(key_for(i)).unwrap();
    }
    set.force_rebuild().unwrap();

    let mut rng = XorShift(seed);
    for _ in 0..500 {
        set.insert(key_for(200_000 + rng.below(500))).unwrap();
    }
    let started = Instant::now();
    let mut total = 0usize;
    for _ in 0..200 {
        total += set.len().unwrap();
    }
    finish(&set, started, total as u64)
}

fn main() {
    let mut args = std::env::args().skip(1);
    let scenario = args.next().unwrap_or_else(|| "mixed".to_string());
    let runs: usize = args.next().and_then(|v| v.parse().ok()).unwrap_or(3);

    let run: fn(u64) -> Outcome = match scenario.as_str() {
        "mixed" => mixed,
        "redundant" => redundant,
        "churn" => churn,
        "lookup" => lookup,
        "len" => len,
        other => panic!("unknown scenario {other}"),
    };

    for run_index in 0..runs {
        let outcome = run(0x9E37_79B9_7F4A_7C15 ^ run_index as u64);
        println!(
            "scenario={scenario} run={run_index} elapsed_ms={:.3} final_len={} buffer_raw={} buffer_bytes={} rebuilds={} checksum={}",
            outcome.elapsed_ms,
            outcome.final_len,
            outcome.buffer_raw,
            outcome.buffer_bytes,
            outcome.rebuilds,
            outcome.checksum,
        );
    }
}
