//! DW-02 paired measurement harness.
//!
//! Usage (release, from `experiments/dragonfly-double-wing-v01/harness`):
//! `cargo run --release --bin dw_bench -- <patterns> <workloads csv> <text_bytes> <warmups> <reps> <out.json> <label>`
//!
//! - Inventory and text come from the DA-03 generators (`dragonfly-da03-treatments`), seed 20261206.
//! - Engines: R2 (`dragonfly-aho`, incumbent), Double Wing (`dragonfly-aho-dw`, successor),
//!   Daachorse 0.4.1 and 5.1.0 (references). All run leftmost-longest.
//! - Output obligation for every engine: count and an order-independent digest of `(start, end, id)`, folded
//!   inside the timed closure. No engine is timed on a counter-only path.
//! - Verification (untimed): every engine must agree on count and digest before any timing is accepted.
//!   Reproduction (untimed): the R2 digest must equal the DA-06 receipt for W0 and W2 at 25,000 patterns.
//! - Timing: warm-ups, then measured observations, with the engine order rotated per observation.
//!   The median is reported with the observed range. Every observation is kept.
//! - Allocation: a counting allocator reports allocation calls in one steady-state scan per engine.
//!   The counter is a measurement instrument of this binary only.

use std::alloc::{GlobalAlloc, Layout, System};
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::time::Instant;

use dragonfly_da03_treatments::workload::{inventory, workload_text, Family, Workload};
use serde_json::{json, Value};

use daachorse_04::{DoubleArrayAhoCorasickBuilder as B04, MatchKind as MK04};
use daachorse_50::{DoubleArrayAhoCorasickBuilder as B50, MatchKind as MK50};

use dragonfly_aho as r2;
use dragonfly_aho_dw as dw;

const SEED: u64 = 20261206;

struct Counting;

static ALLOC_CALLS: AtomicU64 = AtomicU64::new(0);

// Measurement instrument: forwards every request to the system allocator and counts it.
unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let p = System.alloc(layout);
        if !p.is_null() {
            ALLOC_CALLS.fetch_add(1, Relaxed);
        }
        p
    }

    unsafe fn dealloc(&self, p: *mut u8, layout: Layout) {
        System.dealloc(p, layout);
    }

    unsafe fn realloc(&self, p: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        let q = System.realloc(p, layout, new_size);
        if !q.is_null() {
            ALLOC_CALLS.fetch_add(1, Relaxed);
        }
        q
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

/// Order-independent digest of one match.
fn mix(start: u32, end: u32, id: u32) -> u64 {
    let mut z = (start as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15) ^ (((end as u64) << 32) | id as u64);
    z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
    z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
    z ^ (z >> 31)
}

enum Engine {
    R2(r2::Automaton),
    Dw(dw::Automaton),
    D04(daachorse_04::DoubleArrayAhoCorasick),
    D50(daachorse_50::DoubleArrayAhoCorasick<u32>),
}

impl Engine {
    fn name(&self) -> &'static str {
        match self {
            Engine::R2(_) => "r2_incumbent",
            Engine::Dw(_) => "double_wing",
            Engine::D04(_) => "daachorse_0_4_1",
            Engine::D50(_) => "daachorse_5_1_0",
        }
    }

    /// One complete leftmost-longest scan. Returns (matches, digest). The fold is part of the work.
    #[inline(never)]
    fn scan(&self, text: &[u8]) -> (u64, u64) {
        match self {
            Engine::R2(a) => {
                let mut sc = r2::Scratch::new();
                let (mut c, mut h) = (0u64, 0u64);
                a.leftmost_longest(text, &mut sc, r2::Budget::UNLIMITED, |m| {
                    c += 1;
                    h = h.wrapping_add(mix(m.start, m.end, m.id));
                    r2::Control::Continue
                })
                .expect("r2 scan");
                (c, h)
            }
            Engine::Dw(a) => {
                let mut sc = dw::Scratch::new();
                let (mut c, mut h) = (0u64, 0u64);
                a.leftmost_longest(text, &mut sc, dw::Budget::UNLIMITED, |m| {
                    c += 1;
                    h = h.wrapping_add(mix(m.start, m.end, m.id));
                    dw::Control::Continue
                })
                .expect("dw scan");
                (c, h)
            }
            Engine::D04(a) => a.leftmost_find_iter(text).fold((0u64, 0u64), |(c, h), m| {
                (
                    c + 1,
                    h.wrapping_add(mix(m.start() as u32, m.end() as u32, m.value() as u32 + 1)),
                )
            }),
            Engine::D50(a) => a.leftmost_find_iter(text).fold((0u64, 0u64), |(c, h), m| {
                (
                    c + 1,
                    h.wrapping_add(mix(m.start() as u32, m.end() as u32, m.value() as u32 + 1)),
                )
            }),
        }
    }

    fn retained_bytes(&self) -> usize {
        match self {
            Engine::R2(a) => a.stats().retained_bytes,
            Engine::Dw(a) => a.stats().retained_bytes,
            Engine::D04(a) => a.heap_bytes(),
            Engine::D50(a) => a.heap_bytes(),
        }
    }
}

fn build_engine(which: &str, bytes: &[&[u8]], kp: &[r2::Pattern<'_>], dp: &[dw::Pattern<'_>]) -> Engine {
    match which {
        "r2" => Engine::R2(r2::Automaton::build(kp, r2::Limits::ENVELOPE).expect("r2 build")),
        "dw" => Engine::Dw(dw::Automaton::build(dp, dw::Limits::ENVELOPE).expect("dw build")),
        "d04" => Engine::D04(
            B04::new()
                .match_kind(MK04::LeftmostLongest)
                .build(bytes)
                .expect("daachorse 0.4.1 build"),
        ),
        "d50" => Engine::D50(
            B50::new()
                .match_kind(MK50::LeftmostLongest)
                .build(bytes)
                .expect("daachorse 5.1.0 build"),
        ),
        other => panic!("unknown engine {other}"),
    }
}

fn median(mut xs: Vec<f64>) -> f64 {
    xs.sort_by(|a, b| a.partial_cmp(b).expect("finite"));
    xs[xs.len() / 2]
}

fn workload_by_name(name: &str) -> Workload {
    match name {
        "W0" => Workload::W0,
        "W1" => Workload::W1,
        "W2" => Workload::W2,
        "W3" => Workload::W3,
        "W4" => Workload::W4,
        "W5" => Workload::W5,
        other => panic!("unknown workload {other}"),
    }
}

/// DA-06 receipt values for leftmost-longest at 25,000 patterns and 8 MiB text (reproduction check).
fn da06_reference(workload: &str) -> Option<(u64, u64)> {
    match workload {
        "W0" => Some((2_169_691, 8_442_747_678_838_643_336)),
        "W2" => Some((1_430_792, 16_125_831_649_034_359_082)),
        _ => None,
    }
}

fn main() {
    let started = Instant::now();
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 8 {
        eprintln!("usage: dw_bench <patterns> <workloads csv> <text_bytes> <warmups> <reps> <out.json> <label>");
        std::process::exit(2);
    }
    let scale: usize = args[1].parse().expect("patterns");
    let workloads: Vec<&str> = args[2].split(',').collect();
    let text_bytes: usize = args[3].parse().expect("text bytes");
    let warmups: usize = args[4].parse().expect("warmups");
    let reps: usize = args[5].parse().expect("reps");
    let out_path = PathBuf::from(&args[6]);
    let label = args[7].clone();

    let inv = inventory(Family::Lexical, scale, SEED);
    let owned: Vec<Vec<u8>> = inv.clone();
    let kp: Vec<r2::Pattern<'_>> = owned
        .iter()
        .enumerate()
        .map(|(i, s)| r2::Pattern {
            bytes: s,
            id: i as u32 + 1,
        })
        .collect();
    let dp: Vec<dw::Pattern<'_>> = owned
        .iter()
        .enumerate()
        .map(|(i, s)| dw::Pattern {
            bytes: s,
            id: i as u32 + 1,
        })
        .collect();
    let bytes: Vec<&[u8]> = owned.iter().map(|s| s.as_slice()).collect();

    // Construction, untimed for ratios: median of five builds per engine, plus retained bytes.
    let mut construction = serde_json::Map::new();
    let mut retained = serde_json::Map::new();
    for which in ["r2", "dw", "d04", "d50"] {
        let mut times = Vec::new();
        for _ in 0..5 {
            let t = Instant::now();
            let e = build_engine(which, &bytes, &kp, &dp);
            times.push(t.elapsed().as_secs_f64());
            std::hint::black_box(&e);
        }
        let engine = build_engine(which, &bytes, &kp, &dp);
        retained.insert(engine.name().into(), json!(engine.retained_bytes()));
        construction.insert(engine.name().into(), json!({ "median_build_seconds": median(times) }));
    }

    // Engines for the workloads. Built once, outside timing.
    let engines: Vec<Engine> = ["r2", "dw", "d04", "d50"]
        .iter()
        .map(|which| build_engine(which, &bytes, &kp, &dp))
        .collect();

    let mut verification = Vec::new();
    let mut timing = Vec::new();
    let mut allocations = serde_json::Map::new();
    let mut ratios = serde_json::Map::new();
    let mut all_agree = true;

    for name in &workloads {
        let w = workload_by_name(name);
        let text = workload_text(w, &inv, text_bytes, SEED);

        // Verification: every engine must match the reference (R2) on count and digest.
        let reference = engines[0].scan(&text);
        for e in &engines {
            let got = e.scan(&text);
            let agrees = got == reference;
            all_agree &= agrees;
            verification.push(json!({
                "workload": name,
                "engine": e.name(),
                "matches": got.0,
                "digest": got.1,
                "agrees_with_r2": agrees,
            }));
        }
        // The DA-06 reference values exist for 25,000 patterns only; other scales compare engines to each other.
        let reproduction = (scale == 25_000)
            .then(|| da06_reference(name))
            .flatten()
            .map(|(count, digest)| {
            json!({
                "workload": name,
                "da06_matches": count,
                "da06_digest": digest,
                "r2_matches": reference.0,
                "r2_digest": reference.1,
                "reproduces": reference == (count, digest),
            })
        });
        if let Some(r) = &reproduction {
            if r["reproduces"] != json!(true) {
                all_agree = false;
            }
        }
        if let Some(r) = reproduction {
            verification.push(json!({ "reproduction": r }));
        }

        // Steady-state allocations of one scan per engine (after the warm-up above).
        for e in &engines {
            let before = ALLOC_CALLS.load(Relaxed);
            std::hint::black_box(e.scan(&text));
            let calls = ALLOC_CALLS.load(Relaxed) - before;
            allocations.insert(format!("{name}:{}", e.name()), json!(calls));
        }

        // Timing: warm-ups, then rotated observations.
        let n = engines.len();
        for i in 0..warmups {
            for k in 0..n {
                std::hint::black_box(engines[(k + i) % n].scan(&text));
            }
        }
        let mut obs: Vec<Vec<f64>> = vec![Vec::new(); n];
        for i in 0..reps {
            for k in 0..n {
                let idx = (k + i) % n;
                let t = Instant::now();
                let r = engines[idx].scan(&text);
                let dt = t.elapsed().as_secs_f64();
                std::hint::black_box(r);
                obs[idx].push(dt);
            }
        }
        let mut medians = std::collections::BTreeMap::new();
        for (idx, e) in engines.iter().enumerate() {
            let med = median(obs[idx].clone());
            let lo = obs[idx].iter().cloned().fold(f64::INFINITY, f64::min);
            let hi = obs[idx].iter().cloned().fold(f64::NEG_INFINITY, f64::max);
            medians.insert(e.name(), med);
            timing.push(json!({
                "workload": name,
                "engine": e.name(),
                "median_seconds": med,
                "min_seconds": lo,
                "max_seconds": hi,
                "observations_seconds": obs[idx],
            }));
        }
        let dw_med = medians["double_wing"];
        let r2_med = medians["r2_incumbent"];
        let d04_med = medians["daachorse_0_4_1"];
        let d50_med = medians["daachorse_5_1_0"];
        ratios.insert(
            format!("{name}"),
            json!({
                "double_wing_over_daachorse_0_4_1": dw_med / d04_med,
                "double_wing_over_r2": dw_med / r2_med,
                "double_wing_over_daachorse_5_1_0": dw_med / d50_med,
                "r2_over_daachorse_0_4_1": r2_med / d04_med,
                "daachorse_0_4_1_over_5_1_0": d04_med / d50_med,
            }),
        );
    }

    // Double Wing representation accounting (A1: hot, cold and total reported separately).
    let dw_stats = match &engines[1] {
        Engine::Dw(a) => {
            let s = a.stats();
            json!({
                "states": s.states,
                "slots": s.slots,
                "blocks": s.blocks,
                "hot_bytes": s.hot_bytes,
                "cold_bytes": s.cold_bytes,
                "dense_states": s.dense_states,
                "dense_bytes": s.dense_bytes,
                "retained_bytes": s.retained_bytes,
            })
        }
        _ => Value::Null,
    };

    let out = json!({
        "schema": "dragonfly-double-wing-measurement/v02",
        "directive": std::env::var("DW_DIRECTIVE").unwrap_or_else(|_| "DRAGONFLY-I-DW-01-V01".into()),
        "double_wing_stats": dw_stats,
        "label": label,
        "patterns": scale,
        "inventory": "labelled synthetic lexical family (Alex-shaped; DA-03 generator, reused by path)",
        "seed": SEED,
        "text_bytes": text_bytes,
        "warmups": warmups,
        "observations": reps,
        "host": "AMD Ryzen 7 5800X3D, 8 cores / 16 logical, 31.9 GiB, Windows 11 Pro, x86_64-pc-windows-msvc",
        "toolchain": "rustc 1.96.0",
        "build_profile": if cfg!(debug_assertions) { "debug (INVALID for timing)" } else { "release" },
        "reference_dependencies": { "daachorse_04": "=0.4.1", "daachorse_50": "=5.1.0" },
        "all_engines_agree": all_agree,
        "verification": verification,
        "construction": Value::Object(construction),
        "retained_bytes": Value::Object(retained),
        "steady_scan_allocation_calls": Value::Object(allocations),
        "timing": timing,
        "ratios": Value::Object(ratios),
        "process_wall_seconds": started.elapsed().as_secs_f64(),
    });
    std::fs::write(&out_path, serde_json::to_string_pretty(&out).unwrap() + "\n").expect("write receipt");
    println!("wrote {}", out_path.display());
    println!("all_engines_agree = {all_agree}");
}
