//! FFQ-04 measurement harness. Run in the release profile only.
//!
//! Modes:
//!   pauses                 rebuild pauses and non-rebuild latency at base 200,000
//!   bulk                   bulk_insert latency with 4,096 keys at base 200,000
//!   workloads              W0 to W5 at base 200,000, with throughput and peak heap
//!   sustained <minutes>    steady mixed operation at base 200,000, one line per minute
//!
//! Heap figures come from a counting global allocator. They include this harness's own key
//! lists, so they are upper bounds on the container's heap. Workload semantics follow the Pulse
//! definitions. The generator is not the Pulse trace generator.

use incremental_fst::{FstChangeType, FstMutationResult, IncrementalFstError, IncrementalFstSet};
use std::alloc::{GlobalAlloc, Layout, System};
use std::collections::{HashSet, VecDeque};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::{Duration, Instant};

struct Counting;

static LIVE: AtomicUsize = AtomicUsize::new(0);
static PEAK: AtomicUsize = AtomicUsize::new(0);

unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let ptr = unsafe { System.alloc(layout) };
        if !ptr.is_null() {
            let now = LIVE.fetch_add(layout.size(), Ordering::Relaxed) + layout.size();
            PEAK.fetch_max(now, Ordering::Relaxed);
        }
        ptr
    }

    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        unsafe { System.dealloc(ptr, layout) };
        LIVE.fetch_sub(layout.size(), Ordering::Relaxed);
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

const BASE: usize = 200_000;

/// SplitMix64: a fixed-seed generator, so every run sees the same keys.
struct Rng(u64);

impl Rng {
    fn next(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    fn below(&mut self, bound: u64) -> u64 {
        self.next() % bound
    }
}

/// Lowercase ASCII, 8 to 32 bytes.
fn random_key(rng: &mut Rng) -> Vec<u8> {
    let len = 8 + rng.below(25) as usize;
    (0..len).map(|_| b'a' + rng.below(26) as u8).collect()
}

fn percentile(sorted: &[Duration], q: f64) -> Duration {
    if sorted.is_empty() {
        return Duration::ZERO;
    }
    let idx = ((sorted.len() as f64 - 1.0) * q).round() as usize;
    sorted[idx]
}

fn micros(d: Duration) -> f64 {
    d.as_secs_f64() * 1e6
}

fn reset_peak() {
    PEAK.store(LIVE.load(Ordering::Relaxed), Ordering::Relaxed);
}

fn peak_mib() -> f64 {
    PEAK.load(Ordering::Relaxed) as f64 / (1024.0 * 1024.0)
}

fn live_mib() -> f64 {
    LIVE.load(Ordering::Relaxed) as f64 / (1024.0 * 1024.0)
}

/// Builds a set holding exactly `BASE` distinct keys in its persisted FST, using the default
/// (retained P0) policy. Returns the set and the keys.
fn build_base(rng: &mut Rng) -> (IncrementalFstSet, Vec<Vec<u8>>) {
    let set = IncrementalFstSet::new(None).unwrap();
    let mut keys: Vec<Vec<u8>> = Vec::with_capacity(BASE);
    let mut seen = HashSet::with_capacity(BASE);
    while keys.len() < BASE {
        let key = random_key(rng);
        if seen.insert(key.clone()) {
            set.insert(&key).unwrap();
            keys.push(key);
        }
    }
    set.force_rebuild().unwrap();
    (set, keys)
}

fn mode_pauses() {
    let mut rng = Rng(1);
    let (set, base) = build_base(&mut rng);
    println!("PAUSE base_len={} live_mib={:.1}", base.len(), live_mib());

    let mut normal: Vec<Duration> = Vec::new();
    let mut rebuild: Vec<Duration> = Vec::new();

    // Phase A: 200,000 mixed operations. Four in five are fresh inserts, the rest remove base keys.
    let mut removed = 0usize;
    for op in 0..BASE {
        let start = Instant::now();
        let outcome = if op % 5 == 4 {
            let key = &base[removed];
            removed += 1;
            set.remove(key).unwrap()
        } else {
            set.insert(random_key(&mut rng)).unwrap()
        };
        let elapsed = start.elapsed();
        match outcome.change_type {
            FstChangeType::FstRebuilt => rebuild.push(elapsed),
            _ => normal.push(elapsed),
        }
    }

    let after_a = set.get_metrics().unwrap().num_rebuilds;
    println!(
        "PAUSE after_phase_a num_rebuilds={after_a} persisted_estimate={}",
        BASE + 160_000 - removed
    );

    // Phase B: remove 120,000 more base keys. After phase A the persisted FST holds about 320,000
    // keys, so a 0.3 deletion ratio needs about 96,000 tombstones to trigger a rebuild.
    for key in base.iter().skip(removed).take(120_000) {
        let start = Instant::now();
        let outcome = set.remove(key).unwrap();
        let elapsed = start.elapsed();
        match outcome.change_type {
            FstChangeType::FstRebuilt => rebuild.push(elapsed),
            _ => normal.push(elapsed),
        }
    }

    normal.sort();
    rebuild.sort();
    println!(
        "PAUSE normal count={} p50_us={:.1} p99_us={:.1} max_us={:.1}",
        normal.len(),
        micros(percentile(&normal, 0.50)),
        micros(percentile(&normal, 0.99)),
        micros(percentile(&normal, 1.0)),
    );
    println!(
        "PAUSE rebuild count={} min_ms={:.1} p50_ms={:.1} max_ms={:.1}",
        rebuild.len(),
        micros(percentile(&rebuild, 0.0)) / 1e3,
        micros(percentile(&rebuild, 0.50)) / 1e3,
        micros(percentile(&rebuild, 1.0)) / 1e3,
    );
    let after_b = set.get_metrics().unwrap().num_rebuilds;
    println!(
        "PAUSE after_phase_b num_rebuilds={after_b} (phase B rebuilds={})",
        after_b - after_a
    );
    println!(
        "PAUSE final_len={} peak_mib={:.1}",
        set.len().unwrap(),
        peak_mib()
    );
}

fn mode_bulk() {
    let mut rng = Rng(2);
    let (set, _base) = build_base(&mut rng);
    println!(
        "BULK base_len={} live_mib={:.1}",
        set.len().unwrap(),
        live_mib()
    );

    let mut times: Vec<Duration> = Vec::new();
    let mut rebuilds_reported = 0usize;
    for _round in 0..40 {
        let batch: Vec<Vec<u8>> = (0..4_096).map(|_| random_key(&mut rng)).collect();
        let start = Instant::now();
        let outcome = set.bulk_insert(batch.iter()).unwrap();
        times.push(start.elapsed());
        if matches!(outcome.change_type, FstChangeType::FstRebuilt) {
            rebuilds_reported += 1;
        }
    }
    times.sort();
    println!(
        "BULK calls={} p50_ms={:.2} max_ms={:.2} rebuild_reported={rebuilds_reported}",
        times.len(),
        micros(percentile(&times, 0.50)) / 1e3,
        micros(percentile(&times, 1.0)) / 1e3,
    );
    println!(
        "BULK final_len={} peak_mib={:.1}",
        set.len().unwrap(),
        peak_mib()
    );

    // Second arm, the intended pattern: each bulk call is followed by finish, which consolidates
    // the buffer. Reported separately. It does not replace the pre-registered arm above.
    let (set, _base) = build_base(&mut Rng(5));
    let mut arm_times: Vec<Duration> = Vec::new();
    let mut finish_rebuilds = 0usize;
    for _round in 0..40 {
        let batch: Vec<Vec<u8>> = (0..4_096).map(|_| random_key(&mut rng)).collect();
        let start = Instant::now();
        set.bulk_insert(batch.iter()).unwrap();
        let outcome = set.finish_bulk_operations_and_rebuild_if_needed().unwrap();
        arm_times.push(start.elapsed());
        if matches!(outcome.change_type, FstChangeType::FstRebuilt) {
            finish_rebuilds += 1;
        }
    }
    arm_times.sort();
    println!(
        "BULK_FINISH calls={} p50_ms={:.2} max_ms={:.2} rebuilds_on_finish={finish_rebuilds} final_len={}",
        arm_times.len(),
        micros(percentile(&arm_times, 0.50)) / 1e3,
        micros(percentile(&arm_times, 1.0)) / 1e3,
        set.len().unwrap(),
    );
}

/// Counters for one workload run.
#[derive(Default)]
struct Stats {
    ops: usize,
    rebuilds: usize,
    errors: usize,
}

impl Stats {
    fn record(&mut self, result: Result<FstMutationResult, IncrementalFstError>) {
        self.ops += 1;
        match result {
            Ok(outcome) if matches!(outcome.change_type, FstChangeType::FstRebuilt) => {
                self.rebuilds += 1
            }
            Ok(_) => {}
            Err(_) => self.errors += 1,
        }
    }

    fn record_read(&mut self, result: Result<bool, IncrementalFstError>) {
        self.ops += 1;
        if result.is_err() {
            self.errors += 1;
        }
    }
}

/// Keeps `expiring` ordered by due tick. The workload pops from the front.
fn insert_sorted(queue: &mut VecDeque<(u64, Vec<u8>)>, item: (u64, Vec<u8>)) {
    let pos = queue.partition_point(|(due, _)| *due <= item.0);
    queue.insert(pos, item);
}

fn run_workload(
    name: &str,
    set: &IncrementalFstSet,
    base_keys: &[Vec<u8>],
    rng: &mut Rng,
) -> Stats {
    let mut stats = Stats::default();
    match name {
        "W0" => {
            // Growth: 2 x base fresh inserts.
            for _ in 0..2 * BASE {
                stats.record(set.insert(random_key(rng)));
            }
        }
        "W1" => {
            // Redundancy: 50/50 insert and remove over a hot set of base keys.
            let hot = &base_keys[..base_keys.len() / 5];
            for _ in 0..2 * BASE {
                let key = &hot[rng.below(hot.len() as u64) as usize];
                if rng.below(2) == 0 {
                    stats.record(set.insert(key));
                } else {
                    stats.record(set.remove(key));
                }
            }
        }
        "W2" => {
            // Transience: each arrival is removed after its lifetime. 60% live 1 to 64 ticks,
            // 40% live 65 to 4,096 ticks. One arrival per tick, for 2 x base ticks.
            let mut expiring: VecDeque<(u64, Vec<u8>)> = VecDeque::new();
            for tick in 0..2 * BASE as u64 {
                let key = random_key(rng);
                let lifetime = if rng.below(10) < 6 {
                    1 + rng.below(64)
                } else {
                    65 + rng.below(4_032)
                };
                stats.record(set.insert(&key));
                insert_sorted(&mut expiring, (tick + lifetime, key));
                while expiring.front().is_some_and(|(due, _)| *due <= tick) {
                    let (_, gone) = expiring.pop_front().unwrap();
                    stats.record(set.remove(&gone));
                }
            }
        }
        "W3" => {
            // Revision: remove a base key and insert a revised fresh key, in random order.
            for key in base_keys {
                let revised = random_key(rng);
                if rng.below(2) == 0 {
                    stats.record(set.remove(key));
                    stats.record(set.insert(&revised));
                } else {
                    stats.record(set.insert(&revised));
                    stats.record(set.remove(key));
                }
            }
        }
        "W4" => {
            // Retrieval: 90% reads over the base keys, 10% fresh inserts.
            for _ in 0..2 * BASE {
                if rng.below(10) == 0 {
                    stats.record(set.insert(random_key(rng)));
                } else {
                    let key = &base_keys[rng.below(base_keys.len() as u64) as usize];
                    stats.record_read(set.contains(key));
                }
            }
        }
        "W5" => {
            // Phase shift: growth for half the trace, then removal of every base key in random order.
            for _ in 0..BASE {
                stats.record(set.insert(random_key(rng)));
            }
            let mut order: Vec<usize> = (0..base_keys.len()).collect();
            for i in (1..order.len()).rev() {
                order.swap(i, rng.below(i as u64 + 1) as usize);
            }
            for idx in order {
                stats.record(set.remove(&base_keys[idx]));
            }
        }
        _ => unreachable!("unknown workload"),
    }
    stats
}

fn mode_workloads() {
    for name in ["W0", "W1", "W2", "W3", "W4", "W5"] {
        // A fresh base per workload, built from the same seed, so every workload starts equal.
        let mut rng = Rng(3);
        let (set, base_keys) = build_base(&mut rng);
        reset_peak();

        let start = Instant::now();
        let stats = run_workload(name, &set, &base_keys, &mut rng);
        let elapsed = start.elapsed().as_secs_f64();
        let buffer_snapshot = set.buffers_snapshot();
        let buffer = buffer_snapshot.buffer();
        println!(
            "WORKLOAD {name} ops={} seconds={elapsed:.2} ops_per_s={:.0} rebuilds={} errors={} \
             final_len={} peak_mib={:.1} pending_entries={} pending_live={} pending_tombstones={} \
             buffer_arena_bytes={}",
            stats.ops,
            stats.ops as f64 / elapsed,
            stats.rebuilds,
            stats.errors,
            set.len().unwrap(),
            peak_mib(),
            buffer.len_raw(),
            buffer.len(),
            buffer.len_raw() - buffer.len(),
            buffer.size_in_bytes(),
        );
    }
}

fn mode_sustained(minutes: u64) {
    let mut rng = Rng(4);
    let (set, base) = build_base(&mut rng);
    let mut ring: VecDeque<Vec<u8>> = base.into_iter().collect();
    println!(
        "SUST start base_len={} minutes={minutes} live_mib={:.1}",
        set.len().unwrap(),
        live_mib()
    );

    let total = Duration::from_secs(minutes * 60);
    let run_start = Instant::now();
    let mut minute_start = Instant::now();
    let mut stats = Stats::default();
    let mut minute = 1u64;
    reset_peak();

    while run_start.elapsed() < total {
        // Steady state: add one fresh key and retire the oldest, so the set stays at base size.
        let fresh = random_key(&mut rng);
        stats.record(set.insert(&fresh));
        ring.push_back(fresh);
        if let Some(old) = ring.pop_front() {
            stats.record(set.remove(&old));
        }

        if minute_start.elapsed() >= Duration::from_secs(60) {
            let secs = minute_start.elapsed().as_secs_f64();
            println!(
                "SUST minute={minute} ops={} ops_per_s={:.0} rebuilds={} errors={} live_mib={:.2} \
                 peak_mib={:.2} len={}",
                stats.ops,
                stats.ops as f64 / secs,
                stats.rebuilds,
                stats.errors,
                live_mib(),
                peak_mib(),
                set.len().unwrap(),
            );
            minute += 1;
            stats = Stats::default();
            minute_start = Instant::now();
            reset_peak();
        }
    }
    if stats.ops > 0 {
        // The run ends at `total`, usually part-way through a minute. Report that final minute
        // with its own elapsed time, so every minute of the run is printed.
        let secs = minute_start.elapsed().as_secs_f64();
        println!(
            "SUST minute={minute} partial=true ops={} ops_per_s={:.0} rebuilds={} errors={} live_mib={:.2} \
             peak_mib={:.2} len={}",
            stats.ops,
            stats.ops as f64 / secs,
            stats.rebuilds,
            stats.errors,
            live_mib(),
            peak_mib(),
            set.len().unwrap(),
        );
        minute += 1;
    }
    println!(
        "SUST done total_minutes={} live_mib={:.2} len={}",
        minute - 1,
        live_mib(),
        set.len().unwrap()
    );
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    match args.get(1).map(String::as_str) {
        Some("pauses") => mode_pauses(),
        Some("bulk") => mode_bulk(),
        Some("workloads") => mode_workloads(),
        Some("sustained") => {
            let minutes: u64 = args.get(2).and_then(|m| m.parse().ok()).unwrap_or(30);
            mode_sustained(minutes);
        }
        _ => {
            eprintln!("usage: ff04_qualification pauses|bulk|workloads|sustained <minutes>");
            std::process::exit(2);
        }
    }
}
