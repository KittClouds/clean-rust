//! DA-06 resource and reuse accounting at the consumer envelope (200,000 surfaces).
//!
//! Resource accounting separates the components of retained and temporary memory, each measured as a
//! delta of live heap bytes from a counting global allocator:
//!
//! - store: the Chrysalis map and the catalog together, as the store retains them;
//! - surface records: the logical records a build reads, retained only during the build;
//! - inventory: the Alex inventory the automaton is compiled from;
//! - automaton: the kernel representation, with the kernel's own `retained_bytes` report beside it;
//! - construction peak: the highest live heap reached while the automaton is compiled, above the live
//!   heap at the moment compilation starts (the store and the inventory, with the records already
//!   dropped). It is the transient cost of compilation, not the retained automaton;
//! - generation: a full `Generation::build` retained alongside its predecessor during a renewal, which
//!   is the temporary coexistence of two generations;
//! - publication peak: the highest live heap reached during validation and installation of a renewal.
//!
//! Host process memory is sampled from the operating system at named checkpoints; it is not an
//! allocator measurement and is reported as a separate series.
//!
//! Reuse accounting reports, separately, the fingerprint decision, the digests actually computed, the
//! digests skipped by the fast path, and the publication validation. A fast path that computes no
//! digest is not reported as a faster digest computation: the digest cost is measured directly on the
//! renewal path, where it is computed.
//!
//! Run from this directory with `cargo run --release --bin da06_accounting`.

use std::alloc::{GlobalAlloc, Layout, System};
use std::process::Command;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::Instant;

use dragonfly_aho::{Budget, Control, Limits, Scratch};
use dragonfly_alex::{compile_with, Inventory, LexiconInput, ScopeKey};
use dragonfly_chrysalis::generation::{bundle_digest, inventory_digest};
use dragonfly_chrysalis::{
    BuildLimits, Generation, LexiconStore, PublishDecision, Publisher,
};
use serde_json::{json, Value};

/// Live heap bytes, the high-water mark, and the allocation count. Single-threaded windows only.
struct Counting;

static LIVE: AtomicUsize = AtomicUsize::new(0);
static PEAK: AtomicUsize = AtomicUsize::new(0);
static ALLOCS: AtomicUsize = AtomicUsize::new(0);

// SAFETY: every operation is forwarded unchanged to the system allocator; only counters change.
unsafe impl GlobalAlloc for Counting {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        let pointer = System.alloc(layout);
        if !pointer.is_null() {
            let now = LIVE.fetch_add(layout.size(), Ordering::SeqCst) + layout.size();
            PEAK.fetch_max(now, Ordering::SeqCst);
            ALLOCS.fetch_add(1, Ordering::SeqCst);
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
            let now = LIVE.fetch_add(new_size, Ordering::SeqCst) + new_size;
            LIVE.fetch_sub(layout.size(), Ordering::SeqCst);
            PEAK.fetch_max(now, Ordering::SeqCst);
            ALLOCS.fetch_add(1, Ordering::SeqCst);
        }
        grown
    }
}

#[global_allocator]
static GLOBAL: Counting = Counting;

fn live() -> usize {
    LIVE.load(Ordering::SeqCst)
}

fn reset_peak() {
    PEAK.store(live(), Ordering::SeqCst);
}

fn peak() -> usize {
    PEAK.load(Ordering::SeqCst)
}

fn allocations() -> usize {
    ALLOCS.load(Ordering::SeqCst)
}

/// Working set of this process, sampled by the operating system.
fn working_set_mib(checkpoint: &str) -> Value {
    let output = Command::new("powershell")
        .args([
            "-NoProfile",
            "-Command",
            &format!("(Get-Process -Id {}).WorkingSet64", std::process::id()),
        ])
        .output()
        .expect("sample working set");
    let bytes: f64 = String::from_utf8_lossy(&output.stdout)
        .trim()
        .parse()
        .unwrap_or(f64::NAN);
    json!({ "checkpoint": checkpoint, "working_set_mib": bytes / 1_048_576.0 })
}

/// Alex-shaped synthetic label: three tokens, unique by its numeric token, lowercase ASCII, so the
/// normalized surface equals the label. Same generator as the DA-05 harness.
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

fn entry(index: usize, label: String) -> LexiconInput {
    LexiconInput {
        entity_id: format!("entity-{index}"),
        label,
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

/// Loads `count` entries in batches of the consumer bulk limit.
fn load(store: &LexiconStore, count: usize) {
    let mut next = 0;
    while next < count {
        let end = (next + 4096).min(count);
        let batch = (next..end).map(|i| entry(i, label(i))).collect();
        store.bulk_upsert(batch).expect("bulk load");
        next = end;
    }
}

fn accounting(count: usize) -> Value {
    let mut checkpoints = vec![working_set_mib("start")];
    let store = LexiconStore::new().expect("store");
    let base = live();
    let started = Instant::now();
    load(&store, count);
    let load_ms = millis(started);
    let store_bytes = live() - base;
    checkpoints.push(working_set_mib("after load"));
    assert_eq!(store.live_keys().expect("keys"), count);

    let snapshot = store.snapshot().expect("snapshot");

    // Components of one kernel build, each retained in turn.
    let before_records = live();
    let records = snapshot.surface_records().expect("records");
    let records_bytes = live() - before_records;

    let before_inventory = live();
    let inventory = Inventory::build(&records).expect("inventory");
    let inventory_bytes = live() - before_inventory;
    drop(records);

    reset_peak();
    let before_automaton = live();
    let automaton = compile_with(&inventory, Limits::ENVELOPE).expect("compile");
    let automaton_bytes = live() - before_automaton;
    let construction_peak = peak().saturating_sub(before_automaton);
    let kernel_retained = automaton.stats().retained_bytes;
    let kernel_stats = automaton.stats();
    checkpoints.push(working_set_mib("after kernel build"));

    // A full publication-path build, retained beside the first one: temporary coexistence.
    let publisher = Publisher::new();
    let first = Generation::build(&snapshot, BuildLimits::CONSUMER).expect("generation");
    let first_bytes_probe = (inventory_bytes, automaton_bytes);
    assert!(matches!(
        publisher.publish(first, None),
        PublishDecision::Published { publication_id: 1 }
    ));

    // A renewal: one label changes its pattern, so the automaton must be rebuilt and published.
    let renewal_label = |round: usize| label(count + round);
    let mut renewal_ms = Vec::new();
    let mut digest_ms = Vec::new();
    // Per-round digest share of the renewal build, so the share is reported with its spread.
    let mut digest_shares = Vec::new();
    let mut validation_ms = Vec::new();
    let mut verify_ms = Vec::new();
    let mut publish_peak = 0usize;
    let mut coexist_bytes = 0usize;
    let mut renewal_generation_bytes = 0usize;
    let mut recognition_upsert_ms = Vec::new();
    for round in 0..9 {
        let started = Instant::now();
        store
            .upsert(entry(7, renewal_label(round)))
            .expect("renewal upsert");
        recognition_upsert_ms.push(millis(started));
        let current_snapshot = store.snapshot().expect("snapshot");

        let before_build = live();
        let started = Instant::now();
        let prior = publisher.current().expect("serving");
        let candidate = Generation::build_reusing(&current_snapshot, BuildLimits::CONSUMER, &prior)
            .expect("renewal build");
        renewal_ms.push(millis(started));
        assert!(!candidate.automaton_reused(), "a renewal must not reuse the automaton");
        renewal_generation_bytes = live() - before_build;
        coexist_bytes = coexist_bytes.max(live() - before_build);

        // Digest computation on the renewal path, timed on its own.
        let inventory_now: &Inventory = candidate.inventory();
        // The digests are pure functions of the candidate, so each round computes them five times and
        // keeps the median. This damps host noise in the numerator; the build is timed once per round.
        let mut digest_repeats = Vec::with_capacity(5);
        let mut recomputed_bundle = [0u8; 32];
        for _ in 0..5 {
            let started = Instant::now();
            let recomputed_inventory = inventory_digest(inventory_now);
            recomputed_bundle = bundle_digest(
                inventory_now,
                &recomputed_inventory,
                candidate.profile(),
                candidate.kernel_limits(),
            );
            digest_repeats.push(millis(started));
        }
        let digest_elapsed = median(digest_repeats);
        digest_ms.push(digest_elapsed);
        digest_shares.push(100.0 * digest_elapsed / renewal_ms[renewal_ms.len() - 1]);
        assert_eq!(recomputed_bundle, candidate.bundle_digest());

        // Structural verification, which validation also performs on this path.
        let patterns: Vec<dragonfly_aho::Pattern<'_>> = inventory_now
            .surfaces
            .iter()
            .enumerate()
            .map(|(index, surface)| dragonfly_aho::Pattern {
                bytes: &surface.pattern,
                id: index as u32 + 1,
            })
            .collect();
        let started = Instant::now();
        candidate
            .automaton()
            .verify_structure(&patterns)
            .expect("structure");
        verify_ms.push(millis(started));
        drop(patterns);

        // Publication with full validation: a candidate that shares nothing with the serving one.
        let fresh_candidate =
            Generation::build(&current_snapshot, BuildLimits::CONSUMER).expect("fresh build");
        reset_peak();
        let before_publish = live();
        let started = Instant::now();
        let expected = publisher.current().map(|generation| generation.publication_id());
        let decision = publisher.publish(fresh_candidate, expected);
        validation_ms.push(millis(started));
        publish_peak = publish_peak.max(peak().saturating_sub(before_publish));
        assert!(
            matches!(decision, PublishDecision::Published { .. }),
            "renewal publication: {decision:?}"
        );
        drop(candidate);
    }
    checkpoints.push(working_set_mib("after renewals"));

    // Fast path, nothing changed: the fingerprint decides, and the candidate shares the serving
    // inventory and automaton. No digest is derived on this path.
    let serving_now = publisher.current().expect("serving");
    let unchanged_snapshot = store.snapshot().expect("snapshot");
    let mut unchanged_ms = Vec::new();
    for _ in 0..41 {
        let started = Instant::now();
        let candidate =
            Generation::build_reusing(&unchanged_snapshot, BuildLimits::CONSUMER, &serving_now)
                .expect("unchanged build");
        unchanged_ms.push(millis(started));
        assert!(candidate.automaton_reused());
        assert!(Arc::ptr_eq(candidate.inventory(), serving_now.inventory()));
    }

    // Metadata-only change (casing): the same fast path, then a redundant publication that returns
    // through the shared-object validation, which compares and does not recompute.
    // Nine casing toggles: each one changes the lexical text only, so each is a metadata-only mutation.
    let mut metadata_upsert_ms = Vec::new();
    for toggle in 0..9 {
        let text = if toggle % 2 == 0 {
            renewal_label(8).to_uppercase()
        } else {
            renewal_label(8)
        };
        let started = Instant::now();
        store
            .upsert(entry(7, text))
            .expect("metadata upsert");
        metadata_upsert_ms.push(millis(started));
    }
    let casing_snapshot = store.snapshot().expect("snapshot");
    let mut redundant_build_ms = Vec::new();
    let mut redundant_publish_ms = Vec::new();
    for _ in 0..41 {
        let started = Instant::now();
        let candidate =
            Generation::build_reusing(&casing_snapshot, BuildLimits::CONSUMER, &serving_now)
                .expect("metadata build");
        redundant_build_ms.push(millis(started));
        assert!(candidate.automaton_reused());
        let expected = publisher.current().map(|generation| generation.publication_id());
        let started = Instant::now();
        let decision = publisher.publish(candidate, expected);
        redundant_publish_ms.push(millis(started));
        assert!(
            matches!(decision, PublishDecision::Redundant { .. }),
            "metadata-only publication: {decision:?}"
        );
    }

    // Scan allocation: a steady-state leftmost scan must allocate nothing.
    let text: Vec<u8> = (0..1000).map(|i| label(i * 97 % count)).collect::<Vec<_>>().join(" ").into_bytes();
    let mut scratch = Scratch::new();
    let mut matches = 0u64;
    let _warm = automaton.leftmost_longest(&text, &mut scratch, Budget::UNLIMITED, |_| {
        Control::Continue
    });
    let before_scan = allocations();
    let report = automaton
        .leftmost_longest(&text, &mut scratch, Budget::UNLIMITED, |_| {
            matches += 1;
            Control::Continue
        })
        .expect("scan");
    let scan_allocations = allocations() - before_scan;

    json!({
        "scale": count,
        "store": {
            "retained_bytes": store_bytes,
            "load_ms": load_ms,
        },
        "components": {
            "surface_records_bytes": records_bytes,
            "inventory_bytes": inventory_bytes,
            "automaton_bytes_measured": automaton_bytes,
            "kernel_retained_bytes_reported": kernel_retained,
            "kernel_states": kernel_stats.states,
            "kernel_transitions": kernel_stats.transitions,
            "kernel_outputs": kernel_stats.outputs,
            "construction_peak_above_compile_start_bytes": construction_peak,
            "live_heap_at_compile_start_bytes": before_automaton,
        },
        "generation": {
            "first_inventory_plus_automaton_bytes": first_bytes_probe.0 + first_bytes_probe.1,
            "renewal_candidate_retained_bytes": renewal_generation_bytes,
            "coexisting_serving_plus_candidate_bytes": first_bytes_probe.0 + first_bytes_probe.1 + coexist_bytes,
            "publication_peak_above_live_bytes": publish_peak,
        },
        "reuse": {
            "renewal_build_ms_median": median(renewal_ms.clone()),
            "renewal_digest_ms_median_inventory_plus_bundle": median(digest_ms.clone()),
            "renewal_digest_share_percent_median_of_rounds": median(digest_shares.clone()),
            "renewal_digest_share_percent_ratio_of_medians": 100.0 * median(digest_ms.clone()) / median(renewal_ms.clone()),
            "renewal_digest_share_percent_min_round":digest_shares.iter().cloned().fold(f64::INFINITY, f64::min),
            "renewal_digest_share_percent_max_round": digest_shares.iter().cloned().fold(f64::NEG_INFINITY, f64::max),
            "renewal_rounds": renewal_ms.len(),
            "upsert_recognition_relevant_ms_median": median(recognition_upsert_ms.clone()),
            "upsert_metadata_only_ms_median": median(metadata_upsert_ms.clone()),
            "renewal_verify_structure_ms_median": median(verify_ms.clone()),
            "renewal_publication_with_full_validation_ms_median": median(validation_ms.clone()),
            "unchanged_fast_path_build_ms_median": median(unchanged_ms.clone()),
            "metadata_only_fast_path_build_ms_median": median(redundant_build_ms.clone()),
            "metadata_only_shared_validation_publish_ms_median": median(redundant_publish_ms.clone()),
            // Structural, not counted: generation.rs assemble() returns on the fast path before any call
            // to inventory_digest or bundle_digest. No digest counter is instrumented in production code.
            "digests_on_fast_paths": "none by construction (assemble returns before the digest calls)",
        },
        "scan": {
            "leftmost_allocations_per_scan": scan_allocations,
            "leftmost_matches": report.matches,
            "text_bytes": text.len(),
        },
        "working_set": checkpoints,
    })
}

fn main() {
    let count: usize = std::env::args()
        .nth(1)
        .map(|value| value.parse().expect("scale"))
        .unwrap_or(200_000);
    let report = accounting(count);
    println!("{}", serde_json::to_string_pretty(&report).expect("json"));
}
