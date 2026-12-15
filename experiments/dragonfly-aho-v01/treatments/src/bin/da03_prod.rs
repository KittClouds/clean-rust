//! DA-03 production-kernel measurement (`rust/dragonfly/crates/dragonfly-aho`, as shipped).
//!
//! Usage: `da03_prod <patterns>`. Writes `../benchmarks/DA03-PROD-KERNEL-<patterns>-V01.json`.
//!
//! This measures the production crate, not the treatment crate. For every family: construction
//! (Lexical only; median of five builds, one build's peak heap, allocation calls and retained bytes
//! from `Stats`), leftmost-longest scans and overlapping scans (median of seven after one warm-up),
//! and the allocation calls of one steady-state scan. Each kernel scan is checked against Daachorse
//! 0.4.1 (leftmost: `LeftmostLongest`; overlapping: `Standard`) by count and order-independent digest.
//! Run in release, one process at a time, with nothing else running.
//!
//! The counting allocator below is a measurement instrument. It exists only in this binary.

use std::alloc::{GlobalAlloc, Layout, System};
use std::path::PathBuf;
use std::sync::atomic::{AtomicI64, AtomicU64, Ordering::Relaxed};
use std::time::Instant;

use dragonfly_aho::{
    Automaton, Budget, Control, Limits, Match as KMatch, Pattern as KPattern, Scratch as KScratch,
};
use dragonfly_da03_treatments::workload::{inventory, workload_text, Family, Workload};
use daachorse_04::{
    DoubleArrayAhoCorasick as A04, DoubleArrayAhoCorasickBuilder as B04, MatchKind as MK04,
};
use serde_json::{json, Value};

const SEED: u64 = 20261206;
const TEXT_BYTES: usize = 8 << 20;
const SCAN_REPS: usize = 7;
const BUILD_REPS: usize = 5;

struct Counting;

static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);
static LIVE: AtomicI64 = AtomicI64::new(0);
static PEAK: AtomicI64 = AtomicI64::new(0);

// Measurement instrument: forwards every request to the system allocator and counts it.
unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let p = System.alloc(layout);
        if !p.is_null() {
            ALLOC_CALLS.fetch_add(1, Relaxed);
            let live = LIVE.fetch_add(layout.size() as i64, Relaxed) + layout.size() as i64;
            PEAK.fetch_max(live, Relaxed);
        }
        p
    }

    unsafe fn dealloc(&self, p: *mut u8, layout: Layout) {
        System.dealloc(p, layout);
        LIVE.fetch_sub(layout.size() as i64, Relaxed);
    }

    unsafe fn realloc(&self, p: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        let q = System.realloc(p, layout, new_size);
        if !q.is_null() {
            ALLOC_CALLS.fetch_add(1, Relaxed);
            let delta = new_size as i64 - layout.size() as i64;
            let live = LIVE.fetch_add(delta, Relaxed) + delta;
            PEAK.fetch_max(live, Relaxed);
        }
        q
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

/// Order-independent digest of one match.
fn mix(start: u32, end: u32, id: u32) -> u64 {
    let mut z = (start as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15)
        ^ (((end as u64) << 32) | id as u64);
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

/// Median of `SCAN_REPS` timed runs of `f`, after one untimed warm-up.
fn time_scan<F: FnMut() -> (u64, u64)>(mut f: F) -> (f64, (u64, u64)) {
    let _warm = f();
    let mut times = Vec::with_capacity(SCAN_REPS);
    let mut last = (0u64, 0u64);
    for _ in 0..SCAN_REPS {
        let t = Instant::now();
        last = f();
        times.push(t.elapsed().as_secs_f64());
    }
    times.sort_by(|a, b| a.partial_cmp(b).expect("finite time"));
    (times[SCAN_REPS / 2], last)
}

fn median_build<F: FnMut()>(mut f: F) -> f64 {
    let mut times = Vec::with_capacity(BUILD_REPS);
    for _ in 0..BUILD_REPS {
        let t = Instant::now();
        f();
        times.push(t.elapsed().as_secs_f64());
    }
    times.sort_by(|a, b| a.partial_cmp(b).expect("finite time"));
    times[BUILD_REPS / 2]
}

/// Allocation calls made by one invocation of `f`.
fn alloc_calls<T>(f: impl FnOnce() -> T) -> (T, u64) {
    let before = ALLOC_CALLS.load(Relaxed);
    let v = f();
    (v, ALLOC_CALLS.load(Relaxed) - before)
}

/// Runs one construction and reports its peak heap above the baseline, allocation calls and time.
fn measure_build<T>(build_fn: impl FnOnce() -> T) -> (T, Value) {
    let base = LIVE.load(Relaxed);
    PEAK.store(base, Relaxed);
    let calls_before = ALLOC_CALLS.load(Relaxed);
    let t = Instant::now();
    let v = build_fn();
    let secs = t.elapsed().as_secs_f64();
    let peak = PEAK.load(Relaxed) - base;
    let calls = ALLOC_CALLS.load(Relaxed) - calls_before;
    (
        v,
        json!({
            "single_build_seconds": secs,
            "peak_heap_above_baseline_bytes": peak,
            "allocation_calls": calls,
        }),
    )
}

fn build_d04(bytes: &[&[u8]], kind: MK04) -> A04 {
    B04::new()
        .match_kind(kind)
        .build(bytes)
        .expect("daachorse 0.4.1 build")
}

fn row(
    workload: &str,
    mode: &str,
    engine: &str,
    secs: f64,
    count: u64,
    digest: u64,
    allocs: Option<u64>,
) -> Value {
    let mib = TEXT_BYTES as f64 / (1u64 << 20) as f64;
    json!({
        "workload": workload,
        "mode": mode,
        "engine": engine,
        "median_seconds": secs,
        "mib_per_second": mib / secs,
        "matches": count,
        "digest": digest,
        "allocation_calls_per_steady_scan": allocs,
    })
}

fn main() {
    let scale: usize = std::env::args()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .expect("usage: da03_prod <patterns>");
    let build_profile = if cfg!(debug_assertions) {
        "debug (INVALID for timing)"
    } else {
        "release"
    };

    let mut construction = serde_json::Map::new();
    let mut scans: Vec<Value> = Vec::new();
    let mut agreement: Vec<Value> = Vec::new();
    let mut all_agree = true;

    for family in [
        Family::Lexical,
        Family::SharedPrefix,
        Family::Multilingual,
        Family::Repeats,
    ] {
        let inv = inventory(family, scale, SEED);
        let kp: Vec<KPattern> = inv
            .iter()
            .enumerate()
            .map(|(i, s)| KPattern {
                bytes: s,
                id: i as u32 + 1,
            })
            .collect();
        let d_refs: Vec<&[u8]> = inv.iter().map(|s| s.as_slice()).collect();

        if family == Family::Lexical {
            let median = median_build(|| {
                let a = Automaton::build(&kp, Limits::ENVELOPE).expect("kernel build");
                std::hint::black_box(&a);
            });
            let (a, single) = measure_build(|| Automaton::build(&kp, Limits::ENVELOPE).expect("kernel build"));
            let retained = a.stats().retained_bytes;
            drop(a);
            let mut kernel = single.as_object().cloned().unwrap_or_default();
            kernel.insert("median_build_seconds".into(), json!(median));
            kernel.insert("retained_bytes".into(), json!(retained));
            construction.insert("production_kernel".into(), Value::Object(kernel));

            let median4 = median_build(|| {
                let a = build_d04(&d_refs, MK04::LeftmostLongest);
                std::hint::black_box(&a);
            });
            let (a4, single4) = measure_build(|| build_d04(&d_refs, MK04::LeftmostLongest));
            let retained4 = a4.heap_bytes();
            drop(a4);
            let mut d04 = single4.as_object().cloned().unwrap_or_default();
            d04.insert("median_build_seconds".into(), json!(median4));
            d04.insert("retained_bytes".into(), json!(retained4));
            construction.insert("daachorse_0_4_1_leftmost".into(), Value::Object(d04));
        }

        // Engines for this family's scans. Built once, outside any timed region.
        let a0 = Automaton::build(&kp, Limits::ENVELOPE).expect("kernel build");
        let d04 = build_d04(&d_refs, MK04::LeftmostLongest);
        let d04s = build_d04(&d_refs, MK04::Standard);

        for w in Workload::ALL.iter().filter(|w| w.family() == family) {
            let text = workload_text(*w, &inv, TEXT_BYTES, SEED);
            let label = w.label();

            // ---- leftmost-longest ----
            let mut sc = KScratch::new();
            let (tk, (ck, hk)) = time_scan(|| {
                let (mut c, mut h) = (0u64, 0u64);
                a0.leftmost_longest(&text, &mut sc, Budget::UNLIMITED, |m: KMatch| {
                    c += 1;
                    h = h.wrapping_add(mix(m.start, m.end, m.id));
                    Control::Continue
                })
                .expect("kernel scan");
                (c, h)
            });
            let (_, ka) = alloc_calls(|| {
                a0.leftmost_longest(&text, &mut sc, Budget::UNLIMITED, |_| Control::Continue)
                    .expect("kernel scan")
            });
            let (t4, (c4, h4)) = time_scan(|| {
                d04.leftmost_find_iter(&text).fold((0u64, 0u64), |(c, h), m| {
                    (
                        c + 1,
                        h.wrapping_add(mix(m.start() as u32, m.end() as u32, m.value() as u32 + 1)),
                    )
                })
            });
            let (_, a4) = alloc_calls(|| d04.leftmost_find_iter(&text).count());
            let agree = (ck, hk) == (c4, h4);
            all_agree &= agree;
            agreement.push(json!({
                "workload": label, "mode": "leftmost", "engines_agree": agree,
                "matches": ck, "digest": hk,
            }));
            scans.push(row(label, "leftmost", "production_kernel", tk, ck, hk, Some(ka)));
            scans.push(row(label, "leftmost", "daachorse_0_4_1", t4, c4, h4, Some(a4)));

            // ---- overlapping (contract order for the kernel; Standard for Daachorse) ----
            let (tok, (cok, hok)) = time_scan(|| {
                let (mut c, mut h) = (0u64, 0u64);
                a0.overlapping(&text, Budget::UNLIMITED, |m: KMatch| {
                    c += 1;
                    h = h.wrapping_add(mix(m.start, m.end, m.id));
                    Control::Continue
                })
                .expect("kernel scan");
                (c, h)
            });
            let (to4, (co4, ho4)) = time_scan(|| {
                d04s.find_overlapping_iter(&text).fold((0u64, 0u64), |(c, h), m| {
                    (
                        c + 1,
                        h.wrapping_add(mix(m.start() as u32, m.end() as u32, m.value() as u32 + 1)),
                    )
                })
            });
            let o_agree = (cok, hok) == (co4, ho4);
            all_agree &= o_agree;
            agreement.push(json!({
                "workload": label, "mode": "overlapping", "engines_agree": o_agree,
                "matches": cok, "digest": hok,
            }));
            scans.push(row(label, "overlapping", "production_kernel", tok, cok, hok, None));
            scans.push(row(label, "overlapping", "daachorse_0_4_1_standard", to4, co4, ho4, None));

            println!(
                "{label} scale={scale}: leftmost kernel={tk:.4}s d04={t4:.4}s ratio={:.2} | matches={ck} agree={agree} | overlapping kernel={tok:.4}s d04_standard={to4:.4}s agree={o_agree}",
                tk / t4
            );
        }
    }

    let out = json!({
        "schema": "dragonfly-da03-production-kernel-benchmark/v01",
        "directive": "DRAGONFLY-I-DA-01-V01",
        "phase": "DA-03",
        "subject": "rust/dragonfly/crates/dragonfly-aho (production kernel, R2 port)",
        "patterns": scale,
        "inventories": "labelled synthetic (no upstream or consumer lexicon)",
        "text_bytes": TEXT_BYTES,
        "seed": SEED,
        "scan_repetitions": SCAN_REPS,
        "build_repetitions": BUILD_REPS,
        "host": "AMD Ryzen 7 5800X3D, 8 cores / 16 logical, 31.9 GiB, Windows 11 Pro, x86_64-pc-windows-msvc",
        "toolchain": "rustc 1.96.0",
        "build_profile": build_profile,
        "reference_dependencies": { "daachorse_04": "=0.4.1" },
        "construction": Value::Object(construction),
        "scans": scans,
        "agreement": agreement,
        "all_engines_agree": all_agree,
    });
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("benchmarks")
        .join(format!("DA03-PROD-KERNEL-{scale}-V01.json"));
    std::fs::write(&path, serde_json::to_string_pretty(&out).unwrap() + "\n")
        .expect("write benchmark receipt");
    println!("wrote {}", path.display());
    if !all_agree {
        eprintln!("ENGINE DISAGREEMENT: see the agreement array");
        std::process::exit(1);
    }
}
