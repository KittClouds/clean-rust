//! DA-04 measurement harness for the Chrysalis-backed store and the generation compiler.
//!
//! Measures, at each requested scale: bulk load, physical reconstruction, snapshot acquisition,
//! the retained cost of one held snapshot and of one generation (counting allocator), full
//! generation build, reused build, renewal after a single relabel, and publication validation.
//!
//! Run from this directory with `cargo run --release -- 25000 100000 200000`.

use std::alloc::{GlobalAlloc, Layout, System};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Instant;

use dragonfly_aho::Pattern;
use dragonfly_alex::{LexiconInput, ScopeKey};
use dragonfly_chrysalis::generation::{bundle_digest, inventory_digest};
use dragonfly_chrysalis::{BuildLimits, Generation, LexiconStore, PublishDecision, Publisher};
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

/// Alex-shaped synthetic label: three tokens, unique by its numeric token.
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
fn entry(index: usize) -> LexiconInput {
    LexiconInput {
        entity_id: format!("entity-{index}"),
        label: label(index),
        aliases: Vec::new(),
        kind: None,
        scope: ScopeKey::default(),
    }
}

fn millis(since: Instant) -> f64 {
    since.elapsed().as_secs_f64() * 1_000.0
}

fn median(mut values: Vec<f64>) -> f64 {
    values.sort_by(|a, b| a.partial_cmp(b).expect("finite timing"));
    values[values.len() / 2]
}

fn measure(scale: usize) -> Value {
    let store = LexiconStore::new().expect("store");

    let started = Instant::now();
    let mut next = 0;
    while next < scale {
        let end = (next + 4096).min(scale);
        store
            .bulk_upsert((next..end).map(entry).collect())
            .expect("bulk load");
        next = end;
    }
    let bulk_load_ms = millis(started);

    let started = Instant::now();
    store.reconstruct().expect("reconstruct");
    let reconstruct_ms = millis(started);

    let mut acquire = Vec::new();
    for _ in 0..41 {
        let started = Instant::now();
        let snapshot = store.snapshot().expect("snapshot");
        acquire.push(millis(started));
        drop(snapshot);
    }

    let before = live();
    let held = store.snapshot().expect("snapshot");
    let snapshot_retained_bytes = live().saturating_sub(before);
    let persisted_base_bytes = held.base_bytes();
    drop(held);

    let snapshot = store.snapshot().expect("snapshot");
    let mut full = Vec::new();
    for _ in 0..3 {
        let started = Instant::now();
        let built = Generation::build(&snapshot, BuildLimits::CONSUMER).expect("build");
        full.push(millis(started));
        drop(built);
    }

    let before = live();
    let generation = Generation::build(&snapshot, BuildLimits::CONSUMER).expect("build");
    let generation_retained_bytes = live().saturating_sub(before);

    let mut reused = Vec::new();
    for _ in 0..3 {
        let started = Instant::now();
        let again = Generation::build_reusing(&snapshot, BuildLimits::CONSUMER, &generation)
            .expect("reuse");
        reused.push(millis(started));
        assert!(again.automaton_reused(), "an unchanged inventory must reuse");
        drop(again);
    }
    // Dropped before the mutation, so the mutation does not copy the catalog for this snapshot.
    drop(snapshot);

    let relabel = LexiconInput {
        entity_id: "entity-0".to_owned(),
        label: format!("{} renewed", label(0)),
        aliases: Vec::new(),
        kind: None,
        scope: ScopeKey::default(),
    };
    let started = Instant::now();
    store.upsert(relabel).expect("renewal mutation");
    let renewal_upsert_ms = millis(started);

    let renewed_snapshot = store.snapshot().expect("snapshot");
    let started = Instant::now();
    let renewed = Generation::build_reusing(&renewed_snapshot, BuildLimits::CONSUMER, &generation)
        .expect("renewal build");
    let renewal_build_ms = millis(started);
    assert!(!renewed.automaton_reused(), "a changed inventory must rebuild");
    let surfaces = renewed.surface_count();

    // Publication validation is the sum of these three parts: both digests and the structural check.
    let mut inventory_digest_ms = Vec::new();
    let mut bundle_digest_ms = Vec::new();
    for _ in 0..3 {
        let started = Instant::now();
        let digest = inventory_digest(&renewed.inventory());
        inventory_digest_ms.push(millis(started));
        assert_eq!(digest, renewed.inventory_digest());

        let started = Instant::now();
        let bundle = bundle_digest(
            &renewed.inventory(),
            &digest,
            renewed.profile(),
            renewed.kernel_limits(),
        );
        bundle_digest_ms.push(millis(started));
        assert_eq!(bundle, renewed.bundle_digest());
    }
    let mut verify_structure_ms = Vec::new();
    let exhaustive_ms;
    {
        let patterns: Vec<Pattern<'_>> = renewed
            .inventory()
            .surfaces
            .iter()
            .enumerate()
            .map(|(index, surface)| Pattern {
                bytes: &surface.pattern,
                id: index as u32 + 1,
            })
            .collect();
        for _ in 0..3 {
            let started = Instant::now();
            renewed
                .automaton()
                .verify_structure(&patterns)
                .expect("structure verifies");
            verify_structure_ms.push(millis(started));
        }
        let started = Instant::now();
        renewed
            .automaton()
            .verify_structure_exhaustive(&patterns)
            .expect("exhaustive structure verifies");
        exhaustive_ms = millis(started);
    }

    let publisher = Publisher::new();
    let started = Instant::now();
    let decision = publisher.publish(renewed, None);
    let publish_validate_ms = millis(started);
    assert!(matches!(decision, PublishDecision::Published { .. }));

    json!({
        "scale_entries": scale,
        "live_keys": store.live_keys().expect("live keys"),
        "surfaces_after_renewal": surfaces,
        "persisted_base_bytes": persisted_base_bytes,
        "bulk_load_ms": bulk_load_ms,
        "reconstruct_ms": reconstruct_ms,
        "snapshot_acquire_ms_median": median(acquire),
        "snapshot_retained_bytes": snapshot_retained_bytes,
        "generation_build_ms_median": median(full),
        "generation_retained_bytes": generation_retained_bytes,
        "generation_reuse_build_ms_median": median(reused),
        "renewal_upsert_ms": renewal_upsert_ms,
        "renewal_build_ms": renewal_build_ms,
        "publish_validate_ms": publish_validate_ms,
        "validation_parts_ms_median": {
            "inventory_digest": median(inventory_digest_ms),
            "bundle_digest": median(bundle_digest_ms),
            "verify_structure": median(verify_structure_ms),
            "verify_structure_exhaustive_reference_single_run": exhaustive_ms,
        },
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
        "experiment": "dragonfly-aho-v01 DA-04 Chrysalis integration measurements",
        "profile": "release",
        "host": {
            "cpu": "AMD Ryzen 7 5800X3D",
            "os": "Windows 11 Pro 10.0.26300",
            "target": "x86_64-pc-windows-msvc",
            "rustc": rustc,
        },
        "workload": "synthetic Alex-shaped entries: three-token labels, one surface per entry, no aliases or kinds, bulk loads of 4096",
        "repetitions": {"snapshot": 41, "generation_full": 3, "generation_reuse": 3, "renewal": 1},
        "units": {"time": "milliseconds", "memory": "bytes of net live heap"},
        "runs": runs,
    });

    let directory = concat!(env!("CARGO_MANIFEST_DIR"), "/../benchmarks");
    std::fs::create_dir_all(directory).expect("benchmarks directory");
    let path = format!("{directory}/DA04-CHRYSALIS-SCALE-V01.json");
    let text = serde_json::to_string_pretty(&report).expect("json");
    std::fs::write(&path, &text).expect("write benchmark");
    println!("{text}");
}
