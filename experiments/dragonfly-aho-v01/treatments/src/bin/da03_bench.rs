//! DA-03 measurement binary. Run in release, one process at a time, with nothing else running.
//!
//! Usage: `da03_bench <patterns>`. Writes `../benchmarks/DA03-BENCH-<patterns>-V01.json`.
//!
//! For the Lexical inventory (the T-BUILD and T-MEM inventory): construction time as the median of
//! five builds, and for one build the peak heap above baseline, the allocation calls and the
//! retained bytes. For every family: steady-state leftmost-longest scans (median of seven after
//! one warm-up) for R0 (kernel), R1, R2, Daachorse 0.4.1 and Daachorse 5.1.0; overlapping scans for
//! R0, R1, R2 and Daachorse 0.4.1 (standard match kind); output materialization for R0, R2 and
//! Daachorse 0.4.1; and the allocation calls of one steady-state leftmost scan per engine.
//! Each leftmost engine's matches are digested and must agree; so must the overlapping engines'.
//!
//! The counting allocator below is a measurement instrument. It exists only in this binary. The
//! Dragonfly crates are not affected.
//!
//! The engine label `R0_kernel` names the production kernel as it stood at commit 5fd02834 (the
//! sparse R0 reference). The chain in `benchmarks/DA03-BENCH-*-V01.json` was measured with it. The
//! ported R2 kernel is measured by `da03_prod`, which writes `benchmarks/DA03-PROD-KERNEL-*`.

use std::alloc::{GlobalAlloc, Layout, System};
use std::path::PathBuf;
use std::sync::atomic::{AtomicI64, AtomicU64, Ordering::Relaxed};
use std::time::Instant;

use dragonfly_aho::{
    Automaton, Budget, Control, Limits, Match as KMatch, Pattern as KPattern, Scratch as KScratch,
};
use dragonfly_da03_treatments::packed::{build, Dense, Match};
use dragonfly_da03_treatments::workload::{inventory, workload_text, Family, Workload};
use daachorse_04::{
    DoubleArrayAhoCorasick as A04, DoubleArrayAhoCorasickBuilder as B04, MatchKind as MK04,
};
use daachorse_50::{
    DoubleArrayAhoCorasick as A50, DoubleArrayAhoCorasickBuilder as B50, MatchKind as MK50,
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

/// Order-independent digest of one match. Identifiers are the inventory index plus one.
fn mix(start: u32, end: u32, id: u32) -> u64 {
    let mut z = (start as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15)
        ^ (((end as u64) << 32) | id as u64);
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

/// Median of `n` timed runs of `f`, after one untimed warm-up.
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

/// Allocation calls made by one invocation of `f`.
fn alloc_calls<T>(f: impl FnOnce() -> T) -> (T, u64) {
    let before = ALLOC_CALLS.load(Relaxed);
    let v = f();
    (v, ALLOC_CALLS.load(Relaxed) - before)
}

fn construction_row<T>(build_fn: impl Fn() -> T, retained: impl Fn(&T) -> usize) -> Value {
    let median = median_build(|| {
        let v = build_fn();
        std::hint::black_box(&v);
    });
    let (obj, single) = measure_build(&build_fn);
    let ret = retained(&obj);
    drop(obj);
    let mut row = single.as_object().cloned().unwrap_or_default();
    row.insert("median_build_seconds".into(), json!(median));
    row.insert("retained_bytes".into(), json!(ret));
    Value::Object(row)
}

fn build_d04(bytes: &[&[u8]], kind: MK04) -> A04 {
    B04::new()
        .match_kind(kind)
        .build(bytes)
        .expect("daachorse 0.4.1 build")
}

fn build_d50(bytes: &[&[u8]]) -> A50<u32> {
    B50::new()
        .match_kind(MK50::LeftmostLongest)
        .build(bytes)
        .expect("daachorse 5.1.0 build")
}

fn row(
    workload: &str,
    mode: &str,
    engine: &str,
    secs: f64,
    text_bytes: usize,
    count: u64,
    digest: u64,
    allocs: Option<u64>,
) -> Value {
    let mib = text_bytes as f64 / (1u64 << 20) as f64;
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
        .expect("usage: da03_bench <patterns>");
    let dense = Dense::Depth {
        max_depth: 2,
        cap_states: 16384,
    };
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
        let refs: Vec<(&[u8], u32)> = inv
            .iter()
            .enumerate()
            .map(|(i, s)| (s.as_slice(), i as u32 + 1))
            .collect();
        let d_refs: Vec<&[u8]> = inv.iter().map(|s| s.as_slice()).collect();

        if family == Family::Lexical {
            construction.insert(
                "R0_kernel".into(),
                construction_row(
                    || Automaton::build(&kp, Limits::ENVELOPE).expect("R0 build"),
                    |a| a.stats().retained_bytes,
                ),
            );
            construction.insert(
                "R1_packed".into(),
                construction_row(
                    || build(&refs, Dense::None).expect("R1 build"),
                    |p| p.retained_bytes(),
                ),
            );
            construction.insert(
                "R2_dense_depth2".into(),
                construction_row(
                    || build(&refs, dense).expect("R2 build"),
                    |p| p.retained_bytes(),
                ),
            );
            construction.insert(
                "daachorse_0_4_1_leftmost".into(),
                construction_row(
                    || build_d04(&d_refs, MK04::LeftmostLongest),
                    |a| a.heap_bytes(),
                ),
            );
            construction.insert(
                "daachorse_5_1_0_leftmost".into(),
                construction_row(|| build_d50(&d_refs), |a| a.heap_bytes()),
            );
        }

        // Engines for this family's scans. Built once, outside any timed region.
        let a0 = Automaton::build(&kp, Limits::ENVELOPE).expect("R0 build");
        let p1 = build(&refs, Dense::None).expect("R1 build");
        let p2 = build(&refs, dense).expect("R2 build");
        let d04 = build_d04(&d_refs, MK04::LeftmostLongest);
        let d04s = build_d04(&d_refs, MK04::Standard);
        let d50 = build_d50(&d_refs);

        for w in Workload::ALL.iter().filter(|w| w.family() == family) {
            let text = workload_text(*w, &inv, TEXT_BYTES, SEED);
            let label = w.label();

            // ---- leftmost-longest (matched Alex semantics) ----
            let mut sc0 = KScratch::new();

            let (t0, (c0, h0)) = time_scan(|| {
                let (mut c, mut h) = (0u64, 0u64);
                a0.leftmost_longest(&text, &mut sc0, Budget::UNLIMITED, |m: KMatch| {
                    c += 1;
                    h = h.wrapping_add(mix(m.start, m.end, m.id));
                    Control::Continue
                })
                .expect("R0 scan");
                (c, h)
            });
            let (_, a0_allocs) = alloc_calls(|| {
                a0.leftmost_longest(&text, &mut sc0, Budget::UNLIMITED, |_| Control::Continue)
                    .expect("R0 scan")
            });

            let (t1, (c1, h1)) = time_scan(|| {
                let (mut c, mut h) = (0u64, 0u64);
                p1.leftmost_longest(&text, |m: Match| {
                    c += 1;
                    h = h.wrapping_add(mix(m.start, m.end, m.id));
                });
                (c, h)
            });
            let (_, a1_allocs) = alloc_calls(|| p1.leftmost_longest(&text, |_| {}));

            let (t2, (c2, h2)) = time_scan(|| {
                let (mut c, mut h) = (0u64, 0u64);
                p2.leftmost_longest(&text, |m: Match| {
                    c += 1;
                    h = h.wrapping_add(mix(m.start, m.end, m.id));
                });
                (c, h)
            });
            let (_, a2_allocs) = alloc_calls(|| p2.leftmost_longest(&text, |_| {}));

            let (t4, (c4, h4)) = time_scan(|| {
                d04.leftmost_find_iter(&text).fold((0u64, 0u64), |(c, h), m| {
                    (
                        c + 1,
                        h.wrapping_add(mix(
                            m.start() as u32,
                            m.end() as u32,
                            m.value() as u32 + 1,
                        )),
                    )
                })
            });
            let (_, a4_allocs) = alloc_calls(|| d04.leftmost_find_iter(&text).count());

            let (t5, (c5, h5)) = time_scan(|| {
                d50.leftmost_find_iter(&text).fold((0u64, 0u64), |(c, h), m| {
                    (
                        c + 1,
                        h.wrapping_add(mix(
                            m.start() as u32,
                            m.end() as u32,
                            m.value() as u32 + 1,
                        )),
                    )
                })
            });
            let (_, a5_allocs) = alloc_calls(|| d50.leftmost_find_iter(&text).count());

            let agree = (c0, h0) == (c1, h1) && (c0, h0) == (c2, h2) && (c0, h0) == (c4, h4)
                && (c0, h0) == (c5, h5);
            all_agree &= agree;
            agreement.push(json!({
                "workload": label, "mode": "leftmost", "engines_agree": agree,
                "matches": c0, "digest": h0,
            }));
            scans.push(row(label, "leftmost", "R0_kernel", t0, TEXT_BYTES, c0, h0, Some(a0_allocs)));
            scans.push(row(label, "leftmost", "R1_packed", t1, TEXT_BYTES, c1, h1, Some(a1_allocs)));
            scans.push(row(label, "leftmost", "R2_dense_depth2", t2, TEXT_BYTES, c2, h2, Some(a2_allocs)));
            scans.push(row(label, "leftmost", "daachorse_0_4_1", t4, TEXT_BYTES, c4, h4, Some(a4_allocs)));
            scans.push(row(label, "leftmost", "daachorse_5_1_0", t5, TEXT_BYTES, c5, h5, Some(a5_allocs)));

            // ---- materialization (leftmost, matches stored in a reused buffer) ----
            let mut buf0: Vec<KMatch> = Vec::new();
            let (tm0, (mc0, _)) = time_scan(|| {
                buf0.clear();
                a0.leftmost_longest(&text, &mut sc0, Budget::UNLIMITED, |m| {
                    buf0.push(m);
                    Control::Continue
                })
                .expect("R0 scan");
                (buf0.len() as u64, 0)
            });
            let mut buf2: Vec<Match> = Vec::new();
            let (tm2, (mc2, _)) = time_scan(|| {
                buf2.clear();
                p2.leftmost_longest(&text, |m| buf2.push(m));
                (buf2.len() as u64, 0)
            });
            let mut buf4: Vec<(u32, u32, u32)> = Vec::new();
            let (tm4, (mc4, _)) = time_scan(|| {
                buf4.clear();
                d04.leftmost_find_iter(&text)
                    .for_each(|m| buf4.push((m.start() as u32, m.end() as u32, m.value() as u32 + 1)));
                (buf4.len() as u64, 0)
            });
            scans.push(row(label, "leftmost_materialized", "R0_kernel", tm0, TEXT_BYTES, mc0, 0, None));
            scans.push(row(label, "leftmost_materialized", "R2_dense_depth2", tm2, TEXT_BYTES, mc2, 0, None));
            scans.push(row(label, "leftmost_materialized", "daachorse_0_4_1", tm4, TEXT_BYTES, mc4, 0, None));

            // ---- overlapping (no arbitration; contract-order enumeration) ----
            let (o0t, (oc0, oh0)) = time_scan(|| {
                let (mut c, mut h) = (0u64, 0u64);
                a0.overlapping(&text, Budget::UNLIMITED, |m| {
                    c += 1;
                    h = h.wrapping_add(mix(m.start, m.end, m.id));
                    Control::Continue
                })
                .expect("R0 scan");
                (c, h)
            });
            let (o1t, (oc1, oh1)) = time_scan(|| {
                let (mut c, mut h) = (0u64, 0u64);
                p1.overlapping(&text, |m: Match| {
                    c += 1;
                    h = h.wrapping_add(mix(m.start, m.end, m.id));
                });
                (c, h)
            });
            let (o2t, (oc2, oh2)) = time_scan(|| {
                let (mut c, mut h) = (0u64, 0u64);
                p2.overlapping(&text, |m: Match| {
                    c += 1;
                    h = h.wrapping_add(mix(m.start, m.end, m.id));
                });
                (c, h)
            });
            let (o4t, (oc4, oh4)) = time_scan(|| {
                d04s.find_overlapping_iter(&text)
                    .fold((0u64, 0u64), |(c, h), m| {
                        (
                            c + 1,
                            h.wrapping_add(mix(
                                m.start() as u32,
                                m.end() as u32,
                                m.value() as u32 + 1,
                            )),
                        )
                    })
            });
            let o_agree = (oc0, oh0) == (oc1, oh1) && (oc0, oh0) == (oc2, oh2) && (oc0, oh0) == (oc4, oh4);
            all_agree &= o_agree;
            agreement.push(json!({
                "workload": label, "mode": "overlapping", "engines_agree": o_agree,
                "matches": oc0, "digest": oh0,
            }));
            scans.push(row(label, "overlapping", "R0_kernel", o0t, TEXT_BYTES, oc0, oh0, None));
            scans.push(row(label, "overlapping", "R1_packed", o1t, TEXT_BYTES, oc1, oh1, None));
            scans.push(row(label, "overlapping", "R2_dense_depth2", o2t, TEXT_BYTES, oc2, oh2, None));
            scans.push(row(label, "overlapping", "daachorse_0_4_1_standard", o4t, TEXT_BYTES, oc4, oh4, None));

            println!(
                "{} scale={scale}: leftmost R0={:.4}s R1={:.4}s R2={:.4}s d04={:.4}s d50={:.4}s | matches={} agree={agree} | overlapping agree={o_agree}",
                label, t0, t1, t2, t4, t5, c0
            );
        }
    }

    let out = json!({
        "schema": "dragonfly-da03-benchmark/v01",
        "directive": "DRAGONFLY-I-DA-01-V01",
        "phase": "DA-03",
        "patterns": scale,
        "inventories": "labelled synthetic (no upstream or consumer lexicon)",
        "text_bytes": TEXT_BYTES,
        "seed": SEED,
        "scan_repetitions": SCAN_REPS,
        "build_repetitions": BUILD_REPS,
        "host": "AMD Ryzen 7 5800X3D, 8 cores / 16 logical, 31.9 GiB, Windows 11 Pro, x86_64-pc-windows-msvc",
        "toolchain": "rustc 1.96.0",
        "build_profile": build_profile,
        "reference_dependencies": { "daachorse_04": "=0.4.1", "daachorse_50": "=5.1.0" },
        "construction": Value::Object(construction),
        "scans": scans,
        "agreement": agreement,
        "all_engines_agree": all_agree,
    });
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("benchmarks")
        .join(format!("DA03-BENCH-{scale}-V01.json"));
    std::fs::write(&path, serde_json::to_string_pretty(&out).unwrap() + "\n")
        .expect("write benchmark receipt");
    println!("wrote {}", path.display());
    if !all_agree {
        eprintln!("ENGINE DISAGREEMENT: see the agreement array");
        std::process::exit(1);
    }
}
