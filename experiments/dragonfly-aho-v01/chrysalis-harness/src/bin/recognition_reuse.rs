//! DA-05 measurement harness: what recognition reuse, renewal and cancellation cost, and whether
//! reused automata recognize what a fresh compile recognizes.
//!
//! Each scale is loaded and published once, and then exercised by four cases:
//!
//! - unchanged: no mutation; the fast path is taken on the fingerprint alone;
//! - metadata-only: a casing change of one label; the fingerprint, inventory and automaton are
//!   unchanged, so the candidate is redundant at publication. Its scan output is checked against
//!   a fresh compile of the same snapshot;
//! - cancellation: one surface is added and removed again before publication;
//! - renewal: one label changes its pattern; the automaton must be rebuilt and published.
//!
//! The population is `scale - 1` entries, so that the cancellation's added surface reaches exactly
//! `scale`, the consumer limit. Scan timings are medians of seven scans of one fixed haystack.
//!
//! Run from this directory with `cargo run --release --bin recognition_reuse -- 25000 100000 200000`.

use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Instant;

use dragonfly_aho::{Automaton, Match};
use dragonfly_alex::{LexiconInput, ScopeKey};
use dragonfly_chrysalis::{
    BuildLimits, EntryKey, Generation, LexiconStore, PublishDecision, Publisher,
};
use serde_json::{json, Value};

/// Net live heap bytes across the process. Single-threaded measurement windows only.
struct Counting;

static LIVE: AtomicUsize = AtomicUsize::new(0);

// SAFETY: every operation is forwarded unchanged to the system allocator; only a counter changes.
unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let pointer = System.alloc(layout);
        if !pointer.is_null() {
            LIVE.fetch_add(layout.size(), Ordering::SeqCst);
        }
        pointer
    }

    unsafe fn dealloc(&self, pointer: *mut u8, layout: Layout) {
        System.dealloc(pointer, layout);
        LIVE.fetch_sub(layout.size(), Ordering::SeqCst);
    }

    unsafe fn realloc(&self, pointer: *mut u8, layout: Layout, new_size: usize) -> *mut u8 {
        let grown = System.realloc(pointer, layout, new_size);
        if !grown.is_null() {
            LIVE.fetch_add(new_size, Ordering::SeqCst);
            LIVE.fetch_sub(layout.size(), Ordering::SeqCst);
        }
        grown
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

fn live() -> usize {
    LIVE.load(Ordering::SeqCst)
}

/// Alex-shaped synthetic label: three tokens, unique by its numeric token. Lowercase ASCII, so the
/// pattern equals the label bytes.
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

/// One entry, one surface: no aliases and no kind, so surfaces equal entries at every scale.
fn entry(index: usize, label: String) -> LexiconInput {
    LexiconInput {
        entity_id: format!("entity-{index}"),
        label,
        aliases: Vec::new(),
        kind: None,
        scope: ScopeKey::default(),
    }
}

/// A haystack of `count` labels drawn from the first `population` entries, in a fixed
/// pseudo-random order, so every scale scans the same kind of text.
fn haystack(population: usize, count: usize) -> Vec<u8> {
    let mut text = Vec::with_capacity(count * 24);
    for k in 0..count {
        let index = ((k as u64).wrapping_mul(2_654_435_761) % population as u64) as usize;
        text.extend_from_slice(label(index).as_bytes());
        text.push(b' ');
    }
    text
}

fn millis(since: Instant) -> f64 {
    since.elapsed().as_secs_f64() * 1_000.0
}

fn median(mut values: Vec<f64>) -> f64 {
    values.sort_by(|a, b| a.partial_cmp(b).expect("finite timing"));
    values[values.len() / 2]
}

fn collect(automaton: &Automaton, text: &[u8]) -> Vec<Match> {
    automaton.collect_leftmost(text).expect("scan")
}

/// Median scan time over seven scans, and the match count of the scan.
fn scan_median(automaton: &Automaton, text: &[u8]) -> (f64, usize) {
    let mut times = Vec::new();
    let mut matches = 0;
    for _ in 0..7 {
        let started = Instant::now();
        matches = collect(automaton, text).len();
        times.push(millis(started));
    }
    (median(times), matches)
}

fn measure(scale: usize) -> Value {
    let loaded = scale - 1;
    let store = LexiconStore::new().expect("store");
    let started = Instant::now();
    let mut next = 0;
    while next < loaded {
        let end = (next + 4096).min(loaded);
        store
            .bulk_upsert((next..end).map(|index| entry(index, label(index))).collect())
            .expect("bulk load");
        next = end;
    }
    let bulk_load_ms = millis(started);
    store.reconstruct().expect("reconstruct");

    // The first publication, built from scratch: the baseline every reuse is compared with.
    let publisher = Publisher::new();
    let snapshot = store.snapshot().expect("snapshot");
    let mut full = Vec::new();
    for _ in 0..3 {
        let started = Instant::now();
        let built = Generation::build(&snapshot, BuildLimits::CONSUMER).expect("build");
        full.push(millis(started));
        drop(built);
    }
    let before = live();
    let first = Generation::build(&snapshot, BuildLimits::CONSUMER).expect("build");
    let generation_retained_bytes = live().saturating_sub(before);
    drop(snapshot);
    assert!(matches!(
        publisher.publish(first, None),
        PublishDecision::Published { publication_id: 1 }
    ));
    let current = publisher.current().expect("published generation");

    let text = haystack(loaded, 50_000);
    let (scan_before_ms, matches_before) = scan_median(&current.automaton(), &text);

    // Unchanged: snapshot acquisition and the fingerprint comparison, median of 5.
    let mut unchanged = Vec::new();
    for _ in 0..5 {
        let started = Instant::now();
        let snapshot = store.snapshot().expect("snapshot");
        let next = Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, &current)
            .expect("reuse");
        unchanged.push(millis(started));
        assert!(next.automaton_reused(), "an unchanged fingerprint must reuse");
        assert_eq!(next.bundle_digest(), current.bundle_digest());
    }
    let snapshot = store.snapshot().expect("snapshot");
    let before = live();
    let reused_generation = Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, &current)
        .expect("reuse");
    let reused_retained_bytes = live().saturating_sub(before);
    drop(reused_generation);
    drop(snapshot);

    // Metadata-only: a casing change to one label. The inventory and the automaton are unchanged.
    let started = Instant::now();
    store
        .upsert(entry(0, label(0).to_uppercase()))
        .expect("metadata upsert");
    let metadata_upsert_ms = millis(started);
    let snapshot = store.snapshot().expect("snapshot");
    let started = Instant::now();
    let metadata = Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, &current)
        .expect("metadata build");
    let metadata_build_ms = millis(started);
    assert!(metadata.automaton_reused(), "a casing change must reuse");
    assert_eq!(metadata.bundle_digest(), current.bundle_digest());
    // Correctness of reuse: the reused automaton recognizes exactly what a fresh compile does.
    let fresh = Generation::build(&snapshot, BuildLimits::CONSUMER).expect("fresh build");
    assert_eq!(fresh.bundle_digest(), metadata.bundle_digest());
    let reuse_equals_fresh = collect(&metadata.automaton(), &text) == collect(&fresh.automaton(), &text);
    assert!(reuse_equals_fresh, "reused automaton disagrees with a fresh compile");
    drop(fresh);
    drop(snapshot);
    let started = Instant::now();
    let decision = publisher.publish(metadata, Some(1));
    let metadata_publish_ms = millis(started);
    assert!(matches!(
        decision,
        PublishDecision::Redundant {
            current_publication_id: 1
        }
    ));

    // Cancellation: a surface is added and removed again before any publication.
    let added = entry(loaded, label(loaded));
    let added_key = EntryKey::of(&added);
    let started = Instant::now();
    store.upsert(added).expect("add");
    store.remove(&added_key).expect("remove");
    let cancellation_mutations_ms = millis(started);
    let snapshot = store.snapshot().expect("snapshot");
    let started = Instant::now();
    let cancelled = Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, &current)
        .expect("cancellation build");
    let cancellation_build_ms = millis(started);
    assert!(cancelled.automaton_reused(), "a cancelled change must reuse");
    drop(snapshot);
    let started = Instant::now();
    let decision = publisher.publish(cancelled, Some(1));
    let cancellation_publish_ms = millis(started);
    assert!(matches!(
        decision,
        PublishDecision::Redundant {
            current_publication_id: 1
        }
    ));

    // Renewal: one label changes its pattern, so the automaton must be rebuilt and published.
    let started = Instant::now();
    store
        .upsert(entry(0, format!("{} renewed", label(0))))
        .expect("renewal");
    let renewal_upsert_ms = millis(started);
    let snapshot = store.snapshot().expect("snapshot");
    let mut coherence = Vec::new();
    for _ in 0..3 {
        let started = Instant::now();
        snapshot.check_coherence().expect("coherent");
        coherence.push(millis(started));
    }
    let before = live();
    let started = Instant::now();
    let renewed = Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, &current)
        .expect("renewal build");
    let renewal_build_ms = millis(started);
    let renewal_retained_bytes = live().saturating_sub(before);
    assert!(!renewed.automaton_reused(), "a changed pattern must rebuild");
    drop(snapshot);
    let (scan_after_ms, matches_after) = scan_median(&renewed.automaton(), &text);
    let started = Instant::now();
    let decision = publisher.publish(renewed, Some(1));
    let renewal_publish_ms = millis(started);
    assert!(matches!(
        decision,
        PublishDecision::Published { publication_id: 2 }
    ));

    json!({
        "scale_entries": scale,
        "live_keys_after_cases": store.live_keys().expect("live keys"),
        "bulk_load_ms": bulk_load_ms,
        "generation_build_ms_median": median(full),
        "generation_retained_bytes": generation_retained_bytes,
        "unchanged": {
            "snapshot_and_reuse_ms_median": median(unchanged),
            "reused_generation_retained_bytes": reused_retained_bytes,
        },
        "metadata_only": {
            "upsert_ms": metadata_upsert_ms,
            "reuse_build_ms": metadata_build_ms,
            "publish_redundant_ms": metadata_publish_ms,
            "reuse_equals_fresh_compile_on_scan": reuse_equals_fresh,
        },
        "cancellation": {
            "add_and_remove_ms": cancellation_mutations_ms,
            "reuse_build_ms": cancellation_build_ms,
            "publish_redundant_ms": cancellation_publish_ms,
        },
        "renewal": {
            "upsert_ms": renewal_upsert_ms,
            "build_ms": renewal_build_ms,
            "retained_bytes": renewal_retained_bytes,
            "coexisting_bytes_during_publication": generation_retained_bytes + renewal_retained_bytes,
            "publish_validated_ms": renewal_publish_ms,
        },
        "scan": {
            "haystack_bytes": text.len(),
            "before_renewal_ms_median": scan_before_ms,
            "after_renewal_ms_median": scan_after_ms,
            "matches_before_renewal": matches_before,
            "matches_after_renewal": matches_after,
        },
        "coherence_check_ms_median": median(coherence),
        "store_rebuilds": store.metrics().expect("metrics").num_rebuilds,
    })
}

fn main() {
    let mut scales: Vec<usize> = std::env::args()
        .skip(1)
        .map(|argument| argument.parse().expect("scale must be a count"))
        .collect();
    if scales.is_empty() {
        scales = vec![25_000, 100_000, 200_000];
    }

    let rustc = std::process::Command::new("rustc")
        .arg("--version")
        .output()
        .map(|output| String::from_utf8_lossy(&output.stdout).trim().to_owned())
        .unwrap_or_default();

    let mut runs = Vec::new();
    for scale in scales {
        eprintln!("measuring {scale} entries");
        runs.push(measure(scale));
    }

    let report = json!({
        "experiment": "dragonfly-aho-v01 DA-05 recognition reuse, renewal and cancellation measurements",
        "profile": "release",
        "host": {
            "cpu": "AMD Ryzen 7 5800X3D",
            "os": "Windows 11 Pro 10.0.26300",
            "target": "x86_64-pc-windows-msvc",
            "rustc": rustc,
        },
        "workload": "synthetic Alex-shaped entries: three-token labels, one surface per entry, no aliases or kinds; bulk loads of 4096; population scale-1 plus one reserved slot for the cancellation",
        "cases": {
            "unchanged": "no mutation; fingerprint equal",
            "metadata_only": "casing change of entity-0's label; fingerprint equal; redundant publication; scan output equal to a fresh compile",
            "cancellation": "one surface added and removed before publication; fingerprint equal; redundant publication",
            "renewal": "entity-0's label changes its pattern; fingerprint differs; automaton rebuilt; published",
        },
        "repetitions": {"generation_full": 3, "unchanged": 5, "coherence": 3, "scan": 7, "other_cases": 1},
        "units": {"time": "milliseconds", "memory": "bytes of net live heap"},
        "runs": runs,
    });

    let directory = concat!(env!("CARGO_MANIFEST_DIR"), "/../benchmarks");
    std::fs::create_dir_all(directory).expect("benchmarks directory");
    let path = format!("{directory}/DA05-RECOGNITION-REUSE-V01.json");
    let text = serde_json::to_string_pretty(&report).expect("json");
    std::fs::write(&path, &text).expect("write benchmark");
    println!("{text}");
}
