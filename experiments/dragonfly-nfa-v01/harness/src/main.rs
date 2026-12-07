//! DN-02 timed screen for `dragonfly-nfa`, under the frozen DN-00 criteria.
//!
//! Measurements (release build, single thread):
//! - PF-1: heap allocations during one steady-state scan of W1 (after warm-up).
//! - PF-2: compile time of 256 rules (about 14,800 instructions), median of 7.
//! - PF-3: W1 throughput, median of 7 after 3 warm-ups.
//! - PF-4: 10 seconds of sustained W1 scanning with one scratch; allocations
//!   during the run, and overall throughput.
//! - Diagnostic only: W2 common-anchor stress (not a frozen threshold).
//!
//! The harness counts allocations with a global counting allocator. It is an
//! experiment tool and is not part of the production crate.

use dragonfly_nfa::{CompileLimits, Matches, Pattern, PreparedInput, Program, Region, Rule, ScanLimits, Scratch, Token};
use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, Instant};

struct Counting;

static ALLOCS: AtomicU64 = AtomicU64::new(0);

// SAFETY: forwards every call to the system allocator, adding only a counter.
unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        ALLOCS.fetch_add(1, Ordering::Relaxed);
        System.alloc(layout)
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        System.dealloc(ptr, layout)
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        ALLOCS.fetch_add(1, Ordering::Relaxed);
        System.realloc(ptr, layout, new_size)
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

struct Rng(u64);

impl Rng {
    fn next(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.0 = x;
        x.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }
    fn below(&mut self, bound: u64) -> u64 {
        self.next() % bound
    }
}

const TOKENS: usize = 200_000;

/// W1: 64 structural rules, each with a capture, a bounded gap, a class and a bounded repetition.
fn w1_rules(rng: &mut Rng) -> Vec<Rule> {
    (0..64)
        .map(|i| {
            let a = rng.below(64) as u32;
            let b = rng.below(64) as u32;
            let c = rng.below(8) as u8;
            Rule::new(
                i,
                Pattern::seq(vec![
                    Pattern::capture(0, Pattern::literal(a)),
                    Pattern::gap(0, 1),
                    Pattern::class(c),
                    Pattern::repeat(Pattern::literal(b), 1, 2),
                ]),
            )
        })
        .collect()
}

/// Token stream for W1: 64 identifiers, random 8-bit class sets, one region.
fn w1_tokens(rng: &mut Rng) -> Vec<Token> {
    (0..TOKENS)
        .map(|i| Token {
            id: rng.below(64) as u32,
            start: 3 * i as u32,
            end: 3 * i as u32 + 2,
            classes: rng.below(256),
        })
        .collect()
}

/// W2 (diagnostic): every rule begins with the common anchor 0; 30 percent of tokens are 0.
fn w2_rules(rng: &mut Rng) -> Vec<Rule> {
    (0..64)
        .map(|i| {
            let b = rng.below(64) as u32;
            Rule::new(
                i,
                Pattern::seq(vec![
                    Pattern::literal(0),
                    Pattern::gap(0, 1),
                    Pattern::class(rng.below(8) as u8),
                    Pattern::repeat(Pattern::literal(b), 1, 2),
                ]),
            )
        })
        .collect()
}

fn w2_tokens(rng: &mut Rng) -> Vec<Token> {
    (0..TOKENS)
        .map(|i| Token {
            id: if rng.below(10) < 3 { 0 } else { 1 + rng.below(63) as u32 },
            start: 3 * i as u32,
            end: 3 * i as u32 + 2,
            classes: rng.below(256),
        })
        .collect()
}

/// 256 rules of 19 two-way alternations each: about 14,800 packed instructions.
fn compile_load() -> Vec<Rule> {
    (0..256u32)
        .map(|r| {
            let items = (0..19u32)
                .map(|k| Pattern::alt(vec![Pattern::literal((r * 31 + k * 7) % 1000), Pattern::literal((r * 17 + k * 13 + 5) % 1000)]))
                .collect();
            Rule::new(r, Pattern::seq(items))
        })
        .collect()
}

fn median(mut values: Vec<f64>) -> f64 {
    values.sort_by(|a, b| a.partial_cmp(b).expect("finite timings"));
    values[values.len() / 2]
}

fn main() {
    let mut timed = Duration::ZERO;
    let mut rng = Rng(0xD1B5_4A32_D192_ED03);
    let limits = CompileLimits::default();

    // PF-2: compile time, 3 warm-ups then 7 timed.
    let load = compile_load();
    for _ in 0..3 {
        Program::compile(&load, &limits).expect("compile load");
    }
    let mut compile_times = Vec::new();
    let mut instructions = 0;
    for _ in 0..7 {
        let start = Instant::now();
        let program = Program::compile(&load, &limits).expect("compile load");
        let elapsed = start.elapsed();
        timed += elapsed;
        compile_times.push(elapsed.as_secs_f64() * 1000.0);
        instructions = program.instruction_count();
    }
    let compile_ms = median(compile_times.clone());
    println!("PF-2 compile: rules=256 instructions={instructions} median_ms={compile_ms:.3} samples_ms={:?}", round(&compile_times));

    // W1 setup.
    let rules = w1_rules(&mut rng);
    let tokens = w1_tokens(&mut rng);
    let regions = [Region { first: 0, end: TOKENS as u32 }];
    let program = Program::compile(&rules, &limits).expect("W1 compiles");
    let input = PreparedInput { tokens: &tokens, regions: &regions, normalization: 1, generation: 1 };
    let mut scratch = Scratch::new();
    let mut out = Matches::new();
    let scan_limits = ScanLimits::default();

    // PF-3 and PF-1: warm-up, then 7 timed scans, then one counted steady-state scan.
    for _ in 0..3 {
        program.scan(&input, &mut scratch, &scan_limits, &mut out).expect("W1 scan");
    }
    let mut scan_times = Vec::new();
    for _ in 0..7 {
        let start = Instant::now();
        program.scan(&input, &mut scratch, &scan_limits, &mut out).expect("W1 scan");
        let elapsed = start.elapsed();
        timed += elapsed;
        scan_times.push(elapsed.as_secs_f64());
    }
    let w1_median = median(scan_times.clone());
    let w1_rate = TOKENS as f64 / w1_median;
    let matches_per_scan = out.len();
    let status = out.status();
    println!(
        "PF-3 W1 throughput: median_ms={:.3} tokens_per_second={:.0} matches_per_scan={matches_per_scan} status={status:?} samples_ms={:?}",
        w1_median * 1000.0,
        w1_rate,
        scan_times.iter().map(|s| s * 1000.0).collect::<Vec<_>>().iter().map(|v| (v * 1000.0).round() / 1000.0).collect::<Vec<_>>()
    );

    ALLOCS.store(0, Ordering::Relaxed);
    let start = Instant::now();
    program.scan(&input, &mut scratch, &scan_limits, &mut out).expect("W1 scan");
    let counted = start.elapsed();
    timed += counted;
    let steady_allocs = ALLOCS.load(Ordering::Relaxed);
    println!("PF-1 steady-state heap allocations in one warm W1 scan: {steady_allocs}");

    // PF-4: 10 seconds of sustained scanning with the same scratch and output.
    let sustain = Duration::from_secs(10);
    ALLOCS.store(0, Ordering::Relaxed);
    let run_start = Instant::now();
    let mut scans = 0u64;
    while run_start.elapsed() < sustain {
        program.scan(&input, &mut scratch, &scan_limits, &mut out).expect("W1 scan");
        scans += 1;
    }
    let run = run_start.elapsed();
    timed += run;
    let sustained_allocs = ALLOCS.load(Ordering::Relaxed);
    let sustained_rate = (scans as f64 * TOKENS as f64) / run.as_secs_f64();
    println!(
        "PF-4 sustained: seconds={:.2} scans={scans} tokens_per_second={sustained_rate:.0} allocations_during_run={sustained_allocs}",
        run.as_secs_f64()
    );

    // Diagnostic: W2 common-anchor stress, 3 warm-ups then 5 timed.
    let w2 = w2_rules(&mut rng);
    let w2_tok = w2_tokens(&mut rng);
    let w2_regions = [Region { first: 0, end: TOKENS as u32 }];
    let w2_program = Program::compile(&w2, &limits).expect("W2 compiles");
    let w2_input = PreparedInput { tokens: &w2_tok, regions: &w2_regions, normalization: 1, generation: 1 };
    for _ in 0..3 {
        w2_program.scan(&w2_input, &mut scratch, &scan_limits, &mut out).expect("W2 scan");
    }
    let mut w2_times = Vec::new();
    for _ in 0..5 {
        let start = Instant::now();
        w2_program.scan(&w2_input, &mut scratch, &scan_limits, &mut out).expect("W2 scan");
        let elapsed = start.elapsed();
        timed += elapsed;
        w2_times.push(elapsed.as_secs_f64());
    }
    println!(
        "DIAG W2 common-anchor: median_ms={:.3} tokens_per_second={:.0} matches_per_scan={} status={:?}",
        median(w2_times.clone()) * 1000.0,
        TOKENS as f64 / median(w2_times),
        out.len(),
        out.status()
    );

    println!("timed experimental wall time (sum of measured sections): {:.2} s", timed.as_secs_f64());
}

fn round(values: &[f64]) -> Vec<f64> {
    values.iter().map(|v| (v * 1000.0).round() / 1000.0).collect()
}
