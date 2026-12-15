//! DA-06 shipping-configuration kernel measurements (`rust/dragonfly/crates/dragonfly-aho`, as shipped).
//!
//! Usage: `da06_shipping <patterns>`, run in release from this directory:
//! `cargo run --release --bin da06_shipping -- <patterns>`. Writes `../benchmarks/DA06-SHIPPING-KERNEL-<patterns>-V01.json`.
//!
//! - At 200,000 patterns: construction of the Alex-shaped lexical inventory (T-BUILD: median of five
//!   release builds) and retained memory against Daachorse 0.4.1 (T-MEM: kernel `Stats::retained_bytes`
//!   against `heap_bytes()`, the explicit capacity accounting of each engine).
//! - At 25,000 patterns: W0 and W2 scans, leftmost-longest (T-SCAN, the matched semantics of the envelope)
//!   and overlapping (reported, not a frozen target), median of seven after one warm-up; the allocation
//!   calls of one steady-state W0 leftmost scan (T-ALLOC).
//!
//! Every kernel scan is checked against Daachorse 0.4.1 (leftmost: `LeftmostLongest`; overlapping:
//! `Standard`) by count and order-independent digest. Run one process at a time with nothing else running.
//!
//! The counting allocator below is a measurement instrument. It exists only in this binary.

use std::alloc::{GlobalAlloc, Layout, System};
use std::path::PathBuf;
use std::sync::atomic::{AtomicI64, AtomicU64, Ordering::Relaxed};
use std::time::Instant;

use daachorse_04::{
    DoubleArrayAhoCorasick as A04, DoubleArrayAhoCorasickBuilder as B04, MatchKind as MK04,
};
use dragonfly_aho::{
    Automaton, Budget, Control, Limits, Match as KMatch, Pattern as KPattern, Scratch as KScratch,
};
use dragonfly_da03_treatments::workload::{inventory, workload_text, Family, Workload};
use serde_json::{json, Value};

const SEED: u64 = 20261206;
const TEXT_BYTES: usize = 8 << 20;
const SCAN_REPS: usize = 7;
const BUILD_REPS: usize = 5;

/// T-BUILD, T-MEM and T-SCAN thresholds from the frozen operating envelope (section 3).
const T_BUILD_SECONDS: f64 = 2.0;
const T_MEM_RATIO: f64 = 2.0;
const T_SCAN_RATIO: f64 = 2.0;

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

fn construction(kp: &[KPattern], d_refs: &[&[u8]]) -> Value {
    // Kernel: median of five builds, then one instrumented build for peak heap and retained bytes.
    let median_kernel = median_build(|| {
        let a = Automaton::build(kp, Limits::ENVELOPE).expect("kernel build");
        std::hint::black_box(&a);
    });
    let (a, single) = measure_build(|| Automaton::build(kp, Limits::ENVELOPE).expect("kernel build"));
    let stats = a.stats();
    drop(a);
    let mut kernel = single.as_object().cloned().unwrap_or_default();
    kernel.insert("median_build_seconds".into(), json!(median_kernel));
    kernel.insert("retained_bytes".into(), json!(stats.retained_bytes));
    kernel.insert("states".into(), json!(stats.states));
    kernel.insert("transitions".into(), json!(stats.transitions));
    kernel.insert("outputs".into(), json!(stats.outputs));

    // Daachorse 0.4.1, leftmost-longest (the Alex-pinned engine), measured the same way.
    let median_d04 = median_build(|| {
        let a = build_d04(d_refs, MK04::LeftmostLongest);
        std::hint::black_box(&a);
    });
    let (a4, single4) = measure_build(|| build_d04(d_refs, MK04::LeftmostLongest));
    let retained4 = a4.heap_bytes();
    drop(a4);
    let mut d04 = single4.as_object().cloned().unwrap_or_default();
    d04.insert("median_build_seconds".into(), json!(median_d04));
    d04.insert("retained_bytes".into(), json!(retained4));

    let kernel_secs = median_kernel;
    let retained_ratio = stats.retained_bytes as f64 / retained4 as f64;
    json!({
        "production_kernel": Value::Object(kernel),
        "daachorse_0_4_1_leftmost": Value::Object(d04),
        "t_build": {
            "threshold_seconds": T_BUILD_SECONDS,
            "median_seconds": kernel_secs,
            "pass": kernel_secs <= T_BUILD_SECONDS,
        },
        "t_mem": {
            "threshold_ratio": T_MEM_RATIO,
            "kernel_retained_bytes": stats.retained_bytes,
            "daachorse_retained_bytes": retained4,
            "ratio": retained_ratio,
            "pass": retained_ratio <= T_MEM_RATIO,
        },
    })
}

fn scans(scale: usize, inv: &[Vec<u8>], kp: &[KPattern], d_refs: &[&[u8]]) -> (Vec<Value>, Vec<Value>, Value, bool) {
    let mut rows: Vec<Value> = Vec::new();
    let mut agreement: Vec<Value> = Vec::new();
    let mut all_agree = true;

    // Engines for the scans. Built once, outside any timed region.
    let a0 = Automaton::build(kp, Limits::ENVELOPE).expect("kernel build");
    let d04 = build_d04(d_refs, MK04::LeftmostLongest);
    let d04s = build_d04(d_refs, MK04::Standard);

    let mut t_scan_rows: Vec<Value> = Vec::new();
    let mut t_alloc = Value::Null;

    for w in [Workload::W0, Workload::W2] {
        debug_assert_eq!(w.family(), Family::Lexical);
        let text = workload_text(w, inv, TEXT_BYTES, SEED);
        let label = w.label();
        let mib = TEXT_BYTES as f64 / (1u64 << 20) as f64;

        // ---- leftmost-longest (T-SCAN) ----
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
        rows.push(json!({
            "workload": label, "mode": "leftmost", "engine": "production_kernel",
            "median_seconds": tk, "mib_per_second": mib / tk, "matches": ck, "digest": hk,
            "allocation_calls_per_steady_scan": ka,
        }));
        rows.push(json!({
            "workload": label, "mode": "leftmost", "engine": "daachorse_0_4_1",
            "median_seconds": t4, "mib_per_second": mib / t4, "matches": c4, "digest": h4,
            "allocation_calls_per_steady_scan": a4,
        }));
        let ratio = tk / t4;
        t_scan_rows.push(json!({
            "workload": label, "kernel_seconds": tk, "daachorse_seconds": t4,
            "ratio": ratio, "threshold_ratio": T_SCAN_RATIO, "pass": ratio <= T_SCAN_RATIO,
        }));
        if w == Workload::W0 {
            t_alloc = json!({
                "workload": label,
                "kernel_allocation_calls_per_steady_leftmost_scan": ka,
                "threshold": 0,
                "pass": ka == 0,
            });
        }

        // ---- overlapping (reported; contract order for the kernel, Standard for Daachorse) ----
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
        rows.push(json!({
            "workload": label, "mode": "overlapping", "engine": "production_kernel",
            "median_seconds": tok, "mib_per_second": mib / tok, "matches": cok, "digest": hok,
        }));
        rows.push(json!({
            "workload": label, "mode": "overlapping", "engine": "daachorse_0_4_1_standard",
            "median_seconds": to4, "mib_per_second": mib / to4, "matches": co4, "digest": ho4,
        }));

        println!(
            "{label} scale={scale}: leftmost kernel={tk:.4}s d04={t4:.4}s ratio={ratio:.2} | matches={ck} agree={agree} | overlapping kernel={tok:.4}s d04_standard={to4:.4}s ratio={:.2} agree={o_agree}",
            tok / to4
        );
    }

    let block = json!({ "t_scan": t_scan_rows, "t_alloc": t_alloc });
    (rows, agreement, block, all_agree)
}

fn main() {
    let scale: usize = std::env::args()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .expect("usage: da06_shipping <patterns>");
    let build_profile = if cfg!(debug_assertions) {
        "debug (INVALID for timing)"
    } else {
        "release"
    };

    let inv = inventory(Family::Lexical, scale, SEED);
    let kp: Vec<KPattern> = inv
        .iter()
        .enumerate()
        .map(|(i, s)| KPattern {
            bytes: s,
            id: i as u32 + 1,
        })
        .collect();
    let d_refs: Vec<&[u8]> = inv.iter().map(|s| s.as_slice()).collect();

    let construction_block = construction(&kp, &d_refs);

    let mut out = json!({
        "schema": "dragonfly-da06-shipping-kernel-benchmark/v01",
        "directive": "DRAGONFLY-I-DA-01-V01",
        "phase": "DA-06",
        "subject": "rust/dragonfly/crates/dragonfly-aho (production kernel, shipping candidate)",
        "patterns": scale,
        "inventory": "labelled synthetic lexical family (Alex-shaped; no upstream or consumer lexicon)",
        "seed": SEED,
        "text_bytes": TEXT_BYTES,
        "scan_repetitions": SCAN_REPS,
        "build_repetitions": BUILD_REPS,
        "host": "AMD Ryzen 7 5800X3D, 8 cores / 16 logical, 31.9 GiB, Windows 11 Pro, x86_64-pc-windows-msvc",
        "toolchain": "rustc 1.96.0",
        "build_profile": build_profile,
        "reference_dependencies": { "daachorse_04": "=0.4.1" },
        "construction": construction_block,
    });

    if scale <= 25_000 {
        let (rows, agreement, block, all_agree) = scans(scale, &inv, &kp, &d_refs);
        out["scans"] = Value::Array(rows);
        out["agreement"] = Value::Array(agreement);
        out["all_engines_agree"] = json!(all_agree);
        out["scan_gates"] = block;
        if !all_agree {
            let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
                .join("..")
                .join("benchmarks")
                .join(format!("DA06-SHIPPING-KERNEL-{scale}-DISAGREEMENT-V01.json"));
            std::fs::write(&path, serde_json::to_string_pretty(&out).unwrap() + "\n")
                .expect("write benchmark receipt");
            eprintln!("ENGINE DISAGREEMENT: see the agreement array");
            std::process::exit(1);
        }
    }

    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("benchmarks")
        .join(format!("DA06-SHIPPING-KERNEL-{scale}-V01.json"));
    std::fs::write(&path, serde_json::to_string_pretty(&out).unwrap() + "\n")
        .expect("write benchmark receipt");
    println!("wrote {}", path.display());
}
