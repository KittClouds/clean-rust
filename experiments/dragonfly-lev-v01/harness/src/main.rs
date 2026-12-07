//! Dragonfly III screen harness (DL-00 section 13).
//!
//! Modes:
//! - `calibrate <receipt>`: a labelled CALIBRATION run. It measures everything and evaluates no
//!   gate. Its numbers exist only to inform the thresholds frozen by amendment A1.
//! - `screen <receipt>`: the authoritative run. It refuses to start until the A1 thresholds are
//!   frozen (`A1_FROZEN`), then evaluates every gate against them.
//!
//! Timing uses a monotonic clock. Latency samples time only query work. Setup is timed and
//! counted toward the run's aggregate wall-clock, which the receipt reports.

use std::alloc::{GlobalAlloc, Layout, System};
use std::collections::{BTreeMap, HashSet};
use std::fmt::Write as _;
use std::hint::black_box;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Instant;

use dragonfly_lev::{ByteMatcher, Matcher, Policy, Radius};
use dragonfly_lev_chrysalis::{Answer, ApproximateDictionary, FstChangeType, Limits, Query, Status};

// ---------------------------------------------------------------------------------------------
// PF-A1: a counting global allocator. Allocations are counted across every thread.
// ---------------------------------------------------------------------------------------------

struct Counting;
static ALLOCATIONS: AtomicU64 = AtomicU64::new(0);

// SAFETY: every call is forwarded unchanged to the system allocator. Only a counter is added.
unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOCATIONS.fetch_add(1, Ordering::Relaxed);
        System.alloc(layout)
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        System.dealloc(ptr, layout)
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        ALLOCATIONS.fetch_add(1, Ordering::Relaxed);
        System.realloc(ptr, layout, new_size)
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

fn allocations() -> u64 {
    ALLOCATIONS.load(Ordering::SeqCst)
}

// ---------------------------------------------------------------------------------------------
// Fixed parameters.
// ---------------------------------------------------------------------------------------------

const SEED: u64 = 0xDF1A_2026;
const KEYS_25K: usize = 25_000;
const KEYS_200K: usize = 200_000;
const DENSE_STEMS: usize = 60;
const QUERY_COUNT: usize = 200;
const SCAN_QUERY_COUNT: usize = 40;
const TEXT_LEN: usize = 1_000;
const TRANSITION_REPS: usize = 2_000;
const WARMUPS: usize = 3;
const SAMPLES: usize = 7;
const W4_SAMPLES: usize = 5;
const W4_CHECK_QUERIES: usize = 5;
const DIRTY_ADDS: usize = 2_500;
const DIRTY_DELETES: usize = 1_250;
const DIRTY_OVERRIDES: usize = 1_250;

// ---------------------------------------------------------------------------------------------
// Amendment A1 thresholds. They are set from the calibration receipt and frozen before the
// screen. `screen` refuses to run while `A1_FROZEN` is false.
// ---------------------------------------------------------------------------------------------

const A1_FROZEN: bool = true;
const A1_A2_MIN_TRANSITIONS_PER_S: f64 = 11_600_000.0;
const A1_B1_MAX_PRUNED_TO_SCAN_RATIO: f64 = 0.50;
const A1_B2_W0_MAX_US_PER_QUERY: f64 = 2_500.0;
const A1_B2_W1_MAX_US_PER_QUERY: f64 = 7_100.0;
const A1_B4_W4_MAX_US_PER_QUERY: f64 = 5_800.0;

// ---------------------------------------------------------------------------------------------
// Deterministic generation.
// ---------------------------------------------------------------------------------------------

struct Rng(u64);

impl Rng {
    fn next_u64(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }

    fn below(&mut self, bound: usize) -> usize {
        (self.next_u64() % bound as u64) as usize
    }
}

const LETTERS: &[u8; 26] = b"abcdefghijklmnopqrstuvwxyz";

fn letter(rng: &mut Rng) -> char {
    if rng.below(16) == 0 {
        '\u{e9}'
    } else {
        char::from(LETTERS[rng.below(26)])
    }
}

fn word(rng: &mut Rng, min: usize, max: usize) -> String {
    let len = min + rng.below(max - min + 1);
    (0..len).map(|_| letter(rng)).collect()
}

fn sorted_entries(mut words: Vec<String>) -> Vec<(String, u64)> {
    words.sort();
    words
        .into_iter()
        .enumerate()
        .map(|(i, w)| (w, i as u64))
        .collect()
}

/// Uniform random keys, 4 to 12 scalars, sorted, with the index as the value.
fn population(seed: u64, n: usize) -> Vec<(String, u64)> {
    let mut rng = Rng(seed);
    let mut seen = HashSet::with_capacity(n);
    while seen.len() < n {
        seen.insert(word(&mut rng, 4, 12));
    }
    sorted_entries(seen.into_iter().collect())
}

fn stems(seed: u64) -> Vec<String> {
    let mut rng = Rng(seed ^ 0x57EE);
    (0..DENSE_STEMS).map(|_| word(&mut rng, 7, 7)).collect()
}

/// Dense similar keys: each is a stem with one replaced scalar and an optional appended one.
fn dense_population(seed: u64, n: usize, stems: &[String]) -> Vec<(String, u64)> {
    let mut rng = Rng(seed ^ 0xDE57);
    let mut seen = HashSet::with_capacity(n);
    while seen.len() < n {
        let stem = &stems[rng.below(stems.len())];
        let mut chars: Vec<char> = stem.chars().collect();
        let i = rng.below(chars.len());
        chars[i] = letter(&mut rng);
        if rng.below(2) == 0 {
            chars.push(letter(&mut rng));
        }
        seen.insert(chars.into_iter().collect::<String>());
    }
    sorted_entries(seen.into_iter().collect())
}

/// One edit: substitution, insertion, deletion or adjacent transposition.
fn edit_once(rng: &mut Rng, text: &str) -> String {
    let mut c: Vec<char> = text.chars().collect();
    let op = rng.below(4);
    if op == 0 && !c.is_empty() {
        let i = rng.below(c.len());
        c[i] = letter(rng);
    } else if op == 1 {
        let i = rng.below(c.len() + 1);
        let ch = letter(rng);
        c.insert(i, ch);
    } else if op == 2 && !c.is_empty() {
        let i = rng.below(c.len());
        c.remove(i);
    } else if c.len() >= 2 {
        let i = rng.below(c.len() - 1);
        c.swap(i, i + 1);
    } else {
        c.push(letter(rng));
    }
    c.into_iter().collect()
}

/// W0: one edit from a population key. Radius 1.
fn w0_queries(rng: &mut Rng, pop: &[(String, u64)]) -> Vec<String> {
    (0..QUERY_COUNT)
        .map(|_| {
            let idx = rng.below(pop.len());
            edit_once(rng, &pop[idx].0)
        })
        .collect()
}

/// W1: half random words (mostly no match), half two edits from a population key. Radius 2.
fn w1_queries(rng: &mut Rng, pop: &[(String, u64)]) -> Vec<String> {
    (0..QUERY_COUNT)
        .map(|i| {
            if i % 2 == 0 {
                word(rng, 4, 12)
            } else {
                let idx = rng.below(pop.len());
                let once = edit_once(rng, &pop[idx].0);
                edit_once(rng, &once)
            }
        })
        .collect()
}

/// W4: selective confirmation. One edit from a population key. Radius 1.
fn w4_queries(rng: &mut Rng, pop: &[(String, u64)]) -> Vec<String> {
    (0..QUERY_COUNT)
        .map(|_| {
            let idx = rng.below(pop.len());
            edit_once(rng, &pop[idx].0)
        })
        .collect()
}

// ---------------------------------------------------------------------------------------------
// The independent scan baseline: a full-matrix Levenshtein or OSA dynamic program over every
// key, with rolling rows and no band, clipping or pruning. It shares no code with the kernel.
// ---------------------------------------------------------------------------------------------

#[derive(Default)]
struct Rows {
    prev2: Vec<usize>,
    prev: Vec<usize>,
    cur: Vec<usize>,
}

fn full_distance(osa: bool, q: &[char], t: &[char], r: &mut Rows) -> usize {
    let n = q.len();
    r.prev2.clear();
    r.prev2.resize(n + 1, 0);
    r.prev.clear();
    r.prev.extend(0..=n);
    r.cur.clear();
    r.cur.resize(n + 1, 0);
    for (i, &tc) in t.iter().enumerate() {
        let row = i + 1;
        r.cur[0] = row;
        for j in 1..=n {
            let cost = usize::from(tc != q[j - 1]);
            let mut best = (r.prev[j] + 1)
                .min(r.cur[j - 1] + 1)
                .min(r.prev[j - 1] + cost);
            if osa && row >= 2 && j >= 2 && tc == q[j - 2] && t[i - 1] == q[j - 1] {
                best = best.min(r.prev2[j - 2] + 1);
            }
            r.cur[j] = best;
        }
        std::mem::swap(&mut r.prev2, &mut r.prev);
        std::mem::swap(&mut r.prev, &mut r.cur);
    }
    r.prev[n]
}

/// Indices and distances of every population key within `k` of `query`, in key order.
fn scan_indices(
    pop: &[(String, u64)],
    query: &[char],
    k: u8,
    rows: &mut Rows,
    chars: &mut Vec<char>,
    out: &mut Vec<(usize, u8)>,
) {
    out.clear();
    for (idx, (key, _)) in pop.iter().enumerate() {
        chars.clear();
        chars.extend(key.chars());
        let d = full_distance(true, query, chars.as_slice(), rows);
        if d <= usize::from(k) {
            out.push((idx, d as u8));
        }
    }
}

// ---------------------------------------------------------------------------------------------
// Timing.
// ---------------------------------------------------------------------------------------------

/// Runs `f` for `warmups` untimed and `samples` timed iterations. Returns the timed seconds and
/// a checksum that keeps the work observable.
fn timed<F: FnMut() -> u64>(warmups: usize, samples: usize, mut f: F) -> (Vec<f64>, u64) {
    let mut sink = 0u64;
    for _ in 0..warmups {
        sink = sink.wrapping_add(f());
    }
    let mut times = Vec::with_capacity(samples);
    for _ in 0..samples {
        let start = Instant::now();
        sink = sink.wrapping_add(f());
        times.push(start.elapsed().as_secs_f64());
    }
    (times, sink)
}

fn median(mut v: Vec<f64>) -> f64 {
    v.sort_by(f64::total_cmp);
    v[v.len() / 2]
}

// ---------------------------------------------------------------------------------------------
// Dictionary workloads.
// ---------------------------------------------------------------------------------------------

fn build(pop: &[(String, u64)]) -> ApproximateDictionary {
    let dict = ApproximateDictionary::new().expect("new dictionary");
    dict.insert_all(pop.iter().map(|(k, v)| (k.as_str(), *v)))
        .expect("bulk load");
    let change = dict.force_rebuild().expect("rebuild");
    assert_ne!(change, FstChangeType::BuffersModified, "base must be persisted");
    dict
}

fn observed(answer: &Answer) -> Vec<(String, u64, u8)> {
    answer
        .matches
        .iter()
        .map(|m| (m.key.clone(), m.value, m.distance))
        .collect()
}

fn search_one(dict: &ApproximateDictionary, text: &str, radius: u8) -> Answer {
    dict.search(
        Query {
            text,
            policy: Policy::Osa,
            radius: Radius::new(radius).expect("radius"),
        },
        Limits::ENVELOPE,
    )
    .expect("search")
}

/// Untimed correctness check: pruned answers against the full scan, plus completion status.
#[derive(Clone, Copy, Default)]
struct Check {
    queries: usize,
    mismatches: usize,
    incomplete: usize,
    matches: usize,
}

fn check_only(dict: &ApproximateDictionary, pop: &[(String, u64)], queries: &[String], radius: u8) -> Check {
    let mut rows = Rows::default();
    let mut chars = Vec::new();
    let mut out = Vec::new();
    let mut check = Check::default();
    for text in queries {
        let answer = search_one(dict, text, radius);
        let qc: Vec<char> = text.chars().collect();
        scan_indices(pop, &qc, radius, &mut rows, &mut chars, &mut out);
        let scanned: Vec<(String, u64, u8)> = out
            .iter()
            .map(|&(idx, d)| (pop[idx].0.clone(), pop[idx].1, d))
            .collect();
        check.queries += 1;
        check.matches += answer.matches.len();
        if observed(&answer) != scanned {
            check.mismatches += 1;
        }
        if answer.status != Status::Complete {
            check.incomplete += 1;
        }
    }
    check
}

#[derive(Clone, Copy)]
struct Latency {
    per_query_us: f64,
    complete: bool,
    matches_per_pass: usize,
}

/// Median over timed passes of the whole query set, divided by the query count.
fn latency(dict: &ApproximateDictionary, queries: &[String], radius: u8, warmups: usize, samples: usize) -> (Latency, Vec<f64>) {
    let radius_v = Radius::new(radius).expect("radius");
    let mut complete = true;
    let mut matches = 0usize;
    let (times, _) = timed(warmups, samples, || {
        let mut pass = 0usize;
        for text in queries {
            let answer = dict
                .search(
                    Query {
                        text: text.as_str(),
                        policy: Policy::Osa,
                        radius: radius_v,
                    },
                    Limits::ENVELOPE,
                )
                .expect("search");
            complete &= answer.status == Status::Complete;
            pass += answer.matches.len();
        }
        matches = pass;
        pass as u64
    });
    let per_query_us = median(times.clone()) / queries.len() as f64 * 1e6;
    (
        Latency {
            per_query_us,
            complete,
            matches_per_pass: matches,
        },
        times,
    )
}

/// PF-B1: pruned search against the full scan on the same queries, same radius, same outputs.
#[derive(Clone, Copy)]
struct Compare {
    pruned_median_s: f64,
    scan_median_s: f64,
    ratio: f64,
    check: Check,
}

fn compare_with_scan(dict: &ApproximateDictionary, pop: &[(String, u64)], queries: &[String], radius: u8) -> Compare {
    let radius_v = Radius::new(radius).expect("radius");
    let qchars: Vec<Vec<char>> = queries.iter().map(|q| q.chars().collect()).collect();
    let mut rows = Rows::default();
    let mut chars = Vec::new();
    let mut out = Vec::new();

    let (pruned_times, _) = timed(WARMUPS, SAMPLES, || {
        let mut total = 0u64;
        for text in queries {
            let answer = dict
                .search(
                    Query {
                        text: text.as_str(),
                        policy: Policy::Osa,
                        radius: radius_v,
                    },
                    Limits::ENVELOPE,
                )
                .expect("search");
            total += answer.matches.len() as u64;
        }
        total
    });
    let (scan_times, _) = timed(WARMUPS, SAMPLES, || {
        let mut total = 0u64;
        for qc in &qchars {
            scan_indices(pop, qc, radius, &mut rows, &mut chars, &mut out);
            total += out.len() as u64;
        }
        total
    });

    let pruned_median_s = median(pruned_times);
    let scan_median_s = median(scan_times);
    Compare {
        pruned_median_s,
        scan_median_s,
        ratio: pruned_median_s / scan_median_s,
        check: check_only(dict, pop, &queries[..SCAN_QUERY_COUNT.min(queries.len())], radius),
    }
}

/// The dirty mutable dictionary of W3, with its logical model.
struct Dirty {
    dict: ApproximateDictionary,
    model: BTreeMap<String, u64>,
    rebuilds: usize,
    buffered: usize,
}

fn build_dirty(pop: &[(String, u64)], adds: &[String]) -> Dirty {
    let dict = build(pop);
    let mut model: BTreeMap<String, u64> = pop.iter().cloned().collect();
    let mut rng = Rng(SEED ^ 0xD127);
    let mut rebuilds = 0usize;
    let mut buffered = 0usize;
    let mut tally = |change: FstChangeType| match change {
        FstChangeType::FstRebuilt => rebuilds += 1,
        _ => buffered += 1,
    };

    for (i, key) in adds.iter().take(DIRTY_ADDS).enumerate() {
        let value = 2_000_000 + i as u64;
        tally(dict.insert(key, value).expect("add"));
        model.insert(key.clone(), value);
    }
    for _ in 0..DIRTY_DELETES {
        let key = &pop[rng.below(pop.len())].0;
        if model.remove(key).is_some() {
            tally(dict.remove(key).expect("delete"));
        }
    }
    for i in 0..DIRTY_OVERRIDES {
        let (key, _) = &pop[rng.below(pop.len())];
        if model.contains_key(key) {
            let value = 3_000_000 + i as u64;
            tally(dict.insert(key, value).expect("override"));
            model.insert(key.clone(), value);
        }
    }
    Dirty {
        dict,
        model,
        rebuilds,
        buffered,
    }
}

// ---------------------------------------------------------------------------------------------
// Kernel micro-measurements: PF-A1 (allocations) and PF-A2 (throughput).
// ---------------------------------------------------------------------------------------------

struct KernelRun {
    kernel_allocations: u64,
    byte_allocations: u64,
    transitions_per_sample: u64,
    throughput_samples_per_s: Vec<f64>,
    checksum: u64,
}

fn kernel(text: &[char]) -> KernelRun {
    let query = "kittenx";
    let matcher = Matcher::new(query, Policy::Osa, Radius::TWO).expect("matcher");
    let bytes_matcher = ByteMatcher::new(query, Policy::Osa, Radius::TWO).expect("byte matcher");
    let text_bytes: Vec<u8> = text.iter().collect::<String>().into_bytes();

    // PF-A1: count allocations across the transition loops only.
    let before = allocations();
    let mut acc = 0u64;
    let mut state = matcher.start();
    for _ in 0..TRANSITION_REPS {
        for &c in text {
            state = matcher.step(&state, c);
            let v = matcher.verdict(&state);
            acc += u64::from(v.accept.is_some()) + u64::from(v.viable);
            if !v.viable {
                state = matcher.start();
            }
        }
    }
    let kernel_allocations = allocations() - before;
    black_box(acc);

    let before = allocations();
    let mut acc = 0u64;
    let mut bstate = bytes_matcher.start();
    for _ in 0..TRANSITION_REPS {
        for &b in &text_bytes {
            bstate = bytes_matcher.step(&bstate, b);
            let v = bytes_matcher.verdict(&bstate);
            acc += u64::from(v.accept.is_some()) + u64::from(v.viable);
            if !v.viable {
                bstate = bytes_matcher.start();
            }
        }
    }
    let byte_allocations = allocations() - before;
    black_box(acc);

    // PF-A2: throughput. Each sample is TRANSITION_REPS passes over the text.
    let transitions_per_sample = (TRANSITION_REPS * text.len()) as u64;
    let (times, checksum) = timed(WARMUPS, SAMPLES, || {
        let mut acc = 0u64;
        let mut state = matcher.start();
        for _ in 0..TRANSITION_REPS {
            for &c in text {
                state = matcher.step(&state, c);
                let v = matcher.verdict(&state);
                acc += u64::from(v.accept.is_some()) + u64::from(v.viable);
                if !v.viable {
                    state = matcher.start();
                }
            }
        }
        acc
    });
    let throughput_samples_per_s = times
        .iter()
        .map(|t| transitions_per_sample as f64 / t)
        .collect();
    KernelRun {
        kernel_allocations,
        byte_allocations,
        transitions_per_sample,
        throughput_samples_per_s,
        checksum,
    }
}

// ---------------------------------------------------------------------------------------------
// Receipt assembly.
// ---------------------------------------------------------------------------------------------

#[derive(Default)]
struct Receipt {
    fields: Vec<(String, String)>,
}

impl Receipt {
    fn put(&mut self, key: &str, json: String) {
        self.fields.push((key.to_string(), json));
    }

    fn render(&self) -> String {
        let mut out = String::from("{\n");
        for (i, (k, v)) in self.fields.iter().enumerate() {
            let comma = if i + 1 < self.fields.len() { "," } else { "" };
            writeln!(out, "  \"{k}\": {v}{comma}").expect("write");
        }
        out.push_str("}\n");
        out
    }
}

fn js(s: &str) -> String {
    format!("\"{}\"", s.replace('\\', "\\\\").replace('"', "\\\""))
}

fn jn(x: f64) -> String {
    format!("{x:.6}")
}

fn jna(v: &[f64]) -> String {
    let items: Vec<String> = v.iter().map(|x| jn(*x)).collect();
    format!("[{}]", items.join(", "))
}

fn rustc_version() -> String {
    std::process::Command::new("rustc")
        .arg("-V")
        .output()
        .ok()
        .and_then(|o| String::from_utf8(o.stdout).ok())
        .map(|s| s.trim().to_string())
        .unwrap_or_else(|| "unknown".to_string())
}

// ---------------------------------------------------------------------------------------------
// Main.
// ---------------------------------------------------------------------------------------------

fn main() {
    let run_started = Instant::now();
    let args: Vec<String> = std::env::args().collect();
    let (mode, receipt_path) = match (args.get(1), args.get(2)) {
        (Some(m), Some(p)) if m == "calibrate" || m == "screen" => (m.clone(), p.clone()),
        _ => {
            eprintln!("usage: dragonfly-lev-harness <calibrate|screen> <receipt.json>");
            std::process::exit(2);
        }
    };
    let calibration = mode == "calibrate";
    if !calibration && !A1_FROZEN {
        eprintln!("refused: amendment A1 thresholds are not frozen; run calibrate first");
        std::process::exit(3);
    }

    let mut receipt = Receipt::default();
    receipt.put("run_mode", js(if calibration { "CALIBRATION (no gate evaluated)" } else { "SCREEN (A1 gates)" }));
    receipt.put("rustc", js(&rustc_version()));
    receipt.put("seed", format!("{SEED}"));
    receipt.put("keys_25k", format!("{KEYS_25K}"));
    receipt.put("keys_200k", format!("{KEYS_200K}"));
    receipt.put("queries_per_workload", format!("{QUERY_COUNT}"));
    receipt.put("scan_queries", format!("{SCAN_QUERY_COUNT}"));

    // Kernel: PF-A1, PF-A2.
    let text: Vec<char> = {
        let mut rng = Rng(SEED ^ 0x7E47);
        (0..TEXT_LEN).map(|_| letter(&mut rng)).collect()
    };
    let k = kernel(&text);
    let mtps = median(k.throughput_samples_per_s.clone()) / 1e6;
    receipt.put("pf_a1_kernel_allocations", format!("{}", k.kernel_allocations));
    receipt.put("pf_a1_byte_allocations", format!("{}", k.byte_allocations));
    receipt.put("pf_a1_transitions_per_pass", format!("{}", k.transitions_per_sample));
    receipt.put("pf_a2_throughput_Mtps_median", jn(mtps));
    receipt.put("pf_a2_throughput_Mtps_samples", jna(&k.throughput_samples_per_s.iter().map(|x| x / 1e6).collect::<Vec<_>>()));
    println!("PF-A1 kernel allocations over {} transitions: {}", TRANSITION_REPS * TEXT_LEN, k.kernel_allocations);
    println!("PF-A1 byte allocations over {} transitions: {}", TRANSITION_REPS * TEXT_LEN, k.byte_allocations);
    println!("PF-A2 median throughput: {mtps:.2} M transitions/s (checksum {})", k.checksum);

    // W0, W1 at 25k (base dictionary).
    let pop = population(SEED, KEYS_25K);
    let base = build(&pop);
    let mut rng = Rng(SEED ^ 0x0A0A);
    let w0 = w0_queries(&mut rng, &pop);
    let w1 = w1_queries(&mut rng, &pop);

    let (w0_lat, w0_times) = latency(&base, &w0, 1, WARMUPS, SAMPLES);
    let w0_cmp = compare_with_scan(&base, &pop, &w0, 1);
    let w0_check = check_only(&base, &pop, &w0, 1);
    println!(
        "PF-B2 W0 (25k, radius 1): {:.3} us/query, complete={}, PF-B1 pruned/scan ratio {:.4}, scan checks {} mismatches, {} incomplete",
        w0_lat.per_query_us, w0_lat.complete, w0_cmp.ratio, w0_cmp.check.mismatches, w0_cmp.check.incomplete
    );
    receipt.put("w0_per_query_us_median", jn(w0_lat.per_query_us));
    receipt.put("w0_sample_seconds", jna(&w0_times));
    receipt.put("w0_complete", format!("{}", w0_lat.complete));
    receipt.put("w0_matches_per_pass", format!("{}", w0_lat.matches_per_pass));
    receipt.put("w0_full_check_mismatches", format!("{}", w0_check.mismatches));
    receipt.put("w0_full_check_incomplete", format!("{}", w0_check.incomplete));
    receipt.put("pf_b1_pruned_median_s", jn(w0_cmp.pruned_median_s));
    receipt.put("pf_b1_scan_median_s", jn(w0_cmp.scan_median_s));
    receipt.put("pf_b1_ratio", jn(w0_cmp.ratio));
    receipt.put("pf_b1_scan_check_queries", format!("{}", w0_cmp.check.queries));
    receipt.put("pf_b1_scan_check_mismatches", format!("{}", w0_cmp.check.mismatches));
    receipt.put("pf_b1_scan_check_incomplete", format!("{}", w0_cmp.check.incomplete));

    let (w1_lat, w1_times) = latency(&base, &w1, 2, WARMUPS, SAMPLES);
    let w1_check = check_only(&base, &pop, &w1[..SCAN_QUERY_COUNT], 2);
    println!(
        "PF-B2 W1 (25k, radius 2, rare and no-match): {:.3} us/query, complete={}, scan checks {} mismatches",
        w1_lat.per_query_us, w1_lat.complete, w1_check.mismatches
    );
    receipt.put("w1_per_query_us_median", jn(w1_lat.per_query_us));
    receipt.put("w1_sample_seconds", jna(&w1_times));
    receipt.put("w1_complete", format!("{}", w1_lat.complete));
    receipt.put("w1_matches_per_pass", format!("{}", w1_lat.matches_per_pass));
    receipt.put("w1_check_mismatches", format!("{}", w1_check.mismatches));
    receipt.put("w1_check_incomplete", format!("{}", w1_check.incomplete));

    // W2: dense similar keys, many matches per query.
    let stem_list = stems(SEED);
    let dense = dense_population(SEED, KEYS_25K, &stem_list);
    let dense_dict = build(&dense);
    let (w2_lat, w2_times) = latency(&dense_dict, &stem_list, 2, WARMUPS, SAMPLES);
    let w2_check = check_only(&dense_dict, &dense, &stem_list, 2);
    println!(
        "W2 (25k dense, radius 2, {} stems): {:.3} us/query, {} matches per pass, scan checks {} mismatches",
        stem_list.len(), w2_lat.per_query_us, w2_lat.matches_per_pass, w2_check.mismatches
    );
    receipt.put("w2_per_query_us_median", jn(w2_lat.per_query_us));
    receipt.put("w2_sample_seconds", jna(&w2_times));
    receipt.put("w2_complete", format!("{}", w2_lat.complete));
    receipt.put("w2_matches_per_pass", format!("{}", w2_lat.matches_per_pass));
    receipt.put("w2_check_mismatches", format!("{}", w2_check.mismatches));
    receipt.put("w2_check_incomplete", format!("{}", w2_check.incomplete));

    // W3: dirty buffer (additions, deletions, overrides), checked against the logical model.
    let adds = {
        let extra = population(SEED ^ 0xADD5, KEYS_25K / 8);
        let known: HashSet<&str> = pop.iter().map(|(k, _)| k.as_str()).collect();
        extra
            .into_iter()
            .map(|(k, _)| k)
            .filter(|k| !known.contains(k.as_str()))
            .take(DIRTY_ADDS)
            .collect::<Vec<String>>()
    };
    let dirty = build_dirty(&pop, &adds);
    let (w3_lat, w3_times) = latency(&dirty.dict, &w0, 1, WARMUPS, SAMPLES);
    let model_entries: Vec<(String, u64)> = dirty.model.iter().map(|(k, v)| (k.clone(), *v)).collect();
    let w3_check = check_only(&dirty.dict, &model_entries, &w0[..SCAN_QUERY_COUNT], 1);
    let w3_ratio = w3_lat.per_query_us / w0_lat.per_query_us;
    println!(
        "PF-B3 W3 dirty (rebuilds during mutation: {}, buffered changes: {}): {:.3} us/query vs base {:.3} us/query, ratio {:.4}; model checks {} mismatches",
        dirty.rebuilds, dirty.buffered, w3_lat.per_query_us, w0_lat.per_query_us, w3_ratio, w3_check.mismatches
    );
    receipt.put("w3_dirty_per_query_us_median", jn(w3_lat.per_query_us));
    receipt.put("w3_base_per_query_us_median", jn(w0_lat.per_query_us));
    receipt.put("pf_b3_dirty_to_base_ratio", jn(w3_ratio));
    receipt.put("w3_sample_seconds", jna(&w3_times));
    receipt.put("w3_rebuilds_during_mutation", format!("{}", dirty.rebuilds));
    receipt.put("w3_buffered_changes", format!("{}", dirty.buffered));
    receipt.put("w3_logical_entries", format!("{}", model_entries.len()));
    receipt.put("w3_complete", format!("{}", w3_lat.complete));
    receipt.put("w3_model_check_mismatches", format!("{}", w3_check.mismatches));
    receipt.put("w3_model_check_incomplete", format!("{}", w3_check.incomplete));

    // W4: 200k keys, selective confirmation, median of five.
    let build_started = Instant::now();
    let pop200 = population(SEED ^ 0x0020_0000, KEYS_200K);
    let big = build(&pop200);
    let w4_build_s = build_started.elapsed().as_secs_f64();
    let w4 = w4_queries(&mut Rng(SEED ^ 0x4444), &pop200);
    let (w4_lat, w4_times) = latency(&big, &w4, 1, 0, W4_SAMPLES);
    let w4_check = check_only(&big, &pop200, &w4[..W4_CHECK_QUERIES], 1);
    println!(
        "PF-B4 W4 (200k, selective, median of {W4_SAMPLES}): {:.3} us/query, complete={}, build {:.3}s, scan checks {} mismatches",
        w4_lat.per_query_us, w4_lat.complete, w4_build_s, w4_check.mismatches
    );
    receipt.put("w4_build_seconds", jn(w4_build_s));
    receipt.put("w4_per_query_us_median", jn(w4_lat.per_query_us));
    receipt.put("w4_sample_seconds", jna(&w4_times));
    receipt.put("w4_complete", format!("{}", w4_lat.complete));
    receipt.put("w4_matches_per_pass", format!("{}", w4_lat.matches_per_pass));
    receipt.put("w4_check_mismatches", format!("{}", w4_check.mismatches));
    receipt.put("w4_check_incomplete", format!("{}", w4_check.incomplete));

    // Gates (screen) or the labelled calibration suggestion (calibrate).
    if calibration {
        receipt.put("gates", js("NOT EVALUATED: calibration run; thresholds are set by amendment A1"));
    } else {
        let gates = [
            ("PF-A1", k.kernel_allocations == 0 && k.byte_allocations == 0),
            ("PF-A2", mtps * 1e6 >= A1_A2_MIN_TRANSITIONS_PER_S),
            ("PF-B1", w0_cmp.check.mismatches == 0 && w0_cmp.check.incomplete == 0 && w0_cmp.ratio <= A1_B1_MAX_PRUNED_TO_SCAN_RATIO),
            ("PF-B2-W0", w0_lat.per_query_us <= A1_B2_W0_MAX_US_PER_QUERY && w0_lat.complete),
            ("PF-B2-W1", w1_lat.per_query_us <= A1_B2_W1_MAX_US_PER_QUERY && w1_lat.complete),
            ("PF-B3-correct", w3_check.mismatches == 0 && w3_check.incomplete == 0),
            ("PF-B4", w4_lat.per_query_us <= A1_B4_W4_MAX_US_PER_QUERY && w4_lat.complete && w4_check.mismatches == 0 && w4_check.incomplete == 0),
            ("CORRECTNESS", w1_check.mismatches == 0 && w2_check.mismatches == 0 && w0_check.mismatches == 0 && w0_check.incomplete == 0 && w1_check.incomplete == 0 && w2_check.incomplete == 0),
        ];
        let mut all = true;
        let mut body = String::from("{");
        for (i, (id, pass)) in gates.iter().enumerate() {
            all &= *pass;
            println!("GATE {id}: {}", if *pass { "PASS" } else { "FAIL" });
            let sep = if i > 0 { ", " } else { "" };
            write!(body, "{sep}{}: {}", js(id), js(if *pass { "PASS" } else { "FAIL" })).expect("write");
        }
        body.push('}');
        receipt.put("gates", body);
        receipt.put("screen_disposition", js(if all { "ALL GATES PASS" } else { "GATE FAILURE" }));
    }

    let elapsed = run_started.elapsed().as_secs_f64();
    receipt.put("measured_wall_clock_seconds", jn(elapsed));
    std::fs::write(&receipt_path, receipt.render()).expect("write receipt");
    println!("aggregate measured wall-clock for this run: {elapsed:.3} s");
    println!("receipt: {receipt_path}");
}
