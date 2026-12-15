//! DA-06 bounded sustained operation (DRAGONFLY-I-DA-01-V01, section 63) at the consumer envelope.
//!
//! Load: 200,000 surfaces in a `LexiconStore`. Eight readers scan a fixed text against the generation
//! they hold. One writer applies a mixed mutation stream: replacements that change the recognition
//! (60%), redundant mutations (20%), cancelling pairs that return an entity to its label (10%), and
//! remove-then-restore pairs (10%). One publisher rebuilds from each snapshot with `build_reusing`, and
//! publishes against the generation it is serving. A redundant candidate is counted and not published.
//! Every 25th publication the publisher compiles the served inventory again from scratch and compares its
//! scan answers with the served automaton. Generation retirement is observed through weak references to
//! every published generation.
//!
//! Verified during the run (a violation panics, the thread joins with an error, and the run fails):
//! - no panic in any thread;
//! - publication identifiers are non-decreasing for every reader;
//! - every held generation matches its ledger record (lexical revision, inventory digest, bundle digest);
//! - a held generation names only surfaces of its own inventory and answers the same on a repeated scan;
//! - the publisher reports only `Published` or `Redundant` (one publisher, so no stale or mismatched candidate).
//!
//! Reported per sample (every 10 s) and judged at the end:
//! - stalls: a sample window with no reader scans, no mutations, or no publisher rounds;
//! - retirement: the number of generations still alive, which must stay within the readers plus two;
//! - memory: live Rust heap and Windows working set and private bytes, judged by the growth of the last
//!   third of samples over the middle third (a pre-declared bound of 10%);
//! - the final served generation equals a from-scratch derivation of the final snapshot, and its currency
//!   is `Current` after settling.
//!
//! Usage: `da06_sustained [seconds]`. The default of 900 seconds is the envelope's 15-minute sustained-test
//! planning budget. Run from this directory with `cargo run --release --bin da06_sustained -- 900`.
//! Writes `../receipts/DA06-SUSTAINED-200000-V01.json`; progress lines go to stderr.

use std::alloc::{GlobalAlloc, Layout, System};
use std::collections::{BTreeMap, HashSet};
use std::path::PathBuf;
use std::process::Command;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, Ordering::Relaxed};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};

use dragonfly_alex::{compile_with, scan, IdMode, KnownMatch, LexiconInput, ScopeKey};
use dragonfly_chrysalis::generation::{bundle_digest, inventory_digest};
use dragonfly_chrysalis::{
    BuildLimits, Currency, EntryKey, Generation, LexiconStore, PublishDecision, Publisher,
};
use serde_json::{json, Value};

const COUNT: usize = 200_000;
const READERS: usize = 8;
const TEXT_LABELS: usize = 4_000;
const SAMPLE_SECONDS: u64 = 10;
const CHECK_EVERY_SCANS: u64 = 4_096;
const VERIFY_EVERY_PUBLICATIONS: u64 = 25;
const MEMORY_GROWTH_BOUND: f64 = 1.10;

struct Counting;

static LIVE: AtomicI64 = AtomicI64::new(0);
static PEAK: AtomicI64 = AtomicI64::new(0);

// Measurement instrument: forwards every request to the system allocator and tracks live bytes.
unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let p = System.alloc(layout);
        if !p.is_null() {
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
            let delta = new_size as i64 - layout.size() as i64;
            let live = LIVE.fetch_add(delta, Relaxed) + delta;
            PEAK.fetch_max(live, Relaxed);
        }
        q
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

/// Deterministic generator for the writer's mutation stream.
struct Rng(u64);

impl Rng {
    fn next(&mut self, bound: u64) -> u64 {
        self.0 ^= self.0 << 13;
        self.0 ^= self.0 >> 7;
        self.0 ^= self.0 << 17;
        self.0 % bound
    }
}

/// Alex-shaped synthetic label: three tokens, unique by its numeric token, lowercase ASCII. Same
/// generator as the DA-04 to DA-06 accounting and lifecycle harnesses.
fn label(index: usize) -> String {
    const SYLLABLES: [&str; 16] = [
        "ka", "ro", "mi", "tel", "sen", "dor", "va", "lim", "ash", "bre", "quo", "zan", "fel",
        "ith", "ob", "yr",
    ];
    let first = SYLLABLES[index % 16];
    let second = SYLLABLES[(index / 16) % 16];
    let third = SYLLABLES[(index / 256) % 16];
    format!("{first}{second} {third} {index}")
}

fn input_for(entity: usize, label_text: &str) -> LexiconInput {
    LexiconInput {
        entity_id: format!("entity-{entity}"),
        label: label_text.to_string(),
        aliases: Vec::new(),
        kind: None,
        scope: ScopeKey::default(),
    }
}

fn load(store: &LexiconStore) {
    let mut next = 0;
    while next < COUNT {
        let end = (next + 4096).min(COUNT);
        let batch = (next..end).map(|i| input_for(i, &label(i))).collect();
        store.bulk_upsert(batch).expect("bulk load");
        next = end;
    }
}

/// The fixed text every reader scans. Its labels are initial surfaces, so replacements change its matches.
fn fixed_text() -> String {
    (0..TEXT_LABELS)
        .map(|k| label((k * 49) % COUNT))
        .collect::<Vec<_>>()
        .join(" , ")
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Recorded {
    lexical_revision: u64,
    inventory_digest: [u8; 32],
    bundle_digest: [u8; 32],
}

type Ledger = Arc<Mutex<BTreeMap<u64, Recorded>>>;

fn record_of(candidate: &Generation) -> Recorded {
    Recorded {
        lexical_revision: candidate.lexical_revision(),
        inventory_digest: candidate.inventory_digest(),
        bundle_digest: candidate.bundle_digest(),
    }
}

fn scan_text(generation: &Generation, text: &str) -> Vec<KnownMatch> {
    scan(
        generation.automaton(),
        generation.inventory(),
        text,
        &ScopeKey::default(),
        IdMode::Stable,
    )
    .expect("scan")
}

/// Compiles the served inventory again from scratch and compares its scan answers with the served
/// automaton. Also recomputes the digests the generation reports.
fn verify_served(generation: &Generation, text: &str) -> usize {
    let inventory = generation.inventory();
    let recomputed = inventory_digest(inventory);
    assert_eq!(
        recomputed,
        generation.inventory_digest(),
        "the served inventory does not recompute its digest"
    );
    assert_eq!(
        bundle_digest(inventory, &recomputed, generation.profile(), generation.kernel_limits()),
        generation.bundle_digest(),
        "the served bundle does not recompute its digest"
    );
    let served = scan_text(generation, text);
    let independent = compile_with(inventory, generation.kernel_limits()).expect("independent compile");
    let expected = scan(
        &independent,
        inventory,
        text,
        &ScopeKey::default(),
        IdMode::Stable,
    )
    .expect("scan");
    assert_eq!(served, expected, "the served automaton does not answer for its inventory");
    served.len()
}

fn working_set_and_private_mib() -> (f64, f64) {
    let output = Command::new("powershell")
        .args([
            "-NoProfile",
            "-Command",
            &format!(
                "$p = Get-Process -Id {}; $p.WorkingSet64; $p.PrivateMemorySize64",
                std::process::id()
            ),
        ])
        .output()
        .expect("sample process memory");
    let text = String::from_utf8_lossy(&output.stdout);
    let mut values = text.split_whitespace().map(|v| v.parse::<f64>().unwrap_or(f64::NAN));
    let ws = values.next().unwrap_or(f64::NAN) / 1_048_576.0;
    let private = values.next().unwrap_or(f64::NAN) / 1_048_576.0;
    (ws, private)
}

#[derive(Default)]
struct Counters {
    mutations: AtomicU64,
    applied: AtomicU64,
    redundant_mutations: AtomicU64,
    refused_surfaces: AtomicU64,
    publisher_rounds: AtomicU64,
    published: AtomicU64,
    redundant_candidates: AtomicU64,
    independent_verifications: AtomicU64,
    scans: AtomicU64,
    scan_checks: AtomicU64,
    matches: AtomicU64,
}

fn median(mut values: Vec<f64>) -> f64 {
    values.retain(|v| v.is_finite());
    if values.is_empty() {
        return f64::NAN;
    }
    values.sort_by(|a, b| a.partial_cmp(b).expect("finite"));
    values[values.len() / 2]
}

fn main() {
    let seconds: u64 = std::env::args()
        .nth(1)
        .map(|s| s.parse().expect("duration in seconds"))
        .unwrap_or(900);
    let build_profile = if cfg!(debug_assertions) {
        "debug (INVALID for timing)"
    } else {
        "release"
    };

    let store = Arc::new(LexiconStore::new().expect("store"));
    let load_started = Instant::now();
    load(&store);
    let bulk_load_seconds = load_started.elapsed().as_secs_f64();
    assert_eq!(store.live_keys().expect("live keys"), COUNT);

    let text = Arc::new(fixed_text());
    let publisher = Arc::new(Publisher::new());
    let ledger: Ledger = Arc::new(Mutex::new(BTreeMap::new()));
    let weak_refs: Arc<Mutex<Vec<std::sync::Weak<Generation>>>> = Arc::new(Mutex::new(Vec::new()));
    let counters = Arc::new(Counters::default());
    let stop = Arc::new(AtomicBool::new(false));

    // Initial publication, recorded before any reader starts.
    {
        let first = Generation::build(&store.snapshot().expect("capture"), BuildLimits::CONSUMER)
            .expect("compile");
        let record = record_of(&first);
        let mut guard = ledger.lock().unwrap();
        assert!(matches!(
            publisher.publish(first, None),
            PublishDecision::Published { publication_id: 1 }
        ));
        guard.insert(1, record);
        let served = publisher.current().expect("served");
        weak_refs.lock().unwrap().push(Arc::downgrade(&served));
        drop(served);
        counters.published.fetch_add(1, Relaxed);
    }

    // ---- writer ----
    let writer = {
        let store = Arc::clone(&store);
        let counters = Arc::clone(&counters);
        let stop = Arc::clone(&stop);
        thread::spawn(move || {
            let mut rng = Rng(0x5EED_DA06_0001);
            let mut mirror: Vec<String> = (0..COUNT).map(label).collect();
            let mut next_label = 2 * COUNT;
            let tally = |report: &dragonfly_chrysalis::MutationReport| {
                counters.mutations.fetch_add(1, Relaxed);
                counters
                    .refused_surfaces
                    .fetch_add(report.refused.len() as u64, Relaxed);
                match report.outcome {
                    dragonfly_chrysalis::Outcome::Applied => {
                        counters.applied.fetch_add(1, Relaxed);
                    }
                    dragonfly_chrysalis::Outcome::Redundant => {
                        counters.redundant_mutations.fetch_add(1, Relaxed);
                    }
                }
            };
            while !stop.load(Relaxed) {
                let entity = rng.next(COUNT as u64) as usize;
                match rng.next(100) {
                    // Replacement that changes the recognition.
                    0..=59 => {
                        let fresh = label(next_label);
                        next_label += 1;
                        let report = store
                            .upsert(input_for(entity, &fresh))
                            .expect("replacement");
                        tally(&report);
                        mirror[entity] = fresh;
                    }
                    // Redundant mutation: the request already holds.
                    60..=79 => {
                        let report = store
                            .upsert(input_for(entity, &mirror[entity]))
                            .expect("redundant mutation");
                        assert_eq!(report.outcome, dragonfly_chrysalis::Outcome::Redundant);
                        tally(&report);
                    }
                    // Cancelling pair: move to a fresh label and back again.
                    80..=89 => {
                        let fresh = label(next_label);
                        next_label += 1;
                        let back = mirror[entity].clone();
                        let first = store.upsert(input_for(entity, &fresh)).expect("cancel step");
                        tally(&first);
                        let second = store.upsert(input_for(entity, &back)).expect("cancel step");
                        tally(&second);
                    }
                    // Remove, then restore the same entity.
                    _ => {
                        let removed = store
                            .remove(&EntryKey {
                                entity_id: format!("entity-{entity}"),
                                scope: ScopeKey::default(),
                            })
                            .expect("remove");
                        tally(&removed);
                        let restored = store
                            .upsert(input_for(entity, &mirror[entity]))
                            .expect("restore");
                        tally(&restored);
                    }
                }
                thread::sleep(Duration::from_millis(2));
            }
        })
    };

    // ---- publisher ----
    let publisher_thread = {
        let store = Arc::clone(&store);
        let publisher = Arc::clone(&publisher);
        let ledger = Arc::clone(&ledger);
        let weak_refs = Arc::clone(&weak_refs);
        let counters = Arc::clone(&counters);
        let text = Arc::clone(&text);
        let stop = Arc::clone(&stop);
        thread::spawn(move || {
            while !stop.load(Relaxed) {
                counters.publisher_rounds.fetch_add(1, Relaxed);
                let snapshot = store.snapshot().expect("capture");
                let serving = publisher.current();
                let expected = serving.as_ref().map(|g| g.publication_id());
                let candidate = match &serving {
                    Some(prior) => Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, prior),
                    None => Generation::build(&snapshot, BuildLimits::CONSUMER),
                }
                .expect("compile");
                drop(serving);
                let record = record_of(&candidate);
                let mut guard = ledger.lock().unwrap();
                match publisher.publish(candidate, expected) {
                    PublishDecision::Published { publication_id } => {
                        guard.insert(publication_id, record);
                        drop(guard);
                        let generation = publisher.current().expect("just published");
                        weak_refs.lock().unwrap().push(Arc::downgrade(&generation));
                        let published = counters.published.fetch_add(1, Relaxed) + 1;
                        if published % VERIFY_EVERY_PUBLICATIONS == 0 {
                            verify_served(&generation, &text);
                            counters.independent_verifications.fetch_add(1, Relaxed);
                        }
                    }
                    PublishDecision::Redundant { .. } => {
                        drop(guard);
                        counters.redundant_candidates.fetch_add(1, Relaxed);
                    }
                    other => panic!("unexpected publication decision: {other:?}"),
                }
            }
        })
    };

    // ---- readers ----
    let readers: Vec<_> = (0..READERS)
        .map(|_| {
            let publisher = Arc::clone(&publisher);
            let ledger = Arc::clone(&ledger);
            let counters = Arc::clone(&counters);
            let text = Arc::clone(&text);
            let stop = Arc::clone(&stop);
            thread::spawn(move || {
                let mut last = 0u64;
                let mut local_scans = 0u64;
                while !stop.load(Relaxed) {
                    let held = publisher.current().expect("a generation is always served");
                    assert!(
                        held.publication_id() >= last,
                        "publication order went backwards"
                    );
                    last = held.publication_id();
                    let first = scan_text(&held, &text);
                    local_scans += 1;
                    counters.scans.fetch_add(1, Relaxed);
                    counters.matches.fetch_add(first.len() as u64, Relaxed);
                    if local_scans % CHECK_EVERY_SCANS == 0 {
                        let recorded = ledger
                            .lock()
                            .unwrap()
                            .get(&held.publication_id())
                            .copied()
                            .unwrap_or_else(|| {
                                panic!("publication {} is not in the ledger", held.publication_id())
                            });
                        assert_eq!(recorded.lexical_revision, held.lexical_revision(), "revision association");
                        assert_eq!(recorded.inventory_digest, held.inventory_digest(), "inventory digest association");
                        assert_eq!(recorded.bundle_digest, held.bundle_digest(), "bundle digest association");
                        let surfaces: HashSet<u64> =
                            held.inventory().surfaces.iter().map(|s| s.surface_id).collect();
                        for found in &first {
                            assert!(
                                surfaces.contains(&found.surface_id),
                                "a match names a surface outside its generation"
                            );
                        }
                        assert_eq!(scan_text(&held, &text), first, "a held generation changed under its reader");
                        counters.scan_checks.fetch_add(1, Relaxed);
                    }
                }
                local_scans
            })
        })
        .collect();

    // ---- sampler (main thread) ----
    let started = Instant::now();
    let mut samples: Vec<Value> = Vec::new();
    let mut stalls: Vec<Value> = Vec::new();
    let mut max_alive = 0usize;
    let mut currency_counts: BTreeMap<String, u64> = BTreeMap::new();
    let mut prior = (0u64, 0u64, 0u64);
    let mut elapsed = 0u64;
    PEAK.store(LIVE.load(Relaxed), Relaxed);
    while elapsed < seconds {
        let step = (seconds - elapsed).min(SAMPLE_SECONDS);
        thread::sleep(Duration::from_secs(step));
        elapsed += step;
        let t = started.elapsed().as_secs_f64();

        let (ws_mib, private_mib) = working_set_and_private_mib();
        let heap_live = LIVE.load(Relaxed);
        let window_peak = PEAK.load(Relaxed);
        PEAK.store(heap_live, Relaxed);

        let alive = {
            let mut refs = weak_refs.lock().unwrap();
            refs.retain(|w| w.strong_count() > 0);
            refs.len()
        };
        max_alive = max_alive.max(alive);

        let snapshot = store.snapshot().expect("capture");
        let status = publisher.status(&snapshot);
        let currency = match status.map(|s| s.currency()) {
            Some(Currency::Current) => "Current",
            Some(Currency::RecognitionCurrent) => "RecognitionCurrent",
            Some(Currency::RecognitionStale) => "RecognitionStale",
            None => "NothingPublished",
        };
        *currency_counts.entry(currency.to_string()).or_insert(0) += 1;

        let now = (
            counters.scans.load(Relaxed),
            counters.mutations.load(Relaxed),
            counters.publisher_rounds.load(Relaxed),
        );
        let window = (now.0 - prior.0, now.1 - prior.1, now.2 - prior.2);
        prior = now;
        if window.0 == 0 {
            stalls.push(json!({ "t_seconds": t, "kind": "no reader scans in window" }));
        }
        if window.1 == 0 {
            stalls.push(json!({ "t_seconds": t, "kind": "no writer mutations in window" }));
        }
        if window.2 == 0 {
            stalls.push(json!({ "t_seconds": t, "kind": "no publisher rounds in window" }));
        }

        let serving_id = publisher.current().map(|g| g.publication_id());
        let sample = json!({
            "t_seconds": t,
            "lexical_revision": store.revision().expect("revision"),
            "serving_publication_id": serving_id,
            "currency": currency,
            "live_keys": store.live_keys().expect("live keys"),
            "reader_scans_in_window": window.0,
            "mutations_in_window": window.1,
            "publisher_rounds_in_window": window.2,
            "cumulative_scans": now.0,
            "cumulative_mutations": counters.mutations.load(Relaxed),
            "cumulative_published": counters.published.load(Relaxed),
            "cumulative_redundant_candidates": counters.redundant_candidates.load(Relaxed),
            "alive_generations": alive,
            "heap_live_bytes": heap_live,
            "heap_peak_window_bytes": window_peak,
            "working_set_mib": ws_mib,
            "private_memory_mib": private_mib,
        });
        eprintln!(
            "t={t:.0}s rev={} pub={} scans+{} muts+{} rounds+{} alive={} heap={:.1}MiB ws={ws_mib:.1}MiB priv={private_mib:.1}MiB {currency}",
            sample["lexical_revision"],
            sample["serving_publication_id"],
            window.0,
            window.1,
            window.2,
            alive,
            heap_live as f64 / 1_048_576.0,
        );
        samples.push(sample);
    }
    let measured_seconds = started.elapsed().as_secs_f64();

    stop.store(true, Relaxed);
    writer.join().expect("writer thread panicked");
    publisher_thread.join().expect("publisher thread panicked");
    let scans_by_reader: Vec<u64> = readers
        .into_iter()
        .map(|h| h.join().expect("reader thread panicked"))
        .collect();

    // ---- settle and compare with the from-scratch derivation ----
    let final_snapshot = store.snapshot().expect("capture");
    let serving = publisher.current().expect("served");
    let candidate = Generation::build_reusing(&final_snapshot, BuildLimits::CONSUMER, &serving)
        .expect("compile");
    let final_record = record_of(&candidate);
    let settle_decision = {
        let mut guard = ledger.lock().unwrap();
        let decision = publisher.publish(candidate, Some(serving.publication_id()));
        if let PublishDecision::Published { publication_id } = decision {
            guard.insert(publication_id, final_record);
        }
        decision
    };
    assert!(
        matches!(
            settle_decision,
            PublishDecision::Published { .. } | PublishDecision::Redundant { .. }
        ),
        "settling publication: {settle_decision:?}"
    );
    drop(serving);
    let current = publisher.current().expect("served");
    assert_eq!(current.lexical_revision(), final_snapshot.revision());
    let served_matches = verify_served(&current, &text);
    let from_scratch = Generation::build(&final_snapshot, BuildLimits::CONSUMER).expect("compile");
    let final_equal = current.inventory_digest() == from_scratch.inventory_digest()
        && current.bundle_digest() == from_scratch.bundle_digest()
        && scan_text(&current, &text) == scan_text(&from_scratch, &text);
    assert!(final_equal, "the final served generation differs from the from-scratch derivation");
    let final_status = publisher
        .status(&store.snapshot().expect("capture"))
        .expect("status");
    let final_currency = format!("{:?}", final_status.currency());
    assert_eq!(final_status.currency(), Currency::Current, "settled currency");

    // ---- judge ----
    let heap: Vec<f64> = samples
        .iter()
        .map(|s| s["heap_live_bytes"].as_f64().unwrap())
        .collect();
    let ws: Vec<f64> = samples
        .iter()
        .map(|s| s["working_set_mib"].as_f64().unwrap())
        .collect();
    let private: Vec<f64> = samples
        .iter()
        .map(|s| s["private_memory_mib"].as_f64().unwrap())
        .collect();
    let growth = |series: &[f64]| -> Value {
        let n = series.len();
        if n < 6 {
            return json!({ "samples": n, "judged": false });
        }
        let third = n / 3;
        let middle = median(series[third..2 * third].to_vec());
        let last = median(series[2 * third..].to_vec());
        let ratio = last / middle;
        json!({
            "samples": n,
            "middle_third_median": middle,
            "last_third_median": last,
            "last_over_middle": ratio,
            "bound": MEMORY_GROWTH_BOUND,
            "judged": true,
            "pass": ratio <= MEMORY_GROWTH_BOUND,
        })
    };
    let heap_growth = growth(&heap);
    let ws_growth = growth(&ws);
    let private_growth = growth(&private);
    let retirement_bound = READERS + 2;
    let bounded = max_alive <= retirement_bound;

    let totals = json!({
        "reader_scans": counters.scans.load(Relaxed),
        "reader_scans_per_reader": scans_by_reader,
        "reader_checks": counters.scan_checks.load(Relaxed),
        "reader_matches": counters.matches.load(Relaxed),
        "mutations": counters.mutations.load(Relaxed),
        "mutations_applied": counters.applied.load(Relaxed),
        "mutations_redundant": counters.redundant_mutations.load(Relaxed),
        "surfaces_refused_at_admission": counters.refused_surfaces.load(Relaxed),
        "publisher_rounds": counters.publisher_rounds.load(Relaxed),
        "publications": counters.published.load(Relaxed),
        "redundant_candidates": counters.redundant_candidates.load(Relaxed),
        "independent_verifications": counters.independent_verifications.load(Relaxed),
        "final_publication_id": publisher.current().map(|g| g.publication_id()),
        "final_lexical_revision": final_snapshot.revision(),
        "final_live_keys": store.live_keys().expect("live keys"),
    });

    let out = json!({
        "schema": "dragonfly-da06-sustained-operation/v01",
        "directive": "DRAGONFLY-I-DA-01-V01",
        "phase": "DA-06",
        "section": "63 sustained operation",
        "surfaces": COUNT,
        "readers": READERS,
        "text_labels": TEXT_LABELS,
        "planned_duration_seconds": seconds,
        "measured_duration_seconds": measured_seconds,
        "bulk_load_seconds_untimed": bulk_load_seconds,
        "host": "AMD Ryzen 7 5800X3D, 8 cores / 16 logical, 31.9 GiB, Windows 11 Pro, x86_64-pc-windows-msvc",
        "toolchain": "rustc 1.96.0",
        "build_profile": build_profile,
        "mutation_mix": "60% replacement (recognition change), 20% redundant, 10% cancelling pair, 10% remove-and-restore; 2 ms pacing",
        "verdicts": {
            "panics": 0,
            "stalled_windows": stalls.len(),
            "max_alive_generations": max_alive,
            "retirement_bound": retirement_bound,
            "generations_bounded": bounded,
            "heap_live_growth": heap_growth,
            "working_set_growth": ws_growth,
            "private_memory_growth": private_growth,
            "served_matches_on_fixed_text": served_matches,
            "final_equal_to_from_scratch": final_equal,
            "final_currency": final_currency,
            "currency_observed": currency_counts,
            "settling_decision": format!("{settle_decision:?}"),
        },
        "totals": totals,
        "stalls": stalls,
        "samples": samples,
    });
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("receipts")
        .join("DA06-SUSTAINED-200000-V01.json");
    std::fs::write(&path, serde_json::to_string_pretty(&out).expect("json") + "\n")
        .expect("write sustained receipt");
    eprintln!("wrote {}", path.display());
    println!(
        "sustained: {:.1}s, publications {}, reader scans {}, stalls {}, bounded {}, heap growth {:.3}, working-set growth {:.3}",
        measured_seconds,
        counters.published.load(Relaxed),
        counters.scans.load(Relaxed),
        stalls.len(),
        bounded,
        heap_growth["last_over_middle"].as_f64().unwrap_or(f64::NAN),
        ws_growth["last_over_middle"].as_f64().unwrap_or(f64::NAN),
    );
}
